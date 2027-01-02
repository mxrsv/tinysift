//! Device backups as rows that can move: which folders qualify, and that
//! every other backup stays a "Remove these elsewhere" row.

use std::fs;
use std::os::unix::fs::{symlink, MetadataExt};
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

use super::device_backups::{take_device_backups, BackupDevice, BACKUP_FOLDER};
use super::owned::{scan_known_locations, OwnedItem};
use super::{Group, LargeFile};

const MB: usize = 1024 * 1024;
const INFO: &str = "<key>Device Name</key><string>Sam&apos;s iPhone</string>\
    <key>Product Type</key><string>iPhone14,5</string>\
    <key>Last Backup Date</key><date>2025-03-14T09:20:11Z</date>";

struct Home {
    _dir: tempfile::TempDir,
    root: PathBuf,
}

impl Home {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let root = fs::canonicalize(dir.path()).unwrap();
        fs::create_dir_all(root.join(BACKUP_FOLDER)).unwrap();
        Self { _dir: dir, root }
    }

    /// A finished backup of 2 MB whose `Info.plist` holds `info`.
    fn backup(&self, id: &str, info: &str) -> PathBuf {
        let dir = self.root.join(BACKUP_FOLDER).join(id);
        fs::create_dir_all(dir.join("ab")).unwrap();
        fs::write(dir.join("ab/abcdef"), vec![7u8; 2 * MB]).unwrap();
        fs::write(dir.join("Manifest.db"), b"SQLite format 3").unwrap();
        plist(&dir.join("Info.plist"), info);
        plist(
            &dir.join("Status.plist"),
            "<key>SnapshotState</key><string>finished</string>",
        );
        plist(&dir.join("Manifest.plist"), "<key>IsEncrypted</key><true/>");
        dir
    }

    /// The rows that may move, and what stays with group 5.
    fn take(&self, min_bytes: u64) -> (Vec<LargeFile>, Vec<OwnedItem>) {
        let device = fs::metadata(&self.root).unwrap().dev();
        let mut owned = scan_known_locations(&self.root, device, MB as u64, None).items;
        let rows = take_device_backups(&self.root, &mut owned, min_bytes, None);
        (rows, owned)
    }
}

fn plist(path: &Path, body: &str) {
    let text = format!(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n\
         <!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \
         \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n\
         <plist version=\"1.0\"><dict>{body}</dict></plist>"
    );
    fs::write(path, text).unwrap();
}

#[test]
fn a_finished_backup_is_one_row_that_names_its_device_and_date() {
    let home = Home::new();
    let dir = home.backup("00008110-AB", INFO);
    let (rows, left) = home.take(MB as u64);
    assert!(left.is_empty(), "{left:?}");
    let [row] = &rows[..] else { panic!("{rows:?}") };
    assert_eq!(row.path, dir);
    assert_eq!(row.name, "Sam's iPhone");
    assert_eq!(row.group, Group::DeviceBackups);
    assert!(row.group.movable());
    assert!(row.package.is_some() && row.elsewhere.is_none());
    assert!(row.frees.bytes >= 2 * MB as u64);
    let facts = row.backup.as_ref().unwrap();
    assert_eq!(facts.device, Some(BackupDevice::IPhone));
    assert_eq!(facts.encrypted, Some(true));
    assert_eq!(
        facts.last_backup,
        SystemTime::UNIX_EPOCH + Duration::from_secs(1_741_944_011)
    );
}

#[test]
fn what_a_backup_does_not_say_is_left_out() {
    let home = Home::new();
    let dir = home.backup(
        "old",
        "<key>Display Name</key><string>Old one</string>\
         <key>Last Backup Date</key><date>2014-03-14T09:20:11Z</date>",
    );
    // The index before iOS 10, with neither a status nor an encryption flag.
    fs::rename(dir.join("Manifest.db"), dir.join("Manifest.mbdb")).unwrap();
    fs::remove_file(dir.join("Status.plist")).unwrap();
    plist(&dir.join("Manifest.plist"), "");
    let (rows, _) = home.take(MB as u64);
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].name, "Old one");
    let facts = rows[0].backup.as_ref().unwrap();
    assert_eq!((facts.device, facts.encrypted), (None, None));
}

#[test]
fn a_backup_that_cannot_be_vouched_for_stays_listed_elsewhere() {
    let home = Home::new();
    let date = "<key>Last Backup Date</key><date>2025-03-14T09:20:11Z</date>";
    home.backup("no-name", date);
    home.backup("no-date", "<key>Device Name</key><string>Sam</string>");
    let running = home.backup("running", INFO);
    plist(
        &running.join("Status.plist"),
        "<key>SnapshotState</key><string>uploading</string>",
    );
    let unreadable = home.backup("odd-status", INFO);
    fs::write(unreadable.join("Status.plist"), b"not a plist").unwrap();
    let no_index = home.backup("no-index", INFO);
    fs::remove_file(no_index.join("Manifest.db")).unwrap();
    let linked = home.backup("linked-index", INFO);
    fs::rename(linked.join("Manifest.db"), home.root.join("elsewhere.db")).unwrap();
    symlink(home.root.join("elsewhere.db"), linked.join("Manifest.db")).unwrap();
    let (rows, left) = home.take(MB as u64);
    assert!(rows.is_empty(), "{rows:?}");
    assert_eq!(left.len(), 6);
}

#[test]
fn a_backup_under_the_floor_or_behind_a_link_gets_no_row() {
    let home = Home::new();
    home.backup("small", INFO);
    let (rows, left) = home.take(100 * MB as u64);
    assert!(rows.is_empty());
    assert_eq!(left.len(), 1);
    // The folder above the backups is a link: a move would be refused.
    let sync = home.root.join("Library/Application Support/MobileSync");
    fs::rename(&sync, home.root.join("Moved")).unwrap();
    symlink(home.root.join("Moved"), &sync).unwrap();
    let (rows, left) = home.take(MB as u64);
    assert!(rows.is_empty());
    assert_eq!(left.len(), 1);
}

#[test]
fn rows_come_largest_first_and_an_archived_backup_is_its_own() {
    let home = Home::new();
    home.backup("00008110-AB", INFO);
    let archived = home.backup("00008110-AB-20240102-030405", INFO);
    fs::write(archived.join("ab/more"), vec![1u8; 2 * MB]).unwrap();
    let (rows, _) = home.take(MB as u64);
    assert_eq!(rows.len(), 2);
    assert_eq!(rows[0].path, archived);
}
