use std::cell::RefCell;
use std::process::Command;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime};

use super::*;
use crate::clean::providers::node_modules::NodeModules;
use crate::clean::providers::project_activity::GIT;
use crate::clean::providers::python_caches::PythonCaches;
use crate::clean::providers::CleanProvider;
use crate::clean::types::CleanItem;
use crate::options::CleanOptions;
use crate::runner::{CommandError, CommandOutcome, CommandOutput, RealRunner};

thread_local! {
    /// Stands in for the machine's processes; `None` reads the real ones, whose
    /// work a test cannot know.
    pub(super) static WORKING_DIRECTORIES: RefCell<Option<Vec<PathBuf>>> =
        RefCell::new(Some(elsewhere()));
}

/// Processes run, none in a project.
fn elsewhere() -> Vec<PathBuf> {
    vec![PathBuf::from("/")]
}

const HOUR: u64 = 3_600;
const DAY: u64 = 24 * HOUR;
const DAYS: u64 = 7;
/// Longer ago than any line of the rule.
const LONG_AGO: u64 = 60 * DAY;

/// A repository on `main`, with one commit and a manifest, all made long ago.
struct Repo {
    dir: tempfile::TempDir,
}

impl Repo {
    fn new() -> Self {
        let repo = Self {
            dir: tempfile::tempdir().unwrap(),
        };
        let main = repo.main();
        fs::create_dir(&main).unwrap();
        git(&main, &["init", "-q", "-b", "main"]);
        fs::write(main.join("package.json"), "{}").unwrap();
        fs::write(main.join("package-lock.json"), "{}").unwrap();
        fs::write(main.join(".gitignore"), "node_modules\n.venv\n").unwrap();
        fs::write(main.join("app.js"), "one\n").unwrap();
        commit(&main, "start");
        rest(&main);
        repo
    }

    /// Canonical: a temporary folder sits behind a symlink on macOS.
    fn root(&self) -> PathBuf {
        self.dir.path().canonicalize().unwrap()
    }

    fn main(&self) -> PathBuf {
        self.root().join("main")
    }

    /// A linked worktree on a new branch, resting.
    fn worktree(&self, name: &str) -> PathBuf {
        let path = self.root().join(name);
        git(
            &self.main(),
            &["worktree", "add", "-q", "-b", name, path.to_str().unwrap()],
        );
        rest(&path);
        path
    }

    /// `worktree` with one commit of its own.
    fn branch(&self, name: &str) -> PathBuf {
        let path = self.worktree(name);
        fs::write(path.join("app.js"), name).unwrap();
        commit(&path, "change");
        rest(&path);
        path
    }

    fn merge(&self, name: &str) {
        git(&self.main(), &["merge", "-q", "--no-ff", "--no-edit", name]);
    }

    fn squash(&self, name: &str) {
        git(&self.main(), &["merge", "-q", "--squash", name]);
        commit(&self.main(), "squashed");
    }
}

/// git as the fixtures need it, never reading the machine's own config.
fn git(dir: &Path, args: &[&str]) -> String {
    let long_ago = format!("@{} +0000", now_secs() - LONG_AGO as i64);
    let out = Command::new(GIT)
        .args(["-c", "user.name=t", "-c", "user.email=t@example.invalid"])
        .args(["-c", "protocol.file.allow=always"])
        // Its maintenance would go on working in the fixture after git ended.
        .args(["-c", "maintenance.auto=false", "-c", "gc.auto=0"])
        .arg("-C")
        .arg(dir)
        .args(args)
        .env("GIT_CONFIG_GLOBAL", "/dev/null")
        .env("GIT_CONFIG_SYSTEM", "/dev/null")
        .env("GIT_AUTHOR_DATE", &long_ago)
        .env("GIT_COMMITTER_DATE", &long_ago)
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "git {args:?}: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    String::from_utf8(out.stdout).unwrap()
}

fn commit(dir: &Path, message: &str) {
    git(dir, &["add", "-A"]);
    git(dir, &["commit", "-q", "-m", message]);
}

fn commit_file(dir: &Path, file: &str) {
    fs::write(dir.join(file), "x\n").unwrap();
    commit(dir, file);
}

/// Sets a path's modification time to `ago` seconds before now.
fn touch(path: &Path, ago: u64) {
    fs::File::open(path)
        .unwrap()
        .set_modified(SystemTime::now() - Duration::from_secs(ago))
        .unwrap();
}

/// Nothing in the checkout was touched for a long time.
fn rest(tree: &Path) {
    let admin = admin_dir(tree).unwrap();
    for file in [
        admin.join("HEAD"),
        admin.join("index"),
        tree.join("package.json"),
    ] {
        touch(&file, LONG_AGO);
    }
}

/// The checkout was last touched `ago` seconds before now.
fn used(tree: &Path, ago: u64) {
    touch(&admin_dir(tree).unwrap().join("HEAD"), ago);
}

fn judged(tree: &Path) -> (RiskLevel, Vec<Evidence>) {
    judged_after(tree, DAYS)
}

fn judged_after(tree: &Path, days: u64) -> (RiskLevel, Vec<Evidence>) {
    judge_tree(&RealRunner, tree, days, &ScanContext::unchecked())
}

fn judge_tree(
    runner: &dyn CommandRunner,
    tree: &Path,
    days: u64,
    ctx: &ScanContext<'_>,
) -> (RiskLevel, Vec<Evidence>) {
    let manifest = tree.join("package.json");
    judge(runner, Project::of_manifest(&manifest).unwrap(), days, ctx).unwrap()
}

fn risk(tree: &Path) -> RiskLevel {
    judged(tree).0
}

/// Counts git's calls.
#[derive(Default)]
struct Counting(AtomicUsize);

impl CommandRunner for Counting {
    fn which(&self, tool: &str) -> bool {
        RealRunner.which(tool)
    }
    fn run(&self, tool: &str, args: &[&str]) -> CommandOutput {
        RealRunner.run(tool, args)
    }
    fn output(
        &self,
        tool: &str,
        args: &[&str],
        timeout: Duration,
    ) -> std::result::Result<CommandOutcome, CommandError> {
        self.0.fetch_add(1, Ordering::Relaxed);
        RealRunner.output(tool, args, timeout)
    }
}

#[test]
fn each_line_of_the_rule_holds_on_both_sides_of_its_time() {
    use RiskLevel::{Review, Safe};
    let repo = Repo::new();
    let open = repo.branch("open");
    let merged = repo.branch("merged");
    repo.squash("merged");
    let main = repo.main();
    rest(&main);
    // (checkout, quiet for, days chosen, risk)
    let cases = [
        (&merged, 4 * HOUR - 60, 7, Review),
        (&merged, 4 * HOUR + 60, 7, Safe),
        (&open, 4 * HOUR + 60, 7, Review),
        (&open, DAY - 60, 7, Review),
        (&open, DAY + 60, 7, Safe),
        (&open, DAY + 60, 30, Safe),
        (&main, DAY + 60, 7, Review),
        (&main, 7 * DAY - 60, 7, Review),
        (&main, 7 * DAY + 60, 7, Safe),
        (&main, 7 * DAY + 60, 14, Review),
        (&main, 14 * DAY + 60, 14, Safe),
    ];
    for (tree, ago, days, expected) in cases {
        used(tree, ago);
        let name = tree.file_name().unwrap();
        assert_eq!(
            judged_after(tree, days).0,
            expected,
            "{name:?} quiet for {ago}s with {days} days chosen"
        );
    }
}

#[test]
fn a_repository_with_its_git_directory_elsewhere_is_a_main_checkout() {
    let root = tempfile::tempdir().unwrap();
    let root = root.path().canonicalize().unwrap();
    let tree = root.join("tree");
    fs::create_dir(&tree).unwrap();
    git(
        &root,
        &["init", "-q", "--separate-git-dir", "store", "tree"],
    );
    fs::write(tree.join("package.json"), "{}").unwrap();
    commit(&tree, "start");
    rest(&tree);
    used(&tree, 2 * DAY);
    assert_eq!(risk(&tree), RiskLevel::Review);
    used(&tree, 8 * DAY);
    assert_eq!(risk(&tree), RiskLevel::Safe);
}

#[test]
fn every_trace_of_work_keeps_a_worktree_in_use() {
    let repo = Repo::new();
    let tree = repo.branch("traces");
    assert_eq!(risk(&tree), RiskLevel::Safe);
    let admin = admin_dir(&tree).unwrap();
    for file in [
        admin.join("HEAD"),
        admin.join("index"),
        tree.join("package.json"),
    ] {
        touch(&file, HOUR);
        assert_eq!(risk(&tree), RiskLevel::Review, "{file:?}");
        touch(&file, LONG_AGO);
    }
    assert_eq!(risk(&tree), RiskLevel::Safe);
    // A commit whose files and checkout look old.
    let now = format!("@{} +0000", now_secs() - 60);
    let out = Command::new(GIT)
        .args(["-c", "user.name=t", "-c", "user.email=t@example.invalid"])
        .arg("-C")
        .arg(&tree)
        .args(["commit", "-q", "--allow-empty", "--amend", "-m", "now"])
        .env("GIT_CONFIG_GLOBAL", "/dev/null")
        .env("GIT_COMMITTER_DATE", now)
        .status()
        .unwrap();
    assert!(out.success());
    rest(&tree);
    assert_eq!(risk(&tree), RiskLevel::Review, "a commit a minute ago");
}

#[test]
fn uncommitted_files_count_by_when_they_were_edited() {
    let repo = Repo::new();
    let tree = repo.branch("dirty");
    fs::write(tree.join("app.js"), "three\n").unwrap();
    fs::create_dir_all(tree.join("new/deep")).unwrap();
    fs::write(tree.join("new/deep/file name.js"), "x\n").unwrap();
    let old = |ago| {
        for path in ["app.js", "new/deep/file name.js", "new/deep", "new"] {
            touch(&tree.join(path), ago);
        }
    };
    old(2 * DAY);
    assert_eq!(risk(&tree), RiskLevel::Safe, "edited two days ago");
    touch(&tree.join("app.js"), HOUR);
    assert_eq!(risk(&tree), RiskLevel::Review, "a tracked file");
    old(2 * DAY);
    // Editing a file in place leaves its new folder's own time alone.
    touch(&tree.join("new/deep/file name.js"), HOUR);
    assert_eq!(risk(&tree), RiskLevel::Review, "inside a new folder");
    // The user's config hides new files; the rule still reads them.
    git(&tree, &["config", "status.showUntrackedFiles", "no"]);
    rest(&tree);
    assert_eq!(risk(&tree), RiskLevel::Review, "hidden by the config");
}

#[test]
fn a_deleted_file_counts_by_the_nearest_folder_left() {
    let repo = Repo::new();
    let main = repo.main();
    fs::create_dir_all(main.join("src/part")).unwrap();
    fs::write(main.join("src/part/a.js"), "a\n").unwrap();
    commit(&main, "more");
    let tree = repo.worktree("deleted");
    fs::remove_dir_all(tree.join("src/part")).unwrap();
    assert_eq!(risk(&tree), RiskLevel::Review, "removed just now");
    touch(&tree.join("src"), 2 * DAY);
    assert_eq!(risk(&tree), RiskLevel::Safe, "removed two days ago");
}

#[test]
fn what_cannot_be_read_or_asked_is_in_use() {
    let repo = Repo::new();
    let tree = repo.branch("unread");
    assert_eq!(risk(&tree), RiskLevel::Safe);
    // git status would run this repository's own program.
    git(&tree, &["config", "filter.x.clean", "/bin/false"]);
    assert_eq!(risk(&tree), RiskLevel::Review, "a filter of its own");
    git(&tree, &["config", "--unset", "filter.x.clean"]);
    // git could fetch what it lacks.
    git(&tree, &["config", "remote.origin.promisor", "true"]);
    assert_eq!(risk(&tree), RiskLevel::Review, "a promisor remote");
    git(&tree, &["config", "--unset", "remote.origin.promisor"]);
    assert_eq!(risk(&tree), RiskLevel::Safe);
    fs::remove_file(admin_dir(&tree).unwrap().join("index")).unwrap();
    assert_eq!(risk(&tree), RiskLevel::Review, "no index");
    fs::remove_file(tree.join(".git")).unwrap();
    fs::write(tree.join(".git"), "gitdir: /nowhere\n").unwrap();
    assert_eq!(risk(&tree), RiskLevel::Review, "a broken pointer");
}

#[test]
fn a_process_working_inside_keeps_a_project_in_use_and_costs_no_git() {
    let repo = Repo::new();
    let tree = repo.branch("busy");
    fs::create_dir_all(tree.join("packages/ui")).unwrap();
    let outside = repo.root().join("outside");
    fs::create_dir(&outside).unwrap();
    fs::write(outside.join("package.json"), "{}").unwrap();
    let inside = vec![tree.join("packages/ui"), outside.clone()];
    WORKING_DIRECTORIES.set(Some(inside));
    let runner = Counting::default();
    for project in [&tree, &outside] {
        let (risk, evidence) = judge_tree(&runner, project, DAYS, &ScanContext::unchecked());
        assert_eq!(risk, RiskLevel::Review);
        // Never `NotGitRepo`: the app files that under Project Output.
        assert!(matches!(
            evidence.as_slice(),
            [Evidence::ManifestModified { .. }, Evidence::WorkedIn]
        ));
    }
    assert_eq!(runner.0.load(Ordering::Relaxed), 0);
    // A process beside a worktree says nothing about it.
    WORKING_DIRECTORIES.set(Some(vec![repo.root()]));
    assert_eq!(risk(&tree), RiskLevel::Safe);
    let (outside_risk, evidence) = judged(&outside);
    assert_eq!(outside_risk, RiskLevel::Review);
    assert_eq!(evidence.last(), Some(&Evidence::NotGitRepo));
}

#[test]
fn processes_that_cannot_be_listed_leave_every_project_in_use() {
    let repo = Repo::new();
    let tree = repo.branch("unlisted");
    WORKING_DIRECTORIES.set(Some(Vec::new()));
    let (risk, evidence) = judged(&tree);
    assert_eq!(risk, RiskLevel::Review);
    assert!(!evidence.contains(&Evidence::WorkedIn), "nobody was seen");
}

/// A worktree may have no packages of its own: node finds the main checkout's
/// in the folders above, and agents' tools link to them.
#[test]
fn a_main_checkout_is_in_use_while_a_worktree_runs_on_its_output() {
    let repo = Repo::new();
    let main = repo.main();
    fs::create_dir(main.join("node_modules")).unwrap();
    let inside = main.join(".claude/worktrees/inside");
    git(&main, &["worktree", "add", "-q", inside.to_str().unwrap()]);
    let beside = repo.worktree("beside");
    let quiet = || {
        rest(&main);
        rest(&inside);
        rest(&beside);
    };
    quiet();
    used(&beside, HOUR);
    assert_eq!(risk(&main), RiskLevel::Safe, "it has its own packages");
    WORKING_DIRECTORIES.set(Some(vec![beside.clone()]));
    assert_eq!(risk(&main), RiskLevel::Safe, "and a process of its own");
    WORKING_DIRECTORIES.set(Some(elsewhere()));

    used(&inside, HOUR);
    assert_eq!(risk(&main), RiskLevel::Review, "node looks upwards");
    let python = main.join("pyproject.toml");
    commit_file(&main, "pyproject.toml");
    quiet();
    touch(&python, LONG_AGO);
    used(&inside, HOUR);
    // Its own folder, and a file: neither is output of the main checkout.
    fs::create_dir(inside.join("own")).unwrap();
    std::os::unix::fs::symlink(inside.join("own"), inside.join("linked")).unwrap();
    std::os::unix::fs::symlink(main.join("app.js"), inside.join("settings")).unwrap();
    let project = Project::of_manifest(&python).unwrap();
    let ctx = ScanContext::unchecked();
    let (python_risk, _) = judge(&RealRunner, project, DAYS, &ctx).unwrap();
    assert_eq!(python_risk, RiskLevel::Safe, "only node does");
    for link in ["linked", "settings"] {
        fs::remove_file(inside.join(link)).unwrap();
    }
    fs::remove_dir(inside.join("own")).unwrap();

    quiet();
    std::os::unix::fs::symlink(main.join("node_modules"), beside.join("node_modules")).unwrap();
    assert_eq!(risk(&main), RiskLevel::Safe, "linked, and quiet as well");
    used(&beside, HOUR);
    assert_eq!(risk(&main), RiskLevel::Review, "linked, and in use");
    let holding = Project::holding(&main);
    let (cache, _) = judge(&RealRunner, holding, DAYS, &ScanContext::unchecked()).unwrap();
    assert_eq!(cache, RiskLevel::Safe, "Python writes a __pycache__ again");
    used(&beside, LONG_AGO);
    WORKING_DIRECTORIES.set(Some(vec![beside.clone()]));
    let (busy, evidence) = judged(&main);
    assert_eq!(busy, RiskLevel::Review);
    assert_eq!(evidence.last(), Some(&Evidence::WorkedIn));
    WORKING_DIRECTORIES.set(Some(elsewhere()));
    fs::remove_dir_all(&beside).unwrap();
    assert_eq!(risk(&main), RiskLevel::Safe, "a worktree that is gone");
}

/// Another checkout reaches a workspace's package through the root's
/// `node_modules`, not through the package's own folder.
#[test]
fn a_package_is_in_use_while_another_checkout_runs_on_its_workspace() {
    let repo = Repo::new();
    let main = repo.main();
    fs::create_dir_all(main.join("packages/a")).unwrap();
    commit_file(&main, "packages/a/package.json");
    let lender = repo.branch("lender");
    let package = lender.join("packages/a");
    fs::create_dir(lender.join("node_modules")).unwrap();
    let inside = lender.join(".claude/worktrees/inside");
    git(
        &lender,
        &["worktree", "add", "-q", inside.to_str().unwrap()],
    );
    let beside = repo.worktree("beside");
    std::os::unix::fs::symlink(lender.join("node_modules"), beside.join("node_modules")).unwrap();
    let quiet = || {
        rest(&lender);
        rest(&inside);
        rest(&beside);
        touch(&package.join("package.json"), LONG_AGO);
    };
    quiet();
    assert_eq!(risk(&package), RiskLevel::Safe);
    used(&beside, HOUR);
    assert_eq!(risk(&package), RiskLevel::Review, "linked");
    quiet();
    used(&inside, HOUR);
    assert_eq!(risk(&package), RiskLevel::Review, "inside");
    fs::remove_dir(lender.join("node_modules")).unwrap();
    assert_eq!(
        risk(&package),
        RiskLevel::Safe,
        "with nothing to find there"
    );

    // Through a folder between the package and the root.
    fs::remove_file(beside.join("node_modules")).unwrap();
    quiet();
    used(&beside, HOUR);
    assert_eq!(risk(&package), RiskLevel::Safe, "it runs on its own");
    std::os::unix::fs::symlink(&package, beside.join("packages/linked")).unwrap();
    assert_eq!(risk(&package), RiskLevel::Review, "linked between them");
    // One that cannot be listed may hold such a link.
    let packages = beside.join("packages");
    fs::remove_dir_all(&packages).unwrap();
    quiet();
    assert_eq!(risk(&package), RiskLevel::Safe);
    std::os::unix::fs::symlink(&packages, &packages).unwrap();
    assert_eq!(risk(&package), RiskLevel::Review, "unreadable");
}

/// What git skips or would prune holds nothing back, what cannot be read does.
#[test]
fn only_checkouts_that_are_there_run_on_output() {
    let repo = Repo::new();
    let tree = repo.branch("tree");
    let entries = repo.main().join(".git/worktrees");
    fs::write(entries.join(".DS_Store"), "x").unwrap();
    fs::create_dir(entries.join("half")).unwrap();
    let left = tree.join("left");
    git(&tree, &["worktree", "add", "-q", left.to_str().unwrap()]);
    // A server that still ran wrote its output again.
    fs::remove_dir_all(&left).unwrap();
    fs::create_dir_all(left.join("node_modules")).unwrap();
    assert_eq!(risk(&tree), RiskLevel::Safe);

    // The folder around a bare repository is no checkout.
    let project = repo.root().join("project");
    fs::create_dir(&project).unwrap();
    let store = project.join(".git");
    let from = repo.main();
    git(
        &project,
        &[
            "clone",
            "-q",
            "--bare",
            from.to_str().unwrap(),
            store.to_str().unwrap(),
        ],
    );
    let feature = project.join("feature");
    git(
        &project,
        &["worktree", "add", "-q", "-b", "feature", "feature"],
    );
    std::os::unix::fs::symlink(&feature, project.join("current")).unwrap();
    rest(&feature);
    assert_eq!(risk(&feature), RiskLevel::Safe, "beside a bare repository");

    assert_eq!(links_into(&project, &feature, &project), Some(true));
    assert_eq!(
        links_into(&repo.root().join("nowhere"), &feature, &project),
        Some(false)
    );
    let endless = repo.root().join("endless");
    std::os::unix::fs::symlink(&endless, &endless).unwrap();
    assert_eq!(links_into(&endless, &feature, &project), None, "unreadable");
}

/// Every checkout is a linked worktree beside a bare repository, and an
/// agent's worktree may sit inside another's.
#[test]
fn a_worktree_is_in_use_while_another_checkout_runs_on_its_output() {
    let repo = Repo::new();
    let lender = repo.branch("lender");
    fs::create_dir(lender.join("node_modules")).unwrap();
    let inside = lender.join(".claude/worktrees/inside");
    git(
        &lender,
        &["worktree", "add", "-q", inside.to_str().unwrap()],
    );
    let quiet = || {
        rest(&lender);
        rest(&inside);
        rest(&repo.main());
    };
    quiet();
    assert_eq!(risk(&lender), RiskLevel::Safe);
    used(&inside, HOUR);
    assert_eq!(risk(&lender), RiskLevel::Review, "one inside it");
    quiet();
    let link = repo.main().join("node_modules");
    std::os::unix::fs::symlink(lender.join("node_modules"), &link).unwrap();
    assert_eq!(risk(&lender), RiskLevel::Safe, "linked, and quiet as well");
    used(&repo.main(), HOUR);
    assert_eq!(risk(&lender), RiskLevel::Review, "the main checkout");
    // Merged takes hours for its own work, never for the one running on it.
    repo.squash("lender");
    quiet();
    used(&lender, 5 * HOUR);
    assert_eq!(risk(&lender), RiskLevel::Safe);
    used(&inside, 5 * HOUR);
    assert_eq!(risk(&lender), RiskLevel::Review, "merged");
}

#[test]
fn a_repository_inside_a_work_tree_counts_as_work_there() {
    let repo = Repo::new();
    let tree = repo.branch("outer");
    let nested = tree.join("vendor/nested");
    fs::create_dir_all(&nested).unwrap();
    git(&nested, &["init", "-q", "-b", "main"]);
    commit_file(&nested, "lib.js");
    let quiet = || {
        for path in [nested.join("lib.js"), nested.clone(), tree.join("vendor")] {
            touch(&path, LONG_AGO);
        }
        let admin = admin_dir(&nested).unwrap();
        touch(&admin.join("HEAD"), LONG_AGO);
        touch(&admin.join("index"), LONG_AGO);
    };
    quiet();
    assert_eq!(risk(&tree), RiskLevel::Safe);
    fs::write(nested.join("lib.js"), "edited\n").unwrap();
    assert_eq!(risk(&tree), RiskLevel::Review, "edited inside it");
    // Its own older traces are recent for a main checkout, not for this one.
    touch(&admin_dir(&nested).unwrap().join("HEAD"), 3 * DAY);
    assert_eq!(risk(&tree), RiskLevel::Review, "and used days ago");
    // Taken into the index with no `.gitmodules`.
    commit(&tree, "embedded");
    rest(&tree);
    assert_eq!(risk(&tree), RiskLevel::Review, "in the index");
    touch(&nested.join("lib.js"), 4 * DAY);
    assert_eq!(risk(&tree), RiskLevel::Safe);
    // Another repository's worktree is not one `borrowers` knows of.
    let linked = tree.join("linked");
    git(
        &nested,
        &[
            "worktree",
            "add",
            "-q",
            "--detach",
            linked.to_str().unwrap(),
        ],
    );
    let admin = admin_dir(&linked).unwrap();
    for path in [
        admin.join("HEAD"),
        admin.join("index"),
        linked.join("lib.js"),
    ] {
        touch(&path, LONG_AGO);
    }
    assert_eq!(risk(&tree), RiskLevel::Safe);
    fs::write(linked.join("lib.js"), "edited\n").unwrap();
    assert_eq!(risk(&tree), RiskLevel::Review, "edited in its worktree");
}

#[test]
fn a_submodule_and_its_checkout_share_their_work() {
    let repo = Repo::new();
    let library = repo.root().join("library");
    fs::create_dir(&library).unwrap();
    git(&library, &["init", "-q", "-b", "main"]);
    commit_file(&library, "package.json");
    let main = repo.main();
    git(
        &main,
        &[
            "submodule",
            "--quiet",
            "add",
            library.to_str().unwrap(),
            "lib",
        ],
    );
    commit(&main, "a submodule");
    rest(&main);
    let module = main.join("lib");
    rest(&module);
    assert_eq!(risk(&module), RiskLevel::Safe);
    WORKING_DIRECTORIES.set(Some(vec![main.clone()]));
    let (busy, evidence) = judged(&module);
    assert_eq!(busy, RiskLevel::Review, "work around it");
    assert_eq!(evidence.last(), Some(&Evidence::WorkedIn));
    WORKING_DIRECTORIES.set(Some(elsewhere()));
    // git leaves edits inside a submodule out of its checkout's status.
    let file = module.join("package.json");
    fs::write(&file, "edited\n").unwrap();
    assert_eq!(risk(&main), RiskLevel::Review, "edited inside it");
    touch(&file, LONG_AGO);
    assert_eq!(risk(&main), RiskLevel::Safe);
    // A new worktree has the submodule's folder and nothing in it.
    let tree = repo.branch("with-submodule");
    assert!(!tree.join("lib/.git").exists());
    assert_eq!(risk(&tree), RiskLevel::Safe);
}

#[test]
fn a_repository_that_leads_back_to_itself_ends_in_use() {
    let repo = Repo::new();
    let main = repo.main();
    let head = git(&main, &["rev-parse", "HEAD"]);
    let entry = format!("160000,{},loop/main", head.trim());
    std::os::unix::fs::symlink("..", main.join("loop")).unwrap();
    git(&main, &["add", "loop"]);
    git(&main, &["commit", "-q", "-m", "a link"]);
    let info = main.join(".git/info/exclude");
    fs::write(info, "loop\n").unwrap();
    git(&main, &["rm", "-q", "--cached", "loop"]);
    git(&main, &["update-index", "--add", "--cacheinfo", &entry]);
    git(&main, &["commit", "-q", "-m", "a submodule behind it"]);
    rest(&main);
    assert_eq!(risk(&main), RiskLevel::Review);
}

#[test]
fn an_answer_for_some_days_is_not_one_for_others() {
    let repo = Repo::new();
    let main = repo.main();
    used(&main, 10 * DAY);
    fs::write(main.join("app.js"), "edited\n").unwrap();
    let ctx = ScanContext::unchecked();
    for days in [30, 7] {
        let (risk, _) = judge_tree(&RealRunner, &main, days, &ctx);
        assert_eq!(risk, RiskLevel::Review, "{days} days");
    }
}

#[test]
fn merged_means_the_default_branch_has_the_work() {
    let merged_now = |tree: &Path| {
        rest(tree);
        used(tree, 5 * HOUR);
        let (risk, evidence) = judged(tree);
        let merged = evidence.contains(&Evidence::MergedBranch);
        assert_eq!(risk == RiskLevel::Safe, merged);
        merged
    };
    let repo = Repo::new();
    let with_merge = repo.branch("with-merge");
    assert!(!merged_now(&with_merge), "not merged yet");
    repo.merge("with-merge");
    assert!(merged_now(&with_merge), "a merge commit");

    let idle = repo.worktree("no-commits");
    assert!(!merged_now(&idle), "no commits of its own");
    commit_file(&repo.main(), "later.js");
    git(&idle, &["merge", "-q", "--ff-only", "main"]);
    assert!(!merged_now(&idle), "pulled along, still none of its own");
    commit_file(&repo.main(), "even-later.js");
    git(&idle, &["rebase", "-q", "main"]);
    assert!(!merged_now(&idle), "rebased, still none of its own");
    commit_file(&idle, "thrown-away.js");
    git(&idle, &["reset", "-q", "--hard", "main"]);
    assert!(!merged_now(&idle), "its own work was dropped, not merged");

    // Its last commit is a merge of the base, made on it all the same.
    let updated = repo.worktree("updated");
    commit_file(&updated, "updated.js");
    commit_file(&repo.main(), "before-updated.js");
    git(&updated, &["merge", "-q", "main"]);
    assert!(!merged_now(&updated), "updated, not merged yet");
    repo.merge("updated");
    assert!(merged_now(&updated), "updated");
    // The next branch in the same worktree has done nothing yet.
    git(&updated, &["switch", "-q", "-c", "next"]);
    assert!(!merged_now(&updated), "a new branch on merged work");

    let squashed = repo.worktree("squashed");
    fs::write(squashed.join("app.js"), "squashed\n").unwrap();
    fs::write(squashed.join("new.js"), "new\n").unwrap();
    commit(&squashed, "work");
    repo.squash("squashed");
    fs::write(repo.main().join("other.js"), "other\n").unwrap();
    commit(&repo.main(), "later work elsewhere");
    assert!(merged_now(&squashed), "a squash merge");
    // Never the status that ticks a whole worktree for the Trash.
    assert!(!crate::worktrees::status::merged(
        &RealRunner,
        squashed.to_str().unwrap(),
        "squashed",
        "refs/heads/main"
    ));
    fs::write(repo.main().join("app.js"), "edited again\n").unwrap();
    commit(&repo.main(), "the same file");
    assert!(merged_now(&squashed), "whatever became of it later");

    // The base had already changed the same file when the squash landed.
    fs::write(repo.main().join("app.js"), "one\ntwo\nthree\nfour\n").unwrap();
    commit(&repo.main(), "a longer file");
    let behind = repo.worktree("behind");
    let not_taken = repo.worktree("not-taken");
    for tree in [&behind, &not_taken] {
        fs::write(tree.join("app.js"), "one\ntwo\nthree\nFOUR\n").unwrap();
        fs::write(tree.join("image"), [0, 1, 2]).unwrap();
        commit(tree, "work");
    }
    fs::write(repo.main().join("app.js"), "ONE\ntwo\nthree\nfour\n").unwrap();
    commit(&repo.main(), "its first line");
    fs::write(not_taken.join("image"), [0, 9, 9]).unwrap();
    commit(&not_taken, "another image");
    assert!(!merged_now(&behind), "not merged yet");
    fs::write(repo.main().join("app.js"), "ONE\ntwo\nthree\nFOUR\n").unwrap();
    fs::write(repo.main().join("image"), [0, 1, 2]).unwrap();
    commit(&repo.main(), "the squash");
    assert!(merged_now(&behind), "the same lines on another base");
    assert!(!merged_now(&not_taken), "the same files, another image");

    let detached = repo.root().join("detached");
    git(
        &repo.main(),
        &[
            "worktree",
            "add",
            "-q",
            "--detach",
            detached.to_str().unwrap(),
        ],
    );
    assert!(!merged_now(&detached), "detached, no work");
}

/// git's answer is read by its fields, and only an object's name goes back to
/// git: `--output=<file>` empties the file even in a command that only reads.
#[test]
fn a_path_on_the_base_is_never_an_argument_of_git() {
    let repo = Repo::new();
    let main = repo.main();
    let tree = repo.branch("work");
    let kept = repo.root().join("kept");
    fs::write(&kept, "mine\n").unwrap();
    let path = main.join(format!("0\u{1}--output={}", kept.display()));
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, "x\n").unwrap();
    fs::write(main.join("app.js"), "theirs\n").unwrap();
    commit(&main, "a path that reads as an option");
    used(&tree, 5 * HOUR);
    assert_eq!(risk(&tree), RiskLevel::Review);
    assert_eq!(fs::read_to_string(&kept).unwrap(), "mine\n");
    assert_eq!(fs::read_dir(repo.root()).unwrap().count(), 3);

    let name = "a".repeat(40);
    let file = ":100644 100644 0 1 M\0app.js\0";
    let own = BTreeMap::from([("app.js", "2")]);
    let taken = format!("{COMMIT}{name}\0\n{file}{COMMIT}--output=x\0\n{file}");
    assert_eq!(search(&taken, &own), Search::Alike(vec![&name]));
}

/// A file the base changes all the time costs a git for the newest only.
#[test]
fn few_of_the_commits_alike_are_compared() {
    let repo = Repo::new();
    let main = repo.main();
    fs::write(main.join("app.js"), "start\none\n").unwrap();
    commit(&main, "two lines");
    let tree = repo.worktree("one-file");
    fs::write(tree.join("app.js"), "start\nmine\n").unwrap();
    commit(&tree, "work");
    let tip = git(&main, &["rev-parse", "main"]);
    let mut history = String::new();
    for n in 0..3 * MOST_ALIKE {
        history +=
            "commit refs/heads/main\ncommitter t <t@example.invalid> 1700000000 +0000\ndata 1\nx\n";
        if n == 0 {
            history += &format!("from {tip}");
        }
        history += &format!("M 100644 inline app.js\ndata <<END\nversion {n}\none\nEND\n\n");
    }
    let stream = repo.root().join("history");
    fs::write(&stream, history).unwrap();
    let imported = Command::new(GIT)
        .arg("-C")
        .arg(&main)
        .args(["fast-import", "--quiet", "--force"])
        .stdin(fs::File::open(&stream).unwrap())
        .status()
        .unwrap();
    assert!(imported.success());
    rest(&tree);
    used(&tree, 5 * HOUR);
    let runner = Counting::default();
    let (risk, _) = judge_tree(&runner, &tree, DAYS, &ScanContext::unchecked());
    assert_eq!(risk, RiskLevel::Review);
    let asked = runner.0.load(Ordering::Relaxed);
    assert!((MOST_ALIKE..MOST_ALIKE + 20).contains(&asked), "{asked}");
    // The newest are the ones compared.
    git(&main, &["reset", "-q", "--hard"]);
    let last = format!("version {}\nmine\n", 3 * MOST_ALIKE - 1);
    fs::write(main.join("app.js"), last).unwrap();
    commit(&main, "the squash");
    assert_eq!(self::risk(&tree), RiskLevel::Safe);
}

#[test]
fn the_base_is_the_remotes_default_branch_as_last_fetched() {
    let merged_now = |tree: &Path| {
        rest(tree);
        used(tree, 5 * HOUR);
        risk(tree) == RiskLevel::Safe
    };
    let repo = Repo::new();
    let remote = repo.root().join("remote.git");
    let remote_arg = remote.to_str().unwrap().to_string();
    let main = repo.main();
    git(
        &repo.root(),
        &["init", "-q", "--bare", "-b", "main", "remote.git"],
    );
    git(&main, &["remote", "add", "origin", &remote_arg]);
    git(&main, &["push", "-q", "origin", "main"]);
    let tree = repo.branch("work");
    repo.squash("work");
    git(&main, &["push", "-q", "origin", "main"]);
    // The local branch falls behind, as it does when merges happen on GitHub.
    git(&main, &["reset", "-q", "--hard", "HEAD~1"]);
    assert!(merged_now(&tree), "origin/main has it");
    git(&main, &["update-ref", "-d", "refs/remotes/origin/main"]);
    assert!(!merged_now(&tree), "the stale local branch does not");
    // Another default branch, named by origin/HEAD.
    git(&main, &["push", "-q", "origin", "work:trunk"]);
    git(&main, &["remote", "set-head", "origin", "trunk"]);
    assert!(merged_now(&tree), "origin/HEAD names it");
    git(&main, &["worktree", "add", "-q", "-b", "trunk", "../trunk"]);
    assert!(!merged_now(&repo.root().join("trunk")), "the base itself");
    // No base at all.
    git(&main, &["remote", "set-head", "origin", "-d"]);
    git(&main, &["update-ref", "-d", "refs/remotes/origin/trunk"]);
    git(&main, &["branch", "-q", "-m", "main", "develop"]);
    assert!(!merged_now(&tree), "no base");
}

/// AC3: nothing here writes an object, a ref or an index.
#[test]
fn judging_writes_nothing_into_the_repository() {
    let repo = Repo::new();
    let tree = repo.branch("read-only");
    repo.squash("read-only");
    fs::write(tree.join("untracked.js"), "x\n").unwrap();
    touch(&tree.join("untracked.js"), 5 * HOUR);
    let index = admin_dir(&tree).unwrap().join("index");
    // Stat data git would refresh when it writes the index.
    touch(&tree.join("app.js"), 5 * HOUR);
    let state = || {
        (
            git(&tree, &["count-objects", "-v"]),
            git(&tree, &["for-each-ref"]),
            fs::read(&index).unwrap(),
            fs::metadata(&index).unwrap().modified().unwrap(),
        )
    };
    let before = state();
    let (risk, evidence) = judged(&tree);
    assert_eq!(risk, RiskLevel::Safe);
    assert!(evidence.contains(&Evidence::MergedBranch));
    assert_eq!(state(), before);
}

#[test]
fn a_repository_is_asked_once_per_scan() {
    let repo = Repo::new();
    let tree = repo.branch("once");
    repo.squash("once");
    used(&tree, 5 * HOUR);
    let runner = Counting::default();
    let ctx = ScanContext::unchecked();
    let ask = |ctx: &ScanContext<'_>| {
        let (risk, _) = judge_tree(&runner, &tree, DAYS, ctx);
        assert_eq!(risk, RiskLevel::Safe);
        runner.0.load(Ordering::Relaxed)
    };
    let first = ask(&ctx);
    assert_eq!(ask(&ctx), first, "the second folder asks no git");
    assert_eq!(ask(&ScanContext::unchecked()), 2 * first);
    // A checkout in use costs none.
    used(&tree, HOUR);
    let ctx = ScanContext::unchecked();
    judge_tree(&runner, &tree, DAYS, &ctx);
    assert_eq!(runner.0.load(Ordering::Relaxed), 2 * first);
}

/// AC4: what came back into use since the scan stays, and is still there.
#[test]
fn a_project_used_since_the_scan_is_skipped() {
    let repo = Repo::new();
    let tree = repo.branch("since");
    fs::create_dir(tree.join("node_modules")).unwrap();
    WORKING_DIRECTORIES.set(Some(elsewhere()));
    let provider = NodeModules::with_options(&options(&repo.root()), Arc::new(RealRunner));
    let found = provider.discover(&ScanContext::unchecked()).unwrap();
    let item = found
        .iter()
        .find(|item| item.path.starts_with(&tree))
        .unwrap();
    assert_eq!(item.risk, RiskLevel::Safe);
    let run = ScanContext::unchecked();
    assert_eq!(provider.recheck_idle(item, &run), Ok(()));
    // The same run: a process that started after its first folder went.
    WORKING_DIRECTORIES.set(Some(vec![tree.clone()]));
    assert_eq!(
        provider.recheck_idle(item, &run),
        Err(USED_SINCE.to_string())
    );
    WORKING_DIRECTORIES.set(Some(elsewhere()));
    fs::write(tree.join("app.js"), "edited\n").unwrap();
    assert_eq!(
        provider.recheck_idle(item, &ScanContext::unchecked()),
        Err(USED_SINCE.to_string())
    );
    assert!(item.path.is_dir());
}

/// What no build gives back is listed as idle too, so it goes only while its
/// project still is; one in use at the scan goes, ticked as that.
#[test]
fn what_is_hard_to_get_back_is_skipped_once_its_project_is_used() {
    let repo = Repo::new();
    let main = repo.main();
    fs::remove_file(main.join("package-lock.json")).unwrap();
    fs::write(main.join(".gitignore"), "node_modules\ntool\n").unwrap();
    commit(&main, "no lockfile");
    rest(&main);
    let venv = main.join("tool/.venv");
    fs::create_dir_all(&venv).unwrap();
    fs::write(venv.join("pyvenv.cfg"), "home = x").unwrap();
    touch(&venv.join("pyvenv.cfg"), LONG_AGO);
    fs::create_dir(main.join("node_modules")).unwrap();
    WORKING_DIRECTORIES.set(Some(elsewhere()));
    let options = options(&repo.root());
    let runner: Arc<dyn CommandRunner> = Arc::new(RealRunner);
    let providers: [Box<dyn CleanProvider>; 2] = [
        Box::new(NodeModules::with_options(&options, runner.clone())),
        Box::new(PythonCaches::with_options(&options, runner)),
    ];
    for provider in &providers {
        let ask = || -> CleanItem {
            let found = provider.discover(&ScanContext::unchecked()).unwrap();
            let [item] = <[CleanItem; 1]>::try_from(found).unwrap();
            assert_eq!(item.risk, RiskLevel::Review);
            assert!(item.evidence.contains(&Evidence::HardToRestore));
            item
        };
        let again = |item: &CleanItem| provider.recheck_idle(item, &ScanContext::unchecked());
        let used_since = Err(USED_SINCE.to_string());
        let item = ask();
        assert!(item.evidence.contains(&Evidence::IdleProject), "{item:?}");
        assert_eq!(again(&item), Ok(()));

        WORKING_DIRECTORIES.set(Some(vec![main.clone()]));
        assert_eq!(again(&item), used_since, "a process works there");
        WORKING_DIRECTORIES.set(Some(elsewhere()));
        fs::write(main.join("app.js"), "edited\n").unwrap();
        assert_eq!(again(&item), used_since, "a file was edited");

        let in_use = ask();
        assert!(!in_use.evidence.contains(&Evidence::IdleProject));
        assert_eq!(again(&in_use), Ok(()), "ticked by hand as one in use");
        git(&main, &["checkout", "-q", "--", "app.js"]);
        rest(&main);
    }
}

#[cfg(target_os = "macos")]
#[test]
fn a_real_process_is_seen_working() {
    let repo = Repo::new();
    let tree = repo.branch("process");
    WORKING_DIRECTORIES.set(None);
    assert_eq!(judged(&tree).0, RiskLevel::Safe, "{:?}", judged(&tree));
    let mut child = Command::new("/bin/sleep")
        .arg("30")
        .current_dir(&tree)
        .spawn()
        .unwrap();
    let (risk, evidence) = judged(&tree);
    child.kill().unwrap();
    child.wait().unwrap();
    assert_eq!(risk, RiskLevel::Review);
    assert!(evidence.contains(&Evidence::WorkedIn));
}

/// A build does not bring a virtualenv back, so it waits the chosen days
/// with a clean work tree even in a worktree; `node_modules` beside it goes.
#[test]
fn a_virtualenv_keeps_the_other_rule() {
    let repo = Repo::new();
    let tree = repo.branch("venv");
    fs::write(tree.join("pyproject.toml"), "").unwrap();
    commit(&tree, "python");
    rest(&tree);
    touch(&tree.join("pyproject.toml"), 2 * DAY);
    fs::create_dir(tree.join("node_modules")).unwrap();
    fs::create_dir(tree.join(".venv")).unwrap();
    fs::write(tree.join(".venv/pyvenv.cfg"), "home = x").unwrap();
    WORKING_DIRECTORIES.set(Some(elsewhere()));
    let options = options(&tree);
    let runner: Arc<dyn CommandRunner> = Arc::new(RealRunner);
    let providers: [Box<dyn CleanProvider>; 2] = [
        Box::new(NodeModules::with_options(&options, runner.clone())),
        Box::new(PythonCaches::with_options(&options, runner)),
    ];
    let risks: Vec<_> = providers
        .iter()
        .flat_map(|provider| provider.discover(&ScanContext::unchecked()).unwrap())
        .map(|item| (item.path.file_name().unwrap().to_owned(), item.risk))
        .collect();
    assert_eq!(
        risks,
        [
            ("node_modules".into(), RiskLevel::Safe),
            (".venv".into(), RiskLevel::Review)
        ]
    );
}

/// What the scan ticks the run takes: a virtualenv is judged again by the days
/// chosen, not the CLI's, and never goes while a process works in its project.
#[test]
fn a_virtualenv_is_judged_again_as_the_scan_judged_it() {
    let repo = Repo::new();
    let main = repo.main();
    commit_file(&main, "pyproject.toml");
    let outside = repo.root().join("outside");
    for folder in [&main, &outside] {
        fs::create_dir_all(folder.join(".venv")).unwrap();
        fs::write(folder.join(".venv/pyvenv.cfg"), "home = x").unwrap();
    }
    fs::write(outside.join("pyproject.toml"), "").unwrap();
    rest(&main);
    touch(&main.join("pyproject.toml"), 10 * DAY);
    let options = options(&repo.root());
    assert!(options.idle_days > 10 && options.build_output_safe_days < 10);
    let provider = PythonCaches::with_options(&options, Arc::new(RealRunner));
    let ask = || {
        let mut found = provider.discover(&ScanContext::unchecked()).unwrap();
        found.sort_by(|a, b| a.path.cmp(&b.path));
        <[CleanItem; 2]>::try_from(found).unwrap()
    };
    let again = |item: &CleanItem| provider.recheck_idle(item, &ScanContext::unchecked());
    let used_since = Err(USED_SINCE.to_string());

    let [inside, loose] = ask();
    assert_eq!(inside.risk, RiskLevel::Safe);
    assert_eq!(again(&inside), Ok(()));
    // Nobody works there by the new rule, but the older one asks for a clean
    // work tree, and no build brings a virtualenv back.
    fs::write(main.join("app.js"), "edited\n").unwrap();
    touch(&main.join("app.js"), LONG_AGO);
    assert_eq!(risk(&main), RiskLevel::Safe);
    assert_eq!(again(&inside), used_since);
    git(&main, &["checkout", "-q", "--", "app.js"]);
    rest(&main);
    // Ticked by hand, like other output that is not Safe.
    assert_eq!(loose.risk, RiskLevel::Review);
    assert_eq!(again(&loose), Ok(()));

    WORKING_DIRECTORIES.set(Some(vec![main.clone(), outside.clone()]));
    assert_eq!(again(&inside), used_since);
    assert_eq!(again(&loose), used_since);
    for item in ask() {
        assert_eq!(item.risk, RiskLevel::Review);
        assert!(item.evidence.contains(&Evidence::WorkedIn));
        assert!(!item.evidence.contains(&Evidence::NotGitRepo));
        assert_eq!(again(&item), Ok(()), "ticked by hand all the same");
    }
    // Nobody was seen, so the row must not say so, and the run asks again.
    WORKING_DIRECTORIES.set(Some(Vec::new()));
    for item in ask() {
        assert_eq!(item.risk, RiskLevel::Review);
        assert!(!item.evidence.contains(&Evidence::WorkedIn));
        assert_eq!(again(&item), used_since);
    }
    WORKING_DIRECTORIES.set(Some(elsewhere()));

    // A worktree runs on the main checkout's.
    let tree = repo.worktree("borrower");
    std::os::unix::fs::symlink(main.join(".venv"), tree.join(".venv")).unwrap();
    assert_eq!(ask()[0].risk, RiskLevel::Safe, "linked, and quiet as well");
    used(&tree, HOUR);
    assert_eq!(ask()[0].risk, RiskLevel::Review);
    assert_eq!(again(&inside), used_since);
}

/// A `__pycache__` follows the rule with no manifest beside it, and stays
/// when its project came back into use.
#[test]
fn a_pycache_follows_the_rule_without_a_manifest() {
    let repo = Repo::new();
    let tree = repo.branch("pycache");
    let outside = repo.root().join("outside");
    for folder in [&tree, &outside] {
        fs::create_dir_all(folder.join("src/__pycache__")).unwrap();
    }
    WORKING_DIRECTORIES.set(Some(elsewhere()));
    let ask = |options: &CleanOptions| {
        let provider = PythonCaches::with_options(options, Arc::new(RealRunner));
        let mut found = provider.discover(&ScanContext::unchecked()).unwrap();
        found.sort_by(|a, b| a.path.cmp(&b.path));
        (provider, found)
    };
    let options = options(&repo.root());
    let (provider, found) = ask(&options);
    let [loose, item] = found.as_slice() else {
        panic!("{found:?}");
    };
    assert_eq!(loose.risk, RiskLevel::Review);
    assert_eq!(loose.evidence, [Evidence::NotGitRepo]);
    assert_eq!(item.risk, RiskLevel::Safe);
    let run = ScanContext::unchecked();
    assert_eq!(provider.recheck_idle(item, &run), Ok(()));
    assert_eq!(provider.recheck_idle(loose, &run), Ok(()));
    used(&tree, HOUR);
    assert_eq!(
        provider.recheck_idle(item, &ScanContext::unchecked()),
        Err(USED_SINCE.to_string())
    );
    // Off, every one waits for its owner, as before.
    let (_, found) = ask(&CleanOptions {
        quiet_worktrees: false,
        ..options
    });
    assert!(found
        .iter()
        .all(|item| item.risk == RiskLevel::Review && item.evidence.is_empty()));
}

/// The app's options for one folder, with the rule on.
fn options(root: &Path) -> CleanOptions {
    CleanOptions {
        include_review: true,
        all_build_output: true,
        quiet_worktrees: true,
        root: Some(root.to_path_buf()),
        ..CleanOptions::default()
    }
}
