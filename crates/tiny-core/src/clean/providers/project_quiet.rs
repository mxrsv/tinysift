//! Whether anyone still works in a project, for the build output Smart Clean
//! ticks ahead (`CleanOptions::quiet_worktrees`, D2 of
//! `docs/specs/2026-12-24-smart-clean-build-output.md`).
//!
//! `project_activity` asks for days without a trace of work and a clean work
//! tree. Coding agents leave worktrees behind within hours, often with
//! uncommitted files, and only build output goes here, so this rule asks when
//! the work stopped instead: the newest of the last commit, the work tree's
//! `HEAD` and index, the manifest and every uncommitted file. A folder a
//! process works in is in use whatever its age, and so is a main checkout
//! while a worktree runs on its output. Anything that cannot be read or asked
//! counts as in use: a wrong answer costs its owner a rebuild.

use std::cell::{OnceCell, RefCell};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};

use super::project_activity::{
    git_answer_cached, last_commit_cached, now_secs, status_runs_no_filter, unix_secs,
    work_tree_root, SECS_PER_DAY, USED_SINCE,
};
use crate::clean::projects::is_linked_worktree;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{Evidence, RiskLevel};
use crate::error::Result;
use crate::processes::working_dir::all_working_directories;
use crate::runner::CommandRunner;
use crate::worktrees::repo::{locate, pointed_git_dir};
use crate::worktrees::status::BusyFolders;

/// A merged worktree is Safe once quiet for longer than this.
const MERGED_QUIET_SECS: i64 = 4 * 3_600;
/// Any other linked worktree is Safe once quiet for longer than this.
const WORKTREE_QUIET_SECS: i64 = SECS_PER_DAY;

/// Every uncommitted file by name, a rename as its two paths, whatever the
/// user's config hides: a file edited inside a new folder leaves the folder's
/// own time alone.
const EVERY_CHANGE: [&str; 8] = [
    "status",
    "--porcelain",
    "-z",
    "--no-renames",
    "--untracked-files=all",
    "--ignore-submodules=all",
    "--",
    ".",
];
/// `XY ` before each path in `EVERY_CHANGE`'s output.
const CODE_LEN: usize = 3;

/// Each changed file with its blobs, by path.
const BLOBS: [&str; 4] = ["--raw", "-z", "--no-abbrev", "--no-renames"];
/// Starts a commit in `TAKEN`'s answer. A path holding it only hides a merge.
const COMMIT: char = '\u{1}';
/// What the base took in, one merge at a time, the oldest first. A worktree
/// lives for days, so the newest commits are enough.
const TAKEN: [&str; 6] = [
    "log",
    "--first-parent",
    "-m",
    "--reverse",
    "--max-count=2000",
    "--format=%x01%H",
];
/// What changed, line by line, running no program the config names.
const PATCH: [&str; 9] = [
    "diff-tree",
    "-r",
    "-p",
    "-U0",
    "--full-index",
    "--no-color",
    "--no-renames",
    "--no-ext-diff",
    "--no-textconv",
];
/// How a branch's reflog names the moves that add a commit to it. A pull, a
/// fast-forward, a reset or a rebase may only bring in the base's.
const COMMITTING: [&str; 4] = ["commit", "cherry-pick", "revert", "am"];
/// Its tools look for `node_modules` in the folders above, too.
const NODE_MANIFEST: &str = "package.json";

/// Where a repository's default branch may be, the best first. The remote's
/// copy as last fetched: a local one is often behind it.
const BASES: [&str; 5] = [
    "refs/remotes/origin/HEAD",
    "refs/remotes/origin/main",
    "refs/remotes/origin/master",
    "refs/heads/main",
    "refs/heads/master",
];

/// What one scan, or one run, asked about work trees: each is asked once.
#[derive(Default)]
pub(crate) struct QuietAnswers {
    /// `None` when the processes could not be listed.
    busy: OnceCell<Option<BusyFolders>>,
    /// By the days a main checkout needs too: a read stops at the first trace
    /// recent enough for them.
    work_trees: RefCell<BTreeMap<(PathBuf, u64), WorkTree>>,
    merged: RefCell<BTreeMap<PathBuf, bool>>,
    /// By the repository's shared git directory.
    bases: RefCell<BTreeMap<PathBuf, Option<Base>>>,
}

/// The git half of a project's last activity.
#[derive(Debug, Clone, Copy)]
struct WorkTree {
    /// Safe after hours rather than the days of a main checkout.
    brief: bool,
    committed_at: Option<i64>,
    /// The newest trace of work, or one new enough to settle it. `None` when
    /// it cannot be told.
    last_at: Option<i64>,
}

#[derive(Debug, Clone)]
struct Base {
    reference: String,
    /// The branch's name without its remote.
    branch: String,
}

/// The folder build output came from.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Project<'a> {
    folder: &'a Path,
    /// What the tool that wrote it reads. A `__pycache__` needs none.
    manifest: Option<&'a Path>,
}

impl<'a> Project<'a> {
    /// `None` only for a path with no folder above it.
    pub(crate) fn of_manifest(manifest: &'a Path) -> Option<Self> {
        Some(Self {
            folder: manifest.parent()?,
            manifest: Some(manifest),
        })
    }

    pub(crate) fn holding(folder: &'a Path) -> Self {
        Self {
            folder,
            manifest: None,
        }
    }
}

/// Safe when nobody works in `project` any more, with the facts behind the
/// answer; `days` is what a main checkout needs. Review otherwise, and
/// outside git (`Evidence::NotGitRepo`), where only the manifest's age is
/// known. `Err` only when git cannot run at all.
pub(crate) fn judge(
    runner: &dyn CommandRunner,
    project: Project<'_>,
    days: u64,
    ctx: &ScanContext<'_>,
) -> Result<(RiskLevel, Vec<Evidence>)> {
    judge_among(runner, project, days, busy_folders(ctx), ctx)
}

/// Whether a process works in the project as the scan saw it, or that cannot
/// be told.
pub(crate) fn is_worked_in(project: Project<'_>, ctx: &ScanContext<'_>) -> bool {
    worked_in(busy_folders(ctx), project.folder)
}

/// `is_worked_in` right before `project`'s output goes.
pub(crate) fn refuse_if_worked_in(project: Project<'_>) -> std::result::Result<(), String> {
    match worked_in(busy_now().as_ref(), project.folder) {
        true => Err(USED_SINCE.into()),
        false => Ok(()),
    }
}

/// `recheck_idle` under this rule. The processes are read again for every
/// folder, since a run can last minutes; git is asked once per run.
pub(crate) fn refuse_if_in_use(
    runner: &dyn CommandRunner,
    project: Project<'_>,
    days: u64,
    run: &ScanContext<'_>,
) -> std::result::Result<(), String> {
    match judge_among(runner, project, days, busy_now().as_ref(), run) {
        Ok((RiskLevel::Safe, _)) => Ok(()),
        Ok(_) => Err(USED_SINCE.into()),
        Err(e) => Err(e.to_string()),
    }
}

fn judge_among(
    runner: &dyn CommandRunner,
    Project { folder, manifest }: Project<'_>,
    days: u64,
    busy: Option<&BusyFolders>,
    ctx: &ScanContext<'_>,
) -> Result<(RiskLevel, Vec<Evidence>)> {
    let review = |evidence| Ok((RiskLevel::Review, evidence));
    let mut evidence = Vec::new();
    let mut edited_at = None;
    if let Some(manifest) = manifest {
        let (Some(file), Some(at)) = (manifest.file_name(), unix_secs(manifest)) else {
            return review(evidence);
        };
        evidence.push(Evidence::ManifestModified {
            file: file.to_string_lossy().into_owned(),
            at,
        });
        edited_at = Some(at);
    }
    if worked_in(busy, folder) {
        evidence.extend(busy.map(|_| Evidence::WorkedIn));
        return review(evidence);
    }
    let Some(root) = work_tree_root(folder) else {
        evidence.push(Evidence::NotGitRepo);
        return review(evidence);
    };
    let tree = work_tree(runner, root, days, ctx)?;
    evidence.extend(tree.committed_at.map(|at| Evidence::LastCommit { at }));
    let Some(last_at) = tree.last_at.filter(|_| !ctx.is_cancelled()) else {
        return review(evidence);
    };
    let mut last_at = edited_at.map_or(last_at, |at| last_at.max(at));
    let enough = enough(tree.brief, days);
    if now_secs() - last_at > enough {
        let node = manifest.is_some_and(|m| m.file_name().is_some_and(|f| f == NODE_MANIFEST));
        let Some(borrowers) = borrowers(root, folder, node) else {
            return review(evidence);
        };
        for borrower in borrowers {
            if worked_in(busy, &borrower) {
                evidence.push(Evidence::WorkedIn);
                return review(evidence);
            }
            let Some(at) = work_tree(runner, &borrower, days, ctx)?.last_at else {
                return review(evidence);
            };
            last_at = last_at.max(at);
        }
    }
    evidence.push(Evidence::LastActivity { at: last_at });
    let quiet = now_secs() - last_at;
    if quiet > enough {
        return Ok((RiskLevel::Safe, evidence));
    }
    if tree.brief && quiet > MERGED_QUIET_SECS && merged(runner, root, ctx)? {
        evidence.push(Evidence::MergedBranch);
        return Ok((RiskLevel::Safe, evidence));
    }
    review(evidence)
}

/// Whether a process works in the work tree holding `folder` (`folder` itself
/// outside git) or, for a submodule, in the checkout around it. An unknown
/// `busy` says yes.
fn worked_in(busy: Option<&BusyFolders>, folder: &Path) -> bool {
    let Some(busy) = busy else {
        return true;
    };
    let mut top = work_tree_root(folder).unwrap_or(folder);
    loop {
        if busy.contains(top) {
            return true;
        }
        let submodule = fs::symlink_metadata(top.join(".git")).is_ok_and(|meta| meta.is_file())
            && !is_linked_worktree(top);
        match top.parent().and_then(work_tree_root).filter(|_| submodule) {
            Some(around) => top = around,
            None => return false,
        }
    }
}

/// The linked worktrees that run on output in `folder` of the main checkout
/// at `root`: those inside `folder`, when `node` finds its packages upwards,
/// and those whose own `folder` holds a link into the checkout. Empty for a
/// linked worktree. `None` when they cannot be read.
fn borrowers(root: &Path, folder: &Path, node: bool) -> Option<Vec<PathBuf>> {
    if is_linked_worktree(root) {
        return Some(Vec::new());
    }
    let entries = match fs::read_dir(admin_dir(root)?.join("worktrees")) {
        Ok(entries) => entries,
        Err(e) if e.kind() == ErrorKind::NotFound => return Some(Vec::new()),
        Err(_) => return None,
    };
    let real_root = fs::canonicalize(root).ok()?;
    let real_folder = fs::canonicalize(folder).ok()?;
    let within = real_folder.strip_prefix(&real_root).ok()?;
    let mut found = Vec::new();
    for entry in entries {
        let entry = entry.ok()?.path();
        let pointer = fs::read_to_string(entry.join("gitdir")).ok()?;
        let worktree = match fs::canonicalize(entry.join(pointer.trim()).parent()?) {
            Ok(worktree) => worktree,
            // One that is gone runs on nothing.
            Err(e) if e.kind() == ErrorKind::NotFound => continue,
            Err(_) => return None,
        };
        let inside = node && worktree.starts_with(&real_folder);
        if inside || links_into(&worktree.join(within), &real_root, &worktree) {
            found.push(worktree);
        }
    }
    Some(found)
}

/// Whether `folder` directly holds a link that leads into `root` and out of
/// `worktree`.
fn links_into(folder: &Path, root: &Path, worktree: &Path) -> bool {
    let Ok(entries) = fs::read_dir(folder) else {
        return false;
    };
    entries
        .flatten()
        .filter(|entry| entry.file_type().is_ok_and(|kind| kind.is_symlink()))
        .filter_map(|entry| fs::canonicalize(entry.path()).ok())
        .any(|target| target.starts_with(root) && !target.starts_with(worktree))
}

/// The quiet, in seconds, after which a work tree is Safe merged or not.
/// Saturates: days too many to count are never reached.
fn enough(brief: bool, days: u64) -> i64 {
    match brief {
        true => WORKTREE_QUIET_SECS,
        false => i64::try_from(days)
            .unwrap_or(i64::MAX)
            .saturating_mul(SECS_PER_DAY),
    }
}

fn work_tree(
    runner: &dyn CommandRunner,
    root: &Path,
    days: u64,
    ctx: &ScanContext<'_>,
) -> Result<WorkTree> {
    let key = (root.to_path_buf(), days);
    let known = ctx.quiet().work_trees.borrow().get(&key).copied();
    if let Some(known) = known {
        return Ok(known);
    }
    let read = read_work_tree(runner, root, days, ctx)?;
    if !ctx.is_cancelled() {
        ctx.quiet().work_trees.borrow_mut().insert(key, read);
    }
    Ok(read)
}

/// Reads the cheap facts first and stops at one recent enough to keep the
/// work tree in use, so the trees being worked in cost no git.
fn read_work_tree(
    runner: &dyn CommandRunner,
    root: &Path,
    days: u64,
    ctx: &ScanContext<'_>,
) -> Result<WorkTree> {
    // git is not asked about edits inside a submodule, so hours prove nothing.
    let submodules = fs::symlink_metadata(root.join(".gitmodules")).is_ok();
    let brief = is_linked_worktree(root) && !submodules;
    let mut tree = WorkTree {
        brief,
        committed_at: None,
        last_at: None,
    };
    let least = if brief {
        MERGED_QUIET_SECS
    } else {
        enough(brief, days)
    };
    let now = now_secs();
    let settles = |at: i64| now - at <= least;

    let Some(admin) = admin_dir(root) else {
        return Ok(tree);
    };
    let touched = (
        unix_secs(&admin.join("HEAD")),
        unix_secs(&admin.join("index")),
    );
    let (Some(head_at), Some(index_at)) = touched else {
        return Ok(tree);
    };
    let mut last_at = head_at.max(index_at);
    if settles(last_at) {
        tree.last_at = Some(last_at);
        return Ok(tree);
    }

    let Some(dir) = root.to_str().filter(|_| !ctx.is_cancelled()) else {
        return Ok(tree);
    };
    let Some(committed_at) = last_commit_cached(runner, root, dir, ctx)? else {
        return Ok(tree);
    };
    tree.committed_at = Some(committed_at);
    last_at = last_at.max(committed_at);
    if settles(last_at) {
        tree.last_at = Some(last_at);
        return Ok(tree);
    }

    if ctx.is_cancelled() || !status_runs_no_filter(runner, root, dir, ctx)? {
        return Ok(tree);
    }
    let Ok(changes) = git_answer_cached(runner, root, dir, &EVERY_CHANGE, ctx)? else {
        return Ok(tree);
    };
    for change in changes.split('\0').filter(|change| !change.is_empty()) {
        let Some(path) = change.get(CODE_LEN..) else {
            return Ok(tree);
        };
        // git lists a repository inside the work tree as one folder.
        let at = match path.strip_suffix('/').map(|nested| root.join(nested)) {
            // It is a project of its own (`borrowers` where it is not).
            Some(nested) if is_linked_worktree(&nested) => continue,
            Some(nested) if fs::symlink_metadata(nested.join(".git")).is_ok() => {
                work_tree(runner, &nested, days, ctx)?.last_at
            }
            _ => changed_at(root, path),
        };
        let Some(at) = at else {
            return Ok(tree);
        };
        last_at = last_at.max(at);
        if settles(last_at) {
            break;
        }
    }
    tree.last_at = Some(last_at);
    Ok(tree)
}

/// The folder holding the work tree's own `HEAD` and index.
fn admin_dir(root: &Path) -> Option<PathBuf> {
    let dot_git = root.join(".git");
    if fs::symlink_metadata(&dot_git).ok()?.is_dir() {
        return Some(dot_git);
    }
    pointed_git_dir(root)
}

/// When an uncommitted file last changed. One that is gone counts by the
/// nearest folder left, whose own time its removal moved.
fn changed_at(root: &Path, file: &str) -> Option<i64> {
    let mut path = root.join(file);
    while path != root {
        match fs::symlink_metadata(&path) {
            Ok(_) => break,
            Err(e) if matches!(e.kind(), ErrorKind::NotFound | ErrorKind::NotADirectory) => {
                path.pop();
            }
            Err(_) => return None,
        }
    }
    unix_secs(&path)
}

/// Whether the work the linked worktree at `root` committed is on the
/// repository's default branch, a squash merge included. Only for build
/// output: a worktree itself goes to the Trash by
/// `worktrees::WorktreeStatus::Merged`, which a squash merge never is.
fn merged(runner: &dyn CommandRunner, root: &Path, ctx: &ScanContext<'_>) -> Result<bool> {
    let known = ctx.quiet().merged.borrow().get(root).copied();
    if let Some(known) = known {
        return Ok(known);
    }
    let answer = is_merged(runner, root, ctx)?;
    if !ctx.is_cancelled() {
        let mut merged = ctx.quiet().merged.borrow_mut();
        merged.insert(root.to_path_buf(), answer);
    }
    Ok(answer)
}

/// Only reads commits and trees: `git commit-tree` and `git merge-tree
/// --write-tree`, the usual ways to find a squash merge, write objects.
fn is_merged(runner: &dyn CommandRunner, root: &Path, ctx: &ScanContext<'_>) -> Result<bool> {
    let Some(dir) = root.to_str() else {
        return Ok(false);
    };
    let Some(base) = base(runner, root, dir, ctx)? else {
        return Ok(false);
    };
    let ask = |args: &[&str]| -> Result<Option<String>> {
        if ctx.is_cancelled() {
            return Ok(None);
        }
        Ok(git_answer_cached(runner, root, dir, args, ctx)?.ok())
    };
    // None while detached.
    let branch = ask(&["symbolic-ref", "-q", "HEAD"])?
        .and_then(|head| Some(head.trim().strip_prefix("refs/heads/")?.to_string()));
    if branch.as_ref() == Some(&base.branch) {
        return Ok(false);
    }
    let Some(head) = ask(&["rev-parse", "--verify", "--quiet", "HEAD"])? else {
        return Ok(false);
    };
    let Some(fork) = ask(&["merge-base", "HEAD", &base.reference])? else {
        return Ok(false);
    };
    let (head, fork) = (head.trim(), fork.trim());
    if head == fork {
        // Everything here is on the base. Without a commit of its own the
        // branch was never merged: it only started there or was pulled along.
        let Some(branch) = branch else {
            return Ok(false);
        };
        let reference = format!("refs/heads/{branch}");
        let moves = ask(&["log", "-g", "--format=%gs", &reference, "--"])?;
        return Ok(moves.is_some_and(|moves| {
            moves
                .lines()
                .any(|how| COMMITTING.iter().any(|own| how.starts_with(own)))
        }));
    }
    let own = ask(&[&["diff-tree", "-r"], &BLOBS[..], &[fork, head, "--"]].concat())?;
    let Some(own) = own.filter(|own| !own.is_empty()) else {
        return Ok(false);
    };
    let own: BTreeMap<&str, &str> = blobs(&own).collect();
    let since = format!("{fork}..{}", base.reference);
    let taken = ask(&[&TAKEN[..], &BLOBS[..], &[&since, "--"]].concat())?;
    let Some(taken) = taken else {
        return Ok(false);
    };
    let alike = match search(&taken, &own) {
        Search::AllThere => return Ok(true),
        Search::Alike(commits) if commits.is_empty() => return Ok(false),
        Search::Alike(commits) => commits,
    };
    // Squashed onto a base that had changed the same files: the same lines.
    let change = |from: &str, to: &str| -> Result<Option<Vec<String>>> {
        let patch = ask(&[&PATCH[..], &[from, to, "--"]].concat())?;
        Ok(patch.map(|patch| changed_lines(&patch)))
    };
    let Some(mine) = change(fork, head)? else {
        return Ok(false);
    };
    for commit in alike {
        if change(&format!("{commit}^"), commit)?.as_ref() == Some(&mine) {
            return Ok(true);
        }
    }
    Ok(false)
}

/// What `search` found of a branch on the base.
#[derive(Debug, PartialEq, Eq)]
enum Search<'a> {
    /// After some commit every file the branch changed read as on the branch,
    /// whatever became of them later.
    AllThere,
    /// The commits that changed exactly the files the branch did.
    Alike(Vec<&'a str>),
}

/// Reads `TAKEN`'s answer, the base's commits since the branch left it, the
/// oldest first; `own` names the files the branch changed, each with its blob.
fn search<'a>(taken: &'a str, own: &BTreeMap<&str, &str>) -> Search<'a> {
    let mut apart: BTreeSet<&str> = own.keys().copied().collect();
    let mut alike = Vec::new();
    for commit in taken.split(COMMIT).skip(1) {
        let (hash, files) = commit.split_once('\0').unwrap_or((commit, ""));
        let files: BTreeMap<&str, &str> = blobs(files).collect();
        for (path, blob) in &files {
            match own.get(path) {
                Some(mine) if mine == blob => {
                    apart.remove(path);
                }
                Some(_) => {
                    apart.insert(path);
                }
                None => {}
            }
        }
        if apart.is_empty() {
            return Search::AllThere;
        }
        if files.keys().eq(own.keys()) {
            alike.push(hash);
        }
    }
    Search::Alike(alike)
}

/// Each path in git's raw output (`BLOBS`) with its new blob: `:<old mode>
/// <new mode> <old blob> <new blob> <letter>`, then the path.
fn blobs(raw: &str) -> impl Iterator<Item = (&str, &str)> {
    let mut fields = raw.split('\0');
    std::iter::from_fn(move || {
        let blob = fields.next()?.trim_start().split(' ').nth(3)?;
        Some((fields.next()?, blob))
    })
}

/// The lines `PATCH` adds and removes under each file's name, without where
/// they stand. A binary file counts by its blobs.
fn changed_lines(patch: &str) -> Vec<String> {
    let mut lines = Vec::new();
    let mut blobs = "";
    for line in patch.lines() {
        if line.starts_with("index ") {
            blobs = line;
        } else if line.starts_with("Binary files ") {
            lines.push(blobs.to_string());
        } else if !line.starts_with("@@ ") {
            lines.push(line.to_string());
        }
    }
    lines
}

/// The repository's default branch, asked once for all its worktrees. Never
/// fetched, so a merge shows once the owner or a tool fetched it.
fn base(
    runner: &dyn CommandRunner,
    root: &Path,
    dir: &str,
    ctx: &ScanContext<'_>,
) -> Result<Option<Base>> {
    let Some(repository) = locate(root).map(|location| location.git_dir) else {
        return Ok(None);
    };
    let known = ctx.quiet().bases.borrow().get(&repository).cloned();
    if let Some(known) = known {
        return Ok(known);
    }
    let mut args = vec!["for-each-ref", "--format=%(refname) %(symref)"];
    args.extend(BASES);
    let Ok(listed) = git_answer_cached(runner, root, dir, &args, ctx)? else {
        return Ok(None);
    };
    let found = BASES.iter().find_map(|reference| {
        let (_, target) = listed
            .lines()
            .filter_map(|line| line.split_once(' '))
            .find(|(name, _)| name == reference)?;
        let full = if target.is_empty() { reference } else { target };
        let branch = full
            .strip_prefix("refs/remotes/origin/")
            .or_else(|| full.strip_prefix("refs/heads/"))?;
        Some(Base {
            reference: (*reference).to_string(),
            branch: branch.to_string(),
        })
    });
    ctx.quiet()
        .bases
        .borrow_mut()
        .insert(repository, found.clone());
    Ok(found)
}

fn busy_folders<'a>(ctx: &'a ScanContext<'_>) -> Option<&'a BusyFolders> {
    ctx.quiet().busy.get_or_init(busy_now).as_ref()
}

/// `None` when no process could be read, this one included.
fn busy_now() -> Option<BusyFolders> {
    let folders = working_directories();
    (!folders.is_empty()).then(|| BusyFolders::new(&folders))
}

/// The folder every readable process works in.
fn working_directories() -> Vec<PathBuf> {
    #[cfg(test)]
    if let Some(set) = tests::WORKING_DIRECTORIES.with_borrow(Clone::clone) {
        return set;
    }
    all_working_directories()
}

#[cfg(test)]
mod tests;
