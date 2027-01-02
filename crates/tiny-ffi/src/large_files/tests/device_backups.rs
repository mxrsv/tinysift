//! iPhone and iPad backups through the consent path, on invented backups in a
//! temporary home: off by default, moved whole, skipped once changed or held.

use super::*;
use tiny_core::clean::large_files::device_backups::{BACKUP_FOLDER, BACKUP_TOOL};
use tiny_core::clean::large_files::last_used::NoLastUsed;
use tiny_core::clean::open_files::{OpenFiles, Running};

/// A finished backup of 2 MB with its largest file two folders down.
fn backup(world: &World, id: &str) -> PathBuf {
    let dir = world.home.join(BACKUP_FOLDER).join(id);
    fs::create_dir_all(dir.join("ab")).unwrap();
    fs::write(dir.join("ab/abcdef"), vec![7u8; 2 * MB]).unwrap();
    fs::write(dir.join("Manifest.db"), b"SQLite format 3").unwrap();
    let plist = |name: &str, body: &str| {
        let text = format!(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\"><dict>{body}</dict></plist>"
        );
        fs::write(dir.join(name), text).unwrap();
    };
    plist(
        "Info.plist",
        "<key>Device Name</key><string>Test iPad</string>\
         <key>Product Type</key><string>iPad13,1</string>\
         <key>Last Backup Date</key><date>2025-11-02T10:00:00Z</date>",
    );
    plist(
        "Status.plist",
        "<key>SnapshotState</key><string>finished</string>",
    );
    plist("Manifest.plist", "<key>IsEncrypted</key><false/>");
    dir
}

fn scan(world: &World, device_backups: bool, within: Option<&Path>) -> FfiLargeFilesScan {
    let limits = Limits {
        copy_min_bytes: MB as u64,
        only_copy_min_bytes: MB as u64,
        other_min_bytes: MB as u64,
        other_min_age_days: 90,
        old_downloads_days: Some(30),
        owned_min_bytes: MB as u64,
        cloud_min_bytes: MB as u64,
    };
    world
        .session
        .scan_large_files_within(
            &world.roots(),
            MB as u64,
            &NoVersions,
            Some(HomeSettings {
                home: &world.home,
                limits,
                last_used: &NoLastUsed,
                repos: None,
                media_libraries: false,
                device_backups,
                probe: &NoApps,
            }),
            within,
            &CancellationToken::default(),
            &Listener::default(),
        )
        .unwrap()
}

/// The one backup of `world`, picked and previewed.
fn previewed(world: &World) -> String {
    let scan = scan(world, true, None);
    assert_eq!(scan.files.len(), 1);
    let preview = world.session.large_files_preview(ids(&scan)).unwrap();
    preview.preview_id
}

#[test]
fn a_scan_that_does_not_ask_lists_a_backup_that_cannot_move() {
    let world = World::new();
    backup(&world, "00008110-AB");
    let scan = scan(&world, false, None);
    assert_eq!(scan.files.len(), 1);
    assert_eq!(scan.files[0].group, "elsewhere");
    assert_eq!(scan.files[0].last_backup, None);
    let refused = world.session.large_files_preview(ids(&scan));
    assert!(
        matches!(&refused, Err(FfiError::InvalidInput { detail }) if detail.contains("managed elsewhere")),
        "{refused:?}"
    );
}

#[test]
fn a_backup_says_what_it_is_moves_whole_and_comes_back() {
    let world = World::new();
    let dir = backup(&world, "00008110-AB");
    let scan = scan(&world, true, None);
    let [row] = &scan.files[..] else {
        panic!("{:?}", scan.files)
    };
    assert_eq!(row.group, "device_backups");
    assert_eq!(row.name, "Test iPad");
    assert_eq!(row.backup_device.as_deref(), Some("ipad"));
    assert_eq!(row.backup_encrypted, Some(false));
    assert_eq!(row.last_backup, Some(1_762_077_600));
    assert!(!row.follows_size_filter);
    let preview = world.session.large_files_preview(ids(&scan)).unwrap();
    let report = world.run(&preview.preview_id, &world.trash()).unwrap();
    assert_eq!(report.moved_count, 1);
    assert!(!dir.exists());
    assert!(world.home.join(".Trash/00008110-AB/ab/abcdef").exists());
    let undo = world
        .session
        .large_files_undo(report.move_id.unwrap())
        .unwrap();
    assert_eq!(undo.restored_count, 1);
    assert!(dir.join("ab/abcdef").exists());
}

#[test]
fn a_backup_written_to_after_the_scan_stays() {
    let world = World::new();
    let dir = backup(&world, "00008110-AB");
    let preview = previewed(&world);
    // Deep inside, where the folder's own fingerprint shows nothing.
    fs::write(dir.join("ab/new"), b"x").unwrap();
    let report = world.run(&preview, &world.trash()).unwrap();
    assert_eq!((report.moved_count, report.skipped_count), (0, 1));
    assert!(dir.join("ab/abcdef").exists());
}

/// Who uses a backup when asked: one that opens it only after the first look,
/// while it is measured, or one that runs and holds nothing.
#[derive(Default)]
struct InUse {
    opens_it: bool,
    runs: bool,
    asked: std::sync::atomic::AtomicBool,
}

impl OpenFiles for InUse {
    fn holder_inside(&self, _: &Path) -> Option<String> {
        let asked = self.asked.swap(true, std::sync::atomic::Ordering::AcqRel);
        (asked && self.opens_it).then(|| "Finder".into())
    }
    fn running_from(&self, _: &Path) -> Running {
        unreachable!("a move asks who holds the folder")
    }
    fn held_by(&self, path: &Path, names: &[&str]) -> Running {
        assert_eq!((path, names), (Path::new("/"), &[BACKUP_TOOL][..]));
        match self.runs {
            true => Running::By(BACKUP_TOOL.into()),
            false => Running::Nobody,
        }
    }
}

fn moved_while(open_files: &InUse) -> (bool, Option<FfiFailureCause>) {
    let world = World::new();
    let dir = backup(&world, "00008110-AB");
    let preview = previewed(&world);
    let report = world
        .session
        .move_large_files_holding(
            &preview,
            &world.trash(),
            open_files,
            &CancellationToken::default(),
            &Listener::default(),
        )
        .unwrap();
    (!dir.exists(), report.results[0].cause)
}

#[test]
fn a_backup_a_process_opens_during_the_checks_stays() {
    let opened = InUse {
        opens_it: true,
        ..InUse::default()
    };
    assert_eq!(moved_while(&opened), (false, Some(FfiFailureCause::InUse)));
    assert_eq!(moved_while(&InUse::default()), (true, None));
}

#[test]
fn no_backup_moves_while_macos_backs_up_or_restores() {
    let restoring = InUse {
        runs: true,
        ..InUse::default()
    };
    assert_eq!(
        moved_while(&restoring),
        (false, Some(FfiFailureCause::InUse))
    );
}

#[test]
fn a_scan_of_a_folder_inside_a_backup_lists_no_file_of_it() {
    let world = World::new();
    let dir = backup(&world, "00008110-AB");
    assert!(scan(&world, true, Some(&dir.join("ab"))).files.is_empty());
    assert_eq!(scan(&world, true, Some(&dir)).files.len(), 1);
}
