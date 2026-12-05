//! Direct macOS `libproc` process sampling.
//!
//! Replaces `sysinfo`'s per-tick `KERN_PROCARGS2` (full argv + env kernel copy
//! for every readable process), `PROC_PIDVNODEPATHINFO`, and triple
//! `proc_listallpids` on PID-set reads with `PROC_PIDTBSDINFO` +
//! `proc_pid_rusage(RUSAGE_INFO_V2)` + `proc_pidpath` fallback for root/system
//! processes such as `launchd` (PID 1).

use std::ffi::OsStr;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};

use super::footprint::{ticks_to_ns, timebase};

/// Basic process identity & ownership fields returned by `PROC_PIDTBSDINFO`.
#[derive(Debug, Clone)]
pub(super) struct BasicInfo {
    pub parent_pid: Option<u32>,
    pub start_time: u64,
    pub uid: u32,
    pub effective_uid: u32,
    pub zombie: bool,
    pub comm: [u8; 16],
    pub fallback_name: String,
}

/// Resource counters from a single `proc_pid_rusage(RUSAGE_INFO_V2)` syscall.
#[derive(Debug, Clone, Copy, Default)]
pub(super) struct Rusage {
    pub resident_bytes: u64,
    pub footprint_bytes: Option<u64>,
    /// Own user + system CPU time (excluding reaped children) for delta CPU%.
    pub own_cpu_ns: u64,
    /// Cumulative user + system + reaped children CPU time for `ProcessInfo::cpu_time_ns`.
    pub total_cpu_ns: Option<u64>,
}

/// Reads basic BSD metadata for a single PID via `PROC_PIDTBSDINFO`.
pub(super) fn read_bsd(pid: u32) -> Option<BasicInfo> {
    let pid_i32 = libc::c_int::try_from(pid).ok()?;
    if pid_i32 <= 0 {
        return None;
    }
    // SAFETY: all-zero `proc_bsdinfo` is valid POD.
    let mut info: libc::proc_bsdinfo = unsafe { std::mem::zeroed() };
    let expected = std::mem::size_of::<libc::proc_bsdinfo>() as libc::c_int;
    let rc = unsafe {
        libc::proc_pidinfo(
            pid_i32,
            libc::PROC_PIDTBSDINFO,
            0,
            (&mut info as *mut libc::proc_bsdinfo).cast(),
            expected,
        )
    };
    if rc != expected {
        return None;
    }
    let comm = comm_from_slice(&info.pbi_comm);
    let long = c_char_str(&info.pbi_name);
    let fallback_name = if long.is_empty() {
        c_char_str(&info.pbi_comm)
    } else {
        long
    };
    Some(BasicInfo {
        parent_pid: (info.pbi_ppid > 0).then_some(info.pbi_ppid),
        start_time: info.pbi_start_tvsec,
        uid: info.pbi_ruid,
        effective_uid: info.pbi_uid,
        zombie: info.pbi_status == libc::SZOMB,
        comm,
        fallback_name,
    })
}

/// Reads executable path for `pid` into a caller-supplied stack buffer (zero heap
/// allocation on failure or when callers compare against a cached path).
pub(super) fn read_exe_into(
    pid: u32,
    buf: &mut [u8; libc::PROC_PIDPATHINFO_MAXSIZE as usize],
) -> Option<&Path> {
    let pid_i32 = libc::c_int::try_from(pid).ok()?;
    if pid_i32 <= 0 {
        return None;
    }
    // SAFETY: `buf` is `PROC_PIDPATHINFO_MAXSIZE` bytes as required by `proc_pidpath`.
    let len = unsafe { libc::proc_pidpath(pid_i32, buf.as_mut_ptr().cast(), buf.len() as u32) };
    if len <= 0 {
        return None;
    }
    Some(Path::new(OsStr::from_bytes(&buf[..len as usize])))
}

pub(super) fn read_exe(pid: u32) -> Option<PathBuf> {
    let mut buf = [0u8; libc::PROC_PIDPATHINFO_MAXSIZE as usize];
    read_exe_into(pid, &mut buf).map(Path::to_path_buf)
}

/// Reads resident size, physical footprint, and own/cumulative CPU times in one
/// `proc_pid_rusage(RUSAGE_INFO_V2)` syscall.
pub(super) fn read_rusage(pid: u32) -> Option<Rusage> {
    let pid_i32 = libc::c_int::try_from(pid).ok()?;
    if pid_i32 <= 0 {
        return None;
    }
    // SAFETY: all-zero `rusage_info_v2` is valid POD.
    let mut info: libc::rusage_info_v2 = unsafe { std::mem::zeroed() };
    let status = unsafe {
        libc::proc_pid_rusage(
            pid_i32,
            libc::RUSAGE_INFO_V2,
            (&mut info as *mut libc::rusage_info_v2).cast(),
        )
    };
    if status != 0 {
        return None;
    }
    let own_ticks = info.ri_user_time.saturating_add(info.ri_system_time);
    let total_ticks = own_ticks
        .saturating_add(info.ri_child_user_time)
        .saturating_add(info.ri_child_system_time);
    let tb = timebase();
    let own_cpu_ns = tb.map_or(0, |(n, d)| ticks_to_ns(own_ticks, n, d));
    let alive_footprint = info.ri_phys_footprint > 0;
    Some(Rusage {
        resident_bytes: info.ri_resident_size,
        footprint_bytes: alive_footprint.then_some(info.ri_phys_footprint),
        own_cpu_ns,
        total_cpu_ns: alive_footprint
            .then(|| tb.map(|(n, d)| ticks_to_ns(total_ticks, n, d)))
            .flatten(),
    })
}

/// Executable filename component, when present and valid UTF-8.
pub(super) fn exe_file_name(exe: &Path) -> Option<String> {
    exe.file_name()
        .and_then(OsStr::to_str)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
}

/// Process display name matching `sysinfo` on macOS: executable file name when
/// readable, else `pbi_name` / `pbi_comm`.
pub(super) fn process_name(basic: &BasicInfo, exe: Option<&Path>) -> String {
    if let Some(name) = exe.and_then(exe_file_name) {
        return name;
    }
    basic.fallback_name.clone()
}

fn comm_from_slice(slice: &[libc::c_char]) -> [u8; 16] {
    let mut out = [0u8; 16];
    for (dst, &src) in out.iter_mut().zip(slice.iter()) {
        *dst = src as u8;
    }
    out
}

fn c_char_str(buf: &[libc::c_char]) -> String {
    let bytes: Vec<u8> = buf
        .iter()
        .take_while(|&&c| c != 0)
        .map(|&c| c as u8)
        .collect();
    String::from_utf8_lossy(&bytes).into_owned()
}
