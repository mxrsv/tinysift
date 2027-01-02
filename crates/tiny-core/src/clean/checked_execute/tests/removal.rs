//! Permanent deletion and the Trash row: each item is removed only the way
//! its plan says, every guard still applies, and no failure is retried
//! another way. The sinks record calls; only deletion as administrator
//! removes files, and only the ones these tests created.

use super::*;
use crate::clean::failure_cause::FailureCause;
use crate::clean::fs_safe::dir_size_checked;
use crate::clean::open_files::{HeldPaths, NoOpenFiles, OpenFiles};

/// Records every Trash move, Empty Trash, deletion and batch deleted as
/// administrator in one log, so the order across routes is visible; fails
/// the paths it is told to.
#[derive(Default)]
pub(super) struct Sinks {
    /// Shared, so a fake tool can log into the same sequence.
    pub(super) log: Arc<Mutex<Vec<String>>>,
    pub(super) fail_trash: Option<TrashError>,
    /// Fails only Empty Trash; moves still work.
    pub(super) fail_empty: Option<TrashError>,
    /// Fails with "permission denied", as a root-owned path would.
    pub(super) fail_delete: Option<&'static str>,
    pub(super) fail_elevate: Option<ElevatedError>,
    /// Left in place by an elevated batch that otherwise deletes.
    pub(super) keep_on_elevate: Option<&'static str>,
    /// The test's own Trash folder, whose contents Empty Trash removes.
    pub(super) bin: Option<PathBuf>,
}

impl Sinks {
    pub(super) fn log(&self) -> Vec<String> {
        self.log.lock().unwrap().clone()
    }

    fn record(&self, entry: String) {
        self.log.lock().unwrap().push(entry);
    }
}

pub(super) fn name(path: &Path) -> String {
    path.file_name().unwrap().to_string_lossy().into_owned()
}

impl Trash for Sinks {
    fn move_to_trash(&self, path: &Path) -> std::result::Result<(), TrashError> {
        if let Some(error) = &self.fail_trash {
            return Err(error.clone());
        }
        self.record(format!("trash {}", name(path)));
        Ok(())
    }

    fn empty_trash(&self) -> std::result::Result<(), TrashError> {
        if let Some(error) = self.fail_empty.as_ref().or(self.fail_trash.as_ref()) {
            return Err(error.clone());
        }
        self.record("empty".into());
        for entry in self.bin.iter().flat_map(|bin| fs::read_dir(bin).unwrap()) {
            remove_recursive_safe(&entry.unwrap().path()).unwrap();
        }
        Ok(())
    }
}

impl Delete for Sinks {
    fn delete(&self, path: &Path) -> io::Result<()> {
        if self.fail_delete.is_some_and(|fail| path.ends_with(fail)) {
            let denied = io::Error::new(io::ErrorKind::PermissionDenied, "permission denied");
            return Err(denied);
        }
        self.record(format!("delete {}", name(path)));
        // Only the tests' own fixtures reach this sink.
        remove_recursive_safe(path)
    }

    /// The real best-effort removal, so it counts what it frees.
    fn delete_each(
        &self,
        path: &Path,
        identity: Option<crate::clean::fs_safe::FileIdentity>,
    ) -> crate::clean::fs_safe::TreeRemoval {
        if self.fail_delete.is_some_and(|fail| path.ends_with(fail)) {
            let denied = io::Error::new(io::ErrorKind::PermissionDenied, "permission denied");
            return crate::clean::fs_safe::TreeRemoval::failed_at(path, denied);
        }
        self.record(format!("delete {}", name(path)));
        crate::clean::fs_safe::remove_recursive_one_device_each(path, identity)
    }
}

/// The allocated blocks of one test file.
pub(super) fn allocated(path: &Path) -> u64 {
    fs::symlink_metadata(path).unwrap().blocks() * 512
}

/// The run trusts only what is left on disk, so unless the dialog was
/// cancelled or a simulator tool runs, this removes the batch (the tests'
/// own files) except `keep_on_elevate`, then answers `fail_elevate`.
impl ElevatedDelete for Sinks {
    fn delete(&self, paths: &[&Path]) -> std::result::Result<(), ElevatedError> {
        let names: Vec<String> = paths.iter().map(|path| name(path)).collect();
        self.record(format!("elevate {}", names.join(" ")));
        let ran = !matches!(
            self.fail_elevate,
            Some(ElevatedError::Cancelled | ElevatedError::Busy(_))
        );
        let kept = |path: &&&Path| {
            self.keep_on_elevate
                .is_some_and(|keep| path.ends_with(keep))
        };
        for path in paths.iter().filter(|path| ran && !kept(path)) {
            remove_recursive_safe(path).unwrap();
        }
        self.fail_elevate.clone().map_or(Ok(()), Err)
    }
}

fn run_sinks(
    store: &TempStore,
    plan: &[PlannedItem],
    probe: &dyn AppProbe,
    sinks: &Sinks,
) -> CheckedExecReport {
    run_sinks_holding(store, plan, probe, sinks, &NoOpenFiles)
}

/// `run_sinks` while running processes hold what `open_files` says.
fn run_sinks_holding(
    store: &TempStore,
    plan: &[PlannedItem],
    probe: &dyn AppProbe,
    sinks: &Sinks,
    open_files: &dyn OpenFiles,
) -> CheckedExecReport {
    let providers = providers();
    let home = std::env::temp_dir();
    let lease = store.store.lease().unwrap();
    let ctx = ExecContext {
        providers: &providers,
        home: Some(&home),
        probe,
        open_files,
        trash: sinks,
        delete: sinks,
        elevated: sinks,
        cancel: None,
        progress: None,
        policy: &lease,
    };
    execute_checked(plan, &ctx)
}

/// Registered ids, so the sections are the real ones: Rebuilt, build
/// output, Your files, and the Trash row.
fn providers() -> Vec<Box<dyn CleanProvider>> {
    let mut rust = fixture("rust-targets");
    rust.guard = Some("guarded");
    rust.app = Some("cargo");
    let trash = Fixture {
        desktop: false,
        risk: RiskLevel::Destructive,
        empties_trash: true,
        ..fixture("trash")
    };
    vec![
        Box::new(fixture("user-logs")),
        Box::new(fixture("user-caches")),
        Box::new(rust),
        Box::new(fixture("downloads-old")),
        Box::new(trash),
    ]
}

pub(super) fn planned(category: &str, root: &Path, name: &str, removal: Removal) -> PlannedItem {
    PlannedItem {
        removal,
        ..plan(category, root, name)
    }
}

/// `root/.Trash` holding one file, planned as the Trash row.
pub(super) fn trash_row(root: &Path) -> PlannedItem {
    let bin = root.join(".Trash");
    fs::create_dir(&bin).unwrap();
    fs::write(bin.join("old"), b"1234").unwrap();
    // A fixed past time, so the next change shows on any clock granularity.
    let past = std::time::UNIX_EPOCH + std::time::Duration::from_secs(1_000_000);
    fs::File::open(&bin).unwrap().set_modified(past).unwrap();
    let meta = fs::symlink_metadata(&bin).unwrap();
    PlannedItem {
        fingerprint: Some(PathFingerprint::of_listing(&meta)),
        roots: vec![bin.clone()],
        ..planned("trash", root, ".Trash", Removal::EmptyTrash)
    }
}

#[test]
fn permanent_items_are_deleted_and_your_files_still_go_to_the_trash() {
    let root = fixture_root("delete", &["a", "b", "c"]);
    let plan = [
        planned("user-logs", &root, "a", Removal::Delete),
        planned("rust-targets", &root, "b", Removal::Delete),
        planned("downloads-old", &root, "c", Removal::MoveToTrash),
    ];
    let block = allocated(&root.join("a"));
    let sinks = Sinks::default();
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &sinks);
    assert_eq!(
        outcomes(&report),
        vec![
            ItemOutcome::Deleted,
            ItemOutcome::Deleted,
            ItemOutcome::MovedToTrash
        ]
    );
    assert_eq!(sinks.log(), ["delete a", "delete b", "trash c"]);
    assert_eq!(report.bytes_freed, 2 * block, "deleted bytes, as measured");
    let extents: Vec<RemovalExtent> = report.results.iter().map(|r| r.extent).collect();
    assert_eq!(
        extents,
        [
            RemovalExtent::Removed,
            RemovalExtent::Removed,
            RemovalExtent::MovedToTrash
        ]
    );
    assert_eq!(report.results[2].bytes_freed, 0, "a move frees nothing");
    assert_eq!(report.bytes_moved_to_trash(), 4, "moved bytes are not");
    assert!(!report.freed_is_upper_bound);
    assert_eq!(report.count(ItemOutcome::frees_space), 2);
    let _ = remove_recursive_safe(&root);
}

#[test]
fn permanent_removals_run_before_any_move_to_the_trash() {
    let root = fixture_root("order", &["a", "c"]);
    let row = trash_row(&root);
    let block = allocated(&root.join("a"));
    let plan = [
        planned("downloads-old", &root, "c", Removal::MoveToTrash),
        row,
        planned("user-logs", &root, "a", Removal::Delete),
    ];
    let sinks = Sinks {
        bin: Some(root.join(".Trash")),
        ..Default::default()
    };
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &sinks);
    assert_eq!(
        outcomes(&report),
        vec![
            ItemOutcome::MovedToTrash,
            ItemOutcome::TrashEmptied,
            ItemOutcome::Deleted
        ],
        "results stay in plan order"
    );
    assert_eq!(
        sinks.log(),
        ["delete a", "empty", "trash c"],
        "emptying the Trash never takes what this run moved there"
    );
    assert_eq!(
        report.bytes_freed,
        2 * block,
        "the deleted item and the Trash row"
    );
    let _ = remove_recursive_safe(&root);
}

#[test]
fn a_failed_emptying_moves_nothing_into_the_trash_while_other_removals_go_on() {
    let root = fixture_root("empty-fails", &["a", "c"]);
    let plan = [
        planned("downloads-old", &root, "c", Removal::MoveToTrash),
        trash_row(&root),
        planned("user-logs", &root, "a", Removal::Delete),
    ];
    let block = allocated(&root.join("a"));
    let sinks = Sinks {
        fail_empty: Some(TrashError::Failed("-1712 timed out".into())),
        ..Default::default()
    };
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &sinks);
    assert_eq!(
        outcomes(&report),
        vec![
            ItemOutcome::Skipped(SkipReason::SafetyCheckFailed(
                "the Trash was not emptied cleanly, so nothing is moved into it".into()
            )),
            ItemOutcome::Failed {
                error: TrashError::Failed("-1712 timed out".into()),
                source_present: true,
            },
            ItemOutcome::Deleted,
        ]
    );
    assert_eq!(
        sinks.log(),
        ["delete a"],
        "Finder may still be emptying: nothing goes into the Trash after it"
    );
    assert_eq!(report.bytes_freed, block, "only the deleted item");
    assert_eq!(
        report.stopped, None,
        "a failure other than a denial goes on"
    );
    assert!(root.join("c").exists());
    let _ = remove_recursive_safe(&root);
}

#[test]
fn an_emptying_that_never_ran_leaves_the_moves_alone() {
    let root = fixture_root("empty-skipped", &["c"]);
    let mut row = trash_row(&root);
    // Changed since the listing: skipped before Finder is asked.
    fs::write(root.join(".Trash/new"), b"added").unwrap();
    row.fingerprint = None;
    let plan = [
        planned("downloads-old", &root, "c", Removal::MoveToTrash),
        row,
    ];
    let sinks = Sinks::default();
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &sinks);
    assert_eq!(
        outcomes(&report),
        vec![
            ItemOutcome::MovedToTrash,
            ItemOutcome::Skipped(SkipReason::Changed)
        ]
    );
    assert_eq!(sinks.log(), ["trash c"]);
    let _ = remove_recursive_safe(&root);
}

#[test]
fn a_failed_trash_move_is_never_retried_as_a_deletion() {
    let root = fixture_root("trash-fails", &["a", "c"]);
    let plan = [
        planned("user-logs", &root, "a", Removal::MoveToTrash),
        planned("downloads-old", &root, "c", Removal::MoveToTrash),
    ];
    let sinks = Sinks {
        fail_trash: Some(TrashError::Failed("Finder error".into())),
        ..Default::default()
    };
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &sinks);
    let failed = ItemOutcome::Failed {
        error: TrashError::Failed("Finder error".into()),
        source_present: true,
    };
    assert_eq!(outcomes(&report), vec![failed.clone(), failed]);
    assert!(sinks.log().is_empty(), "nothing deleted: {:?}", sinks.log());
    assert_eq!(report.bytes_freed, 0);
    assert!(root.join("a").exists() && root.join("c").exists());
    let _ = remove_recursive_safe(&root);
}

#[test]
fn a_failed_deletion_is_never_moved_to_the_trash_or_retried() {
    let root = fixture_root("delete-fails", &["a", "b"]);
    let plan = [
        planned("user-logs", &root, "a", Removal::Delete),
        planned("rust-targets", &root, "b", Removal::Delete),
    ];
    let block = allocated(&root.join("b"));
    let sinks = Sinks {
        fail_delete: Some("a"),
        ..Default::default()
    };
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &sinks);
    assert_eq!(
        outcomes(&report),
        vec![
            ItemOutcome::DeleteFailed {
                detail: "permission denied".into(),
                source_present: true,
            },
            ItemOutcome::Deleted,
        ],
        "each item reports its own outcome and the run goes on"
    );
    assert_eq!(
        sinks.log(),
        ["delete b"],
        "no Trash, no administrator rights, no second attempt"
    );
    assert_eq!(report.stopped, None);
    assert_eq!(report.bytes_freed, block, "only what was deleted");
    assert_eq!(report.results[0].extent, RemovalExtent::NotRemoved);
    assert_eq!(report.results[0].bytes_left, block);
    let _ = remove_recursive_safe(&root);
}

#[test]
fn a_denied_empty_trash_leaves_the_moves_alone_and_a_denied_move_stops() {
    let root = fixture_root("empty-denied", &["c", "d"]);
    let plan = [
        trash_row(&root),
        planned("downloads-old", &root, "c", Removal::MoveToTrash),
    ];
    let sinks = Sinks {
        fail_empty: Some(TrashError::AutomationDenied("(-1743)".into())),
        ..Default::default()
    };
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &sinks);
    assert_eq!(
        report.stopped, None,
        "nothing was emptied: moves still work"
    );
    assert!(matches!(outcomes(&report)[0], ItemOutcome::Failed { .. }));
    assert_eq!(
        report.results[0].failure.as_ref().map(|f| f.cause),
        Some(FailureCause::AutomationDenied)
    );
    assert_eq!(outcomes(&report)[1], ItemOutcome::MovedToTrash);
    assert_eq!(sinks.log(), ["trash c"]);

    // A Finder move route (uninstall's) still stops at a denial.
    let plan = [
        planned("downloads-old", &root, "d", Removal::MoveToTrash),
        planned("user-logs", &root, "d", Removal::MoveToTrash),
    ];
    let sinks = Sinks {
        fail_trash: Some(TrashError::AutomationDenied("(-1743)".into())),
        ..Default::default()
    };
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &sinks);
    assert_eq!(report.stopped, Some(StopReason::AutomationDenied));
    assert_eq!(outcomes(&report)[1], ItemOutcome::NotAttempted);
    let _ = remove_recursive_safe(&root);
}

#[test]
fn the_executor_refuses_a_removal_the_category_does_not_allow() {
    let root = fixture_root("mismatch", &["a", "b", "c"]);
    let row = trash_row(&root);
    let your_file = planned("downloads-old", &root, "c", Removal::Delete);
    let carrying = PlannedItem {
        covers: vec![plan("downloads-old", &root, "c").item],
        ..planned("user-logs", &root, "a", Removal::Delete)
    };
    let not_trash = planned("user-logs", &root, "b", Removal::EmptyTrash);
    let row_moved = PlannedItem {
        removal: Removal::MoveToTrash,
        ..row.clone()
    };
    let row_deleted = PlannedItem {
        removal: Removal::Delete,
        ..row
    };
    let sinks = Sinks::default();
    let report = run_sinks(
        &TempStore::new(),
        &[your_file, carrying, not_trash, row_moved, row_deleted],
        &MockChecker::none(),
        &sinks,
    );
    let only_trash = || {
        ItemOutcome::Skipped(SkipReason::ProviderGuard(
            "only the Trash may take it".into(),
        ))
    };
    assert_eq!(
        outcomes(&report),
        vec![
            only_trash(),
            only_trash(),
            ItemOutcome::Skipped(SkipReason::ReportOnly),
            ItemOutcome::Skipped(SkipReason::ReportOnly),
            ItemOutcome::Skipped(SkipReason::ReportOnly),
        ]
    );
    assert!(sinks.log().is_empty(), "{:?}", sinks.log());
    let _ = remove_recursive_safe(&root);
}

/// A deletion the person asked for is judged again too: only a listed file of
/// theirs goes, never a cache, nor a file that carries a folder no app claims.
#[test]
fn the_executor_deletes_only_what_may_skip_the_trash_when_asked() {
    use crate::clean::types::Evidence;
    let root = fixture_root("asked", &["a", "b", "c", "d"]);
    let asked = planned("downloads-old", &root, "a", Removal::DeleteAsAsked);
    let cache = planned("user-logs", &root, "b", Removal::DeleteAsAsked);
    let mut unclaimed = plan("user-caches", &root, "d").item;
    unclaimed.evidence = vec![Evidence::OwningAppUnknown];
    let carrying = PlannedItem {
        covers: vec![unclaimed],
        ..planned("downloads-old", &root, "c", Removal::DeleteAsAsked)
    };
    let sinks = Sinks::default();
    let report = run_sinks(
        &TempStore::new(),
        &[asked, cache, carrying],
        &MockChecker::none(),
        &sinks,
    );
    let only_trash = || {
        ItemOutcome::Skipped(SkipReason::ProviderGuard(
            "only the Trash may take it".into(),
        ))
    };
    assert_eq!(
        outcomes(&report),
        vec![ItemOutcome::Deleted, only_trash(), only_trash()]
    );
    assert_eq!(sinks.log(), ["delete a"]);
    let _ = remove_recursive_safe(&root);
}

/// The run derives the removal again from the trusted plan: a folder no app
/// claims, alone or carried along, is never deleted, whatever the plan says.
#[test]
fn the_executor_never_deletes_a_folder_no_app_claims() {
    use crate::clean::types::Evidence;
    let root = fixture_root("unknown-owner", &["a", "b", "c", "d"]);
    let owner = |name: &str| Evidence::OwningApp { name: name.into() };
    let mut alone = planned("user-caches", &root, "a", Removal::Delete);
    alone.item.evidence = vec![Evidence::OwningAppUnknown];
    let mut carried = plan("user-caches", &root, "c").item;
    carried.evidence = vec![Evidence::OwningAppUnknown];
    let mut carrying = planned("user-caches", &root, "b", Removal::Delete);
    carrying.item.evidence = vec![owner("Known")];
    carrying.covers = vec![carried];
    let mut known = planned("user-caches", &root, "d", Removal::Delete);
    known.item.evidence = vec![owner("Known")];
    let sinks = Sinks::default();
    let report = run_sinks(
        &TempStore::new(),
        &[alone, carrying, known],
        &MockChecker::none(),
        &sinks,
    );
    let only_trash = || {
        ItemOutcome::Skipped(SkipReason::ProviderGuard(
            "only the Trash may take it".into(),
        ))
    };
    assert_eq!(
        outcomes(&report),
        vec![only_trash(), only_trash(), ItemOutcome::Deleted]
    );
    assert_eq!(sinks.log(), ["delete d"]);
    let _ = remove_recursive_safe(&root);
}

#[test]
fn permanent_deletion_keeps_every_guard() {
    let root = fixture_root("guards", &["kept", "guarded", "running", "changed"]);
    fs::create_dir(root.join("real")).unwrap();
    std::os::unix::fs::symlink(root.join("real"), root.join("link")).unwrap();
    let store = TempStore::new();
    store.keep(&root.join("kept"), RuleScope::File);
    let row = trash_row(&root);
    store.keep(&root.join(".Trash/old"), RuleScope::File);
    let changed = planned("user-logs", &root, "changed", Removal::Delete);
    fs::write(root.join("changed"), b"edited since the scan").unwrap();
    let mut system = planned("user-logs", &root, "kept", Removal::Delete);
    system.item.path = PathBuf::from("/System/Library/tiny-test-missing");
    let running = planned("rust-targets", &root, "running", Removal::Delete);
    let plan = [
        planned("user-logs", &root, "kept", Removal::Delete),
        planned("rust-targets", &root, "guarded", Removal::Delete),
        PlannedItem {
            fingerprint: fingerprint(&root.join("link")).ok(),
            ..planned("user-logs", &root, "link", Removal::Delete)
        },
        changed,
        system,
        row,
    ];
    let sinks = Sinks::default();
    let report = run_sinks(&store, &plan, &MockChecker::none(), &sinks);
    let skipped = outcomes(&report);
    assert!(matches!(
        skipped[0],
        ItemOutcome::Skipped(SkipReason::Kept { .. })
    ));
    assert_eq!(
        skipped[1],
        ItemOutcome::Skipped(SkipReason::ProviderGuard("guarded is protected".into()))
    );
    assert_eq!(skipped[2], ItemOutcome::Skipped(SkipReason::Symlink));
    assert_eq!(skipped[3], ItemOutcome::Skipped(SkipReason::Changed));
    assert_eq!(
        skipped[4],
        ItemOutcome::Skipped(SkipReason::ProtectedPath("inside /System".into()))
    );
    assert!(
        matches!(
            skipped[5],
            ItemOutcome::Skipped(SkipReason::HoldsKept { .. })
        ),
        "a kept path inside the Trash keeps it from being emptied"
    );

    let report = run_sinks(
        &TempStore::new(),
        &[running],
        &MockChecker::with_running(["cargo"]),
        &sinks,
    );
    assert_eq!(
        outcomes(&report),
        vec![ItemOutcome::Skipped(SkipReason::AppRunning("cargo".into()))]
    );
    assert!(sinks.log().is_empty(), "{:?}", sinks.log());
    let _ = remove_recursive_safe(&root);
}

#[test]
fn the_trash_is_emptied_only_as_discovery_listed_it() {
    let root = fixture_root("trash-changed", &[]);
    let row = trash_row(&root);
    fs::write(root.join(".Trash/added later"), b"not reviewed").unwrap();
    let sinks = Sinks::default();
    let report = run_sinks(&TempStore::new(), &[row], &MockChecker::none(), &sinks);
    assert_eq!(
        outcomes(&report),
        vec![ItemOutcome::Skipped(SkipReason::Changed)]
    );
    assert!(sinks.log().is_empty());
    let _ = remove_recursive_safe(&root);
}

#[test]
fn an_item_a_process_holds_stays_whichever_way_it_would_go() {
    let root = fixture_root("in-use", &["b", "c"]);
    fs::create_dir(root.join("cache")).unwrap();
    fs::write(root.join("cache/index.db"), b"1234").unwrap();
    let plan = [
        planned("user-logs", &root, "cache", Removal::Delete),
        planned("downloads-old", &root, "b", Removal::MoveToTrash),
        planned("user-logs", &root, "c", Removal::Delete),
    ];
    // One process has a file inside the folder open, another runs `b`.
    let held = HeldPaths::new([
        (root.join("cache/index.db"), "node".to_string()),
        (root.join("b"), "b".to_string()),
    ]);
    let sinks = Sinks::default();
    let report = run_sinks_holding(
        &TempStore::new(),
        &plan,
        &MockChecker::none(),
        &sinks,
        &held,
    );
    assert_eq!(
        outcomes(&report),
        vec![
            ItemOutcome::Skipped(SkipReason::InUse {
                holder: "node".into()
            }),
            ItemOutcome::Skipped(SkipReason::InUse { holder: "b".into() }),
            ItemOutcome::Deleted,
        ]
    );
    assert_eq!(sinks.log(), ["delete c"]);
    let causes: Vec<Option<FailureCause>> = report
        .results
        .iter()
        .map(|r| r.failure.as_ref().map(|f| f.cause))
        .collect();
    assert_eq!(
        causes,
        [Some(FailureCause::InUse), Some(FailureCause::InUse), None]
    );
    let _ = remove_recursive_safe(&root);
}

/// Finder decides what in the Trash is still in use, so a held file there
/// never keeps the row from being emptied.
#[test]
fn the_trash_row_is_not_asked_whether_a_process_holds_it() {
    let root = fixture_root("in-use-trash", &[]);
    let row = trash_row(&root);
    let held = HeldPaths::new([(root.join(".Trash/old"), "Preview".to_string())]);
    let sinks = Sinks {
        bin: Some(root.join(".Trash")),
        ..Sinks::default()
    };
    let report = run_sinks_holding(
        &TempStore::new(),
        &[row],
        &MockChecker::none(),
        &sinks,
        &held,
    );
    assert_eq!(outcomes(&report), vec![ItemOutcome::TrashEmptied]);
    let _ = remove_recursive_safe(&root);
}

/// `name` under `root` with the size and shared blocks discovery measures.
fn measured(category: &str, root: &Path, name: &str) -> PlannedItem {
    let path = root.join(name);
    let ctx = ScanContext::unchecked();
    let size = dir_size_checked(&path, &ctx);
    let mut findings = ctx.take_findings();
    let mut planned = planned(category, root, name, Removal::Delete);
    planned.item.size = size;
    planned.size_is_upper_bound = findings.size_upper_bound.contains(&path);
    planned.shared = findings.shared.remove(&path).unwrap_or_default();
    planned
}

/// Two items, `a` and `b`, each holding one link of a 50 kB file; `a` also
/// holds 20 kB of its own. Returns the root, the plan, `a`'s own bytes and
/// the linked file's bytes.
fn split_link() -> (PathBuf, [PlannedItem; 2], u64, u64) {
    let root = fixture_root("split", &[]);
    for dir in ["a", "b"] {
        fs::create_dir(root.join(dir)).unwrap();
    }
    fs::write(root.join("a/own"), vec![1u8; 20_000]).unwrap();
    fs::write(root.join("a/linked"), vec![2u8; 50_000]).unwrap();
    fs::hard_link(root.join("a/linked"), root.join("b/linked")).unwrap();
    let linked = allocated(&root.join("a/linked"));
    let plan = [
        measured("user-logs", &root, "a"),
        measured("rust-targets", &root, "b"),
    ];
    let own = plan[0].item.size;
    assert_eq!(plan[1].item.size, 0, "each item alone leaves the inode out");
    (root, plan, own, linked)
}

#[test]
fn a_hard_link_split_between_deleted_items_is_freed_once_both_are_gone() {
    let (root, plan, own, linked) = split_link();
    let report = run_sinks(
        &TempStore::new(),
        &plan,
        &MockChecker::none(),
        &Sinks::default(),
    );
    assert_eq!(report.bytes_freed, own + linked, "counted once");
    assert_eq!(
        report.results[1].bytes_freed, linked,
        "freed with b, the last link"
    );
    // Only macOS can tell which blocks other files share.
    assert_eq!(report.freed_is_upper_bound, cfg!(not(target_os = "macos")));
    let _ = remove_recursive_safe(&root);

    let (root, plan, own, _) = split_link();
    let one_left = Sinks {
        fail_delete: Some("b"),
        ..Default::default()
    };
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &one_left);
    assert_eq!(report.bytes_freed, own, "the link left in b keeps the data");
    let _ = remove_recursive_safe(&root);
}

#[test]
fn an_entry_put_in_the_trash_during_its_measuring_walk_is_never_emptied() {
    let root = fixture_root("trash-walk", &["c"]);
    let plan = [trash_row(&root)];
    super::super::measure::AFTER_MEASURE.with(|hook| {
        *hook.borrow_mut() = Some(Box::new(|bin: &Path| {
            fs::write(bin.join("just-trashed"), b"keep").unwrap();
        }))
    });
    let sinks = Sinks {
        bin: Some(root.join(".Trash")),
        ..Default::default()
    };
    let report = run_sinks(&TempStore::new(), &plan, &MockChecker::none(), &sinks);
    super::super::measure::AFTER_MEASURE.with(|hook| *hook.borrow_mut() = None);

    assert_eq!(
        outcomes(&report),
        [ItemOutcome::Skipped(SkipReason::Changed)]
    );
    assert_eq!(
        report.results[0].failure.as_ref().map(|f| f.cause),
        Some(FailureCause::ChangedSinceScan)
    );
    assert!(
        sinks.log().is_empty(),
        "Finder never asked: {:?}",
        sinks.log()
    );
    assert!(root.join(".Trash/just-trashed").exists());
    let _ = remove_recursive_safe(&root);
}

/// A Trash that moves into `bin` and says where, or keeps quiet about it.
struct Bin {
    bin: PathBuf,
    says: bool,
}

impl Trash for Bin {
    fn move_to_trash(&self, path: &Path) -> std::result::Result<(), TrashError> {
        self.move_to_trash_reporting(path).map(|_| ())
    }

    fn move_to_trash_reporting(
        &self,
        path: &Path,
    ) -> std::result::Result<Option<PathBuf>, TrashError> {
        // Another name, as macOS gives when the Trash already has this one.
        let name = format!("{} 2", path.file_name().unwrap().to_string_lossy());
        let target = self.bin.join(name);
        fs::rename(path, &target).unwrap();
        Ok(self.says.then_some(target))
    }
}

#[test]
fn a_move_reports_what_putting_it_back_needs() {
    let root = fixture_root("trashed", &["a", "b"]);
    let bin = root.join(".Trash");
    fs::create_dir(&bin).unwrap();
    let mut both = planned("downloads-old", &root, "a", Removal::MoveToTrash);
    both.covers = vec![planned("chat", &root, "a", Removal::MoveToTrash).item];
    let gone = planned("downloads-old", &root, "missing", Removal::MoveToTrash);
    let before = both.fingerprint.clone().unwrap();
    let providers = || -> Vec<Box<dyn CleanProvider>> {
        let chat = Fixture {
            app: Some("Slack"),
            ..fixture("chat")
        };
        vec![Box::new(fixture("downloads-old")), Box::new(chat)]
    };
    let says = Bin {
        bin: bin.clone(),
        says: true,
    };
    let report = run(
        &[both, gone],
        providers(),
        &MockChecker::none(),
        &says,
        None,
    );
    let trashed = report.results[0].trashed.as_ref().unwrap();
    assert_eq!(trashed.moved.original, root.join("a"));
    assert_eq!(trashed.moved.trashed, bin.join("a 2"));
    assert_eq!(trashed.moved.fingerprint, before);
    assert_eq!(trashed.apps, ["Slack"], "the apps of what it carried too");
    let parts = trashed.parts.iter();
    assert_eq!(
        parts.map(|p| p.category_id.as_str()).collect::<Vec<_>>(),
        ["downloads-old", "chat"]
    );
    assert_eq!(trashed.parts[0].path, root.join("a"));
    assert!(report.results[1].trashed.is_none(), "it never moved");

    let quiet = Bin { bin, says: false };
    let plan = [planned("downloads-old", &root, "b", Removal::MoveToTrash)];
    let report = run(&plan, providers(), &MockChecker::none(), &quiet, None);
    assert_eq!(outcomes(&report), [ItemOutcome::MovedToTrash]);
    assert!(report.results[0].trashed.is_none());
    let _ = remove_recursive_safe(&root);
}
