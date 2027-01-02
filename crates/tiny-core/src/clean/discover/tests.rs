use super::*;
use crate::options::CleanOptions as CleanOpts;

fn opts() -> CleanOpts {
    CleanOpts {
        category: Vec::new(),
        include_review: false,
        include_destructive: false,
        idle_days: 30,
        all_build_output: false,
        build_output_safe_days: 7,
        quiet_worktrees: false,
        include_trash: false,
        tool_commands: false,
        measure_held: false,
        web_app_profiles: false,
        app_containers: false,
        every_pnpm_store: false,
        headless_chrome: false,
        project_folders: Vec::new(),
        used_simulator_runtimes: false,
        npx_packages: false,
        root: None,
    }
}

/// CA1: no value makes build output Safe sooner than the default 7 days.
#[test]
fn build_output_safe_days_below_the_default_are_refused() {
    let with = |build_output_safe_days| CleanOpts {
        build_output_safe_days,
        ..opts()
    };
    assert_eq!(CleanOpts::default().build_output_safe_days, 7);
    for days in [0, 1, 6] {
        let refused = validate_options(&with(days));
        assert!(
            matches!(refused, Err(crate::error::Error::InvalidInput(_))),
            "{days}: {refused:?}"
        );
    }
    for days in [7, 14, 30] {
        assert!(validate_options(&with(days)).is_ok(), "{days}");
    }
}

#[test]
fn default_only_safe_providers() {
    let providers = select_providers(&opts());
    let ids: Vec<&str> = providers.iter().map(|p| p.id()).collect();
    assert!(ids.contains(&"user-logs"));
    assert!(ids.contains(&"xcode-derived"));
    assert!(!ids.contains(&"user-caches"));
    assert!(!ids.contains(&"trash"));
}

#[test]
fn the_cli_lists_root_owned_caches_only_when_named() {
    let ids = |o: &CleanOpts| {
        select_providers(o)
            .iter()
            .map(|p| p.id())
            .collect::<Vec<_>>()
    };
    let mut o = opts();
    o.include_review = true;
    assert!(!ids(&o).contains(&"system-simulator-caches"));
    o.category = vec!["system-simulator-caches".into()];
    assert_eq!(ids(&o), ["system-simulator-caches"]);
    let runner = Arc::new(crate::runner::test_support::MockRunner::new());
    let desktop = select_providers_with(&opts(), runner);
    let id = "system-simulator-caches";
    assert!(
        desktop.iter().any(|p| p.id() == id),
        "the app deletes it as administrator"
    );
}

#[test]
fn include_review_adds_review() {
    let mut o = opts();
    o.include_review = true;
    let providers = select_providers(&o);
    let ids: Vec<&str> = providers.iter().map(|p| p.id()).collect();
    assert!(ids.contains(&"user-caches"));
    assert!(ids.contains(&"cargo"));
    assert!(!ids.contains(&"trash"));
}

#[test]
fn include_destructive_adds_trash() {
    let mut o = opts();
    o.include_destructive = true;
    let providers = select_providers(&o);
    let ids: Vec<&str> = providers.iter().map(|p| p.id()).collect();
    assert!(ids.contains(&"trash"));
}

#[test]
fn the_trash_option_adds_only_the_trash() {
    let mut o = opts();
    o.include_review = true;
    o.include_trash = true;
    let providers = select_providers(&o);
    let destructive: Vec<&str> = providers
        .iter()
        .filter(|p| p.risk() == RiskLevel::Destructive)
        .map(|p| p.id())
        .collect();
    assert_eq!(destructive, ["trash"]);
}

#[test]
fn category_overrides_risk_filtering() {
    let mut o = opts();
    o.category = vec!["trash".into()];
    let providers = select_providers(&o);
    let ids: Vec<&str> = providers.iter().map(|p| p.id()).collect();
    assert_eq!(ids, vec!["trash"]);
}

#[test]
fn category_can_pick_review_without_flag() {
    let mut o = opts();
    o.category = vec!["cargo".into()];
    let providers = select_providers(&o);
    let ids: Vec<&str> = providers.iter().map(|p| p.id()).collect();
    assert_eq!(ids, vec!["cargo"]);
}

#[test]
fn running_xcode_skips_xcode_categories_at_discovery() {
    use crate::clean::process::test_support::MockChecker;
    let mut o = opts();
    o.category = vec!["xcode-derived".into(), "xcode-archives".into()];
    let mock = MockChecker::with_running(["Xcode"]);
    let report = cli_discovery_of(&select_providers(&o), &o, &mock, None, None).report;
    // Both Xcode categories must be skipped, not discovered.
    assert!(
        report.groups.iter().all(|g| g.id != "xcode-derived"),
        "xcode-derived should have been skipped"
    );
    assert!(
        report.groups.iter().all(|g| g.id != "xcode-archives"),
        "xcode-archives should have been skipped"
    );
    // And the skip must be reported.
    let skipped_apps: Vec<&str> = report
        .skipped_running
        .iter()
        .map(|(_, app)| app.as_str())
        .collect();
    assert!(skipped_apps.iter().all(|a| *a == "Xcode"));
    assert!(report
        .skipped_running
        .iter()
        .any(|(id, _)| id == "xcode-derived"));
    assert!(report
        .skipped_running
        .iter()
        .any(|(id, _)| id == "xcode-archives"));
}

mod checked {
    use super::super::*;
    use crate::clean::process::test_support::{FailingProbe, MockChecker};
    use crate::clean::providers::{root_as_item, run_tool, top_level_entries};
    use crate::clean::types::{ExecAction, ExecReport};
    use crate::runner::test_support::MockRunner;
    use crate::runner::CommandError;
    use std::path::Path;
    use std::sync::atomic::{AtomicBool, Ordering};

    /// Lists `root`'s children; `fail` makes discovery error instead.
    struct Fixture {
        id: &'static str,
        root: PathBuf,
        fail: bool,
        app: Option<&'static str>,
        cancel: Option<&'static AtomicBool>,
    }

    impl Fixture {
        fn new(id: &'static str, root: &Path) -> Self {
            Self {
                id,
                root: root.to_path_buf(),
                fail: false,
                app: None,
                cancel: None,
            }
        }
    }

    impl CleanProvider for Fixture {
        fn id(&self) -> &'static str {
            self.id
        }
        fn label(&self) -> &'static str {
            self.id
        }
        fn risk(&self) -> RiskLevel {
            RiskLevel::Safe
        }
        fn inclusion_reason(&self) -> String {
            "fixture".into()
        }
        fn requires_app_quit(&self) -> Option<&'static str> {
            self.app
        }
        fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
            if self.fail {
                return Err(crate::engine_error!("fixture failure"));
            }
            if let Some(flag) = self.cancel {
                flag.store(true, Ordering::Release);
            }
            Ok(top_level_entries(
                ctx,
                &self.root,
                self.id,
                self.id,
                RiskLevel::Safe,
            ))
        }
        fn execute(&self, _: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
            unreachable!("discovery tests never execute")
        }
    }

    /// A tool-backed provider, like docker/go.
    struct ToolFixture(MockRunner);

    impl CleanProvider for ToolFixture {
        fn id(&self) -> &'static str {
            "tool"
        }
        fn label(&self) -> &'static str {
            "tool"
        }
        fn risk(&self) -> RiskLevel {
            RiskLevel::Safe
        }
        fn inclusion_reason(&self) -> String {
            "fixture".into()
        }
        fn available(&self) -> bool {
            self.0.which("fake-tool")
        }
        fn required_tool(&self) -> Option<&'static str> {
            Some("fake-tool")
        }
        fn roots_from_tool_output(&self) -> bool {
            true
        }
        fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
            let out = run_tool(&self.0, "fake-tool", &["path"])?;
            Ok(root_as_item(
                ctx,
                Path::new(out.stdout.trim()),
                "tool",
                "tool",
                RiskLevel::Safe,
            ))
        }
        fn execute(&self, _: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
            unreachable!("discovery tests never execute")
        }
    }

    /// Works ahead until `first` has discovered, so it ends only when both
    /// run at the same time; its own `discover` reports what the work saw.
    struct Ahead {
        first: Arc<AtomicBool>,
        saw: Arc<AtomicBool>,
        panics: bool,
    }

    impl CleanProvider for Ahead {
        fn id(&self) -> &'static str {
            "ahead"
        }
        fn label(&self) -> &'static str {
            "ahead"
        }
        fn risk(&self) -> RiskLevel {
            RiskLevel::Safe
        }
        fn inclusion_reason(&self) -> String {
            "fixture".into()
        }
        fn head_start(&self, _: &ScanContext<'_>) -> Option<HeadStart> {
            let (first, saw) = (self.first.clone(), self.saw.clone());
            let panics = self.panics;
            Some(Box::new(move |cancel| {
                assert!(!panics, "the test's panic");
                let give_up = std::time::Instant::now() + std::time::Duration::from_secs(20);
                while std::time::Instant::now() < give_up {
                    if first.load(Ordering::Acquire)
                        || cancel.is_some_and(|flag| flag.load(Ordering::Acquire))
                    {
                        saw.store(true, Ordering::Release);
                        return;
                    }
                    std::thread::yield_now();
                }
            }))
        }
        fn discover(&self, _: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
            Ok(Vec::new())
        }
        fn execute(&self, _: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
            unreachable!("discovery tests never execute")
        }
    }

    /// Marks `done` when it discovers, before the category after it starts.
    struct Marks(Arc<AtomicBool>);

    impl CleanProvider for Marks {
        fn id(&self) -> &'static str {
            "marks"
        }
        fn label(&self) -> &'static str {
            "marks"
        }
        fn risk(&self) -> RiskLevel {
            RiskLevel::Safe
        }
        fn inclusion_reason(&self) -> String {
            "fixture".into()
        }
        fn discover(&self, _: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
            self.0.store(true, Ordering::Release);
            Ok(Vec::new())
        }
        fn execute(&self, _: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
            unreachable!("discovery tests never execute")
        }
    }

    #[test]
    fn a_head_start_runs_beside_the_categories_before_its_own() {
        let (first, saw) = (Arc::<AtomicBool>::default(), Arc::<AtomicBool>::default());
        let providers: Vec<Box<dyn CleanProvider>> = vec![
            Box::new(Marks(first.clone())),
            Box::new(Ahead {
                first,
                saw: saw.clone(),
                panics: false,
            }),
        ];
        let probe = MockChecker::with_running([""; 0]);
        let report = discover_checked(&providers, &ScanContext::new(None, &probe), None);
        assert!(!report.cancelled);
        let ids: Vec<&str> = report.categories.iter().map(|c| c.id.as_str()).collect();
        assert_eq!(ids, ["marks", "ahead"], "the order stays the providers'");
        assert!(saw.load(Ordering::Acquire));
    }

    #[test]
    fn a_panic_ahead_costs_only_the_head_start() {
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Ahead {
            first: Arc::default(),
            saw: Arc::default(),
            panics: true,
        })];
        let report = discover_checked(&providers, &ScanContext::unchecked(), None);
        assert!(!report.cancelled);
        assert_eq!(report.categories.len(), 1);
    }

    /// The scan waits for the work, so the work must hear the cancel flag.
    #[test]
    fn a_cancelled_scan_stops_the_work_started_ahead() {
        static CANCEL: AtomicBool = AtomicBool::new(false);
        let root = fixture_root("cancel-ahead");
        let saw = Arc::<AtomicBool>::default();
        let mut stops = Fixture::new("stops", &root);
        stops.cancel = Some(&CANCEL);
        let providers: Vec<Box<dyn CleanProvider>> = vec![
            Box::new(stops),
            Box::new(Ahead {
                first: Arc::default(),
                saw: saw.clone(),
                panics: false,
            }),
        ];
        let probe = MockChecker::with_running([""; 0]);
        let report = discover_checked(&providers, &ScanContext::new(Some(&CANCEL), &probe), None);
        assert!(report.cancelled);
        assert!(saw.load(Ordering::Acquire), "the flag ended it");
        std::fs::remove_dir_all(&root).unwrap();
    }

    fn fixture_root(label: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "tiny-discover-{label}-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(dir.join("child")).unwrap();
        std::fs::write(dir.join("child/file"), b"12345").unwrap();
        dir
    }

    fn outcome<'a>(report: &'a CheckedDiscovery, id: &str) -> &'a CategoryOutcome {
        &report
            .categories
            .iter()
            .find(|c| c.id == id)
            .unwrap_or_else(|| panic!("{id} missing"))
            .outcome
    }

    #[test]
    fn cli_report_keeps_its_old_shape() {
        let item = |size| CheckedItem {
            item: CleanItem {
                category_id: "a".into(),
                category_label: "a".into(),
                path: PathBuf::from(format!("/x/{size}")),
                size,
                risk: RiskLevel::Safe,
                evidence: Vec::new(),
            },
            unreadable: None,
            size_is_upper_bound: false,
            shared: SharedBlocks::default(),
        };
        let note = Unreadable {
            entries: 1,
            first_error: "denied".into(),
        };
        let category = |id: &str, outcome| CheckedCategory {
            id: id.into(),
            label: id.into(),
            inclusion_reason: String::new(),
            risk: RiskLevel::Safe,
            outcome,
        };
        let checked = CheckedDiscovery {
            categories: vec![
                category(
                    "found",
                    CategoryOutcome::Found {
                        items: vec![item(3), item(4)],
                        unreadable: Vec::new(),
                        roots: Vec::new(),
                        refused: Vec::new(),
                        held: Vec::new(),
                        locked: Vec::new(),
                    },
                ),
                category(
                    "denied-only",
                    CategoryOutcome::Found {
                        items: Vec::new(),
                        unreadable: vec![(PathBuf::from("/m"), note)],
                        roots: Vec::new(),
                        refused: Vec::new(),
                        held: Vec::new(),
                        locked: Vec::new(),
                    },
                ),
                category(
                    "running",
                    CategoryOutcome::AppRunning { app: "Mail".into() },
                ),
                category(
                    "docker",
                    CategoryOutcome::Failed {
                        error: "daemon down".into(),
                    },
                ),
                category(
                    "go",
                    CategoryOutcome::Unavailable {
                        reason: "go was not found".into(),
                    },
                ),
            ],
            cancelled: false,
        };
        let report = legacy_report(checked, &[]);
        assert_eq!(report.groups.len(), 1);
        assert_eq!(report.groups[0].id, "found");
        assert_eq!(report.groups[0].total_size, 7);
        assert_eq!(
            report.skipped_running,
            vec![("running".to_string(), "Mail".to_string())]
        );
    }

    /// `sift clean` compares each path with this right before it goes.
    #[test]
    fn the_cli_report_keeps_what_the_scan_saw_of_each_path() {
        let root = fixture_root("seen");
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Fixture::new("logs", &root))];
        let probe = MockChecker::none();
        let ctx = ScanContext::new(None, &probe);
        let checked = discover_checked(&providers, &ctx, None);
        let report = legacy_report(checked, &providers);
        let group = &report.groups[0];
        assert!(!group.items.is_empty());
        for item in &group.items {
            let now = PathFingerprint::of(&std::fs::symlink_metadata(&item.path).unwrap());
            assert_eq!(group.seen.fingerprints.get(&item.path), Some(&now));
        }
        assert_eq!(group.seen.roots, [root]);
    }

    #[test]
    fn failing_provider_is_isolated_from_healthy_ones() {
        use std::os::unix::fs::MetadataExt;
        let root = fixture_root("isolate");
        let mut failing = Fixture::new("bad", &root);
        failing.fail = true;
        let providers: Vec<Box<dyn CleanProvider>> =
            vec![Box::new(failing), Box::new(Fixture::new("good", &root))];
        let probe = MockChecker::none();
        let ctx = ScanContext::new(None, &probe);
        let report = discover_checked(&providers, &ctx, None);
        assert!(!report.cancelled);
        assert!(
            matches!(outcome(&report, "bad"), CategoryOutcome::Failed { error } if error.contains("fixture failure"))
        );
        match outcome(&report, "good") {
            CategoryOutcome::Found { items, roots, .. } => {
                let file = std::fs::symlink_metadata(root.join("child/file")).unwrap();
                assert_eq!(items.len(), 1);
                assert_eq!(items[0].item.size, file.blocks() * 512);
                assert!(items[0].unreadable.is_none());
                assert_eq!(roots, &vec![root.clone()]);
            }
            other => panic!("unexpected {other:?}"),
        }
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn progress_carries_bytes_found_so_far_counting_each_path_once() {
        use std::os::unix::fs::MetadataExt;
        use std::sync::Mutex;
        let root = fixture_root("found-bytes");
        let missing = std::env::temp_dir().join("tiny-discover-found-bytes-missing");
        let size = std::fs::symlink_metadata(root.join("child/file"))
            .unwrap()
            .blocks()
            * 512;
        // "twin" lists the same path as "first": it adds nothing.
        let providers: Vec<Box<dyn CleanProvider>> = vec![
            Box::new(Fixture::new("first", &root)),
            Box::new(Fixture::new("twin", &root)),
            Box::new(Fixture::new("empty", &missing)),
        ];
        let events = Mutex::new(Vec::new());
        let record = |p: crate::progress::Progress| events.lock().unwrap().push(p);
        let ctx = ScanContext::unchecked();
        discover_checked(&providers, &ctx, Some(&record));
        let seen: Vec<(u64, Option<u64>, Option<String>)> = events
            .into_inner()
            .unwrap()
            .into_iter()
            .map(|p| (p.completed, p.found_bytes, p.category))
            .collect();
        let after_first = (Some(size), Some("first".to_string()));
        assert_eq!(
            seen,
            vec![
                (0, Some(0), None),
                (1, after_first.0, after_first.1.clone()),
                (2, Some(size), Some("twin".into())),
                (3, Some(size), Some("empty".into())),
            ]
        );
        assert!(size > 0);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn every_event_says_where_each_category_stands_in_scan_order() {
        use std::sync::Mutex;
        let root = fixture_root("places");
        let missing = std::env::temp_dir().join("tiny-discover-places-missing");
        let mut broken = Fixture::new("broken", &root);
        broken.fail = true;
        let mut open = Fixture::new("open", &root);
        open.app = Some("Slack");
        // "twin" lists what "first" already counted.
        let providers: Vec<Box<dyn CleanProvider>> = vec![
            Box::new(Fixture::new("first", &root)),
            Box::new(Fixture::new("twin", &root)),
            Box::new(Fixture::new("empty", &missing)),
            Box::new(broken),
            Box::new(open),
        ];
        let events = Mutex::new(Vec::new());
        let record = |p: crate::progress::Progress| events.lock().unwrap().push(p);
        let probe = MockChecker::with_running(["Slack"]);
        let ctx = ScanContext::new(None, &probe);
        discover_checked(&providers, &ctx, Some(&record));
        let events = events.into_inner().unwrap();
        let ids = ["first", "twin", "empty", "broken", "open"];
        for (done, event) in events.iter().enumerate() {
            assert!(event.places.iter().map(|p| p.category.as_str()).eq(ids));
            for (index, place) in event.places.iter().enumerate() {
                assert_eq!(
                    place.found_bytes.is_some(),
                    index < done,
                    "{done} {place:?}"
                );
            }
        }
        let last = events.last().unwrap();
        let sum: u64 = last.places.iter().filter_map(|p| p.found_bytes).sum();
        assert_eq!(Some(sum), last.found_bytes);
        assert!(sum > 0 && last.places[0].found_bytes == Some(sum));
        // Only "empty" may be called empty: "twin" holds counted files, and the others were not read.
        let more: Vec<bool> = last.places.iter().map(|p| p.more).collect();
        assert_eq!(more, [false, true, false, true, true]);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn a_category_left_out_of_the_figure_is_not_called_empty() {
        use std::sync::Mutex;
        let root = fixture_root("places-uncounted");
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Fixture::new("asked", &root))];
        let last = Mutex::new(None);
        let record = |p: crate::progress::Progress| *last.lock().unwrap() = Some(p);
        let ctx = ScanContext::unchecked();
        discover_checked_counting(&providers, &ctx, Some(&record), &|_| false);
        let last = last.into_inner().unwrap().unwrap();
        assert_eq!(last.places[0].found_bytes, Some(0));
        assert!(last.places[0].more);
        assert!(!last.places[0].upper_bound);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn a_category_that_finds_nothing_is_still_reported() {
        let missing = std::env::temp_dir().join("tiny-discover-nothing-here-missing");
        let providers: Vec<Box<dyn CleanProvider>> =
            vec![Box::new(Fixture::new("empty", &missing))];
        let ctx = ScanContext::unchecked();
        let report = discover_checked(&providers, &ctx, None);
        assert!(
            matches!(outcome(&report, "empty"), CategoryOutcome::Found { items, .. } if items.is_empty())
        );
    }

    #[test]
    fn missing_tool_is_reported_unavailable() {
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(ToolFixture(MockRunner::new()))];
        let ctx = ScanContext::unchecked();
        let report = discover_checked(&providers, &ctx, None);
        assert!(
            matches!(outcome(&report, "tool"), CategoryOutcome::Unavailable { reason } if reason.contains("fake-tool"))
        );
    }

    #[test]
    fn a_tool_printing_home_or_a_path_outside_it_is_refused_on_the_desktop_only() {
        let home = fixture_root("tool-home");
        let printed = |path: &Path, desktop: bool| {
            let runner = MockRunner::new().with_which("fake-tool").with_exit(
                "fake-tool",
                &["path"],
                0,
                &format!("{}\n", path.display()),
            );
            let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(ToolFixture(runner))];
            let ctx = ScanContext::unchecked();
            let ctx = if desktop {
                ctx.refusing_protected_paths(home.clone())
            } else {
                ctx
            };
            let report = discover_checked(&providers, &ctx, None);
            match outcome(&report, "tool").clone() {
                CategoryOutcome::Found { items, refused, .. } => (items.len(), refused),
                other => panic!("unexpected {other:?}"),
            }
        };
        let (found, refused) = printed(&home, true);
        assert_eq!((found, refused[0].1.as_str()), (0, "the home folder"));
        // Outside `home` (an ancestor here): refused on the desktop ...
        let (found, refused) = printed(&std::env::temp_dir(), true);
        assert_eq!((found, refused.len()), (0, 1));
        // ... but the CLI lists it exactly as before.
        let (found, refused) = printed(&std::env::temp_dir(), false);
        assert_eq!((found, refused.len()), (1, 0));
        let (found, refused) = printed(&home, false);
        assert_eq!((found, refused.len()), (1, 0));
        let (found, refused) = printed(&home.join("child"), true);
        assert_eq!((found, refused.len()), (1, 0));
        let _ = crate::clean::fs_safe::remove_recursive_safe(&home);
    }

    #[test]
    fn child_command_timeout_fails_the_category() {
        let runner = MockRunner::new().with_which("fake-tool").with_output(
            "fake-tool",
            &["path"],
            Err(CommandError::Timeout {
                bin: "fake-tool".into(),
                timeout_ms: 30_000,
            }),
        );
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(ToolFixture(runner))];
        let ctx = ScanContext::unchecked();
        let report = discover_checked(&providers, &ctx, None);
        assert!(
            matches!(outcome(&report, "tool"), CategoryOutcome::Failed { error } if error.contains("did not finish"))
        );
    }

    /// Offers `/free` and holds what its fixture says.
    struct Holding(Vec<(PathBuf, &'static str)>);

    impl CleanProvider for Holding {
        fn id(&self) -> &'static str {
            "holding"
        }
        fn label(&self) -> &'static str {
            "holding"
        }
        fn risk(&self) -> RiskLevel {
            RiskLevel::Safe
        }
        fn inclusion_reason(&self) -> String {
            "fixture".into()
        }
        fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
            for (path, app) in &self.0 {
                ctx.note_held(path, app);
            }
            Ok(Vec::new())
        }
        fn execute(&self, _: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
            unreachable!("discovery tests never execute")
        }
    }

    #[test]
    fn a_held_folder_has_its_size_and_app_and_is_no_item() {
        let home = tempfile::tempdir().unwrap();
        let full = home.path().join("full");
        let empty = home.path().join("empty");
        std::fs::create_dir_all(&full).unwrap();
        std::fs::create_dir_all(&empty).unwrap();
        std::fs::write(full.join("f"), vec![1u8; 8192]).unwrap();
        // The home itself is protected, held or not.
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Holding(vec![
            (full.clone(), "Google Chrome"),
            (empty, "Slack"),
            (home.path().to_path_buf(), "Arc"),
        ]))];
        let ctx = ScanContext::unchecked()
            .refusing_protected_paths(home.path().to_path_buf())
            .measuring_held(true);
        let report = discover_checked(&providers, &ctx, None);
        match outcome(&report, "holding") {
            CategoryOutcome::Found {
                items,
                held,
                refused,
                unreadable,
                ..
            } => {
                assert!(items.is_empty() && refused.is_empty() && unreadable.is_empty());
                assert_eq!(held.len(), 1);
                assert_eq!(held[0].path, full);
                assert_eq!(held[0].process, "Google Chrome");
                assert!(held[0].size >= 8192);
            }
            other => panic!("unexpected {other:?}"),
        }
    }

    /// Skipped whole while `Code` runs, but names the folder it would offer.
    struct Skipped(PathBuf);

    impl CleanProvider for Skipped {
        fn id(&self) -> &'static str {
            "skipped"
        }
        fn label(&self) -> &'static str {
            "skipped"
        }
        fn risk(&self) -> RiskLevel {
            RiskLevel::Review
        }
        fn inclusion_reason(&self) -> String {
            "fixture".into()
        }
        fn requires_app_quit(&self) -> Option<&'static str> {
            Some("Code")
        }
        fn folders_while_open(&self) -> Vec<PathBuf> {
            vec![self.0.clone()]
        }
        fn discover(&self, _: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
            unreachable!("the app is open")
        }
        fn execute(&self, _: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
            unreachable!("discovery tests never execute")
        }
    }

    #[test]
    fn a_category_skipped_whole_is_measured_only_when_the_scan_asks() {
        let folder = tempfile::tempdir().unwrap();
        std::fs::write(folder.path().join("f"), vec![1u8; 8192]).unwrap();
        let running = MockChecker::with_running(["Code"]);
        let scan = |measures: bool| {
            let providers: Vec<Box<dyn CleanProvider>> =
                vec![Box::new(Skipped(folder.path().to_path_buf()))];
            let ctx = ScanContext::new(None, &running).measuring_held(measures);
            outcome(&discover_checked(&providers, &ctx, None), "skipped").clone()
        };
        match scan(true) {
            CategoryOutcome::Found { items, held, .. } => {
                assert!(items.is_empty());
                assert_eq!(held.len(), 1);
                assert_eq!(held[0].process, "Code");
                assert!(held[0].size >= 8192);
            }
            other => panic!("unexpected {other:?}"),
        }
        assert!(matches!(scan(false), CategoryOutcome::AppRunning { app } if app == "Code"));
    }

    /// Held folders are sized on another thread, so each must land in the
    /// category that held it, past one that holds nothing.
    #[test]
    fn held_sizes_land_in_their_own_category() {
        let home = tempfile::tempdir().unwrap();
        let folder = |name: &str, bytes: usize| {
            let path = home.path().join(name);
            std::fs::create_dir_all(&path).unwrap();
            std::fs::write(path.join("f"), vec![1u8; bytes]).unwrap();
            path
        };
        let (small, large) = (folder("small", 8192), folder("large", 1 << 20));
        let holding = |path: &PathBuf, app| Box::new(Holding(vec![(path.clone(), app)]));
        let providers: Vec<Box<dyn CleanProvider>> = vec![
            holding(&large, "Google Chrome"),
            Box::new(Holding(Vec::new())),
            holding(&small, "Slack"),
        ];
        let ctx = ScanContext::unchecked().measuring_held(true);
        let report = discover_checked(&providers, &ctx, None);
        let held: Vec<&[HeldCache]> = report
            .categories
            .iter()
            .map(|category| match &category.outcome {
                CategoryOutcome::Found { held, .. } => held.as_slice(),
                other => panic!("unexpected {other:?}"),
            })
            .collect();
        assert_eq!(held[0][0].path, large);
        assert!(held[0][0].size >= 1 << 20);
        assert!(held[1].is_empty());
        assert_eq!(held[2][0].path, small);
        assert!((8192..1 << 20).contains(&held[2][0].size));
    }

    /// The categories after a held folder do not wait for its size: only the
    /// end of the scan does, and it says so, never past a finished count.
    #[test]
    fn every_category_is_read_before_the_scan_waits_for_held_sizes() {
        let home = tempfile::tempdir().unwrap();
        let folder = home.path().join("cache");
        std::fs::create_dir_all(&folder).unwrap();
        std::fs::write(folder.join("f"), vec![1u8; 8192]).unwrap();
        let steps = |ctx: &ScanContext<'_>| {
            let providers: Vec<Box<dyn CleanProvider>> = vec![
                Box::new(Holding(vec![(folder.clone(), "Google Chrome")])),
                Box::new(Holding(Vec::new())),
            ];
            let seen = std::sync::Mutex::new(Vec::new());
            let progress = |p: crate::progress::Progress| {
                seen.lock().unwrap().push((p.completed, p.message));
            };
            discover_checked(&providers, ctx, Some(&progress));
            seen.into_inner().unwrap()
        };
        let step = |done: u64, message: &str| (done, message.to_string());
        assert_eq!(
            steps(&ScanContext::unchecked().measuring_held(true)),
            [
                step(0, "holding"),
                step(1, "holding"),
                step(1, MEASURING_HELD),
                step(2, "Discovery complete"),
            ]
        );
        assert_eq!(
            steps(&ScanContext::unchecked()),
            [
                step(0, "holding"),
                step(1, "holding"),
                step(2, "Discovery complete"),
            ]
        );
    }

    /// Without `measure_held` nothing is walked: the folder and its app are
    /// named with no size, and an empty folder is still left out.
    #[test]
    fn an_unmeasured_scan_names_held_folders_without_a_size() {
        let home = tempfile::tempdir().unwrap();
        let full = home.path().join("full");
        let empty = home.path().join("empty");
        std::fs::create_dir_all(&full).unwrap();
        std::fs::create_dir_all(&empty).unwrap();
        std::fs::write(full.join("f"), vec![1u8; 8192]).unwrap();
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Holding(vec![
            (full.clone(), "Google Chrome"),
            (empty, "Slack"),
        ]))];
        let report = discover_checked(&providers, &ScanContext::unchecked(), None);
        match outcome(&report, "holding") {
            CategoryOutcome::Found { held, .. } => assert_eq!(
                held,
                &[HeldCache {
                    path: full,
                    process: "Google Chrome".into(),
                    size: 0,
                }]
            ),
            other => panic!("unexpected {other:?}"),
        }
    }

    /// Gated on two apps through `quit_apps`, like the simulator categories.
    struct TwoApps;

    impl CleanProvider for TwoApps {
        fn id(&self) -> &'static str {
            "two-apps"
        }
        fn label(&self) -> &'static str {
            "two-apps"
        }
        fn risk(&self) -> RiskLevel {
            RiskLevel::Safe
        }
        fn inclusion_reason(&self) -> String {
            "fixture".into()
        }
        fn quit_apps(&self) -> Vec<&'static str> {
            vec!["Xcode", "Simulator"]
        }
        fn discover(&self, _: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
            Ok(Vec::new())
        }
        fn execute(&self, _: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
            unreachable!("discovery tests never execute")
        }
    }

    #[test]
    fn any_running_quit_app_refuses_the_category() {
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(TwoApps)];
        for app in ["Xcode", "Simulator"] {
            let running = MockChecker::with_running([app]);
            let ctx = ScanContext::new(None, &running);
            let report = discover_checked(&providers, &ctx, None);
            assert!(
                matches!(outcome(&report, "two-apps"), CategoryOutcome::AppRunning { app: a } if a == app),
                "{app}"
            );
        }
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        let report = discover_checked(&providers, &ctx, None);
        assert!(matches!(
            outcome(&report, "two-apps"),
            CategoryOutcome::Found { .. }
        ));
        assert_eq!(
            TwoApps.item_apps(Path::new("/x")),
            vec!["Xcode", "Simulator"]
        );
    }

    #[test]
    fn failed_running_app_probe_refuses_the_category() {
        let root = fixture_root("probe");
        let mut gated = Fixture::new("gated", &root);
        gated.app = Some("Xcode");
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(gated)];
        let ctx = ScanContext::new(None, &FailingProbe);
        let report = discover_checked(&providers, &ctx, None);
        assert!(
            matches!(outcome(&report, "gated"), CategoryOutcome::Unavailable { reason } if reason.contains("Xcode"))
        );
        // `sift clean` stops before anything is removed.
        let cli = cli_discovery_of(&providers, &super::opts(), &FailingProbe, None, None);
        assert!(cli.failed && cli.report.groups.is_empty());
        assert!(cli.diagnostics[0].contains("running-app check for Xcode failed"));
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn an_upper_bound_size_is_attached_to_its_item() {
        let item = |path: &str| CleanItem {
            category_id: "a".into(),
            category_label: "a".into(),
            path: PathBuf::from(path),
            size: 1,
            risk: RiskLevel::Safe,
            evidence: Vec::new(),
        };
        let mut findings = crate::clean::scan_context::ScanFindings::default();
        findings.size_upper_bound.insert(PathBuf::from("/x/hfs"));
        let outcome = found(
            vec![item("/x/hfs"), item("/x/apfs")],
            findings,
            Vec::new(),
            |_| None,
        );
        let providers: Vec<Box<dyn CleanProvider>> =
            vec![Box::new(Fixture::new("a", Path::new("/x")))];
        let mut so_far = FoundSoFar::new(&providers);
        so_far.add(0, &outcome, true, false, false);
        assert!(so_far.places[0].upper_bound && !so_far.places[0].more);
        match outcome {
            CategoryOutcome::Found { items, .. } => {
                let flags: Vec<bool> = items.iter().map(|i| i.size_is_upper_bound).collect();
                assert_eq!(flags, vec![true, false]);
            }
            other => panic!("unexpected {other:?}"),
        }
    }

    #[test]
    fn denied_reads_are_attached_to_the_item() {
        use std::os::unix::fs::PermissionsExt;
        let root = fixture_root("denied");
        let locked = root.join("child/locked");
        std::fs::create_dir(&locked).unwrap();
        std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o000)).unwrap();
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Fixture::new("d", &root))];
        let ctx = ScanContext::unchecked();
        let report = discover_checked(&providers, &ctx, None);
        std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o755)).unwrap();
        match outcome(&report, "d") {
            CategoryOutcome::Found { items, .. } => {
                assert_eq!(items[0].unreadable.as_ref().map(|u| u.entries), Some(1));
            }
            other => panic!("unexpected {other:?}"),
        }
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn cancellation_inside_a_provider_discards_its_partial_result() {
        static FLAG: AtomicBool = AtomicBool::new(false);
        let root = fixture_root("cancel");
        let mut cancelling = Fixture::new("first", &root);
        cancelling.cancel = Some(&FLAG);
        let providers: Vec<Box<dyn CleanProvider>> = vec![
            Box::new(cancelling),
            Box::new(Fixture::new("second", &root)),
        ];
        let probe = MockChecker::none();
        let ctx = ScanContext::new(Some(&FLAG), &probe);
        let report = discover_checked(&providers, &ctx, None);
        assert!(report.cancelled);
        assert!(report.categories.is_empty());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }
}

#[test]
fn cli_keeps_failed_unavailable_and_running_statuses_outside_legacy_json() {
    let category = |outcome| CheckedCategory {
        id: "fixture".into(),
        label: "Fixture".into(),
        inclusion_reason: String::new(),
        risk: RiskLevel::Safe,
        outcome,
    };
    for outcome in [
        CategoryOutcome::Failed {
            error: "fixture failure".into(),
        },
        CategoryOutcome::Unavailable {
            reason: "probe failed".into(),
        },
        CategoryOutcome::AppRunning {
            app: "FixtureApp".into(),
        },
    ] {
        let mut options = opts();
        options.category = vec!["fixture".into()];
        let result = cli_discovery(
            CheckedDiscovery {
                categories: vec![category(outcome)],
                cancelled: false,
            },
            &options,
            &[],
        );
        assert!(result.failed);
        assert_eq!(result.diagnostics.len(), 1);
        let json = serde_json::to_value(result.report).unwrap();
        assert!(json.get("groups").is_some());
        assert!(json.get("skippedRunning").is_some());
        assert!(json.get("diagnostics").is_none());
    }
}

#[test]
fn cli_adapter_refuses_both_category_and_candidate_unreadable_results() {
    let unreadable = || Unreadable {
        entries: 1,
        first_error: "fixture permission denied".into(),
    };
    for candidate_partial in [false, true] {
        let outcome = CategoryOutcome::Found {
            items: if candidate_partial {
                vec![CheckedItem {
                    item: CleanItem {
                        category_id: "fixture".into(),
                        category_label: "Fixture".into(),
                        path: "/fixture/candidate".into(),
                        size: 5,
                        risk: RiskLevel::Safe,
                        evidence: Vec::new(),
                    },
                    unreadable: Some(unreadable()),
                    size_is_upper_bound: false,
                    shared: SharedBlocks::default(),
                }]
            } else {
                Vec::new()
            },
            unreadable: if candidate_partial {
                Vec::new()
            } else {
                vec![(PathBuf::from("/fixture/unreadable"), unreadable())]
            },
            roots: vec![PathBuf::from("/fixture")],
            refused: Vec::new(),
            held: Vec::new(),
            locked: Vec::new(),
        };
        let result = cli_discovery(
            CheckedDiscovery {
                categories: vec![CheckedCategory {
                    id: "fixture".into(),
                    label: "Fixture".into(),
                    inclusion_reason: String::new(),
                    risk: RiskLevel::Safe,
                    outcome,
                }],
                cancelled: false,
            },
            &opts(),
            &[],
        );
        assert!(
            result.failed,
            "partial candidate={candidate_partial} must refuse cleanup"
        );
        assert!(result
            .diagnostics
            .iter()
            .any(|message| message.contains("fixture")
                && message.contains("could not be fully read")));
        if candidate_partial {
            assert_eq!(
                result.report.groups[0].items[0].size, 5,
                "retain the measured lower bound rather than invent zero"
            );
        }
    }
}
