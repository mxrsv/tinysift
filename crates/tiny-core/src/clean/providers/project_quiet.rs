//! Whether anyone still works in a project, for the build output Smart Clean
//! ticks ahead (`CleanOptions::quiet_worktrees`, D2 of
//! `docs/specs/2026-12-24-smart-clean-build-output.md`).
//!
//! `project_activity` asks for days without a trace of work and a clean work
//! tree. Coding agents leave worktrees behind within hours, often with
//! uncommitted files, and only build output goes here, so this rule asks when
//! the work stopped instead: the newest of the last commit, the work tree's
//! `HEAD` and index, the manifest and every uncommitted file. A folder a
//! process works in is in use whatever its age, and so is a checkout while
//! another one runs on its output. Anything that cannot be read or asked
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
use crate::worktrees::status::{gitlinks, BusyFolders};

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
/// Starts the field naming a commit in `TAKEN`'s answer.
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
/// In that name when the commit is a merge made there.
const MERGING: &str = ": Merge made by";
/// How many of the base's commits, the newest first, are compared line by
/// line with a branch that changed the same files: each costs a git.
const MOST_ALIKE: usize = 50;
/// Every file in the index, a submodule among them.
const STAGED: [&str; 3] = ["ls-files", "--stage", "-z"];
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
    /// By the seconds the read was for, too: it stops at the first trace as
    /// recent as that.
    work_trees: RefCell<BTreeMap<(PathBuf, i64), WorkTree>>,
    merged: RefCell<BTreeMap<PathBuf, bool>>,
    /// By the repository's shared git directory, as the next.
    bases: RefCell<BTreeMap<PathBuf, Option<Base>>>,
    /// `None` when they cannot be read.
    checkouts: RefCell<BTreeMap<PathBuf, Option<Vec<PathBuf>>>>,
}

/// The git half of a project's last activity.
#[derive(Debug, Clone, Copy)]
struct WorkTree {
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

    /// The project that made `output`. A manifest the tool wrote inside
    /// `output` speaks for the folder around it.
    pub(crate) fn of_output(output: &'a Path, manifest: &'a Path) -> Option<Self> {
        let mut project = Self::of_manifest(manifest)?;
        if project.folder.starts_with(output) {
            project.folder = output.parent()?;
        }
        Some(project)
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

/// Refuses while a process works in `project`, or that cannot be told.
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
    let linked = is_linked_worktree(root);
    let idle = if linked {
        WORKTREE_QUIET_SECS
    } else {
        // Days too many to count are never reached.
        i64::try_from(days)
            .unwrap_or(i64::MAX)
            .saturating_mul(SECS_PER_DAY)
    };
    let least = if linked { MERGED_QUIET_SECS } else { idle };
    let tree = work_tree(runner, root, least, ctx)?;
    evidence.extend(tree.committed_at.map(|at| Evidence::LastCommit { at }));
    let Some(last_at) = tree.last_at.filter(|_| !ctx.is_cancelled()) else {
        return review(evidence);
    };
    let last_at = edited_at.map_or(last_at, |at| last_at.max(at));
    let activity = |at| Evidence::LastActivity { at };
    let quiet = now_secs() - last_at;
    let merged = linked && quiet > least && quiet <= idle && merged(runner, root, ctx)?;
    if quiet <= idle && !merged {
        evidence.push(activity(last_at));
        return review(evidence);
    }
    // Python writes a `__pycache__` again on its own, whoever runs on it.
    let borrowers = manifest.map_or(Some(Vec::new()), |m| borrowers(root, m, ctx));
    let Some(borrowers) = borrowers else {
        return review(evidence);
    };
    for borrower in borrowers {
        if worked_in(busy, &borrower) {
            evidence.push(Evidence::WorkedIn);
            return review(evidence);
        }
        let Some(at) = work_tree(runner, &borrower, least, ctx)?.last_at else {
            return review(evidence);
        };
        if now_secs() - at <= idle {
            evidence.push(activity(last_at.max(at)));
            return review(evidence);
        }
    }
    evidence.push(activity(last_at));
    evidence.extend(merged.then_some(Evidence::MergedBranch));
    Ok((RiskLevel::Safe, evidence))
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

/// The other checkouts that run on output beside `manifest` in the one at
/// `root`, by its folder or by one above it, since a workspace's packages are
/// reached through its root: those inside such a folder, when node finds its
/// packages upwards, and those whose own copy of it holds a link into `root`.
/// `None` when they cannot be read.
fn borrowers(root: &Path, manifest: &Path, ctx: &ScanContext<'_>) -> Option<Vec<PathBuf>> {
    let folder = fs::canonicalize(manifest.parent()?).ok()?;
    let root = fs::canonicalize(root).ok()?;
    let within = folder.strip_prefix(&root).ok()?;
    let node = manifest.file_name()? == NODE_MANIFEST;
    let repository = locate(&root)?.git_dir;
    let mut known = ctx.quiet().checkouts.borrow_mut();
    let checkouts = known
        .entry(repository)
        .or_insert_with_key(|repository| checkouts(repository))
        .as_ref()?;
    let mut found = Vec::new();
    for checkout in checkouts.iter().filter(|checkout| **checkout != root) {
        for at in within.ancestors() {
            let above = root.join(at);
            let packages = || at == within || exists(&above.join("node_modules"));
            if (node && checkout.starts_with(&above) && packages())
                || links_into(&checkout.join(at), &root, checkout)?
            {
                found.push(checkout.clone());
                break;
            }
        }
    }
    Some(found)
}

/// Every checkout of the repository at `git_dir`: the main one, where it is
/// the folder around it and not bare, and the linked worktrees still there.
/// What git skips, or would prune, is none.
fn checkouts(git_dir: &Path) -> Option<Vec<PathBuf>> {
    let mut found = Vec::new();
    let named = git_dir.file_name().is_some_and(|name| name == ".git");
    if named && exists(&git_dir.join("index")) {
        found.push(fs::canonicalize(git_dir.parent()?).ok()?);
    }
    let entries = match fs::read_dir(git_dir.join("worktrees")) {
        Ok(entries) => entries,
        Err(e) if is_gone(&e) => return Some(found),
        Err(_) => return None,
    };
    for entry in entries {
        let entry = entry.ok()?.path();
        // The worktree's own `.git`.
        let pointer = fs::read_to_string(entry.join("gitdir"))
            .and_then(|pointer| fs::canonicalize(entry.join(pointer.trim())));
        match pointer {
            Ok(dot_git) => found.push(dot_git.parent()?.to_path_buf()),
            Err(e) if is_gone(&e) => {}
            Err(_) => return None,
        }
    }
    Some(found)
}

/// Whether `folder` directly holds a link to a folder in `root` that is not in
/// `checkout`, a worktree that may be inside it. `None` when it cannot be read.
fn links_into(folder: &Path, root: &Path, checkout: &Path) -> Option<bool> {
    let entries = match fs::read_dir(folder) {
        Ok(entries) => entries,
        Err(e) if is_gone(&e) => return Some(false),
        Err(_) => return None,
    };
    let its_own = |target: &Path| checkout.starts_with(root) && target.starts_with(checkout);
    let linked = entries
        .flatten()
        .filter(|entry| entry.file_type().is_ok_and(|kind| kind.is_symlink()))
        .filter_map(|entry| fs::canonicalize(entry.path()).ok())
        .filter(|target| target.starts_with(root) && !its_own(target))
        // Output is a folder; a linked `.env` runs on none.
        .any(|target| fs::symlink_metadata(target).is_ok_and(|meta| meta.is_dir()));
    Some(linked)
}

fn exists(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok()
}

fn is_gone(error: &std::io::Error) -> bool {
    matches!(error.kind(), ErrorKind::NotFound | ErrorKind::NotADirectory)
}

/// `least` is the shortest quiet the caller asks about, in seconds.
fn work_tree(
    runner: &dyn CommandRunner,
    root: &Path,
    least: i64,
    ctx: &ScanContext<'_>,
) -> Result<WorkTree> {
    let key = (root.to_path_buf(), least);
    let known = ctx.quiet().work_trees.borrow().get(&key).copied();
    if let Some(known) = known {
        return Ok(known);
    }
    let read = read_work_tree(runner, root, least, ctx)?;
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
    least: i64,
    ctx: &ScanContext<'_>,
) -> Result<WorkTree> {
    let mut tree = WorkTree {
        committed_at: None,
        last_at: None,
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
    // Repositories inside this one: git names an untracked one as a folder and
    // is told to leave submodules out, so each is asked itself.
    let mut nested = Vec::new();
    for change in changes.split('\0').filter(|change| !change.is_empty()) {
        let Some(path) = change.get(CODE_LEN..) else {
            return Ok(tree);
        };
        if path.ends_with('/') && exists(&root.join(path).join(".git")) {
            nested.push(root.join(path));
            continue;
        }
        let Some(at) = changed_at(root, path) else {
            return Ok(tree);
        };
        last_at = last_at.max(at);
        if settles(last_at) {
            tree.last_at = Some(last_at);
            return Ok(tree);
        }
    }
    let Ok(staged) = git_answer_cached(runner, root, dir, &STAGED, ctx)? else {
        return Ok(tree);
    };
    let submodules = gitlinks(&staged).into_iter();
    let submodules = submodules.map(|(_, path)| root.join(path));
    nested.extend(submodules.filter(|path| exists(&path.join(".git"))));
    let repository_of = |path: &Path| locate(path).map(|location| location.git_dir);
    let Ok(real_root) = fs::canonicalize(root) else {
        return Ok(tree);
    };
    for repository in nested {
        // A worktree of the same repository is a project of its own;
        // `borrowers` asks where it is not.
        if is_linked_worktree(&repository) && repository_of(&repository) == repository_of(root) {
            continue;
        }
        // A link may lead back out, and round again.
        let inside = fs::canonicalize(&repository)
            .ok()
            .filter(|real| *real != real_root && real.starts_with(&real_root));
        let Some(inside) = inside else {
            return Ok(tree);
        };
        let Some(at) = work_tree(runner, &inside, least, ctx)?.last_at else {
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
            Err(e) if is_gone(&e) => {
                path.pop();
            }
            Err(_) => return None,
        }
    }
    unix_secs(&path)
}

/// Whether the work the linked worktree at `root` holds is on the
/// repository's default branch, a squash merge included. A branch started
/// from another one is merged with it. Only for build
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
        // Everything here is on the base. Unless its last commit was made on
        // this branch it was never merged: it started there, was pulled along
        // or was reset. `HEAD`'s reflog would answer for the worktree's other
        // branches as well.
        let Some(branch) = branch else {
            return Ok(false);
        };
        let reference = format!("refs/heads/{branch}");
        let moves = ask(&["log", "-g", "--format=%H %gs", &reference, "--"])?;
        return Ok(moves.is_some_and(|moves| {
            moves
                .lines()
                .filter_map(|line| line.strip_prefix(head)?.strip_prefix(' '))
                .any(|how| {
                    how.contains(MERGING) || COMMITTING.iter().any(|own| how.starts_with(own))
                })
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
    for commit in alike.into_iter().rev().take(MOST_ALIKE) {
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
    for (commit, files) in commits(taken) {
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
        // It becomes an argument of git, so it is an object's name or nothing.
        let is_name = commit.len() >= 40 && commit.bytes().all(|b| b.is_ascii_hexdigit());
        if is_name && files.keys().eq(own.keys()) {
            alike.push(commit);
        }
    }
    Search::Alike(alike)
}

/// Each commit in `TAKEN`'s answer with the files it changed, as `blobs`.
/// Read field by field: a path may hold any character except the one between
/// the fields, `COMMIT` too.
fn commits(taken: &str) -> Vec<(&str, BTreeMap<&str, &str>)> {
    let mut found: Vec<(&str, BTreeMap<&str, &str>)> = Vec::new();
    let mut fields = taken.split('\0');
    while let Some(field) = fields.next() {
        if let Some(commit) = field.strip_prefix(COMMIT) {
            found.push((commit, BTreeMap::new()));
        } else if let Some(blob) = new_blob(field) {
            let (Some(path), Some((_, files))) = (fields.next(), found.last_mut()) else {
                break;
            };
            files.insert(path, blob);
        }
    }
    found
}

/// Each path in git's raw output (`BLOBS`) with its new blob.
fn blobs(raw: &str) -> impl Iterator<Item = (&str, &str)> {
    let mut fields = raw.split('\0');
    std::iter::from_fn(move || {
        let blob = new_blob(fields.next()?)?;
        Some((fields.next()?, blob))
    })
}

/// The new blob in `:<old mode> <new mode> <old blob> <new blob> <letter>`,
/// the field before each path.
fn new_blob(field: &str) -> Option<&str> {
    field.trim_start().strip_prefix(':')?.split(' ').nth(3)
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
