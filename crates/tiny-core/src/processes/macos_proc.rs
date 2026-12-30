//! Direct macOS `libproc` process sampling.
//!
//! Replaces `sysinfo`'s per-tick `KERN_PROCARGS2` (full argv + env kernel copy
//! for every readable process), `PROC_PIDVNODEPATHINFO`, and triple
//! `proc_listallpids` on PID-set reads with `PROC_PIDTBSDINFO` +
//! `proc_pid_rusage(RUSAGE_INFO_V2)` + `proc_pidpath` fallback for root/system
//! processes such as `launchd` (PID 1).

use std::ffi::OsStr;
use std::os::unix::ffi::OsStrExt;
use std::path::{Component, Path, PathBuf};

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

/// The kernel's `proc_bsdinfo` for a single PID, via `PROC_PIDTBSDINFO`.
pub(super) fn bsd_info(pid: u32) -> Option<libc::proc_bsdinfo> {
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
    (rc == expected).then_some(info)
}

/// Reads basic BSD metadata for a single PID.
pub(super) fn read_bsd(pid: u32) -> Option<BasicInfo> {
    let info = bsd_info(pid)?;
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
/// readable, else `pbi_name` / `pbi_comm`. A file named after a release
/// ([`looks_like_version`]) gives way to the name the process was launched by.
/// Callers cache the name per process, so the command line is read once per
/// such process, never per tick.
pub(super) fn process_name(pid: u32, basic: &BasicInfo, exe: Option<&Path>) -> String {
    let name = exe
        .and_then(exe_file_name)
        .unwrap_or_else(|| basic.fallback_name.clone());
    if !looks_like_version(&name) {
        return name;
    }
    read_procargs(pid)
        .and_then(|buffer| launch_name(&buffer))
        .unwrap_or(name)
}

/// `2.1.337`: an executable named after a release. Installers that keep each
/// release side by side (Claude Code's native installer runs
/// `~/.local/share/claude/versions/2.1.337` through a `claude` link) leave the
/// process a name that says nothing; the name it was launched by does.
pub(super) fn looks_like_version(name: &str) -> bool {
    name.starts_with(|c: char| c.is_ascii_digit())
        && name.contains('.')
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '+' | '_'))
}

/// The file name of `argv[0]` in a `KERN_PROCARGS2` buffer (`argc`, the
/// executable path, NUL padding, then the arguments). Only the first argument
/// is looked at and only its last path component is kept: the rest of the
/// command line can hold tokens and is never read. `None` when it is empty or
/// itself a release number. An empty `argv[0]` cannot be told from the padding,
/// so what follows it (a flag, an environment entry) is refused by shape.
pub(super) fn launch_name(buffer: &[u8]) -> Option<String> {
    let argc = i32::from_ne_bytes(buffer.get(..4)?.try_into().ok()?);
    if argc < 1 {
        return None;
    }
    let rest = &buffer[4..];
    let rest = &rest[rest.iter().position(|byte| *byte == 0)?..];
    let first = rest.iter().position(|byte| *byte != 0)?;
    let arg0 = rest[first..].split(|byte| *byte == 0).next()?;
    let file = Path::new(OsStr::from_bytes(arg0)).file_name()?.to_str()?;
    (!file.is_empty() && !file.starts_with('-') && !file.contains('=') && !looks_like_version(file))
        .then(|| file.to_string())
}

/// The file `pid` was started from, for a process whose file is gone from the
/// disk (an app updated while it ran), when `proc_pidpath` has no name left
/// to give. `None` when macOS will not say or the path may not be the real one.
pub(crate) fn started_from(pid: u32) -> Option<PathBuf> {
    launch_path(&read_procargs(pid)?).filter(|path| is_real_location(path))
}

/// The executable path of a `KERN_PROCARGS2` buffer; nothing after it is read.
fn launch_path(buffer: &[u8]) -> Option<PathBuf> {
    let path = buffer.get(4..)?.split(|byte| *byte == 0).next()?;
    Some(PathBuf::from(OsStr::from_bytes(path)))
}

/// Whether `path`, which may name nothing now, is spelled as the disk spells
/// it: absolute, with no `..` and no link in the part that still exists. A
/// link may have pointed elsewhere when the process started.
fn is_real_location(path: &Path) -> bool {
    path.is_absolute()
        && !path.components().any(|c| c == Component::ParentDir)
        && path
            .ancestors()
            .find(|part| std::fs::symlink_metadata(part).is_ok())
            .is_some_and(|part| std::fs::canonicalize(part).is_ok_and(|real| real == part))
}

/// `pid`'s `KERN_PROCARGS2` buffer: argv and environment. Callers parse what
/// they need and drop it; nothing from it is stored beyond their result.
pub(super) fn read_procargs(pid: u32) -> Option<Vec<u8>> {
    let pid = libc::c_int::try_from(pid).ok().filter(|pid| *pid > 0)?;
    let mut mib = [libc::CTL_KERN, libc::KERN_PROCARGS2, pid];
    let mut size: libc::size_t = 0;
    // SAFETY: a null output buffer asks only for the size, written to `size`.
    let status = unsafe {
        libc::sysctl(
            mib.as_mut_ptr(),
            3,
            std::ptr::null_mut(),
            &mut size,
            std::ptr::null_mut(),
            0,
        )
    };
    if status != 0 || size == 0 {
        return None;
    }
    let mut buffer = vec![0u8; size];
    // SAFETY: `buffer` is `size` writable bytes; the kernel writes at most `size` and updates it.
    let status = unsafe {
        libc::sysctl(
            mib.as_mut_ptr(),
            3,
            buffer.as_mut_ptr().cast(),
            &mut size,
            std::ptr::null_mut(),
            0,
        )
    };
    if status != 0 {
        return None;
    }
    buffer.truncate(size);
    Some(buffer)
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

#[cfg(test)]
mod tests {
    use super::*;

    /// A `KERN_PROCARGS2` buffer: argc, executable path, NUL padding, arguments, environment.
    fn buffer(exe: &str, args: &[&str]) -> Vec<u8> {
        let mut bytes = i32::try_from(args.len()).unwrap().to_ne_bytes().to_vec();
        bytes.extend_from_slice(exe.as_bytes());
        bytes.extend_from_slice(b"\0\0\0\0");
        for arg in args.iter().chain(&["TOKEN=sk-secret"]) {
            bytes.extend_from_slice(arg.as_bytes());
            bytes.push(0);
        }
        bytes
    }

    #[test]
    fn the_launch_path_is_read_and_nothing_after_it() {
        let path = launch_path(&buffer(NATIVE, &["claude", "--key=sk-secret"]));
        assert_eq!(path, Some(PathBuf::from(NATIVE)));
        assert_eq!(launch_path(&[1, 0]), None);
    }

    #[test]
    fn a_launch_path_through_a_link_or_a_relative_one_is_not_believed() {
        let folder = tempfile::tempdir().unwrap();
        let root = std::fs::canonicalize(folder.path()).unwrap();
        std::fs::create_dir(root.join("App")).unwrap();
        std::os::unix::fs::symlink(root.join("App"), root.join("Current")).unwrap();
        std::os::unix::fs::symlink(root.join("old"), root.join("tool")).unwrap();
        // The file, or its whole version folder, may be gone.
        assert!(is_real_location(&root.join("App/helper")));
        assert!(is_real_location(&root.join("App/1.2/helper")));
        for path in ["Current/helper", "tool", "App/../App/helper"] {
            assert!(!is_real_location(&root.join(path)), "{path}");
        }
        assert!(!is_real_location(Path::new("App/helper")));
        assert!(!is_real_location(Path::new("")));
    }

    const NATIVE: &str = "/Users/me/.local/share/claude/versions/2.1.337";

    #[test]
    fn a_release_named_executable_is_named_by_how_it_was_launched() {
        assert_eq!(
            launch_name(&buffer(NATIVE, &["claude", "--resume"])).as_deref(),
            Some("claude")
        );
        assert_eq!(
            launch_name(&buffer(NATIVE, &["/Users/me/.local/bin/claude"])).as_deref(),
            Some("claude")
        );
    }

    #[test]
    fn a_launch_name_that_is_itself_a_release_or_missing_is_no_name() {
        assert_eq!(launch_name(&buffer(NATIVE, &[NATIVE])), None);
        assert_eq!(launch_name(&buffer(NATIVE, &[""])), None);
        assert_eq!(launch_name(&buffer(NATIVE, &[])), None);
        assert_eq!(launch_name(&[1, 0]), None);
    }

    #[test]
    fn only_release_numbers_look_like_versions() {
        for name in ["2.1.337", "0.13.2", "1.0.0-beta.1", "2.1.337+build"] {
            assert!(looks_like_version(name), "{name}");
        }
        for name in [
            "claude",
            "codex",
            "node",
            "Python3.12",
            "2",
            "-zsh",
            "3 copy.app",
            "",
        ] {
            assert!(!looks_like_version(name), "{name}");
        }
    }
}
