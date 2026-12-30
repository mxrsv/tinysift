//! Project build output on the desktop (spec OC15–OC17): its own section,
//! every project listed, Safe or Review per candidate, folders git cannot
//! check refused with a reason, and the consent contract unchanged. Temp
//! dirs, fake runners and `FakeTrash` only.

use std::sync::Arc;

use tiny_core::clean::providers::{node_modules::NodeModules, rust_targets::RustTargets};
use tiny_core::runner::{CommandError, CommandOutcome, CommandOutput};

use super::*;

/// The fixtures sit outside any git work tree, so no tool may run.
pub(super) struct NoTools;

impl CommandRunner for NoTools {
    fn which(&self, bin: &str) -> bool {
        panic!("{bin} must not run")
    }
    fn run(&self, bin: &str, _: &[&str]) -> CommandOutput {
        panic!("{bin} must not run")
    }
    fn output(&self, bin: &str, _: &[&str], _: Duration) -> Result<CommandOutcome, CommandError> {
        panic!("{bin} must not run")
    }
}

/// `/usr/bin/git` for fixtures under a `.git` folder: every project's last
/// commit is 30 days old, every work tree clean, and `ls-files` answers
/// `ls_files`.
pub(super) struct Git {
    ls_files: CommandOutcome,
}

impl Git {
    /// `ls-files` lists nothing: no tracked file inside the build output.
    pub(super) fn untracked() -> Self {
        Self {
            ls_files: answer(String::new()),
        }
    }
}

fn answer(stdout: String) -> CommandOutcome {
    CommandOutcome {
        status: Some(0),
        stdout,
        stderr: String::new(),
    }
}

impl CommandRunner for Git {
    fn which(&self, bin: &str) -> bool {
        panic!("{bin} must not be looked up")
    }
    fn run(&self, bin: &str, _: &[&str]) -> CommandOutput {
        panic!("{bin} must not run unbounded")
    }
    fn output(
        &self,
        bin: &str,
        args: &[&str],
        _: Duration,
    ) -> Result<CommandOutcome, CommandError> {
        assert_eq!(bin, "/usr/bin/git");
        // `<inspect-only options> -C <dir> <subcommand> ...`
        let subcommand = args
            .iter()
            .position(|a| *a == "-C")
            .map(|i| args.get(i + 2));
        Ok(match subcommand.flatten() {
            Some(&"log") => {
                let now = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH);
                answer(format!("{}\n", now.unwrap().as_secs() - 30 * 86_400))
            }
            Some(&"status") => answer(String::new()),
            Some(&"ls-files") => self.ls_files.clone(),
            // The fixture repositories define no filter of their own.
            Some(&"config") => CommandOutcome {
                status: Some(1),
                ..answer(String::new())
            },
            other => panic!("unexpected git {other:?}"),
        })
    }
}

#[test]
fn the_desktop_option_reaches_core_options() {
    let options = |all_build_output| FfiCleanOptions {
        categories: Vec::new(),
        include_review: true,
        include_destructive: false,
        idle_days: 30,
        all_build_output,
        build_output_safe_days: 7,
        quiet_worktrees: all_build_output,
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
    };
    assert!(CleanOptions::from(options(true)).all_build_output);
    assert!(!CleanOptions::from(options(false)).all_build_output);
    assert!(CleanOptions::from(options(true)).quiet_worktrees);
    assert!(!CleanOptions::from(options(false)).quiet_worktrees);
}

/// CA1: the app's days reach core, and fewer than 7 are refused before
/// anything is scanned.
#[test]
fn the_safe_days_reach_core_options_and_fewer_than_7_are_refused() {
    let options = |build_output_safe_days| FfiCleanOptions {
        categories: Vec::new(),
        include_review: true,
        include_destructive: false,
        idle_days: 30,
        all_build_output: true,
        build_output_safe_days,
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
    };
    assert_eq!(CleanOptions::from(options(14)).build_output_safe_days, 14);
    let result = TestSession::new().discover_clean(
        CleanOptions::from(options(6)),
        &[],
        &NotRunning,
        &CancellationToken::default(),
        &Progress::default(),
    );
    assert!(matches!(result, Err(FfiError::InvalidInput { .. })));
}

#[test]
fn every_category_carries_its_desktop_section() {
    let dir = fixture_dir("sections", &["x"], 1);
    let providers: Vec<Box<dyn CleanProvider>> =
        ["node-modules", "user-logs", "downloads-old", "logs"]
            .into_iter()
            .map(|id| Box::new(Fixture::new(id, &dir)) as Box<dyn CleanProvider>)
            .collect();
    let discovery = discover(&TestSession::new(), &providers).unwrap();
    let sections: Vec<_> = discovery
        .categories
        .iter()
        .map(|c| (c.id.as_str(), c.section))
        .collect();
    assert_eq!(
        sections,
        [
            ("node-modules", Some(FfiCleanSection::BuildOutput)),
            ("user-logs", Some(FfiCleanSection::Rebuilt)),
            ("downloads-old", Some(FfiCleanSection::YourFiles)),
            ("logs", None),
        ]
    );
    remove(&dir);
}

/// `<root>/<name>/<manifest>`, `days` old, beside `<output>/file`, with its
/// packages locked.
pub(super) fn project(root: &Path, name: &str, manifest: &str, output: &str, days: u64) -> PathBuf {
    let dir = root.join(name);
    std::fs::create_dir_all(dir.join(output)).unwrap();
    std::fs::write(dir.join(output).join("file"), b"x").unwrap();
    if manifest == "package.json" {
        std::fs::write(dir.join("package-lock.json"), b"{}").unwrap();
    }
    let manifest = dir.join(manifest);
    std::fs::write(&manifest, b"{}").unwrap();
    let when = SystemTime::now() - Duration::from_secs(days * 86_400);
    std::fs::File::open(&manifest)
        .unwrap()
        .set_modified(when)
        .unwrap();
    dir.join(output)
}

/// The build output providers for `options`, searching `root`.
fn build_output(
    options: &CleanOptions,
    root: &Path,
    runner: Arc<dyn CommandRunner>,
) -> Vec<Box<dyn CleanProvider>> {
    let mut node_modules = NodeModules::with_options(options, runner.clone());
    node_modules.search_roots = vec![root.to_path_buf()];
    let mut rust_targets = RustTargets::with_options(options, runner);
    rust_targets.search_roots = vec![root.to_path_buf()];
    vec![Box::new(node_modules), Box::new(rust_targets)]
}

pub(super) fn candidate<'a>(discovery: &'a FfiDiscovery, path: &Path) -> &'a FfiCleanCandidate {
    let path = path.to_string_lossy();
    discovery
        .categories
        .iter()
        .flat_map(|c| &c.candidates)
        .find(|c| c.path == path)
        .unwrap_or_else(|| panic!("{path} not listed"))
}

fn risk_of(discovery: &FfiDiscovery, path: &Path) -> FfiRisk {
    candidate(discovery, path).risk
}

/// The desktop's scan of `root`'s build output, with `runner` as git.
fn discover_build_output(
    session: &TinySession,
    root: &Path,
    runner: Arc<dyn CommandRunner>,
) -> FfiDiscovery {
    let options = desktop_options();
    session
        .discover_clean(
            options.clone(),
            &build_output(&options, root, runner),
            &NotRunning,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap()
}

fn desktop_options() -> CleanOptions {
    CleanOptions {
        all_build_output: true,
        ..CleanOptions::default()
    }
}

#[test]
fn idle_build_output_outside_git_is_listed_for_review_with_the_reason() {
    let root = fixture_dir("outside-git", &[], 0);
    let loose = project(&root, "loose", "Cargo.toml", "target", 40);
    let discovery = discover_build_output(&TestSession::new(), &root, Arc::new(NoTools));
    let candidate = candidate(&discovery, &loose);
    assert_eq!(candidate.risk, FfiRisk::Review);
    assert!(matches!(
        candidate.evidence.as_slice(),
        [
            FfiEvidence::ManifestModified { .. },
            FfiEvidence::NotGitRepo
        ]
    ));
    remove(&root);
}

#[test]
fn build_output_git_cannot_check_is_never_offered_and_the_category_says_why() {
    let root = fixture_dir("git-shim", &[], 0);
    std::fs::create_dir(root.join(".git")).unwrap();
    let target = project(&root, "crate", "Cargo.toml", "target", 40);
    let shim = Git {
        ls_files: CommandOutcome {
            status: Some(1),
            stdout: String::new(),
            stderr: "xcrun: error: invalid active developer path \
                     (/Library/Developer/CommandLineTools)\n"
                .into(),
        },
    };
    let discovery = discover_build_output(&TestSession::new(), &root, Arc::new(shim));
    let category = discovery
        .categories
        .iter()
        .find(|c| c.id == "rust-targets")
        .unwrap();
    assert_eq!(category.status, FfiCategoryStatus::Found);
    assert!(category.candidates.is_empty());
    assert_eq!(category.refused.len(), 1);
    let refused = &category.refused[0];
    assert_eq!(refused.path, target.to_string_lossy());
    assert!(
        refused
            .reason
            .starts_with("git could not tell whether it holds tracked files"),
        "{}",
        refused.reason
    );
    assert!(
        refused.reason.contains("invalid active developer path"),
        "{}",
        refused.reason
    );
    remove(&root);
}

#[test]
fn safe_build_output_moves_without_review_consent_and_review_output_still_needs_it() {
    let root = fixture_dir("build-output", &[], 0);
    // Only git can show a project idle (Safe).
    std::fs::create_dir(root.join(".git")).unwrap();
    let idle = project(&root, "idle-crate", "Cargo.toml", "target", 10);
    let web = project(&root, "web", "package.json", "node_modules", 10);
    // An active package inside the idle crate's target. Nothing inside a
    // node_modules is a separate candidate: other walks stop there.
    let active = project(&idle, "dep", "package.json", "node_modules", 1);
    let session = TestSession::new();
    let discovery = discover_build_output(&session, &root, Arc::new(Git::untracked()));
    for category in &discovery.categories {
        assert_eq!(category.section, Some(FfiCleanSection::BuildOutput));
        assert_eq!(category.risk, FfiRisk::Review, "{}", category.id);
    }
    assert_eq!(risk_of(&discovery, &idle), FfiRisk::Safe);
    assert_eq!(risk_of(&discovery, &web), FfiRisk::Safe);
    assert_eq!(risk_of(&discovery, &active), FfiRisk::Review);

    let idle_id = id_of(&discovery, "idle-crate/target");
    let active_id = id_of(&discovery, "dep/node_modules");
    // A Safe folder carrying an unselected Review one is excluded (PC-C3)...
    let preview = session.clean_preview(vec![idle_id.clone()]).unwrap();
    assert!(preview.items.is_empty());
    assert_eq!(
        preview.excluded[0].reason,
        FfiExclusionReason::CoversUnselected {
            candidate_ids: vec![active_id.clone()]
        }
    );
    // ...until the Review one is selected too.
    let both = session.clean_preview(vec![idle_id, active_id]).unwrap();
    assert_eq!(both.items.len(), 1);
    assert!(both.items[0].path.ends_with("idle-crate/target"));

    // A Safe item alone previews and moves; execution rebuilds the providers
    // from the stored options.
    let preview = session
        .clean_preview(vec![id_of(&discovery, "web/node_modules")])
        .unwrap();
    let factory = |stored: &CleanOptions| {
        assert!(stored.all_build_output);
        build_output(stored, &root, Arc::new(Git::untracked()))
    };
    let trash = FakeTrash::default();
    let report = session
        .execute_clean(
            &preview.preview_id,
            &factory,
            &NotRunning,
            &trash,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap();
    assert_eq!(outcomes(&report), vec![FfiItemOutcome::MovedToTrash]);
    assert_eq!(*trash.moved.lock().unwrap(), vec![web]);
    remove(&root);
}

/// git in a fixture, never reading the machine's own config; commits are
/// 60 days old.
fn fixture_git(dir: &Path, args: &[&str]) {
    let since = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH);
    let long_ago = format!("@{} +0000", since.unwrap().as_secs() - 60 * 86_400);
    let status = std::process::Command::new("/usr/bin/git")
        .args(["-c", "user.name=t", "-c", "user.email=t@example.invalid"])
        .arg("-C")
        .arg(dir)
        .args(args)
        .env("GIT_CONFIG_GLOBAL", "/dev/null")
        .env("GIT_CONFIG_SYSTEM", "/dev/null")
        .env("GIT_AUTHOR_DATE", &long_ago)
        .env("GIT_COMMITTER_DATE", &long_ago)
        .status()
        .unwrap();
    assert!(status.success(), "git {args:?}");
}

/// AC4 of docs/specs/2026-12-24-smart-clean-build-output.md: a run judges a
/// worktree by the rule its scan used, and one edited since then stays.
#[test]
fn a_worktree_edited_since_the_scan_keeps_its_build_output() {
    let root = fixture_dir("quiet-worktree", &[], 0);
    let main = root.join("main");
    std::fs::create_dir(&main).unwrap();
    fixture_git(&main, &["init", "-q", "-b", "main"]);
    std::fs::write(main.join(".gitignore"), "node_modules\n").unwrap();
    std::fs::write(main.join("package.json"), "{}").unwrap();
    std::fs::write(main.join("package-lock.json"), "{}").unwrap();
    fixture_git(&main, &["add", "-A"]);
    fixture_git(&main, &["commit", "-q", "-m", "start"]);
    let worktree = |name: &str| {
        fixture_git(
            &main,
            &["worktree", "add", "-q", "-b", name, &format!("../{name}")],
        );
        let output = project(&root, name, "package.json", "node_modules", 2);
        let admin = main.join(".git/worktrees").join(name);
        for file in [admin.join("HEAD"), admin.join("index")] {
            let two_days_ago = SystemTime::now() - Duration::from_secs(2 * 86_400);
            let file = std::fs::File::open(file).unwrap();
            file.set_modified(two_days_ago).unwrap();
        }
        output
    };
    let (quiet, edited) = (worktree("quiet"), worktree("edited"));
    let options = CleanOptions {
        quiet_worktrees: true,
        ..desktop_options()
    };
    let runner: Arc<dyn CommandRunner> = Arc::new(tiny_core::runner::RealRunner);
    let session = TestSession::new();
    let discovery = session
        .discover_clean(
            options.clone(),
            &build_output(&options, &root, runner.clone()),
            &NotRunning,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap();
    assert_eq!(risk_of(&discovery, &quiet), FfiRisk::Safe);
    assert_eq!(risk_of(&discovery, &edited), FfiRisk::Safe);

    let ids = [&quiet, &edited].map(|path| candidate(&discovery, path).id.clone());
    let preview = session.clean_preview(ids.to_vec()).unwrap();
    std::fs::write(root.join("edited/new.js"), "x").unwrap();
    let factory = |stored: &CleanOptions| {
        assert!(stored.quiet_worktrees);
        build_output(stored, &root, runner.clone())
    };
    let trash = FakeTrash::default();
    let report = session
        .execute_clean(
            &preview.preview_id,
            &factory,
            &NotRunning,
            &trash,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap();
    assert_eq!((report.moved_count, report.skipped_count), (1, 1));
    assert_eq!(*trash.moved.lock().unwrap(), [quiet]);
    assert!(edited.join("file").is_file());
    remove(&root);
}
