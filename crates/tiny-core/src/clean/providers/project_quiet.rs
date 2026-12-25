//! Whether anyone still works in a project, for the build output Smart Clean
//! ticks ahead (`CleanOptions::quiet_worktrees`, D2 of
//! `docs/specs/2026-12-24-smart-clean-build-output.md`).
//!
//! `project_activity` asks for days without a trace of work and a clean work
//! tree. Coding agents leave worktrees behind within hours, often with
//! uncommitted files, and only build output goes here, so this rule asks when
//! the work stopped instead: the newest of the last commit, the work tree's
//! `HEAD` and index, the manifest and every uncommitted file. A folder a
//! process works in is in use whatever its age. Anything that cannot be read
//! or asked counts as in use: a wrong answer costs its owner a rebuild.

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
use crate::worktrees::status::{merged_with_own_commits, BusyFolders};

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
    busy: OnceCell<BusyFolders>,
    work_trees: RefCell<BTreeMap<PathBuf, WorkTree>>,
    merged: RefCell<BTreeMap<PathBuf, bool>>,
    /// By the repository's shared git directory.
    bases: RefCell<BTreeMap<PathBuf, Option<Base>>>,
}

/// The git half of a project's last activity.
#[derive(Debug, Clone, Copy)]
struct WorkTree {
    linked: bool,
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
    let busy = ctx
        .quiet()
        .busy
        .get_or_init(|| BusyFolders::new(&working_directories()));
    judge_among(runner, project, days, busy, ctx)
}

/// `recheck_idle` under this rule. The processes are read again for every
/// folder, since a run can last minutes; git is asked once per run.
pub(crate) fn refuse_if_in_use(
    runner: &dyn CommandRunner,
    project: Project<'_>,
    days: u64,
    run: &ScanContext<'_>,
) -> std::result::Result<(), String> {
    let busy = BusyFolders::new(&working_directories());
    match judge_among(runner, project, days, &busy, run) {
        Ok((RiskLevel::Safe, _)) => Ok(()),
        Ok(_) => Err(USED_SINCE.into()),
        Err(e) => Err(e.to_string()),
    }
}

fn judge_among(
    runner: &dyn CommandRunner,
    Project { folder, manifest }: Project<'_>,
    days: u64,
    busy: &BusyFolders,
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
    let root = work_tree_root(folder);
    if busy.contains(root.unwrap_or(folder)) {
        evidence.push(Evidence::WorkedIn);
        return review(evidence);
    }
    let Some(root) = root else {
        evidence.push(Evidence::NotGitRepo);
        return review(evidence);
    };
    let tree = work_tree(runner, root, days, ctx)?;
    evidence.extend(tree.committed_at.map(|at| Evidence::LastCommit { at }));
    let Some(last_at) = tree.last_at.filter(|_| !ctx.is_cancelled()) else {
        return review(evidence);
    };
    let last_at = edited_at.map_or(last_at, |at| last_at.max(at));
    evidence.push(Evidence::LastActivity { at: last_at });
    let quiet = now_secs() - last_at;
    if quiet > enough(tree.linked, days) {
        return Ok((RiskLevel::Safe, evidence));
    }
    if tree.linked && quiet > MERGED_QUIET_SECS && merged(runner, root, ctx)? {
        evidence.push(Evidence::MergedBranch);
        return Ok((RiskLevel::Safe, evidence));
    }
    review(evidence)
}

/// The quiet, in seconds, after which a work tree is Safe merged or not.
/// Saturates: days too many to count are never reached.
fn enough(linked: bool, days: u64) -> i64 {
    match linked {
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
    let known = ctx.quiet().work_trees.borrow().get(root).copied();
    if let Some(known) = known {
        return Ok(known);
    }
    let read = read_work_tree(runner, root, days, ctx)?;
    if !ctx.is_cancelled() {
        let mut trees = ctx.quiet().work_trees.borrow_mut();
        trees.insert(root.to_path_buf(), read);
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
    let linked = is_linked_worktree(root);
    let mut tree = WorkTree {
        linked,
        committed_at: None,
        last_at: None,
    };
    let least = if linked {
        MERGED_QUIET_SECS
    } else {
        enough(linked, days)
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
        let Some(at) = change
            .get(CODE_LEN..)
            .and_then(|path| changed_at(root, path))
        else {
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
        return Ok(branch
            .is_some_and(|branch| merged_with_own_commits(runner, dir, &branch, &base.reference)));
    }
    // A squash: every file the branch changed reads the same on the base.
    let changed = |from: &str, to: &str| {
        ask(&[
            "diff-tree",
            "-r",
            "-z",
            "--name-only",
            "--no-renames",
            from,
            to,
            "--",
        ])
    };
    let Some(own) = changed(fork, head)? else {
        return Ok(false);
    };
    let own: BTreeSet<&str> = own.split('\0').filter(|file| !file.is_empty()).collect();
    if own.is_empty() {
        return Ok(false);
    }
    let Some(apart) = changed(head, &base.reference)? else {
        return Ok(false);
    };
    Ok(!apart.split('\0').any(|file| own.contains(file)))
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
