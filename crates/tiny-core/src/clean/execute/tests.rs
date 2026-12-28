use super::*;
use crate::clean::open_files::NoOpenFiles;
use crate::clean::process::test_support::{FailingProbe, MockChecker};
use crate::clean::protection::RuleScope;
use crate::clean::types::RiskLevel;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;

mod paths;

/// A protection store in a temporary folder of its own.
pub(super) struct TestStore {
    _dir: tempfile::TempDir,
    pub store: ProtectionStore,
}

impl TestStore {
    pub fn empty() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let root = std::fs::canonicalize(dir.path()).unwrap();
        Self {
            store: ProtectionStore::at(root.join("clean-protection")),
            _dir: dir,
        }
    }

    /// Saves a rule, as the app does.
    pub fn keep(&self, path: &Path, scope: RuleScope) {
        let mut lease = self.store.lease().unwrap();
        let revision = lease.snapshot().revision;
        lease.add(revision, path, scope).unwrap();
    }
}

/// Fails the test when a run reaches the Trash or a deletion.
pub(super) struct NoPaths;

impl Trash for NoPaths {
    fn move_to_trash(
        &self,
        path: &Path,
    ) -> std::result::Result<(), crate::clean::finder_trash::TrashError> {
        panic!("{} was moved", path.display());
    }
}

impl Delete for NoPaths {
    fn delete(&self, path: &Path) -> std::io::Result<()> {
        panic!("{} was deleted", path.display());
    }
}

/// Routes that reach no path, for categories a tool cleans.
pub(super) fn tool_routes<'a>(
    providers: &'a [Box<dyn CleanProvider>],
    probe: &'a dyn AppProbe,
) -> Routes<'a> {
    Routes {
        providers,
        home: Path::new("/"),
        probe,
        open_files: &NoOpenFiles,
        trash: &NoPaths,
        delete: &NoPaths,
    }
}

fn execute_with_providers(
    groups: &[&CategoryGroup],
    action: CleanAction,
    excluded_paths: &HashSet<PathBuf>,
    store: &TestStore,
    providers: &[Box<dyn CleanProvider>],
    probe: &dyn AppProbe,
) -> Result<ExecReport> {
    let routes = tool_routes(providers, probe);
    execute_observed_in(
        &store.store,
        groups,
        action,
        excluded_paths,
        &routes,
        &mut |_| ControlFlow::Continue(()),
    )
    .map(|run| run.report)
}

/// A category a tool cleans: its items reach `execute` as one batch.
struct CountingProvider {
    id: &'static str,
    calls: Arc<AtomicUsize>,
    last_len: Arc<AtomicUsize>,
}
impl CleanProvider for CountingProvider {
    fn id(&self) -> &'static str {
        self.id
    }
    fn label(&self) -> &'static str {
        "test"
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Safe
    }
    fn inclusion_reason(&self) -> String {
        "fixture".into()
    }
    fn discover(
        &self,
        _ctx: &crate::clean::scan_context::ScanContext<'_>,
    ) -> Result<Vec<CleanItem>> {
        Ok(Vec::new())
    }
    fn check_item(&self, path: &std::path::Path) -> std::result::Result<(), String> {
        if path.ends_with("denied") {
            Err("provider refused fixture".into())
        } else {
            Ok(())
        }
    }
    fn execute(&self, items: &[CleanItem], _action: ExecAction) -> Result<ExecReport> {
        self.calls.fetch_add(1, Ordering::SeqCst);
        self.last_len.store(items.len(), Ordering::SeqCst);
        Ok(ExecReport {
            removed_paths: items
                .iter()
                .filter(|i| !i.path.ends_with("failure"))
                .map(|i| i.path.clone())
                .collect(),
            failed: items
                .iter()
                .filter(|i| i.path.ends_with("failure"))
                .map(|i| (i.path.clone(), "fixture mutation failed".into()))
                .collect(),
            ..ExecReport::default()
        })
    }
}

fn item(path: &str, cat: &str) -> CleanItem {
    CleanItem {
        category_id: cat.into(),
        category_label: cat.into(),
        path: PathBuf::from(path),
        size: 0,
        risk: RiskLevel::Safe,
        evidence: Vec::new(),
    }
}

fn group_with(items: Vec<CleanItem>, id: &str) -> CategoryGroup {
    CategoryGroup {
        id: id.into(),
        label: id.into(),
        risk: RiskLevel::Safe,
        total_size: 0,
        seen: SeenAtScan::default(),
        items,
    }
}

#[test]
fn drill_down_filter_removes_empty_categories() {
    let calls = Arc::new(AtomicUsize::new(0));
    let last_len = Arc::new(AtomicUsize::new(0));
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(CountingProvider {
        id: "user-logs",
        calls: calls.clone(),
        last_len: last_len.clone(),
    })];
    let g = group_with(
        vec![item("/a", "user-logs"), item("/b", "user-logs")],
        "user-logs",
    );
    let groups = vec![&g];
    let mut excluded = HashSet::new();
    excluded.insert(PathBuf::from("/a"));
    excluded.insert(PathBuf::from("/b"));
    let report = execute_with_providers(
        &groups,
        CleanAction::Trash,
        &excluded,
        &TestStore::empty(),
        &providers,
        &MockChecker::none(),
    )
    .unwrap();
    assert_eq!(report.removed_paths.len(), 0);
    assert_eq!(
        calls.load(Ordering::SeqCst),
        0,
        "provider must NOT be called when filtered set is empty"
    );
}

#[test]
fn execute_filters_only_excluded_items() {
    let calls = Arc::new(AtomicUsize::new(0));
    let last_len = Arc::new(AtomicUsize::new(0));
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(CountingProvider {
        id: "user-logs",
        calls: calls.clone(),
        last_len: last_len.clone(),
    })];
    let g = group_with(
        vec![
            item("/a", "user-logs"),
            item("/b", "user-logs"),
            item("/c", "user-logs"),
        ],
        "user-logs",
    );
    let groups = vec![&g];
    let mut excluded = HashSet::new();
    excluded.insert(PathBuf::from("/b"));
    let _ = execute_with_providers(
        &groups,
        CleanAction::Trash,
        &excluded,
        &TestStore::empty(),
        &providers,
        &MockChecker::none(),
    )
    .unwrap();
    assert_eq!(calls.load(Ordering::SeqCst), 1);
    assert_eq!(
        last_len.load(Ordering::SeqCst),
        2,
        "filtered should pass 2 items, not 3"
    );
}

#[test]
fn always_keep_rules_hold_items_before_any_provider_runs() {
    let dir = tempfile::tempdir().unwrap();
    let root = std::fs::canonicalize(dir.path()).unwrap();
    let (kept, free) = (root.join("kept"), root.join("free"));
    std::fs::write(&kept, b"k").unwrap();
    std::fs::write(&free, b"f").unwrap();
    let store = TestStore::empty();
    store.keep(&kept, RuleScope::File);
    let calls = Arc::new(AtomicUsize::new(0));
    let last_len = Arc::new(AtomicUsize::new(0));
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(CountingProvider {
        id: "user-logs",
        calls: calls.clone(),
        last_len: last_len.clone(),
    })];
    let group = group_with(
        vec![
            item(kept.to_str().unwrap(), "user-logs"),
            item(free.to_str().unwrap(), "user-logs"),
        ],
        "user-logs",
    );
    let report = execute_with_providers(
        &[&group],
        CleanAction::HardDelete,
        &HashSet::new(),
        &store,
        &providers,
        &MockChecker::none(),
    )
    .unwrap();
    assert_eq!(
        calls.load(Ordering::SeqCst),
        1,
        "only the free item reaches the provider"
    );
    assert_eq!(last_len.load(Ordering::SeqCst), 1);
    assert!(report
        .failed
        .iter()
        .any(|(path, reason)| path == &kept && reason.contains("Always keep")));
}

#[test]
fn excluded_descendant_blocks_ancestor_for_both_actions() {
    for action in [CleanAction::Trash, CleanAction::HardDelete] {
        let calls = Arc::new(AtomicUsize::new(0));
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(CountingProvider {
            id: "user-logs",
            calls: calls.clone(),
            last_len: Arc::new(AtomicUsize::new(0)),
        })];
        let parent = group_with(vec![item("/logs/JetBrains", "user-logs")], "user-logs");
        let child = group_with(
            vec![item("/logs/JetBrains/Product", "jetbrains")],
            "jetbrains",
        );
        let excluded = HashSet::from([PathBuf::from("/logs/JetBrains/Product")]);
        let report = execute_with_providers(
            &[&parent, &child],
            action,
            &excluded,
            &TestStore::empty(),
            &providers,
            &MockChecker::none(),
        )
        .unwrap();
        assert_eq!(
            calls.load(Ordering::SeqCst),
            0,
            "excluded child must block its selected ancestor"
        );
        assert_eq!(
            report.failed.len(),
            1,
            "explain why the selected parent was kept"
        );
        assert_eq!(report.failed[0].0, PathBuf::from("/logs/JetBrains"));
    }
}

#[test]
fn exclusions_keep_nested_items_but_not_similar_sibling_names() {
    let calls = Arc::new(AtomicUsize::new(0));
    let last_len = Arc::new(AtomicUsize::new(0));
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(CountingProvider {
        id: "user-logs",
        calls: calls.clone(),
        last_len: last_len.clone(),
    })];
    let directory = tempfile::tempdir().unwrap();
    let root = std::fs::canonicalize(directory.path()).unwrap();
    let sibling = root.join("keeper");
    let child = root.join("keep/child");
    let group = group_with(
        vec![
            item(child.to_str().unwrap(), "user-logs"),
            item(sibling.to_str().unwrap(), "user-logs"),
        ],
        "user-logs",
    );
    let excluded = HashSet::from([root.join("keep")]);
    let report = execute_with_providers(
        &[&group],
        CleanAction::Trash,
        &excluded,
        &TestStore::empty(),
        &providers,
        &MockChecker::none(),
    )
    .unwrap();
    assert_eq!(calls.load(Ordering::SeqCst), 1);
    assert_eq!(
        last_len.load(Ordering::SeqCst),
        1,
        "only the unrelated sibling reaches the provider"
    );
    assert_eq!(report.failed[0].0, child);
}

#[test]
fn a_running_app_or_a_failed_probe_keeps_a_tool_from_running() {
    struct Gated(CountingProvider);
    impl CleanProvider for Gated {
        fn id(&self) -> &'static str {
            self.0.id()
        }
        fn label(&self) -> &'static str {
            "test"
        }
        fn risk(&self) -> RiskLevel {
            RiskLevel::Safe
        }
        fn inclusion_reason(&self) -> String {
            "fixture".into()
        }
        fn requires_app_quit(&self) -> Option<&'static str> {
            Some("uv")
        }
        fn discover(
            &self,
            _: &crate::clean::scan_context::ScanContext<'_>,
        ) -> Result<Vec<CleanItem>> {
            Ok(Vec::new())
        }
        fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
            self.0.execute(items, action)
        }
    }
    let running = MockChecker::with_running(["uv"]);
    for probe in [&running as &dyn AppProbe, &FailingProbe] {
        let calls = Arc::new(AtomicUsize::new(0));
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Gated(CountingProvider {
            id: "uv",
            calls: calls.clone(),
            last_len: Arc::new(AtomicUsize::new(0)),
        }))];
        let group = group_with(vec![item("/cache", "uv")], "uv");
        let report = execute_with_providers(
            &[&group],
            CleanAction::Trash,
            &HashSet::new(),
            &TestStore::empty(),
            &providers,
            probe,
        )
        .unwrap();
        assert_eq!(calls.load(Ordering::SeqCst), 0);
        assert_eq!(report.failed.len(), 1);
    }
}

#[test]
fn hard_delete_maps_to_empty_trash_for_trash_provider() {
    assert_eq!(
        map_action(CleanAction::HardDelete, "trash").unwrap(),
        ExecAction::EmptyTrash
    );
}

/// A category that needs administrator rights; counts `execute` calls.
struct AdminProvider {
    calls: Arc<AtomicUsize>,
}
impl CleanProvider for AdminProvider {
    fn id(&self) -> &'static str {
        "system-simulator-caches"
    }
    fn label(&self) -> &'static str {
        "test"
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Safe
    }
    fn inclusion_reason(&self) -> String {
        "fixture".into()
    }
    fn discover(
        &self,
        _ctx: &crate::clean::scan_context::ScanContext<'_>,
    ) -> Result<Vec<CleanItem>> {
        Ok(Vec::new())
    }
    fn needs_admin(&self) -> bool {
        true
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn execute(&self, items: &[CleanItem], _action: ExecAction) -> Result<ExecReport> {
        self.calls.fetch_add(1, Ordering::SeqCst);
        Ok(ExecReport {
            removed_paths: items.iter().map(|i| i.path.clone()).collect(),
            ..ExecReport::default()
        })
    }
}

#[test]
fn the_cli_refuses_categories_that_need_admin_before_the_provider_runs() {
    let calls = Arc::new(AtomicUsize::new(0));
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(AdminProvider {
        calls: calls.clone(),
    })];
    let paths = ["/Library/Developer/CoreSimulator/Caches/tiny-test-missing"];
    let group = group_with(
        paths.map(|p| item(p, "system-simulator-caches")).to_vec(),
        "system-simulator-caches",
    );
    for action in [CleanAction::Trash, CleanAction::HardDelete] {
        let report = execute_with_providers(
            &[&group],
            action,
            &HashSet::new(),
            &TestStore::empty(),
            &providers,
            &FailingProbe,
        )
        .unwrap();
        assert!(report.removed_paths.is_empty());
        assert_eq!(
            report.failed,
            vec![(
                PathBuf::from(paths[0]),
                format!("kept: {}", crate::clean::providers::NEEDS_ADMIN)
            )]
        );
    }
    assert_eq!(calls.load(Ordering::SeqCst), 0);
}

/// Every registered category except `trash`, whose hard delete empties
/// the real Trash whatever the paths. The paths do not exist, so nothing
/// on disk could change even if a check were missing.
#[test]
fn no_cli_execute_path_accepts_a_path_inside_system() {
    use crate::clean::providers::{all_providers_with, known_category_ids};
    use crate::runner::test_support::MockRunner;
    let runner: Arc<dyn crate::runner::CommandRunner> = Arc::new(MockRunner::new());
    let providers = all_providers_with(&CleanOpts::default(), runner);
    let paths = [
        "/System/Library/AssetsV2/tiny-test-missing/x.dmg",
        "/system/library/assetsv2/tiny-test-missing/x.dmg",
        "/System/Volumes/Data/System/Library/AssetsV2/tiny-test-missing/x.dmg",
        "/Library/Developer/CoreSimulator/Caches/../../../../System/tiny-test-missing",
    ];
    let groups: Vec<CategoryGroup> = known_category_ids()
        .iter()
        .filter(|id| **id != TRASH_ID)
        .map(|id| group_with(paths.map(|p| item(p, id)).to_vec(), id))
        .collect();
    let refs: Vec<&CategoryGroup> = groups.iter().collect();
    let report = execute_with_providers(
        &refs,
        CleanAction::HardDelete,
        &HashSet::new(),
        &TestStore::empty(),
        &providers,
        &MockChecker::none(),
    )
    .unwrap();
    assert!(
        report.removed_paths.is_empty(),
        "{:?}",
        report.removed_paths
    );
    assert!(report.removal_requested.is_empty());
    assert_eq!(report.failed.len(), groups.len() * paths.len());
}

#[test]
fn hard_delete_maps_to_hard_delete_for_others() {
    assert_eq!(
        map_action(CleanAction::HardDelete, "user-logs").unwrap(),
        ExecAction::HardDelete
    );
    assert_eq!(
        map_action(CleanAction::HardDelete, "cargo").unwrap(),
        ExecAction::HardDelete
    );
}

#[test]
fn trash_action_rejected_for_trash_provider() {
    assert!(map_action(CleanAction::Trash, "trash").is_err());
}

#[test]
fn trash_action_passes_for_others() {
    assert_eq!(
        map_action(CleanAction::Trash, "user-logs").unwrap(),
        ExecAction::Trash
    );
}

#[test]
fn symlinked_ancestor_never_reaches_the_provider_in_either_mode() {
    let directory = tempfile::tempdir().unwrap();
    let root = std::fs::canonicalize(directory.path()).unwrap();
    std::fs::create_dir(root.join("real")).unwrap();
    std::os::unix::fs::symlink(root.join("real"), root.join("link")).unwrap();
    for action in [CleanAction::Trash, CleanAction::HardDelete] {
        let calls = Arc::new(AtomicUsize::new(0));
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(CountingProvider {
            id: "user-logs",
            calls: calls.clone(),
            last_len: Arc::new(AtomicUsize::new(0)),
        })];
        let group = group_with(
            vec![item(root.join("link/file").to_str().unwrap(), "user-logs")],
            "user-logs",
        );
        let report = execute_with_providers(
            &[&group],
            action,
            &HashSet::new(),
            &TestStore::empty(),
            &providers,
            &MockChecker::none(),
        )
        .unwrap();
        assert_eq!(calls.load(Ordering::SeqCst), 0);
        assert_eq!(report.failed.len(), 1);
    }
}

#[test]
fn relative_files_cannot_impersonate_a_tool_identifier() {
    let calls = Arc::new(AtomicUsize::new(0));
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(CountingProvider {
        id: "user-logs",
        calls: calls.clone(),
        last_len: Arc::new(AtomicUsize::new(0)),
    })];
    let group = group_with(vec![item("relative/file", "user-logs")], "user-logs");
    let report = execute_with_providers(
        &[&group],
        CleanAction::Trash,
        &HashSet::new(),
        &TestStore::empty(),
        &providers,
        &MockChecker::none(),
    )
    .unwrap();
    assert!(report.removed_paths.is_empty());
    assert_eq!(calls.load(Ordering::SeqCst), 0);
}

#[test]
fn provider_owned_tool_ids_pass_policy_without_becoming_filesystem_paths() {
    use crate::clean::providers::docker::Docker;
    use crate::runner::test_support::MockRunner;
    let context = crate::docker::CONTEXT_ARGS;
    let runner = Arc::new(
        MockRunner::new()
            .with_exit("docker", context, 0, "default unix:///var/run/docker.sock")
            .with_response("docker", &["image", "prune", "-af"], true, ""),
    );
    let providers: Vec<Box<dyn CleanProvider>> =
        vec![Box::new(Docker::with_runner(runner.clone()))];
    let group = group_with(vec![item("<docker:images>", "docker")], "docker");
    let report = execute_with_providers(
        &[&group],
        CleanAction::Trash,
        &HashSet::new(),
        &TestStore::empty(),
        &providers,
        &MockChecker::none(),
    )
    .unwrap();
    assert_eq!(report.removed_paths, [PathBuf::from("<docker:images>")]);
    assert_eq!(
        *runner.run_calls.lock().unwrap(),
        ["docker image prune -af"]
    );
}
