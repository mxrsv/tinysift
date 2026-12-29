//! The delete mode and the Trash row over FFI: what a preview decides per
//! item, what `clean_remove` does and reports, and that old callers keep the
//! Trash-only flow. The fake routes change nothing on disk unless a test
//! uses `SafeDelete` on its own temp dir.

use std::fs;

use tiny_core::clean::fs_safe::SafeDelete;

use super::*;

/// `logs/a` (Rebuilt automatically), `targets/t` (Project build output),
/// `downloads/d` (Your files) and `.Trash` holding `old` (the Trash row).
fn layout(label: &str) -> PathBuf {
    let dir = fixture_dir(label, &[], 0);
    for (folder, name) in [
        ("logs", "a"),
        ("targets", "t"),
        ("downloads", "d"),
        (".Trash", "old"),
    ] {
        fs::create_dir(dir.join(folder)).unwrap();
        fs::write(dir.join(folder).join(name), b"1234").unwrap();
    }
    dir
}

/// Registered ids, so each category sits in its real section.
fn providers(dir: &Path) -> Vec<Box<dyn CleanProvider>> {
    let trash = Fixture {
        risk: RiskLevel::Destructive,
        desktop: false,
        empties_trash: true,
        extra: vec![dir.join(".Trash")],
        ..Fixture::new("trash", &dir.join("no-such-folder"))
    };
    vec![
        Box::new(Fixture::new("user-logs", &dir.join("logs"))),
        Box::new(Fixture::new("rust-targets", &dir.join("targets"))),
        Box::new(Fixture::new("downloads-old", &dir.join("downloads"))),
        Box::new(trash),
    ]
}

fn with_trash() -> CleanOptions {
    CleanOptions {
        include_trash: true,
        ..CleanOptions::default()
    }
}

/// Candidates of the categories the app may act on.
fn movable(discovery: &FfiDiscovery) -> Vec<String> {
    discovery
        .categories
        .iter()
        .filter(|c| !matches!(c.desktop_action, FfiDesktopAction::ReportOnly { .. }))
        .flat_map(|c| c.candidates.iter().map(|c| c.id.clone()))
        .collect()
}

fn permanent(preview: &FfiPreview) -> Vec<(&str, bool)> {
    preview
        .items
        .iter()
        .map(|i| (i.category_id.as_str(), i.permanent))
        .collect()
}

fn run_remove(
    session: &TinySession,
    preview_id: &str,
    dir: &Path,
    trash: &FakeTrash,
    delete: &dyn Delete,
) -> Result<FfiRemovalReport, FfiError> {
    let dir = dir.to_path_buf();
    let providers = move |_: &CleanOptions| providers(&dir);
    session.remove_clean(
        preview_id,
        &providers,
        &NotRunning,
        trash,
        delete,
        trash,
        &CancellationToken::default(),
        &Progress::default(),
    )
}

/// The Trash-only `clean_execute` on the same providers.
fn run_execute(
    session: &TinySession,
    preview_id: &str,
    dir: &Path,
    trash: &FakeTrash,
) -> Result<FfiExecReport, FfiError> {
    let dir = dir.to_path_buf();
    let providers = move |_: &CleanOptions| providers(&dir);
    session.execute_clean(
        preview_id,
        &providers,
        &NotRunning,
        trash,
        &CancellationToken::default(),
        &Progress::default(),
    )
}

fn removal_outcomes(report: &FfiRemovalReport) -> Vec<FfiRemovalOutcome> {
    report.results.iter().map(|r| r.outcome.clone()).collect()
}

#[test]
fn old_callers_keep_the_trash_only_flow() {
    let dir = layout("old-callers");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let trash_row = discovery.categories.iter().find(|c| c.id == "trash");
    assert_eq!(
        trash_row.unwrap().desktop_action,
        FfiDesktopAction::ReportOnly {
            reason: FfiReportOnlyReason::Destructive
        },
        "no Trash row unless the app asks for it"
    );
    let preview = session.clean_preview(movable(&discovery)).unwrap();
    assert!(preview.items.iter().all(|i| !i.permanent));
    assert_eq!(preview.bytes_to_free, 0);
    assert_eq!(preview.bytes_to_trash, preview.bytes_selected);

    let trash = FakeTrash::default();
    let report = run_execute(&session, &preview.preview_id, &dir, &trash).unwrap();
    assert_eq!(outcomes(&report), vec![FfiItemOutcome::MovedToTrash; 3]);
    assert_eq!(trash.steps(), ["trash d", "trash a", "trash t"]);
    let options = |include_trash| FfiCleanOptions {
        categories: Vec::new(),
        include_review: true,
        include_destructive: false,
        idle_days: 30,
        all_build_output: true,
        build_output_safe_days: 7,
        quiet_worktrees: false,
        include_trash,
        tool_commands: false,
        measure_held: false,
        web_app_profiles: false,
        app_containers: false,
        every_pnpm_store: false,
        headless_chrome: false,
        project_folders: Vec::new(),
        used_simulator_runtimes: false,
        npx_packages: false,
    };
    assert!(CleanOptions::from(options(true)).include_trash);
    assert!(!CleanOptions::from(options(false)).include_trash);
    remove(&dir);
}

/// AM5: a model goes to the Trash in Permanent mode too, and its section
/// stays the one its download puts it in.
#[test]
fn permanent_mode_moves_models_to_the_trash() {
    let dir = fixture_dir("models", &[], 0);
    for folder in ["hub", "lmstudio", "logs"] {
        fs::create_dir(dir.join(folder)).unwrap();
        fs::write(dir.join(folder).join("m"), b"1234").unwrap();
    }
    let providers: Vec<Box<dyn CleanProvider>> = vec![
        Box::new(Fixture::new("huggingface", &dir.join("hub"))),
        Box::new(Fixture::new("lmstudio-models", &dir.join("lmstudio"))),
        Box::new(Fixture::new("user-logs", &dir.join("logs"))),
    ];
    let session = TestSession::new();
    let discovery = discover(&session, &providers).unwrap();
    for id in ["huggingface", "lmstudio-models"] {
        let row = discovery.categories.iter().find(|c| c.id == id).unwrap();
        assert_eq!(row.section, Some(FfiCleanSection::Rebuilt), "{id}");
    }
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Permanent)
        .unwrap();
    let mut decided = permanent(&preview);
    decided.sort();
    assert_eq!(
        decided,
        [
            ("huggingface", false),
            ("lmstudio-models", false),
            ("user-logs", true)
        ]
    );
    remove(&dir);
}

/// A `user-caches` folder no app claims goes to the Trash in Permanent mode
/// too, and the preview says so per item, beside a Rebuilt item it deletes.
/// A known owner's cache is still deleted (`trash_plan` tests).
#[test]
fn permanent_mode_moves_a_cache_no_app_claims_to_the_trash() {
    use tiny_core::clean::types::Evidence;
    let dir = fixture_dir("unknown-owner", &[], 0);
    for folder in ["unknown", "known"] {
        fs::create_dir(dir.join(folder)).unwrap();
        fs::write(dir.join(folder).join("c"), b"1234").unwrap();
    }
    let user_caches = |folder: &str, evidence| Fixture {
        evidence,
        ..Fixture::new("user-caches", &dir.join(folder))
    };
    let providers: Vec<Box<dyn CleanProvider>> = vec![
        Box::new(user_caches("unknown", vec![Evidence::OwningAppUnknown])),
        Box::new(Fixture::new("user-logs", &dir.join("known"))),
    ];
    let session = TestSession::new();
    let discovery = discover(&session, &providers).unwrap();
    let row = discovery.categories.iter().find(|c| c.id == "user-caches");
    assert_eq!(row.unwrap().section, Some(FfiCleanSection::Rebuilt));
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Permanent)
        .unwrap();
    let mut decided = permanent(&preview);
    decided.sort();
    assert_eq!(decided, [("user-caches", false), ("user-logs", true)]);
    let unclaimed = preview
        .items
        .iter()
        .find(|i| i.category_id == "user-caches");
    assert_eq!(preview.bytes_to_trash, unclaimed.unwrap().size_bytes);
    remove(&dir);
}

#[test]
fn permanent_mode_deletes_what_comes_back_and_trashes_your_files() {
    let dir = layout("permanent");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Permanent)
        .unwrap();
    assert_eq!(
        permanent(&preview),
        [
            ("downloads-old", false),
            ("user-logs", true),
            ("rust-targets", true)
        ]
    );
    let size = |path: &str| allocated(&dir.join(path));
    assert_eq!(preview.bytes_to_free, size("logs/a") + size("targets/t"));
    assert_eq!(preview.bytes_to_trash, size("downloads/d"));
    let log = size("logs/a");

    let sinks = FakeTrash {
        deletes: true,
        ..Default::default()
    };
    let report = run_remove(&session, &preview.preview_id, &dir, &sinks, &sinks).unwrap();
    assert_eq!(
        removal_outcomes(&report),
        [
            FfiRemovalOutcome::MovedToTrash,
            FfiRemovalOutcome::Deleted,
            FfiRemovalOutcome::Deleted
        ]
    );
    assert_eq!(sinks.steps(), ["delete a", "delete t", "trash d"]);
    assert_eq!(report.bytes_freed, preview.bytes_to_free);
    let extents: Vec<_> = report.results.iter().map(|r| r.extent).collect();
    assert_eq!(
        extents,
        [
            Some(FfiRemovalExtent::MovedToTrash),
            Some(FfiRemovalExtent::Removed),
            Some(FfiRemovalExtent::Removed)
        ]
    );
    assert_eq!(report.results[0].bytes_freed, 0, "moved, not freed");
    assert_eq!(report.results[1].bytes_freed, log);
    assert!(report
        .results
        .iter()
        .all(|r| r.cause.is_none() && r.raw_error.is_none()));
    assert_eq!(report.bytes_moved_to_trash, preview.bytes_to_trash);
    assert_eq!((report.deleted_count, report.moved_count), (2, 1));
    remove(&dir);
}

/// The box ticked on the confirmation: the named file of yours is deleted
/// for good, everything else goes as the preview said, and an item that may
/// only go to the Trash refuses the call with the preview still usable.
#[test]
fn a_file_the_person_asked_for_is_deleted_for_good() {
    let dir = layout("for-good");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Trash)
        .unwrap();
    let skips: Vec<_> = preview
        .items
        .iter()
        .map(|i| (i.category_id.as_str(), i.can_skip_trash))
        .collect();
    assert_eq!(
        skips,
        [
            ("downloads-old", true),
            ("user-logs", false),
            ("rust-targets", false)
        ]
    );
    let id = |category: &str| {
        let item = preview.items.iter().find(|i| i.category_id == category);
        item.unwrap().candidate_id.clone()
    };
    let sinks = FakeTrash {
        deletes: true,
        ..Default::default()
    };
    let fixtures = dir.clone();
    let factory = move |_: &CleanOptions| providers(&fixtures);
    let run = |for_good: &[String]| {
        session.remove_clean_for_good(
            &preview.preview_id,
            for_good,
            &factory,
            &NotRunning,
            &sinks,
            &CancellationToken::default(),
            &Progress::default(),
        )
    };
    for wrong in [id("user-logs"), "c999".to_string()] {
        let refused = run(&[id("downloads-old"), wrong]);
        assert!(matches!(refused, Err(FfiError::InvalidInput { .. })));
    }
    assert!(sinks.steps().is_empty(), "nothing ran");

    let report = run(&[id("downloads-old")]).unwrap();
    assert_eq!(
        removal_outcomes(&report),
        [
            FfiRemovalOutcome::Deleted,
            FfiRemovalOutcome::MovedToTrash,
            FfiRemovalOutcome::MovedToTrash
        ]
    );
    assert_eq!(sinks.steps(), ["delete d", "trash a", "trash t"]);
    assert_eq!(report.bytes_freed, report.results[0].size_bytes);
    assert!(run(&[]).is_err(), "the preview is spent");
    remove(&dir);
}

/// A held item crosses the boundary under its own reason, with the process's
/// name and the in-use cause, so the app never calls a shell an open app.
#[test]
fn an_item_a_process_holds_is_reported_as_in_use_by_that_process() {
    use tiny_core::clean::open_files::HeldPaths;

    let dir = layout("held");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Permanent)
        .unwrap();
    let held = HeldPaths::new([(dir.join("logs/a"), "node".to_string())]);
    let sinks = FakeTrash {
        deletes: true,
        ..Default::default()
    };
    let fixtures = dir.clone();
    let providers = move |_: &CleanOptions| providers(&fixtures);
    let report = session
        .remove_clean_holding(
            &preview.preview_id,
            &providers,
            &NotRunning,
            &held,
            &sinks,
            &sinks,
            &sinks,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap();
    assert_eq!(
        removal_outcomes(&report),
        [
            FfiRemovalOutcome::MovedToTrash,
            FfiRemovalOutcome::Skipped {
                reason: FfiSkipReason::HeldByProcess,
                detail: Some("node".into())
            },
            FfiRemovalOutcome::Deleted
        ]
    );
    assert_eq!(sinks.steps(), ["delete t", "trash d"]);
    assert_eq!(report.results[1].cause, Some(FfiFailureCause::InUse));
    assert_eq!(report.results[1].bytes_freed, 0);
    remove(&dir);
}

/// `discover` with processes holding `held`.
fn discover_holding(
    session: &TinySession,
    providers: &[Box<dyn CleanProvider>],
    options: CleanOptions,
    held: &tiny_core::clean::open_files::HeldPaths,
) -> FfiDiscovery {
    session
        .discover_clean_holding(
            options,
            providers,
            &NotRunning,
            held,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap()
}

/// Each candidate's path under `dir` with the process the scan named for it.
fn held_at_scan(discovery: &FfiDiscovery, dir: &Path) -> Vec<(String, Option<String>)> {
    let mut held: Vec<(String, Option<String>)> = discovery
        .categories
        .iter()
        .flat_map(|c| &c.candidates)
        .map(|c| {
            let path = Path::new(&c.path).strip_prefix(dir).unwrap();
            (path.to_string_lossy().into_owned(), c.in_use_by.clone())
        })
        .collect();
    held.sort();
    held
}

/// The scan already says which item a process holds, by the rule the run
/// skips it with: the path itself or something inside it, never a sibling
/// that only shares a prefix.
#[test]
fn a_scan_names_the_process_holding_a_candidate() {
    use tiny_core::clean::open_files::HeldPaths;

    let dir = layout("held-at-scan");
    for folder in ["logs/session", "logs/session-old"] {
        fs::create_dir(dir.join(folder)).unwrap();
        fs::write(dir.join(folder).join("log"), b"1234").unwrap();
    }
    let held = HeldPaths::new([
        (dir.join("logs/a"), "tail".to_string()),
        (dir.join("logs/session/log"), "zsh".to_string()),
    ]);
    let session = TestSession::new();
    let discovery = discover_holding(&session, &providers(&dir), CleanOptions::default(), &held);
    assert_eq!(
        held_at_scan(&discovery, &dir),
        [
            (".Trash".to_string(), None),
            ("downloads/d".to_string(), None),
            ("logs/a".to_string(), Some("tail".to_string())),
            ("logs/session".to_string(), Some("zsh".to_string())),
            ("logs/session-old".to_string(), None),
            ("targets/t".to_string(), None),
        ]
    );
    remove(&dir);
}

/// Only what the app would move or delete itself is asked about: the Trash
/// row is emptied by Finder, which decides what is in use there, and a
/// report-only category is never acted on.
#[test]
fn a_scan_asks_no_holder_for_the_trash_row_or_a_report_only_category() {
    use tiny_core::clean::open_files::HeldPaths;

    let dir = layout("held-not-asked");
    fs::create_dir(dir.join("reports")).unwrap();
    fs::write(dir.join("reports/r"), b"1234").unwrap();
    let mut all = providers(&dir);
    all.push(Box::new(Fixture {
        desktop: false,
        ..Fixture::new("crash-reports", &dir.join("reports"))
    }));
    let held = HeldPaths::new([
        (dir.join(".Trash/old"), "Preview".to_string()),
        (dir.join("reports/r"), "tail".to_string()),
    ]);
    let session = TestSession::new();
    let discovery = discover_holding(&session, &all, with_trash(), &held);
    let action = |id: &str| {
        let category = discovery.categories.iter().find(|c| c.id == id).unwrap();
        category.desktop_action
    };
    assert_eq!(action("trash"), FfiDesktopAction::EmptyTrash);
    assert!(matches!(
        action("crash-reports"),
        FfiDesktopAction::ReportOnly { .. }
    ));
    assert!(held_at_scan(&discovery, &dir)
        .iter()
        .all(|(_, holder)| holder.is_none()));
    remove(&dir);
}

/// What the scan marks is what the run then skips, so a client that leaves
/// marked items unticked no longer offers an item only to skip it.
#[test]
fn the_items_a_scan_marks_are_the_ones_the_run_skips() {
    use tiny_core::clean::open_files::HeldPaths;

    let dir = layout("held-scan-and-run");
    let held = HeldPaths::new([(dir.join("targets/t"), "cargo".to_string())]);
    let session = TestSession::new();
    let discovery = discover_holding(&session, &providers(&dir), CleanOptions::default(), &held);
    let marked: Vec<String> = discovery
        .categories
        .iter()
        .flat_map(|c| &c.candidates)
        .filter(|c| c.in_use_by.is_some())
        .map(|c| c.id.clone())
        .collect();
    assert_eq!(marked.len(), 1);
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Permanent)
        .unwrap();
    let sinks = FakeTrash {
        deletes: true,
        ..Default::default()
    };
    let fixtures = dir.clone();
    let providers = move |_: &CleanOptions| providers(&fixtures);
    let report = session
        .remove_clean_holding(
            &preview.preview_id,
            &providers,
            &NotRunning,
            &held,
            &sinks,
            &sinks,
            &sinks,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap();
    let skipped: Vec<String> = report
        .results
        .iter()
        .filter(|r| {
            matches!(
                r.outcome,
                FfiRemovalOutcome::Skipped {
                    reason: FfiSkipReason::HeldByProcess,
                    ..
                }
            )
        })
        .map(|r| r.candidate_id.clone())
        .collect();
    assert_eq!(skipped, marked);
    remove(&dir);
}

#[test]
fn trash_mode_moves_everything_to_the_trash() {
    let dir = layout("trash-mode");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Trash)
        .unwrap();
    assert!(preview.items.iter().all(|i| !i.permanent));
    let sinks = FakeTrash::default();
    let report = run_remove(&session, &preview.preview_id, &dir, &sinks, &sinks).unwrap();
    assert_eq!(
        removal_outcomes(&report),
        vec![FfiRemovalOutcome::MovedToTrash; 3]
    );
    assert_eq!(sinks.steps(), ["trash d", "trash a", "trash t"]);
    assert_eq!(report.bytes_freed, 0, "moved, not freed");
    remove(&dir);
}

#[test]
fn the_old_execute_refuses_a_permanent_preview_without_spending_it() {
    let dir = layout("old-execute");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Permanent)
        .unwrap();
    let trash = FakeTrash::default();
    let refused = run_execute(&session, &preview.preview_id, &dir, &trash);
    assert!(matches!(refused, Err(FfiError::InvalidInput { .. })));
    assert!(trash.steps().is_empty());
    let report = run_remove(&session, &preview.preview_id, &dir, &trash, &trash).unwrap();
    assert_eq!(report.deleted_count, 2, "the preview was still unspent");
    remove(&dir);
}

#[test]
fn permanent_deletion_removes_only_the_previewed_path() {
    let dir = layout("real-delete");
    fs::write(dir.join("logs/sibling"), b"stays").unwrap();
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let a = id_of(&discovery, "logs/a");
    let preview = session
        .clean_preview_with_mode(vec![a], FfiDeleteMode::Permanent)
        .unwrap();
    let trash = FakeTrash::default();
    let report = run_remove(&session, &preview.preview_id, &dir, &trash, &SafeDelete).unwrap();
    assert_eq!(removal_outcomes(&report), [FfiRemovalOutcome::Deleted]);
    assert!(fs::symlink_metadata(dir.join("logs/a")).is_err());
    assert!(dir.join("logs/sibling").exists() && dir.join("targets/t").exists());
    assert!(trash.steps().is_empty());
    remove(&dir);
}

#[test]
fn a_partly_removed_item_reports_measured_bytes_and_its_cause() {
    let dir = layout("partly");
    fs::remove_file(dir.join("logs/a")).unwrap();
    fs::create_dir(dir.join("logs/a")).unwrap();
    fs::write(dir.join("logs/a/free"), vec![1u8; 10_000]).unwrap();
    fs::write(dir.join("logs/a/locked"), vec![2u8; 10_000]).unwrap();
    let (free, locked) = (
        allocated(&dir.join("logs/a/free")),
        allocated(&dir.join("logs/a/locked")),
    );
    let lock = dir.join("logs/a/locked");
    // `chflags`, as a user locks a file; this crate has no libc.
    let flag = |flags: &str| {
        let status = std::process::Command::new("/usr/bin/chflags")
            .args([flags, lock.to_str().unwrap()])
            .status()
            .unwrap();
        assert!(status.success());
    };
    flag("uchg");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let a = id_of(&discovery, "logs/a");
    let preview = session
        .clean_preview_with_mode(vec![a], FfiDeleteMode::Permanent)
        .unwrap();
    let trash = FakeTrash::default();
    let report = run_remove(&session, &preview.preview_id, &dir, &trash, &SafeDelete);
    flag("nouchg");
    let report = report.unwrap();

    let result = &report.results[0];
    assert!(matches!(
        result.outcome,
        FfiRemovalOutcome::Failed {
            reason: FfiRemovalFailure::DeleteFailed,
            source_still_present: true,
            ..
        }
    ));
    assert_eq!(result.extent, Some(FfiRemovalExtent::PartlyRemoved));
    assert_eq!((result.bytes_freed, result.bytes_left), (free, locked));
    assert_eq!(
        result.cause,
        Some(FfiFailureCause::Other),
        "a lock the user set"
    );
    assert!(result.raw_error.as_deref().unwrap().contains("locked"));
    assert_eq!((report.bytes_freed, report.bytes_left), (free, locked));
    assert_eq!((report.partly_removed_count, report.failed_count), (1, 1));
    assert!(!dir.join("logs/a/free").exists());
    remove(&dir);
}

#[test]
fn a_review_item_needs_explicit_consent_in_both_modes() {
    let dir = review_fixture("review-modes");
    let mut jetbrains = Fixture::new("jetbrains", &dir.join("Logs/JetBrains"));
    jetbrains.risk = RiskLevel::Review;
    let providers: Vec<Box<dyn CleanProvider>> = vec![
        Box::new(Fixture::new("user-logs", &dir.join("Logs"))),
        Box::new(jetbrains),
    ];
    let session = TestSession::new();
    for mode in [FfiDeleteMode::Trash, FfiDeleteMode::Permanent] {
        let discovery = discover(&session, &providers).unwrap();
        let logs = candidate_ids(&discovery, "user-logs");
        let preview = session.clean_preview_with_mode(logs, mode).unwrap();
        let blocked = preview
            .excluded
            .iter()
            .find(|e| e.path.ends_with("Logs/JetBrains"));
        assert!(
            blocked
                .is_some_and(|e| matches!(e.reason, FfiExclusionReason::CoversUnselected { .. })),
            "{mode:?}"
        );
        assert!(preview
            .items
            .iter()
            .all(|i| !i.path.ends_with("Logs/JetBrains")));
    }
    remove(&dir);
}

#[test]
fn report_only_items_never_reach_a_preview_in_either_mode() {
    let dir = layout("report-only");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let row = candidate_ids(&discovery, "trash");
    for mode in [FfiDeleteMode::Trash, FfiDeleteMode::Permanent] {
        let refused = session.clean_preview_with_mode(row.clone(), mode);
        assert!(matches!(refused, Err(FfiError::InvalidInput { .. })));
    }
    remove(&dir);
}

#[test]
fn the_trash_row_is_emptied_only_when_selected_and_before_any_move() {
    let dir = layout("trash-row");
    let session = TestSession::new();
    let discovery = discover_with(&session, &providers(&dir), with_trash()).unwrap();
    let row = discovery
        .categories
        .iter()
        .find(|c| c.id == "trash")
        .unwrap();
    assert_eq!(row.desktop_action, FfiDesktopAction::EmptyTrash);
    assert_eq!(row.section, Some(FfiCleanSection::YourFiles));
    assert_eq!(
        row.candidates[0].risk,
        FfiRisk::Destructive,
        "never preselected"
    );
    let row_id = row.candidates[0].id.clone();
    let others: Vec<String> = movable(&discovery)
        .into_iter()
        .filter(|id| *id != row_id)
        .collect();

    let preview = session
        .clean_preview_with_mode(others, FfiDeleteMode::Permanent)
        .unwrap();
    let sinks = FakeTrash::default();
    run_remove(&session, &preview.preview_id, &dir, &sinks, &sinks).unwrap();
    assert!(
        !sinks.steps().contains(&"empty".to_string()),
        "not selected"
    );

    let discovery = discover_with(&session, &providers(&dir), with_trash()).unwrap();
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Trash)
        .unwrap();
    assert_eq!(
        permanent(&preview)[0],
        ("trash", true),
        "permanent by nature"
    );
    let old = allocated(&dir.join(".Trash/old"));
    let sinks = FakeTrash {
        bin: Some(dir.join(".Trash")),
        ..Default::default()
    };
    let report = run_remove(&session, &preview.preview_id, &dir, &sinks, &sinks).unwrap();
    assert_eq!(report.results[0].outcome, FfiRemovalOutcome::TrashEmptied);
    assert_eq!(
        sinks.steps(),
        ["empty", "trash d", "trash a", "trash t"],
        "emptied before this run moved anything there"
    );
    assert_eq!(report.bytes_freed, old, "measured before minus after");
    assert_eq!(report.results[0].bytes_freed, old);
    assert_eq!(report.deleted_count, 1);
    remove(&dir);
}

#[test]
fn a_failure_is_never_retried_another_way() {
    let dir = layout("no-fallback");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let preview = session
        .clean_preview_with_mode(movable(&discovery), FfiDeleteMode::Permanent)
        .unwrap();
    let sinks = FakeTrash {
        fail_on: Some("d"),
        fail_delete_on: Some("a"),
        ..Default::default()
    };
    let report = run_remove(&session, &preview.preview_id, &dir, &sinks, &sinks).unwrap();
    let failure = |outcome: &FfiRemovalOutcome| match outcome {
        FfiRemovalOutcome::Failed { reason, .. } => Some(*reason),
        _ => None,
    };
    let reasons: Vec<_> = report.results.iter().map(|r| failure(&r.outcome)).collect();
    assert_eq!(
        reasons,
        [
            Some(FfiRemovalFailure::TrashFailed),
            Some(FfiRemovalFailure::DeleteFailed),
            None
        ]
    );
    assert_eq!(
        sinks.steps(),
        ["delete t"],
        "a failed move is not deleted, a failed deletion is not moved or escalated"
    );
    assert_eq!((report.failed_count, report.deleted_count), (2, 1));
    assert_eq!(report.stopped, None);
    remove(&dir);
}

#[test]
fn the_total_counts_a_hard_link_split_between_selected_items_once() {
    let dir = fixture_dir("split-link", &[], 0);
    for project in ["one", "two"] {
        fs::create_dir_all(dir.join("targets").join(project)).unwrap();
        fs::write(dir.join("targets").join(project).join("own"), [1u8; 9000]).unwrap();
    }
    fs::write(dir.join("targets/one/linked"), [2u8; 50_000]).unwrap();
    fs::hard_link(
        dir.join("targets/one/linked"),
        dir.join("targets/two/linked"),
    )
    .unwrap();
    let providers: Vec<Box<dyn CleanProvider>> =
        vec![Box::new(Fixture::new("rust-targets", &dir.join("targets")))];
    let session = TestSession::new();
    let discovery = discover(&session, &providers).unwrap();
    let own = allocated(&dir.join("targets/one/own"));
    let linked = allocated(&dir.join("targets/one/linked"));
    let sizes: Vec<u64> = discovery.categories[0]
        .candidates
        .iter()
        .map(|c| c.size_bytes)
        .collect();
    assert_eq!(sizes, [own, own], "alone, neither frees the linked file");

    let one = session
        .clean_preview_with_mode(vec![id_of(&discovery, "one")], FfiDeleteMode::Permanent)
        .unwrap();
    assert_eq!(one.bytes_to_free, own);
    let both = session
        .clean_preview_with_mode(ids(&discovery), FfiDeleteMode::Permanent)
        .unwrap();
    assert_eq!(both.bytes_to_free, 2 * own + linked, "counted once");
    assert_eq!(both.bytes_selected, 2 * own, "the plain sum is unchanged");
    // Only macOS can tell which blocks other files share.
    assert_eq!(
        both.bytes_to_free_is_upper_bound,
        cfg!(not(target_os = "macos"))
    );
    remove(&dir);
}
