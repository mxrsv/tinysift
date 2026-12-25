//! Adapter tests. They use only temp dirs they create, a fake `Trash` that
//! renames inside the fixture's own `.Trash` and a temp saved-rules store:
//! never the real home, Finder or Application Support.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use tiny_core::clean::finder_trash::TrashError;
use tiny_core::clean::open_files::NoOpenFiles;
use tiny_core::clean::protection::RuleScope;
use tiny_core::clean::protection_store::ProtectionStore;

use super::*;
use crate::clean::{FfiFailureCause, FfiItemOutcome, FfiSkipReason};
use crate::FfiProgress;

const KB: usize = 1024;

/// A canonical temp directory removed on drop (macOS's `/var` is a symlink,
/// which the move checks refuse on the way to a file).
struct TempDir(PathBuf);

impl TempDir {
    fn new() -> Self {
        static NEXT: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let path = std::env::temp_dir().join(format!(
            "tiny-ffi-duplicates-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
        ));
        fs::create_dir_all(&path).unwrap();
        Self(path.canonicalize().unwrap())
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

#[derive(Default)]
struct Listener(Mutex<Vec<FfiProgress>>);

impl ProgressListener for Listener {
    fn on_progress(&self, progress: FfiProgress) {
        self.0.lock().unwrap().push(progress);
    }
}

/// Renames into the fixture's `.Trash`, numbering a name already there.
struct FakeTrash {
    trash: PathBuf,
    fail: Option<TrashError>,
}

impl Trash for FakeTrash {
    fn move_to_trash(&self, path: &Path) -> Result<(), TrashError> {
        self.move_to_trash_reporting(path).map(|_| ())
    }

    fn move_to_trash_reporting(&self, path: &Path) -> Result<Option<PathBuf>, TrashError> {
        if let Some(error) = &self.fail {
            return Err(error.clone());
        }
        let name = path.file_name().unwrap().to_string_lossy().into_owned();
        let mut target = self.trash.join(&name);
        let mut n = 1;
        while target.exists() {
            target = self.trash.join(format!("{n} {name}"));
            n += 1;
        }
        fs::rename(path, &target).unwrap();
        Ok(Some(target))
    }
}

struct World {
    _dir: TempDir,
    home: PathBuf,
    session: Arc<TinySession>,
    rules: PathBuf,
}

impl World {
    fn new() -> Self {
        let dir = TempDir::new();
        let base = dir.0.clone();
        let home = base.join("home");
        fs::create_dir_all(home.join(".Trash")).unwrap();
        let rules = base.join("rules/clean-protection");
        let session = TinySession::new();
        session.inject_clean_inputs(&home, &home, rules.clone());
        Self {
            _dir: dir,
            home,
            session,
            rules,
        }
    }

    /// 64 KB from `seed` at `relative` in the home.
    fn file(&self, relative: &str, seed: u8) -> PathBuf {
        let path = self.home.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        let bytes: Vec<u8> = (0..64 * KB).map(|i| (i % 251) as u8 ^ seed).collect();
        fs::write(&path, bytes).unwrap();
        path
    }

    fn scan_with(&self, within: Option<&Path>, listener: &Listener) -> FfiDuplicatesScan {
        self.session
            .scan_duplicates_in(
                &self.home,
                within,
                1,
                &CancellationToken::default(),
                listener,
            )
            .unwrap()
    }

    fn scan(&self) -> FfiDuplicatesScan {
        self.scan_with(None, &Listener::default())
    }

    fn trash(&self) -> FakeTrash {
        FakeTrash {
            trash: self.home.join(".Trash"),
            fail: None,
        }
    }

    fn run(&self, preview_id: &str) -> Result<FfiDuplicatesMoveReport, FfiError> {
        self.session.move_duplicates_holding(
            preview_id,
            &self.trash(),
            &NoOpenFiles,
            &CancellationToken::default(),
            &Listener::default(),
        )
    }

    fn keep(&self, path: &Path) {
        let store = ProtectionStore::at(self.rules.clone());
        let mut lease = store.lease().unwrap();
        let revision = lease.snapshot().revision;
        lease.add(revision, path, RuleScope::File).unwrap();
    }
}

fn member<'a>(group: &'a FfiDuplicateGroup, path: &Path) -> &'a FfiDuplicateMember {
    group
        .members
        .iter()
        .find(|m| m.path == path.to_str().unwrap())
        .unwrap()
}

/// Every copy but the suggested keeper.
fn all_copies(group: &FfiDuplicateGroup) -> FfiDuplicatesSelection {
    FfiDuplicatesSelection {
        group_id: group.id.clone(),
        keeper_id: group.keeper_id.clone(),
        member_ids: group
            .members
            .iter()
            .map(|m| m.id.clone())
            .filter(|id| *id != group.keeper_id)
            .collect(),
    }
}

/// Three copies: the keeper in Documents, two in Downloads.
fn three_copies(world: &World) -> (PathBuf, PathBuf, PathBuf) {
    (
        world.file("Documents/report.pdf", 1),
        world.file("Downloads/report.pdf", 1),
        world.file("Downloads/report (1).pdf", 1),
    )
}

#[test]
fn a_scan_lists_each_group_with_its_keeper_and_reports_its_stages() {
    let world = World::new();
    let (keeper, _, _) = three_copies(&world);
    world.file("Documents/other.bin", 2);
    let listener = Listener::default();
    let scan = world.scan_with(None, &listener);
    assert_eq!(scan.groups.len(), 1);
    let group = &scan.groups[0];
    assert_eq!(group.members.len(), 3);
    assert_eq!(group.kind, "document");
    assert_eq!(group.keeper_id, member(group, &keeper).id);
    assert_eq!(group.keep_reason, "not_in_downloads_or_backup");
    assert!(group.frees_bytes >= 2 * 64 * KB as u64);
    assert!(scan.files_checked >= 4);
    let stages: Vec<String> = listener
        .0
        .lock()
        .unwrap()
        .iter()
        .map(|p| p.operation.clone())
        .collect();
    for stage in ["list", "compare", "read"] {
        assert!(stages.iter().any(|s| s == stage), "{stage} in {stages:?}");
    }
}

#[test]
fn evaluate_sums_the_picked_copies_and_refuses_the_keeper() {
    let world = World::new();
    three_copies(&world);
    let scan = world.scan();
    let group = &scan.groups[0];
    let all = world
        .session
        .duplicates_evaluate(vec![all_copies(group)])
        .unwrap();
    assert_eq!(all.frees_bytes, group.frees_bytes);
    let one = FfiDuplicatesSelection {
        member_ids: vec![all_copies(group).member_ids[0].clone()],
        ..all_copies(group)
    };
    let half = world.session.duplicates_evaluate(vec![one]).unwrap();
    assert_eq!(half.frees_bytes * 2, all.frees_bytes);
    let with_keeper = FfiDuplicatesSelection {
        member_ids: vec![group.keeper_id.clone()],
        ..all_copies(group)
    };
    assert!(matches!(
        world.session.duplicates_evaluate(vec![with_keeper]),
        Err(FfiError::InvalidInput { .. })
    ));
    let unknown = FfiDuplicatesSelection {
        member_ids: vec!["d999-0-1".into()],
        ..all_copies(group)
    };
    assert!(matches!(
        world.session.duplicates_evaluate(vec![unknown]),
        Err(FfiError::PreviewInvalid { .. })
    ));
}

#[test]
fn copies_move_to_the_trash_the_keeper_stays_and_undo_brings_them_back() {
    let world = World::new();
    let (keeper, a, b) = three_copies(&world);
    let scan = world.scan();
    let group = &scan.groups[0];
    let preview = world
        .session
        .duplicates_preview(vec![all_copies(group)])
        .unwrap();
    assert_eq!(preview.items.len(), 2);
    assert_eq!(preview.keepers.len(), 1);
    assert_eq!(preview.keepers[0].path, keeper.to_str().unwrap());
    assert!(preview.keepers[0].suggested);
    let report = world.run(&preview.preview_id).unwrap();
    assert_eq!(report.moved_count, 2, "{:?}", report.results);
    assert!(keeper.exists() && !a.exists() && !b.exists());
    // The moved copies are no longer listed; the keeper alone is left.
    let left = world
        .session
        .duplicates_evaluate(vec![FfiDuplicatesSelection {
            member_ids: vec![],
            ..all_copies(group)
        }])
        .unwrap();
    assert_eq!(left.groups[0].members.len(), 1);
    // A replay is refused.
    assert!(matches!(
        world.run(&preview.preview_id),
        Err(FfiError::PreviewInvalid { .. })
    ));
    let undo = world
        .session
        .duplicates_undo(report.move_id.clone().unwrap())
        .unwrap();
    assert_eq!(undo.restored_count, 2);
    assert!(a.exists() && b.exists());
    let back = world
        .session
        .duplicates_evaluate(vec![all_copies(group)])
        .unwrap();
    assert_eq!(back.groups[0].members.len(), 3);
    assert_eq!(back.frees_bytes, group.frees_bytes);
}

#[test]
fn a_copy_stays_when_its_keeper_was_replaced_after_the_scan() {
    let world = World::new();
    let (keeper, a, b) = three_copies(&world);
    let scan = world.scan();
    let preview = world
        .session
        .duplicates_preview(vec![all_copies(&scan.groups[0])])
        .unwrap();
    // Same bytes, new file: the keeper is not the file the scan saw.
    let bytes = fs::read(&keeper).unwrap();
    fs::remove_file(&keeper).unwrap();
    fs::write(&keeper, bytes).unwrap();
    let report = world.run(&preview.preview_id).unwrap();
    assert_eq!(report.moved_count, 0);
    assert_eq!(report.skipped_count, 2);
    for result in &report.results {
        assert!(
            matches!(
                result.outcome,
                FfiItemOutcome::Skipped {
                    reason: FfiSkipReason::KeeperChanged,
                    ..
                }
            ),
            "{:?}",
            result.outcome
        );
        assert_eq!(result.cause, Some(FfiFailureCause::ChangedSinceScan));
    }
    assert!(a.exists() && b.exists());
    assert!(report.move_id.is_none());
}

#[test]
fn the_user_may_keep_another_copy() {
    let world = World::new();
    let (keeper, a, b) = three_copies(&world);
    let scan = world.scan();
    let group = &scan.groups[0];
    let chosen = member(group, &a).id.clone();
    let selection = FfiDuplicatesSelection {
        group_id: group.id.clone(),
        keeper_id: chosen,
        member_ids: vec![
            member(group, &keeper).id.clone(),
            member(group, &b).id.clone(),
        ],
    };
    let preview = world.session.duplicates_preview(vec![selection]).unwrap();
    assert!(!preview.keepers[0].suggested);
    world.run(&preview.preview_id).unwrap();
    assert!(a.exists() && !keeper.exists() && !b.exists());
}

#[test]
fn a_preview_refuses_an_empty_pick_the_keeper_and_a_group_twice() {
    let world = World::new();
    three_copies(&world);
    let scan = world.scan();
    let group = &scan.groups[0];
    let empty = FfiDuplicatesSelection {
        member_ids: vec![],
        ..all_copies(group)
    };
    assert!(matches!(
        world.session.duplicates_preview(vec![empty]),
        Err(FfiError::InvalidInput { .. })
    ));
    let mut with_keeper = all_copies(group);
    with_keeper.member_ids.push(group.keeper_id.clone());
    assert!(matches!(
        world.session.duplicates_preview(vec![with_keeper]),
        Err(FfiError::InvalidInput { .. })
    ));
    assert!(matches!(
        world
            .session
            .duplicates_preview(vec![all_copies(group), all_copies(group)]),
        Err(FfiError::InvalidInput { .. })
    ));
}

#[test]
fn a_kept_copy_is_held_out_of_the_preview() {
    let world = World::new();
    let (_, a, b) = three_copies(&world);
    world.keep(&a);
    let scan = world.scan();
    let group = &scan.groups[0];
    let preview = world
        .session
        .duplicates_preview(vec![all_copies(group)])
        .unwrap();
    assert_eq!(preview.held_ids, vec![member(group, &a).id.clone()]);
    assert_eq!(preview.items.len(), 1);
    world.run(&preview.preview_id).unwrap();
    assert!(a.exists() && !b.exists());
}

#[test]
fn every_link_of_a_hard_linked_copy_moves() {
    let world = World::new();
    let keeper = world.file("Documents/a.bin", 1);
    let copy = world.file("Downloads/a.bin", 1);
    let link = world.home.join("Downloads/a link.bin");
    fs::hard_link(&copy, &link).unwrap();
    let scan = world.scan();
    let group = &scan.groups[0];
    assert_eq!(group.members.len(), 2);
    assert_eq!(member(group, &keeper).id, group.keeper_id);
    let preview = world
        .session
        .duplicates_preview(vec![all_copies(group)])
        .unwrap();
    let report = world.run(&preview.preview_id).unwrap();
    assert_eq!(report.results.len(), 2);
    assert_eq!(report.moved_count, 2);
    assert!(keeper.exists() && !copy.exists() && !link.exists());
}

#[test]
fn a_folder_scan_keeps_the_home_list_and_reaches_only_its_folder() {
    let world = World::new();
    three_copies(&world);
    world.file("Projects/x.bin", 3);
    world.file("Projects/sub/x.bin", 3);
    let home = world.scan();
    let folder = world.scan_with(Some(&world.home.join("Projects")), &Listener::default());
    assert_eq!(folder.groups.len(), 1);
    assert!(folder.groups[0].members[0].path.contains("/Projects/"));
    // The home's list still answers.
    assert!(world
        .session
        .duplicates_evaluate(vec![all_copies(&home.groups[0])])
        .is_ok());
    let outside = world.session.duplicates_scan_in(
        "/".into(),
        CancellationToken::new(),
        Arc::new(Listener::default()),
    );
    assert!(matches!(outside, Err(FfiError::InvalidInput { .. })));
}

#[test]
fn a_rescan_replaces_the_preview_and_ends_undo() {
    let world = World::new();
    three_copies(&world);
    let scan = world.scan();
    let preview = world
        .session
        .duplicates_preview(vec![all_copies(&scan.groups[0])])
        .unwrap();
    let report = world.run(&preview.preview_id).unwrap();
    let again = world.scan();
    assert!(again.groups.is_empty());
    assert!(matches!(
        world.session.duplicates_undo(report.move_id.unwrap()),
        Err(FfiError::PreviewInvalid { .. })
    ));
    let stale = world
        .session
        .duplicates_evaluate(vec![all_copies(&scan.groups[0])]);
    assert!(matches!(stale, Err(FfiError::PreviewInvalid { .. })));
}

#[test]
fn a_second_duplicates_scan_is_busy_while_one_runs() {
    let world = World::new();
    let _held = world.session.begin_scan(ScanSlot::Duplicates).unwrap();
    let busy = world.session.scan_duplicates_in(
        &world.home,
        None,
        1,
        &CancellationToken::default(),
        &Listener::default(),
    );
    assert!(matches!(busy, Err(FfiError::Busy)));
}

/// Duplicates never removes a file for good: no `fs::remove_*` in its code.
#[test]
fn nothing_in_duplicates_removes_a_file_for_good() {
    let sources = [
        include_str!("../duplicates.rs"),
        include_str!("records.rs"),
        include_str!("../../../tiny-core/src/clean/duplicates/mod.rs"),
        include_str!("../../../tiny-core/src/clean/duplicates/matcher.rs"),
        include_str!("../../../tiny-core/src/clean/duplicates/figures.rs"),
        include_str!("../../../tiny-core/src/clean/duplicates/keeper.rs"),
        include_str!("../../../tiny-core/src/clean/duplicates/kind.rs"),
    ];
    for source in sources {
        for banned in ["remove_file", "remove_dir", "unlink"] {
            assert!(!source.contains(banned), "{banned} in duplicates code");
        }
    }
}

// ---------- Share Space ----------

fn share_with(
    world: &World,
    preview_id: &str,
    free_bytes: &dyn Fn() -> Option<u64>,
) -> Result<FfiDuplicatesShareReport, FfiError> {
    world.session.share_duplicates_holding(
        preview_id,
        &tiny_core::clean::duplicates::share::SystemVolume,
        &NoOpenFiles,
        free_bytes,
        &CancellationToken::default(),
        &Listener::default(),
    )
}

/// What the user agreed to is one action: neither preview runs the other,
/// and the refusal spends nothing.
#[test]
fn a_preview_runs_only_the_action_it_was_built_for() {
    let world = World::new();
    let (_, copy, _) = three_copies(&world);
    let group = world.scan().groups.remove(0);
    let sharing = world
        .session
        .duplicates_share_preview(vec![all_copies(&group)])
        .unwrap();
    assert_eq!(sharing.items.len(), 2);
    assert!(matches!(
        world.run(&sharing.preview_id),
        Err(FfiError::PreviewInvalid { .. })
    ));
    let moving = world
        .session
        .duplicates_preview(vec![all_copies(&group)])
        .unwrap();
    assert!(matches!(
        share_with(&world, &moving.preview_id, &|| None),
        Err(FfiError::PreviewInvalid { .. })
    ));
    assert!(copy.exists());
    assert_eq!(world.run(&moving.preview_id).unwrap().moved_count, 2);
}

#[test]
fn a_share_preview_leaves_out_kept_and_hard_linked_copies() {
    let world = World::new();
    let (_, linked, kept) = three_copies(&world);
    fs::hard_link(&linked, world.home.join("Downloads/link.pdf")).unwrap();
    world.keep(&kept);
    let group = world.scan().groups.remove(0);
    let preview = world
        .session
        .duplicates_share_preview(vec![all_copies(&group)])
        .unwrap();
    assert!(preview.items.is_empty() && preview.keepers.is_empty());
    assert_eq!(preview.shares_bytes, 0);
    assert_eq!(preview.held_ids, vec![member(&group, &kept).id.clone()]);
    let id = group
        .members
        .iter()
        .find(|m| !m.other_links.is_empty())
        .unwrap()
        .id
        .clone();
    assert_eq!(preview.hard_linked_ids, vec![id]);
}

#[cfg(target_os = "macos")]
#[test]
fn shared_copies_stay_in_place_and_leave_the_list() {
    let world = World::new();
    let (keeper, copy, second) = three_copies(&world);
    let before = fs::read(&copy).unwrap();
    let group = world.scan().groups.remove(0);
    let downloads = copy.parent().unwrap().to_string_lossy().into_owned();
    let folder = world
        .session
        .duplicates_scan_in(
            downloads,
            CancellationToken::new(),
            Arc::new(Listener::default()),
        )
        .unwrap();
    let folder_pick = all_copies(&folder.groups[0]);
    let preview = world
        .session
        .duplicates_share_preview(vec![all_copies(&group)])
        .unwrap();
    // A snapshot keeps the blocks: free space does not move.
    let report = share_with(&world, &preview.preview_id, &|| Some(5)).unwrap();
    assert_eq!(report.shared_count, 2, "{report:?}");
    assert_eq!(report.bytes_shared, preview.shares_bytes);
    assert_eq!(report.bytes_freed_now, Some(0));
    for path in [&keeper, &copy, &second] {
        assert_eq!(fs::read(path).unwrap(), before);
    }
    assert!(world
        .session
        .duplicates_interrupted_shares()
        .unwrap()
        .is_empty());
    // Spent, and its copies can be picked no more.
    assert!(share_with(&world, &preview.preview_id, &|| None).is_err());
    assert!(world
        .session
        .duplicates_share_preview(vec![all_copies(&group)])
        .is_err());
    // A folder's list scanned before the run knows of it too.
    assert!(matches!(
        world.session.duplicates_preview(vec![folder_pick]),
        Err(FfiError::InvalidInput { .. })
    ));
    // A new scan finds a group that frees nothing.
    let again = world.scan();
    assert_eq!((again.groups.len(), again.shared_group_count), (0, 1));
}
