use super::*;
use std::os::unix::fs::PermissionsExt;

/// `dir`'s entries by name, listed as the walks list them.
fn listed(dir: &Path, ctx: &ScanContext<'_>) -> Vec<(PathBuf, Entry)> {
    let device = fs::symlink_metadata(dir).unwrap().dev();
    let mut entries = list_folder(dir, dir, device, ctx, &mut Buffer::default());
    entries.sort_by(|a, b| a.0.cmp(&b.0));
    entries
}

/// The same by `lstat`, one entry at a time.
fn one_by_one(dir: &Path, ctx: &ScanContext<'_>) -> Vec<(PathBuf, Entry)> {
    let mut entries: Vec<_> = read_entries(dir, dir, ctx)
        .into_iter()
        .map(|(path, meta)| (path, Entry::from(&meta)))
        .collect();
    entries.sort_by(|a, b| a.0.cmp(&b.0));
    entries
}

fn without_sharing(entries: &[(PathBuf, Entry)]) -> Vec<(PathBuf, Entry)> {
    let plain = |entry| match entry {
        Entry::File(file) => Entry::File(SeenFile {
            sharing: None,
            ..file
        }),
        other => other,
    };
    entries
        .iter()
        .map(|(p, e)| (p.clone(), plain(*e)))
        .collect()
}

/// More entries than one call returns, of every kind a cache holds.
#[test]
fn a_listing_tells_what_lstat_tells() {
    let dir = tempfile::tempdir().unwrap();
    let at = |name: &str| dir.path().join(name);
    for i in 0..3000 {
        fs::write(at(&format!("file-{i}")), vec![1u8; i % 9000]).unwrap();
    }
    fs::hard_link(at("file-2999"), at("linked")).unwrap();
    fs::create_dir(at("folder")).unwrap();
    fs::write(at("Ünï côdé 🗂"), b"x").unwrap();
    fs::write(at(&"n".repeat(255)), b"x").unwrap();
    fs::write(at(".hidden"), b"").unwrap();
    std::os::unix::fs::symlink(at("folder"), at("to-folder")).unwrap();
    std::os::unix::fs::symlink(at("missing"), at("to-nothing")).unwrap();
    let _socket = std::os::unix::net::UnixListener::bind(at("socket")).unwrap();
    let sparse = fs::File::create(at("sparse")).unwrap();
    sparse.set_len(64 * 1024 * 1024).unwrap();

    let ctx = ScanContext::unchecked();
    let entries = listed(dir.path(), &ctx);
    assert_eq!(entries.len(), 3009);
    assert_eq!(without_sharing(&entries), one_by_one(dir.path(), &ctx));
    assert_eq!(ctx.take_findings(), Default::default());
}

#[test]
fn an_empty_folder_lists_nothing() {
    let dir = tempfile::tempdir().unwrap();
    assert!(listed(dir.path(), &ScanContext::unchecked()).is_empty());
}

/// A folder that cannot be listed, and one whose entries cannot be read,
/// record what they always did.
#[test]
fn a_refused_folder_records_the_same_findings() {
    let dir = tempfile::tempdir().unwrap();
    let locked = dir.path().join("locked");
    fs::create_dir(&locked).unwrap();
    for name in ["a", "b"] {
        fs::write(locked.join(name), b"x").unwrap();
    }
    for mode in [0o000, 0o444, 0o111] {
        fs::set_permissions(&locked, fs::Permissions::from_mode(mode)).unwrap();
        let (fast, slow) = (ScanContext::unchecked(), ScanContext::unchecked());
        let entries = (listed(&locked, &fast), one_by_one(&locked, &slow));
        let findings = (fast.take_findings(), slow.take_findings());
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o755)).unwrap();
        assert_eq!(without_sharing(&entries.0), entries.1, "{mode:o}");
        assert_eq!(findings.0, findings.1, "{mode:o}");
    }
}

#[cfg(target_os = "macos")]
mod bulk_read {
    use super::super::bulk;
    use super::*;
    use crate::clean::freed_size::sharing_of;
    use std::ffi::CString;
    use std::io::{Seek, SeekFrom, Write};
    use std::os::unix::ffi::OsStrExt;

    fn clone_file(from: &Path, to: &Path) -> bool {
        let from = CString::new(from.as_os_str().as_bytes()).unwrap();
        let to = CString::new(to.as_os_str().as_bytes()).unwrap();
        // SAFETY: both are NUL-terminated paths that outlive the call.
        unsafe { libc::clonefile(from.as_ptr(), to.as_ptr(), 0) == 0 }
    }

    /// The listing itself answers here: a silent fall back to the slow way
    /// would pass every other test.
    #[test]
    fn a_listing_knows_clones_as_the_query_for_one_file_does() {
        let dir = tempfile::tempdir().unwrap();
        let at = |name: &str| dir.path().join(name);
        fs::write(at("plain"), vec![0xA5; 1 << 20]).unwrap();
        fs::write(at("original"), vec![0x5A; 1 << 20]).unwrap();
        if !clone_file(&at("original"), &at("clone")) || !clone_file(&at("plain"), &at("changed")) {
            eprintln!("skipped: the temp dir is not on APFS");
            return;
        }
        let mut changed = fs::OpenOptions::new()
            .write(true)
            .open(at("changed"))
            .unwrap();
        changed.seek(SeekFrom::Start(0)).unwrap();
        changed.write_all(&vec![1; 64 * 1024]).unwrap();
        changed.sync_all().unwrap();

        let device = fs::symlink_metadata(dir.path()).unwrap().dev();
        let entries = bulk::list(dir.path(), device, &mut Buffer::default()).unwrap();
        assert_eq!(entries.len(), 4);
        let mut told = 0;
        for (path, entry) in entries {
            let Entry::File(file) = entry else {
                panic!("{path:?} is a file")
            };
            if let Some(sharing) = file.sharing {
                assert_eq!(sharing, sharing_of(&path), "{path:?}");
                told += 1;
            }
        }
        assert!(told >= 2, "a full clone needs no query of its own");
    }

    #[test]
    fn a_listing_never_opens_a_link_or_another_device() {
        let dir = tempfile::tempdir().unwrap();
        let link = dir.path().join("link");
        std::os::unix::fs::symlink(dir.path(), &link).unwrap();
        let device = fs::symlink_metadata(dir.path()).unwrap().dev();
        let mut buffer = Buffer::default();
        assert!(bulk::list(dir.path(), device, &mut buffer).is_ok());
        assert!(bulk::list(&link, device, &mut buffer).is_err());
        assert!(bulk::list(dir.path(), device + 1, &mut buffer).is_err());
    }

    /// `/dev` is mounted on a folder of `/`, as every Mac has it.
    #[test]
    fn a_mount_point_shows_the_mounted_device() {
        let root = Path::new("/");
        let device = fs::symlink_metadata(root).unwrap().dev();
        let entries = bulk::list(root, device, &mut Buffer::default()).unwrap();
        let (path, entry) = entries.iter().find(|(p, _)| p.ends_with("dev")).unwrap();
        let mounted = fs::symlink_metadata(path).unwrap().dev();
        assert_ne!(mounted, device);
        assert_eq!(*entry, Entry::Folder { dev: mounted });
    }

    /// A record cut short is refused, never read past its end.
    #[test]
    fn a_short_record_is_refused() {
        for length in 0..64 {
            assert!(bulk::parse(&vec![0xFF; length]).is_none(), "{length}");
            assert!(bulk::parse(&vec![0; length]).is_none(), "{length}");
        }
    }
}
