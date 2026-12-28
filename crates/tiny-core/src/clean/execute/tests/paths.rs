//! `sift clean` on real paths: each is checked against what the scan saw
//! right before it goes, by the app's own executor.

use std::fs;
use std::sync::Mutex;

use super::*;
use crate::clean::finder_trash::TrashError;
use crate::clean::fs_safe::{FileIdentity, TreeRemoval};
use crate::clean::open_files::HeldPaths;
use crate::clean::scan_context::ScanContext;

const BOTH: [CleanAction; 2] = [CleanAction::Trash, CleanAction::HardDelete];

/// A category of paths. Its `execute` must never run.
struct Paths {
    id: &'static str,
    app: Option<&'static str>,
    /// `check_item` refuses paths ending in it.
    guard: Option<&'static str>,
    refuses_hard: bool,
    empties_trash: bool,
}

fn paths(id: &'static str) -> Paths {
    Paths {
        id,
        app: None,
        guard: None,
        refuses_hard: false,
        empties_trash: false,
    }
}

impl CleanProvider for Paths {
    fn id(&self) -> &'static str {
        self.id
    }
    fn label(&self) -> &'static str {
        self.id
    }
    fn risk(&self) -> RiskLevel {
        match self.empties_trash {
            true => RiskLevel::Destructive,
            false => RiskLevel::Safe,
        }
    }
    fn inclusion_reason(&self) -> String {
        "fixture".into()
    }
    fn requires_app_quit(&self) -> Option<&'static str> {
        self.app
    }
    fn discover(&self, _: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(Vec::new())
    }
    fn desktop_trash_paths(&self) -> bool {
        !self.empties_trash
    }
    fn desktop_empties_trash(&self) -> bool {
        self.empties_trash
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        match self.guard {
            Some(name) if path.ends_with(name) => Err(format!("{name} is guarded")),
            _ => Ok(()),
        }
    }
    fn hard_delete_refusal(&self, _: &CleanItem) -> Option<&'static str> {
        self.refuses_hard.then_some("only the Trash gives it back")
    }
    fn execute(&self, _: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
        panic!(
            "{}: a path must only go through the checked executor",
            self.id
        );
    }
}

/// Moves into a folder of the test's own and really deletes in the fixture.
struct Sinks {
    trash: PathBuf,
    log: Mutex<Vec<String>>,
    deny: bool,
    /// Emptying the Trash times out.
    empty_fails: bool,
    /// A Hard delete leaves entries of this name.
    stuck: Option<&'static str>,
    /// Runs after each move.
    after: Option<Box<dyn Fn() + Send + Sync>>,
}

impl Sinks {
    fn note(&self, what: &str, path: &Path) {
        let name = path.file_name().unwrap().to_string_lossy();
        self.log.lock().unwrap().push(format!("{what} {name}"));
    }
    fn log(&self) -> Vec<String> {
        self.log.lock().unwrap().clone()
    }
}

impl Trash for Sinks {
    fn move_to_trash(&self, path: &Path) -> std::result::Result<(), TrashError> {
        if self.deny {
            return Err(TrashError::AutomationDenied("denied".into()));
        }
        self.note("move", path);
        fs::rename(path, self.trash.join(path.file_name().unwrap())).unwrap();
        if let Some(after) = &self.after {
            after();
        }
        Ok(())
    }
    fn empty_trash(&self) -> std::result::Result<(), TrashError> {
        self.log.lock().unwrap().push("empty".into());
        if self.empty_fails {
            return Err(TrashError::Failed("timed out (-1712)".into()));
        }
        Ok(())
    }
}

impl Delete for Sinks {
    fn delete(&self, path: &Path) -> std::io::Result<()> {
        self.note("delete", path);
        SafeDelete.delete(path)
    }

    fn delete_each(&self, path: &Path, identity: Option<FileIdentity>) -> TreeRemoval {
        let Some(stuck) = self
            .stuck
            .map(|name| path.join(name))
            .filter(|p| p.exists())
        else {
            self.note("delete", path);
            return SafeDelete.delete_each(path, identity);
        };
        let mut done = TreeRemoval::failed_at(&stuck, std::io::Error::other("it is locked"));
        for entry in fs::read_dir(path).unwrap().map(|e| e.unwrap().path()) {
            if entry != stuck {
                let went = SafeDelete.delete_each(&entry, None);
                done.removed_entries += went.removed_entries;
                done.freed += went.freed;
            }
        }
        done
    }
}

/// A home with a `caches` folder the scan listed.
struct Home {
    _dir: tempfile::TempDir,
    root: PathBuf,
    caches: PathBuf,
    sinks: Sinks,
    store: TestStore,
}

impl Home {
    /// `folders` each hold one file, `old.txt`.
    fn with(folders: &[&str]) -> Self {
        let dir = tempfile::tempdir().unwrap();
        // Fixtures use physical paths, not macOS's /var alias.
        let root = fs::canonicalize(dir.path()).unwrap();
        let (caches, trash) = (root.join("caches"), root.join("trash"));
        fs::create_dir(&trash).unwrap();
        for folder in folders {
            fs::create_dir_all(caches.join(folder)).unwrap();
            fs::write(caches.join(folder).join("old.txt"), b"old").unwrap();
        }
        Self {
            _dir: dir,
            root,
            caches,
            sinks: Sinks {
                trash,
                log: Mutex::default(),
                deny: false,
                empty_fails: false,
                stuck: None,
                after: None,
            },
            store: TestStore::empty(),
        }
    }

    /// What a scan finds: `names` under `caches`, as they are now.
    fn scan(&self, id: &str, names: &[&str]) -> CategoryGroup {
        let items: Vec<CleanItem> = names
            .iter()
            .map(|name| item(self.caches.join(name).to_str().unwrap(), id))
            .collect();
        let seen = SeenAtScan::of(&items, vec![self.caches.clone()], false);
        CategoryGroup {
            seen,
            ..group_with(items, id)
        }
    }

    fn run_holding(
        &self,
        groups: &[&CategoryGroup],
        action: CleanAction,
        providers: Vec<Paths>,
        probe: &dyn AppProbe,
        open_files: &dyn OpenFiles,
    ) -> ExecReport {
        let providers: Vec<Box<dyn CleanProvider>> = providers
            .into_iter()
            .map(|p| Box::new(p) as Box<dyn CleanProvider>)
            .collect();
        let routes = Routes {
            providers: &providers,
            home: &self.root,
            probe,
            open_files,
            trash: &self.sinks,
            delete: &self.sinks,
        };
        let go_on = &mut |_: &GroupOutcome| ControlFlow::Continue(());
        execute_observed_in(
            &self.store.store,
            groups,
            action,
            &HashSet::new(),
            &routes,
            go_on,
        )
        .unwrap()
        .report
    }

    fn run(
        &self,
        groups: &[&CategoryGroup],
        action: CleanAction,
        providers: Vec<Paths>,
    ) -> ExecReport {
        let probe = MockChecker::none();
        self.run_holding(groups, action, providers, &probe, &NoOpenFiles)
    }

    fn kept(&self, name: &str, reason: &str) -> Vec<(PathBuf, String)> {
        vec![(self.caches.join(name), reason.into())]
    }
}

#[test]
fn a_folder_put_in_place_of_the_scanned_one_is_kept() {
    for action in BOTH {
        let home = Home::with(&["a", "b"]);
        let group = home.scan("user-logs", &["a", "b"]);
        // Still there under another name, so the new folder cannot reuse its inode.
        fs::rename(home.caches.join("a"), home.root.join("was-a")).unwrap();
        fs::create_dir(home.caches.join("a")).unwrap();
        fs::write(home.caches.join("a/mine.txt"), b"mine").unwrap();

        let report = home.run(&[&group], action, vec![paths("user-logs")]);

        assert_eq!(report.removed_paths, [home.caches.join("b")], "{action:?}");
        assert_eq!(
            report.failed,
            home.kept("a", "kept: it changed since the scan")
        );
        assert_eq!(fs::read(home.caches.join("a/mine.txt")).unwrap(), b"mine");
    }
}

#[test]
fn a_file_edited_since_the_scan_is_kept() {
    for action in BOTH {
        let home = Home::with(&["a"]);
        let group = home.scan("user-logs", &["a/old.txt"]);
        fs::write(home.caches.join("a/old.txt"), b"longer than before").unwrap();
        let report = home.run(&[&group], action, vec![paths("user-logs")]);
        assert!(report.removed_paths.is_empty());
        assert_eq!(report.failed.len(), 1);
        assert!(home.sinks.log().is_empty());
    }
}

#[test]
fn an_unchanged_path_goes_the_way_the_action_says() {
    for (action, went) in [
        (CleanAction::Trash, "move a"),
        (CleanAction::HardDelete, "delete a"),
    ] {
        let home = Home::with(&["a"]);
        let group = home.scan("downloads-old", &["a"]);
        let report = home.run(&[&group], action, vec![paths("downloads-old")]);
        assert_eq!(report.removed_paths, [home.caches.join("a")]);
        assert!(report.failed.is_empty());
        assert_eq!(home.sinks.log(), [went]);
        assert!(!home.caches.join("a").exists());
    }
}

#[test]
fn a_group_without_what_the_scan_saw_removes_nothing() {
    for action in BOTH {
        let home = Home::with(&["a"]);
        let group = CategoryGroup {
            seen: SeenAtScan::default(),
            ..home.scan("user-logs", &["a"])
        };
        let report = home.run(&[&group], action, vec![paths("user-logs")]);
        assert_eq!(report.failed.len(), 1);
        assert!(home.caches.join("a/old.txt").exists());
    }
}

#[test]
fn a_path_a_process_holds_is_kept() {
    for action in BOTH {
        let home = Home::with(&["a", "b"]);
        let group = home.scan("user-logs", &["a", "b"]);
        let held = HeldPaths::new([(home.caches.join("a/old.txt"), "tail".to_string())]);
        let report = home.run_holding(
            &[&group],
            action,
            vec![paths("user-logs")],
            &MockChecker::none(),
            &held,
        );
        assert_eq!(report.removed_paths, [home.caches.join("b")]);
        assert_eq!(report.failed, home.kept("a", "kept: in use by tail"));
    }
}

#[test]
fn running_apps_failed_probes_and_provider_guards_keep_a_path() {
    let running = MockChecker::with_running(["Code"]);
    let absent = MockChecker::none();
    for (probe, name, reason) in [
        (&running as &dyn AppProbe, "a", "kept: Code is running"),
        (
            &FailingProbe,
            "a",
            "kept: running-app check for Code failed",
        ),
        (&absent, "denied", "kept: denied is guarded"),
    ] {
        let home = Home::with(&["a", "denied"]);
        let group = home.scan("vscode", &[name]);
        let provider = Paths {
            app: Some("Code"),
            guard: Some("denied"),
            ..paths("vscode")
        };
        let report = home.run_holding(
            &[&group],
            CleanAction::HardDelete,
            vec![provider],
            probe,
            &NoOpenFiles,
        );
        assert!(home.sinks.log().is_empty());
        assert!(report.failed[0].1.starts_with(reason), "{report:?}");
    }
}

#[test]
fn a_rule_saved_during_the_run_stops_the_paths_after_it() {
    use std::os::unix::fs::PermissionsExt;
    let mut home = Home::with(&["a", "b", "c", "other"]);
    home.store
        .keep(&home.caches.join("other"), RuleScope::Directory);
    let rules = home.store.store.dir().join("rules.json");
    // As another process would: atomically, owner-only.
    home.sinks.after = Some(Box::new(move || {
        let text = fs::read_to_string(&rules).unwrap();
        let next = rules.with_file_name("rules.next");
        fs::write(&next, text.replace("other", "another")).unwrap();
        fs::set_permissions(&next, fs::Permissions::from_mode(0o600)).unwrap();
        fs::rename(&next, &rules).unwrap();
    }));
    let logs = home.scan("user-logs", &["a", "b"]);
    let reports = home.scan("crash-reports", &["c"]);
    let report = home.run(
        &[&logs, &reports],
        CleanAction::Trash,
        vec![paths("user-logs"), paths("crash-reports")],
    );
    assert_eq!(report.removed_paths, [home.caches.join("a")]);
    assert_eq!(report.failed.len(), 2, "{report:?}");
    assert_eq!(home.sinks.log(), ["move a"]);
}

/// One failed check of the rules ends the run, even if they read the same
/// again a moment later.
#[test]
fn rules_that_changed_once_stop_the_categories_after_it() {
    use std::os::unix::fs::PermissionsExt;
    let mut home = Home::with(&["a", "b", "c", "other"]);
    home.store
        .keep(&home.caches.join("other"), RuleScope::Directory);
    let rules = home.store.store.dir().join("rules.json");
    let saved = fs::read_to_string(&rules).unwrap();
    let write = |rules: &Path, text: &str| {
        let next = rules.with_file_name("rules.next");
        fs::write(&next, text).unwrap();
        fs::set_permissions(&next, fs::Permissions::from_mode(0o600)).unwrap();
        fs::rename(&next, rules).unwrap();
    };
    let (file, other) = (rules.clone(), saved.replace("other", "another"));
    home.sinks.after = Some(Box::new(move || write(&file, &other)));
    let logs = home.scan("user-logs", &["a", "b"]);
    let reports = home.scan("crash-reports", &["c"]);
    let providers: Vec<Box<dyn CleanProvider>> = vec![
        Box::new(paths("user-logs")),
        Box::new(paths("crash-reports")),
    ];
    let routes = Routes {
        providers: &providers,
        home: &home.root,
        probe: &MockChecker::none(),
        open_files: &NoOpenFiles,
        trash: &home.sinks,
        delete: &home.sinks,
    };
    execute_observed_in(
        &home.store.store,
        &[&logs, &reports],
        CleanAction::Trash,
        &HashSet::new(),
        &routes,
        &mut |_| {
            write(&rules, &saved);
            ControlFlow::Continue(())
        },
    )
    .unwrap();
    assert_eq!(home.sinks.log(), ["move a"]);
}

#[test]
fn a_denied_finder_move_says_why_and_deletes_nothing() {
    let mut home = Home::with(&["a", "b"]);
    home.sinks.deny = true;
    let group = home.scan("user-logs", &["a", "b"]);
    let report = home.run(&[&group], CleanAction::Trash, vec![paths("user-logs")]);
    assert!(report.removed_paths.is_empty());
    assert!(report.failed[0].1.contains("automation permission denied"));
    assert!(report.failed[1].1.starts_with("not attempted: "));
    assert!(home.caches.join("a/old.txt").exists() && home.caches.join("b/old.txt").exists());
}

#[test]
fn hard_delete_never_deletes_what_only_the_trash_gives_back() {
    // Refused by its category.
    let home = Home::with(&["a"]);
    let refusing = || Paths {
        refuses_hard: true,
        ..paths("agent-transcripts")
    };
    let group = home.scan("agent-transcripts", &["a"]);
    let report = home.run(&[&group], CleanAction::HardDelete, vec![refusing()]);
    assert_eq!(
        report.failed,
        home.kept("a", "only the Trash gives it back")
    );
    // Moved instead, as in every mode of the app.
    let models = home.scan("huggingface", &["a"]);
    let report = home.run(
        &[&models],
        CleanAction::HardDelete,
        vec![paths("huggingface")],
    );
    assert_eq!(report.removed_paths, [home.caches.join("a")]);
    assert_eq!(home.sinks.log(), ["move a"]);

    // Carried along by another category's folder.
    let home = Home::with(&["a/inside"]);
    let outer = home.scan("user-caches", &["a"]);
    let inner = home.scan("agent-transcripts", &["a/inside"]);
    let report = home.run(
        &[&outer, &inner],
        CleanAction::HardDelete,
        vec![paths("user-caches"), refusing()],
    );
    assert!(report.removed_paths.is_empty());
    assert!(home.sinks.log().is_empty());
}

#[test]
fn a_folder_waits_for_the_guards_of_what_it_carries_along() {
    for action in BOTH {
        let home = Home::with(&["a/inside", "b/inside"]);
        let outer = home.scan("user-logs", &["a", "b"]);
        let inner = home.scan("jetbrains", &["a/inside"]);
        let gated = Paths {
            guard: Some("inside"),
            ..paths("jetbrains")
        };
        let report = home.run(&[&outer, &inner], action, vec![paths("user-logs"), gated]);
        assert_eq!(report.removed_paths, [home.caches.join("b")]);
        assert!(home.caches.join("a/inside/old.txt").exists());
    }
}

#[test]
fn a_folder_goes_after_the_part_of_it_that_went_first() {
    let home = Home::with(&["a/inside"]);
    let inner = home.scan("jetbrains", &["a/inside"]);
    let outer = home.scan("user-logs", &["a"]);
    // Its guard refuses a path that is gone, as a real one does.
    let gated = Paths {
        guard: Some("gone"),
        ..paths("jetbrains")
    };
    let report = home.run(
        &[&inner, &outer],
        CleanAction::HardDelete,
        vec![gated, paths("user-logs")],
    );
    assert!(report.failed.is_empty(), "{report:?}");
    assert!(!home.caches.join("a").exists());
}

#[test]
fn the_trash_is_emptied_only_while_it_holds_what_the_scan_listed() {
    for changed in [false, true] {
        let home = Home::with(&["bin"]);
        let items = vec![item(home.caches.join("bin").to_str().unwrap(), "trash")];
        // An old mtime, so a new entry changes it on any clock.
        let old = std::time::SystemTime::UNIX_EPOCH + std::time::Duration::from_secs(1_000_000);
        let folder = fs::File::open(home.caches.join("bin")).unwrap();
        folder.set_modified(old).unwrap();
        let group = CategoryGroup {
            seen: SeenAtScan::of(&items, vec![home.caches.join("bin")], true),
            ..group_with(items, "trash")
        };
        if changed {
            fs::write(home.caches.join("bin/just-thrown-away"), b"1").unwrap();
        }
        let trash = Paths {
            empties_trash: true,
            ..paths("trash")
        };
        let report = home.run(&[&group], CleanAction::HardDelete, vec![trash]);
        assert_eq!(report.removed_paths.is_empty(), changed);
        assert_eq!(home.sinks.log().is_empty(), changed);
    }
}

/// A model goes to the Trash under Hard delete too: it must neither keep the
/// Trash from being emptied nor be emptied with it.
#[test]
fn the_trash_is_emptied_before_the_run_moves_anything_there() {
    for fails in [false, true] {
        let mut home = Home::with(&["model"]);
        home.sinks.empty_fails = fails;
        let bin = home.sinks.trash.clone();
        let items = vec![item(bin.to_str().unwrap(), "trash")];
        let group = CategoryGroup {
            seen: SeenAtScan::of(&items, vec![bin], true),
            ..group_with(items, "trash")
        };
        let models = home.scan("huggingface", &["model"]);
        let trash = Paths {
            empties_trash: true,
            ..paths("trash")
        };
        let report = home.run(
            &[&models, &group],
            CleanAction::HardDelete,
            vec![paths("huggingface"), trash],
        );
        // Finder may still be emptying after a timeout, and would take the model.
        if fails {
            assert_eq!(home.sinks.log(), ["empty"]);
            assert!(report.removed_paths.is_empty());
            assert_eq!(report.failed.len(), 2, "{:?}", report.failed);
            assert!(home.caches.join("model/old.txt").exists());
        } else {
            assert!(report.failed.is_empty(), "{:?}", report.failed);
            assert_eq!(home.sinks.log(), ["empty", "move model"]);
        }
    }
}

/// A path that cannot be read may still be there, so its guards still count.
#[test]
fn what_a_folder_carries_counts_until_it_is_surely_gone() {
    let home = Home::with(&["a"]);
    let at = |rest: &str| item(home.caches.join(rest).to_str().unwrap(), "inner");
    let outer = item(home.caches.join("a").to_str().unwrap(), "outer");
    // `old.txt` is a file, so looking inside it fails, but not with "not found".
    let (unread, gone) = (at("a/old.txt/x"), at("a/gone"));
    let carried = carried_along(&outer, &[&unread, &gone]);
    assert_eq!(carried.len(), 1);
    assert_eq!(carried[0].path, unread.path);
}

/// What went of a folder whose rest stayed is gone for good, so it is said.
#[test]
fn a_folder_deleted_in_part_is_reported_with_what_it_freed() {
    let mut home = Home::with(&["a"]);
    fs::write(home.caches.join("a/locked"), b"stays").unwrap();
    home.sinks.stuck = Some("locked");
    let group = home.scan("user-logs", &["a"]);
    let report = home.run(&[&group], CleanAction::HardDelete, vec![paths("user-logs")]);
    let a = home.caches.join("a");
    assert!(!a.join("old.txt").exists() && a.join("locked").exists());
    assert!(report.removed_paths.is_empty());
    let [(path, freed)] = &report.partly_removed[..] else {
        panic!("{:?}", report.partly_removed);
    };
    assert_eq!(path, &a);
    assert!(*freed > 0);
    let (_, reason) = &report.failed[0];
    assert!(
        reason.starts_with("partly deleted, the rest stays: "),
        "{reason}"
    );
}

#[test]
fn a_rule_on_what_a_tool_deletes_holds_the_tool() {
    struct Tool(PathBuf, Arc<AtomicUsize>);
    impl CleanProvider for Tool {
        fn owns_tool_id(&self, path: &Path) -> bool {
            path == Path::new("<tool>")
        }
        fn id(&self) -> &'static str {
            "homebrew"
        }
        fn label(&self) -> &'static str {
            "tool"
        }
        fn risk(&self) -> RiskLevel {
            RiskLevel::Review
        }
        fn inclusion_reason(&self) -> String {
            "fixture".into()
        }
        fn discover(&self, _: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
            Ok(Vec::new())
        }
        fn tool_touches(&self) -> std::result::Result<Vec<PathBuf>, String> {
            Ok(vec![self.0.clone()])
        }
        fn execute(&self, items: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
            self.1.fetch_add(1, Ordering::SeqCst);
            Ok(ExecReport {
                removed_paths: items.iter().map(|i| i.path.clone()).collect(),
                ..ExecReport::default()
            })
        }
    }
    for held in [false, true] {
        let home = Home::with(&["downloads"]);
        if held {
            let kept = home.caches.join("downloads/old.txt");
            home.store.keep(&kept, RuleScope::File);
        }
        let calls = Arc::new(AtomicUsize::new(0));
        let tool = Tool(home.caches.join("downloads"), calls.clone());
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(tool)];
        let group = group_with(vec![item("<tool>", "homebrew")], "homebrew");
        let report = execute_with_providers(
            &[&group],
            CleanAction::Trash,
            &HashSet::new(),
            &home.store,
            &providers,
            &MockChecker::none(),
        )
        .unwrap();
        assert_eq!(calls.load(Ordering::SeqCst), usize::from(!held));
        assert_eq!(report.failed.len(), usize::from(held));
    }
}
