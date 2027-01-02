//! Backups of an iPhone or iPad that Finder keeps, as rows of their own that
//! can go to the Trash (docs/internals/clean.md, "iPhone and iPad backups").
//!
//! A backup may be the only copy of what a device held, so a folder gets a row
//! here only when everything a person needs to recognise it was read: the
//! device's name and the date of its last backup. It must also be a finished
//! backup, all on this Mac, reached through real folders. Any other backup
//! stays a "Remove these elsewhere" row, which cannot be moved. A backup moves
//! whole: no file inside one is ever listed.

use std::fs;
use std::path::Path;
use std::sync::atomic::AtomicBool;
use std::time::SystemTime;

use crate::clean::checked_execute::ancestors_are_real_dirs;
use crate::clean::fs_safe::PathFingerprint;
use crate::clean::private_size::private_allocated_bytes_until;
use crate::plist;

use super::lens::Lens;
use super::owned::OwnedItem;
use super::packages::stamp;
use super::{Group, LargeFile};

/// Home-relative folder whose direct children are the backups.
pub const BACKUP_FOLDER: &str = "Library/Application Support/MobileSync/Backup";

/// The process macOS runs while it backs a device up or restores one. Not
/// seen on a real Mac yet; under another name, only the files it holds open
/// tell of it.
pub const BACKUP_TOOL: &str = "AppleMobileBackup";

/// The index of a backup's files: `Manifest.db` since iOS 10, `Manifest.mbdb` before.
const INDEXES: &[&str] = &["Manifest.db", "Manifest.mbdb"];

/// The device a backup was made of, by its `Product Type`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BackupDevice {
    IPhone,
    IPad,
    IPod,
}

impl BackupDevice {
    /// The stable identifier the clients key on.
    pub fn id(self) -> &'static str {
        match self {
            Self::IPhone => "iphone",
            Self::IPad => "ipad",
            Self::IPod => "ipod",
        }
    }

    fn of_product_type(product: &str) -> Option<Self> {
        [
            ("iPhone", Self::IPhone),
            ("iPad", Self::IPad),
            ("iPod", Self::IPod),
        ]
        .into_iter()
        .find_map(|(prefix, device)| product.starts_with(prefix).then_some(device))
    }
}

/// What a backup says of itself. The device's name is the row's name.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceBackup {
    pub last_backup: SystemTime,
    /// `None` when the backup names no device kind this page knows.
    pub device: Option<BackupDevice>,
    /// `None` when the backup does not say.
    pub encrypted: Option<bool>,
}

/// Takes the backups that may move out of `owned` and returns their rows,
/// largest first. What stays in `owned` is listed by
/// [`super::scan_elsewhere`]: a backup this page cannot vouch for, or one that
/// frees less than `min_bytes`, which that scan drops.
pub fn take_device_backups(
    home: &Path,
    owned: &mut Vec<OwnedItem>,
    min_bytes: u64,
    cancel: Option<&AtomicBool>,
) -> Vec<LargeFile> {
    let folder = home.join(BACKUP_FOLDER);
    let mut rows = Vec::new();
    owned.retain(|item| {
        let row = (item.path.parent() == Some(folder.as_path()))
            .then(|| backup_row(&item.path, min_bytes, cancel))
            .flatten();
        let stays = row.is_none();
        rows.extend(row);
        stays
    });
    rows.sort_by(|a, b| (b.frees.bytes.cmp(&a.frees.bytes)).then_with(|| a.path.cmp(&b.path)));
    rows
}

fn backup_row(path: &Path, min_bytes: u64, cancel: Option<&AtomicBool>) -> Option<LargeFile> {
    let meta = fs::symlink_metadata(path).ok()?;
    if !meta.is_dir() || !ancestors_are_real_dirs(path) {
        return None;
    }
    // Stamped before anything inside is read, so a backup that runs during the
    // scan leaves the row with a stamp that no longer matches.
    let package = stamp(path, cancel).ok()?;
    let (name, backup) = read_backup(path)?;
    let frees = private_allocated_bytes_until(path, cancel).ok()?;
    if frees.bytes < min_bytes.max(1) {
        return None;
    }
    Some(LargeFile {
        path: path.to_path_buf(),
        name,
        group: Group::DeviceBackups,
        reason: "May be the only copy of what this device held · a backup Finder keeps".into(),
        frees,
        matched_app: None,
        fingerprint: PathFingerprint::of(&meta),
        elsewhere: None,
        copy: None,
        extracted: None,
        lens: Lens::Other,
        downloaded_from: None,
        changed: Some(backup.last_backup),
        package: Some(package),
        backup: Some(backup),
    })
}

/// The device's name and what the backup in `dir` says of itself; `None` when
/// it is not a finished backup that names its device and its date.
fn read_backup(dir: &Path) -> Option<(String, DeviceBackup)> {
    let is_file = |name: &str| fs::symlink_metadata(dir.join(name)).is_ok_and(|m| m.is_file());
    if !INDEXES.iter().any(|index| is_file(index)) {
        return None;
    }
    // "finished" once a backup is whole; another word means one is being
    // written or broke off. A backup without the file is from before it existed.
    if fs::symlink_metadata(dir.join("Status.plist")).is_ok()
        && plist::read_string(&dir.join("Status.plist"), "SnapshotState").as_deref()
            != Some("finished")
    {
        return None;
    }
    let info = plist::read_backup_info(&dir.join("Info.plist"));
    Some((
        info.device_name?,
        DeviceBackup {
            last_backup: info.last_backup?,
            device: info
                .product_type
                .as_deref()
                .and_then(BackupDevice::of_product_type),
            encrypted: plist::read_flag(&dir.join("Manifest.plist"), "IsEncrypted"),
        },
    ))
}
