//! The other drives a Duplicates scan may look at. Deny by default: only a
//! writable drive on this Mac that the user sees in Finder, and never a
//! backup, a disk image, a network share or another macOS system. A copy
//! there is shown and may be the one that stays, but is never moved: Finder
//! may delete at once on a drive with no Trash.

use std::path::{Path, PathBuf};
use std::time::Duration;

use crate::runner::CommandRunner;

/// A drive a scan may look at.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Drive {
    pub mount: PathBuf,
    /// Its name in Finder.
    pub name: String,
    pub device: u64,
    pub total: u64,
    /// Its own bytes; `None` when macOS does not say.
    pub used: Option<u64>,
}

/// A drive, or one folder of it, to look at.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DriveFolder {
    pub path: PathBuf,
    pub drive: Drive,
}

/// How long `diskutil` may take for one drive.
const DISKUTIL_TIMEOUT: Duration = Duration::from_secs(10);

/// What a Time Machine drive, or a drive with macOS on it, holds at its top.
const NEVER_HOLDING: &[&str] = &[
    "Backups.backupdb",
    "backup_manifest.plist",
    "System/Library",
    // The Data volume of another macOS.
    "private/var",
];

/// A mounted volume, as `getmntinfo` lists it.
#[derive(Debug, Clone, Default)]
struct Mount {
    on: PathBuf,
    local: bool,
    read_only: bool,
    /// macOS keeps it out of Finder.
    hidden: bool,
    total: u64,
    used: Option<u64>,
}

/// The drives a scan may look at, in name order.
#[cfg(target_os = "macos")]
pub fn drives(home: &Path, runner: &dyn CommandRunner) -> Vec<Drive> {
    eligible(mounts(), home, runner)
}

#[cfg(not(target_os = "macos"))]
pub fn drives(home: &Path, runner: &dyn CommandRunner) -> Vec<Drive> {
    eligible(Vec::new(), home, runner)
}

fn eligible(mounts: Vec<Mount>, home: &Path, runner: &dyn CommandRunner) -> Vec<Drive> {
    use std::os::unix::fs::MetadataExt;

    let Ok(home) = std::fs::metadata(home) else {
        return Vec::new();
    };
    let mut drives: Vec<Drive> = mounts
        .into_iter()
        .filter(is_in_finder_and_writable)
        // The home may live on a drive of its own.
        .filter(|m| is_apart_from(&m.on, home.dev()))
        .filter(|m| is_a_disk(&m.on, runner))
        .filter(|m| holds_none_of(&m.on, NEVER_HOLDING))
        .filter_map(|m| {
            let meta = std::fs::symlink_metadata(&m.on).ok()?;
            Some(Drive {
                name: m.on.file_name()?.to_string_lossy().into_owned(),
                device: meta.dev(),
                total: m.total,
                used: m.used,
                mount: m.on,
            })
        })
        .collect();
    drives.sort_by(|a, b| a.name.cmp(&b.name));
    drives
}

/// False on the volume `device`, and when the drive cannot be read.
fn is_apart_from(mount: &Path, device: u64) -> bool {
    use std::os::unix::fs::MetadataExt;
    std::fs::symlink_metadata(mount).is_ok_and(|meta| meta.is_dir() && meta.dev() != device)
}

fn is_in_finder_and_writable(mount: &Mount) -> bool {
    mount.local
        && !mount.read_only
        && !mount.hidden
        && mount.on.parent() == Some(Path::new("/Volumes"))
}

/// Only when each is known to be absent.
fn holds_none_of(mount: &Path, names: &[&str]) -> bool {
    names.iter().all(|name| {
        std::fs::symlink_metadata(mount.join(name))
            .is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound)
    })
}

/// False for a disk image, and when `diskutil` does not say what it is.
fn is_a_disk(mount: &Path, runner: &dyn CommandRunner) -> bool {
    let Some(path) = mount.to_str() else {
        return false;
    };
    let Ok(info) = runner.output("diskutil", &["info", "-plist", path], DISKUTIL_TIMEOUT) else {
        return false;
    };
    info.success()
        && string_after(&info.stdout, "BusProtocol").is_some_and(|bus| bus != "Disk Image")
}

/// The string that follows `key` in an XML property list.
fn string_after<'a>(plist: &'a str, key: &str) -> Option<&'a str> {
    let (_, rest) = plist.split_once(&format!("<key>{key}</key>"))?;
    let (value, _) = rest
        .trim_start()
        .strip_prefix("<string>")?
        .split_once("</string>")?;
    (!value.trim().is_empty()).then(|| value.trim())
}

#[cfg(target_os = "macos")]
fn mounts() -> Vec<Mount> {
    use std::ffi::{CStr, OsStr};
    use std::os::unix::ffi::OsStrExt;

    use crate::disk_breakdown::volumes::space_used;

    let mut buffer: *mut libc::statfs = std::ptr::null_mut();
    // SAFETY: getmntinfo_r_np allocates `buffer`, an array of `count` records
    // that is this call's own and is freed below.
    let count = unsafe { getmntinfo_r_np(&mut buffer, libc::MNT_NOWAIT) };
    if count <= 0 || buffer.is_null() {
        return Vec::new();
    }
    // SAFETY: see above; `count` records are valid.
    let records = unsafe { std::slice::from_raw_parts(buffer, count as usize) };
    let has = |flags: u32, flag: libc::c_int| flags & flag as u32 != 0;
    let mounts = records
        .iter()
        .map(|record| {
            let block = u64::from(record.f_bsize);
            // A share that does not answer would hold up the list.
            let local = has(record.f_flags, libc::MNT_LOCAL);
            // SAFETY: the kernel NUL-terminates this fixed-size name field.
            let on = unsafe { CStr::from_ptr(record.f_mntonname.as_ptr()) };
            // SAFETY: as above.
            let apfs = unsafe { CStr::from_ptr(record.f_fstypename.as_ptr()) } == c"apfs";
            Mount {
                on: PathBuf::from(OsStr::from_bytes(on.to_bytes())),
                local,
                read_only: has(record.f_flags, libc::MNT_RDONLY),
                hidden: has(record.f_flags, libc::MNT_DONTBROWSE),
                total: record.f_blocks.saturating_mul(block),
                used: local
                    .then(|| space_used(&record.f_mntonname))
                    .flatten()
                    .or_else(|| {
                        // An APFS volume's free space is its whole container's.
                        (!apfs).then(|| {
                            (record.f_blocks.saturating_sub(record.f_bfree)).saturating_mul(block)
                        })
                    }),
            }
        })
        .collect();
    // SAFETY: the array is malloc'ed and nothing borrows it any more.
    unsafe { libc::free(buffer.cast()) };
    mounts
}

#[cfg(target_os = "macos")]
extern "C" {
    /// `getmntinfo` with a buffer of the caller's own (macOS 10.13).
    fn getmntinfo_r_np(mounts: *mut *mut libc::statfs, flags: libc::c_int) -> libc::c_int;
}

/// `folder` on one of `drives`: a real folder, still on that drive.
pub fn drive_folder(drives: &[Drive], folder: &Path) -> Option<DriveFolder> {
    use std::os::unix::fs::MetadataExt;

    let path = std::fs::canonicalize(folder).ok()?;
    let meta = std::fs::symlink_metadata(&path).ok()?;
    let drive = drives
        .iter()
        .find(|d| path.starts_with(&d.mount) && meta.dev() == d.device)?;
    meta.is_dir().then(|| DriveFolder {
        path,
        drive: drive.clone(),
    })
}

/// `folders` without one that lies inside another, so nothing is read twice.
pub fn apart(mut folders: Vec<DriveFolder>) -> Vec<DriveFolder> {
    folders.sort_by(|a, b| a.path.cmp(&b.path));
    let mut kept: Vec<DriveFolder> = Vec::new();
    for folder in folders {
        if !kept.iter().any(|k| folder.path.starts_with(&k.path)) {
            kept.push(folder);
        }
    }
    kept
}

/// Whether a folder above `path` on its drive is named like a backup.
pub fn may_be_backup(path: &Path, drive: &Drive) -> bool {
    path.strip_prefix(&drive.mount).is_ok_and(|rel| {
        rel.parent().is_some_and(|dir| {
            dir.components().any(|c| {
                c.as_os_str()
                    .to_string_lossy()
                    .to_lowercase()
                    .contains("backup")
            })
        })
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runner::test_support::MockRunner;

    fn info(bus: &str) -> String {
        format!("<dict>\n\t<key>BusProtocol</key>\n\t<string>{bus}</string>\n</dict>")
    }

    #[test]
    fn a_disk_image_or_an_unknown_disk_is_left_out() {
        let ask = |stdout: &str, status| {
            let args = ["info", "-plist", "/Volumes/T7"];
            let runner = MockRunner::new().with_exit("diskutil", &args, status, stdout);
            is_a_disk(Path::new("/Volumes/T7"), &runner)
        };
        assert!(ask(&info("USB"), 0));
        assert!(!ask(&info("Disk Image"), 0));
        assert!(!ask(&info("USB"), 1));
        assert!(!ask("<dict></dict>", 0));
        assert!(!ask(&info(""), 0));
    }

    #[test]
    fn a_backup_or_a_system_drive_is_left_out() {
        for name in NEVER_HOLDING {
            let dir = tempfile::tempdir().unwrap();
            assert!(holds_none_of(dir.path(), NEVER_HOLDING));
            std::fs::create_dir_all(dir.path().join(name)).unwrap();
            assert!(!holds_none_of(dir.path(), NEVER_HOLDING), "{name}");
        }
    }

    #[test]
    fn a_network_read_only_hidden_or_misplaced_mount_is_left_out() {
        let fine = || Mount {
            on: PathBuf::from("/Volumes/T7"),
            local: true,
            ..Default::default()
        };
        assert!(is_in_finder_and_writable(&fine()));
        let mut network = fine();
        network.local = false;
        let mut read_only = fine();
        read_only.read_only = true;
        let mut hidden = fine();
        hidden.hidden = true;
        let mut system = fine();
        system.on = PathBuf::from("/System/Volumes/Data");
        for mount in [network, read_only, hidden, system] {
            assert!(!is_in_finder_and_writable(&mount), "{mount:?}");
        }
    }

    #[test]
    fn the_drive_the_home_is_on_is_not_another_one() {
        use std::os::unix::fs::MetadataExt;
        let dir = tempfile::tempdir().unwrap();
        let device = std::fs::metadata(dir.path()).unwrap().dev();
        assert!(!is_apart_from(dir.path(), device));
        assert!(is_apart_from(dir.path(), device + 1));
        assert!(!is_apart_from(&dir.path().join("absent"), device + 1));
    }

    #[test]
    fn a_folder_is_taken_only_on_a_listed_drive_and_once() {
        use std::os::unix::fs::MetadataExt;
        let dir = tempfile::tempdir().unwrap();
        let mount = dir.path().canonicalize().unwrap().join("T7");
        std::fs::create_dir_all(mount.join("Clips/2025")).unwrap();
        let drive = Drive {
            device: std::fs::metadata(&mount).unwrap().dev(),
            name: "T7".into(),
            total: 0,
            used: None,
            mount: mount.clone(),
        };
        let drives = [drive.clone()];
        let on = |path: &Path| drive_folder(&drives, path);
        assert!(on(dir.path()).is_none());
        assert!(on(&mount.join("absent")).is_none());
        std::os::unix::fs::symlink(dir.path(), mount.join("out")).unwrap();
        assert!(on(&mount.join("out")).is_none());
        let moved = [Drive {
            device: drive.device + 1,
            ..drive.clone()
        }];
        assert!(drive_folder(&moved, &mount).is_none());
        let picked = ["Clips/2025", "Clips", "Clips"].map(|f| on(&mount.join(f)).unwrap());
        let kept = apart(picked.to_vec());
        assert_eq!(kept.len(), 1);
        assert_eq!(kept[0].path, mount.join("Clips"));
        assert!(may_be_backup(&mount.join("My Backups/a.mov"), &drive));
        assert!(!may_be_backup(&mount.join("Clips/backup.mov"), &drive));
    }
}
