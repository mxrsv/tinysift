//! One status per worktree, the first of this table that matches (spec
//! UG-W4, and 2026-12-25-projects-worktree-safety): Active session, App open,
//! Uncommitted, Unpushed, Detached commits, Managed by a tool, On another
//! disk, Locked by git, Used recently, Merged, Last change. All but the last
//! two lock the row. Anything git cannot answer locks it too, as Not
//! checked with git's reason: when safety and convenience collide, the row
//! stays.
//!
//! The base branch is `origin/HEAD`'s branch (the local one when it exists),
//! else `main`, else `master`; none means nothing is Merged. git never
//! fetches, so a branch squash-merged on the remote reads as Last change.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::io;
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;
use std::time::UNIX_EPOCH;

use super::repo::{normalized, pointed_git_dir, Entry};
use super::SECS_PER_DAY;
use crate::clean::providers::project_activity::{
    exit_detail, fetch_refusal, no_repository_filter, run_git,
};
use crate::runner::CommandRunner;

/// At most this many worktrees are asked about at once.
const WORKERS: usize = 4;
/// Submodules inside submodules are checked this deep; deeper is Not checked.
pub(super) const SUBMODULE_DEPTH: usize = 3;
/// A worktree used within this many days is locked.
pub const RECENT_DAYS: u64 = 7;
/// Finder writes it when a folder is only looked at.
const FINDER_FILE: &str = ".DS_Store";
/// What git keeps in a worktree's own folder in the repository while an
/// operation is under way there; the prune after a move deletes it.
const UNDER_WAY: [&str; 7] = [
    "rebase-merge",
    "rebase-apply",
    "sequencer",
    "MERGE_HEAD",
    "CHERRY_PICK_HEAD",
    "REVERT_HEAD",
    "BISECT_LOG",
];
/// Where a linked worktree's submodules keep their repositories.
const SUBMODULE_REPOSITORIES: &str = "modules";
const HOLDS_SUBMODULES: &str = "its submodules have a history of their own, which would go with it";
/// What git warns, and exits 0, when it skips a folder it may not open.
const SKIPPED_FOLDER: &str = "could not open directory";
const GITLINK_MODE: &str = "160000";
const ORIGIN_HEAD: &str = "refs/remotes/origin/HEAD";
const ORIGIN_PREFIX: &str = "refs/remotes/origin/";
const BRANCH_PREFIX: &str = "refs/heads/";
const FALLBACK_BASES: [&str; 2] = ["main", "master"];
const CODEX_WORKTREES: &str = ".codex/worktrees";
const CLAUDE_WORKTREES: [&str; 2] = [".claude", "worktrees"];

/// The tool that keeps a worktree in its own folder and removes it itself.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ManagedBy {
    Codex,
    ClaudeCode,
}

/// A worktree's one status.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WorktreeStatus {
    /// A process works inside it, or a session's folder cannot be read.
    ActiveSession,
    /// A program started from inside it is running: an app's name, or the
    /// program file's.
    AppOpen {
        name: String,
    },
    /// Tracked or untracked changes, a changed submodule included.
    Uncommitted,
    /// Its branch has commits no other branch, remote branch or tag has.
    Unpushed,
    /// Detached, at a commit no branch, remote branch or tag has.
    DetachedCommits,
    Managed(ManagedBy),
    /// Not on the home volume, which is the one with a Trash.
    OtherVolume,
    /// `git worktree lock`, with its reason when one was given.
    LockedByGit {
        reason: Option<String>,
    },
    /// git could not say whether it holds work; `reason` is git's.
    NotChecked {
        reason: String,
    },
    /// Used `days` whole days ago, less than [`RECENT_DAYS`].
    UsedRecently {
        days: u64,
    },
    /// Its branch has commits of its own, all on the base branch, and the
    /// tree is clean.
    Merged,
    /// Everything else: whole days since its last commit or index change.
    LastChange {
        days: u64,
    },
}

impl WorktreeStatus {
    /// Whether the row can never be ticked. One that can never starts ticked.
    pub fn is_locked(&self) -> bool {
        !matches!(self, Self::Merged | Self::LastChange { .. })
    }
}

/// The folders processes work in, each with every folder above it, by
/// device and inode, so a worktree is busy whatever spelling (Unicode form,
/// case, symlink) either path uses.
#[derive(Debug, Default)]
pub(crate) struct BusyFolders {
    ids: HashSet<(u64, u64)>,
}

impl BusyFolders {
    pub(crate) fn new(working_directories: &[PathBuf]) -> Self {
        let mut ids = HashSet::new();
        let mut seen: HashSet<&Path> = HashSet::new();
        for folder in working_directories {
            for dir in folder.ancestors() {
                if !seen.insert(dir) {
                    break;
                }
                if let Ok(meta) = fs::metadata(dir) {
                    ids.insert((meta.dev(), meta.ino()));
                }
            }
        }
        Self { ids }
    }

    pub(crate) fn contains(&self, path: &Path) -> bool {
        fs::metadata(path).is_ok_and(|meta| self.ids.contains(&(meta.dev(), meta.ino())))
    }
}

/// The folders that hold a running program, each with that program's name.
#[derive(Debug, Default)]
pub(crate) struct RunningPrograms {
    names: HashMap<(u64, u64), String>,
}

impl RunningPrograms {
    /// `programs` are the files processes run.
    pub(crate) fn new(programs: &[PathBuf]) -> Self {
        let mut names = HashMap::new();
        for program in programs {
            // From the file up, so a folder's name is the outermost app in it.
            let mut name = program.file_name().unwrap_or_default().to_string_lossy();
            for dir in program.ancestors().skip(1) {
                if let Ok(meta) = fs::metadata(dir) {
                    names
                        .entry((meta.dev(), meta.ino()))
                        .or_insert_with(|| name.to_string());
                }
                if dir.extension().is_some_and(|e| e == "app") {
                    name = dir.file_stem().unwrap_or_default().to_string_lossy();
                }
            }
        }
        Self { names }
    }

    fn name_in(&self, path: &Path) -> Option<&String> {
        let meta = fs::metadata(path).ok()?;
        self.names.get(&(meta.dev(), meta.ino()))
    }
}

pub(crate) struct Context<'a> {
    pub runner: &'a dyn CommandRunner,
    pub home: &'a Path,
    pub busy: BusyFolders,
    pub running: RunningPrograms,
    pub unreadable_session: bool,
    pub now: i64,
}

/// The status of each of `entries`, in order, asking git about up to
/// [`WORKERS`] worktrees at a time.
pub(crate) fn judge_all(
    context: &Context<'_>,
    entries: &[Entry],
    base: Option<&str>,
) -> Vec<WorktreeStatus> {
    let next = AtomicUsize::new(0);
    let results: Mutex<Vec<Option<WorktreeStatus>>> = Mutex::new(vec![None; entries.len()]);
    std::thread::scope(|scope| {
        for _ in 0..WORKERS.min(entries.len()) {
            scope.spawn(|| loop {
                let index = next.fetch_add(1, Ordering::Relaxed);
                let Some(entry) = entries.get(index) else {
                    break;
                };
                let status = judge(context, entry, base);
                results.lock().unwrap_or_else(|e| e.into_inner())[index] = Some(status);
            });
        }
    });
    results
        .into_inner()
        .unwrap_or_else(|e| e.into_inner())
        .into_iter()
        .map(|status| {
            status.unwrap_or(WorktreeStatus::NotChecked {
                reason: "it was not checked".into(),
            })
        })
        .collect()
}

/// The first row of the table that matches `entry`.
pub(crate) fn judge(context: &Context<'_>, entry: &Entry, base: Option<&str>) -> WorktreeStatus {
    if context.unreadable_session || context.busy.contains(&entry.path) {
        return WorktreeStatus::ActiveSession;
    }
    if let Some(name) = context.running.name_in(&entry.path) {
        return WorktreeStatus::AppOpen { name: name.clone() };
    }
    let Some(dir) = entry.path.to_str() else {
        return not_checked("its path is not valid UTF-8".into());
    };
    let runner = context.runner;
    match has_changes(runner, &entry.path, 0) {
        Err(reason) => return not_checked(reason),
        Ok(true) => return WorktreeStatus::Uncommitted,
        Ok(false) => {}
    }
    if let Err(reason) = nothing_under_way(&entry.path) {
        return not_checked(reason);
    }
    match has_own_commits(runner, dir, entry.branch.as_deref()) {
        Err(reason) => return not_checked(reason),
        Ok(true) if entry.branch.is_some() => return WorktreeStatus::Unpushed,
        Ok(true) => return WorktreeStatus::DetachedCommits,
        Ok(false) => {}
    }
    if let Some(tool) = managed_by(context.home, &entry.path) {
        return WorktreeStatus::Managed(tool);
    }
    if !on_volume_of(&entry.path, context.home) {
        return WorktreeStatus::OtherVolume;
    }
    if let Some(reason) = &entry.locked {
        let reason = Some(reason.clone()).filter(|r| !r.is_empty());
        return WorktreeStatus::LockedByGit { reason };
    }
    let Some(changed) = last_change(runner, dir, &entry.path) else {
        return not_checked("its last use could not be read".into());
    };
    let days = context.now.saturating_sub(changed).max(0) / SECS_PER_DAY;
    let days = u64::try_from(days).unwrap_or(0);
    if days < RECENT_DAYS {
        return WorktreeStatus::UsedRecently { days };
    }
    if let (Some(branch), Some(base)) = (entry.branch.as_deref(), base) {
        if merged(runner, dir, branch, base) {
            return WorktreeStatus::Merged;
        }
    }
    WorktreeStatus::LastChange { days }
}

fn not_checked(reason: String) -> WorktreeStatus {
    WorktreeStatus::NotChecked { reason }
}

/// Whether git keeps nothing of the worktree's own in the repository that a
/// prune would delete: a rebase's saved changes, or a submodule's commits.
fn nothing_under_way(path: &Path) -> Result<(), String> {
    let admin = pointed_git_dir(path).ok_or("its .git file could not be read")?;
    let there = |name: &str| match fs::symlink_metadata(admin.join(name)) {
        Ok(_) => Ok(true),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(false),
        Err(e) => Err(e.to_string()),
    };
    for name in UNDER_WAY {
        if there(name)? {
            return Err("a rebase, merge or bisect is under way in it".into());
        }
    }
    if there(SUBMODULE_REPOSITORIES)? {
        return Err(HOLDS_SUBMODULES.into());
    }
    Ok(())
}

/// git's stdout for a call that must succeed and read everything it was
/// asked about, or why it did not.
pub(super) fn ask(runner: &dyn CommandRunner, dir: &str, args: &[&str]) -> Result<String, String> {
    match run_git(runner, dir, args) {
        Ok(outcome) if outcome.success() => {
            match outcome.stderr.lines().find(|l| l.contains(SKIPPED_FOLDER)) {
                Some(line) => Err(line.trim().to_string()),
                None => Ok(outcome.stdout),
            }
        }
        Ok(outcome) => Err(exit_detail(&outcome)),
        Err(error) => Err(error.to_string()),
    }
}

/// Whether the work tree at `path` has tracked or untracked changes, or a
/// populated submodule that moved off its recorded commit or has changes of
/// its own. `Err` for any other populated submodule, whose commits, branches
/// and stashes may be nowhere else, and when git may not be asked (a repository that could fetch
/// or defines its own filter) or does not answer.
fn has_changes(runner: &dyn CommandRunner, path: &Path, depth: usize) -> Result<bool, String> {
    let dir = path
        .to_str()
        .ok_or_else(|| "its path is not valid UTF-8".to_string())?;
    if let Some(why) = fetch_refusal(runner, dir).map_err(|e| e.to_string())? {
        return Err(why);
    }
    if !no_repository_filter(runner, dir).map_err(|e| e.to_string())? {
        return Err("its git config names a filter git status would run".into());
    }
    let status = ask(
        runner,
        dir,
        &[
            "status",
            "--porcelain",
            "-z",
            "--untracked-files=normal",
            "--ignore-submodules=all",
        ],
    )?;
    if !status.is_empty() {
        return Ok(true);
    }
    // Not only with a `.gitmodules`: `git add` takes a repository inside this
    // one as a submodule without it, and git status then says nothing of it.
    let staged = ask(runner, dir, &["ls-files", "--stage", "-z"])?;
    let mut populated = false;
    for (commit, sub) in gitlinks(&staged) {
        let sub = path.join(sub);
        if !is_populated(&sub)? {
            continue;
        }
        if depth >= SUBMODULE_DEPTH {
            return Err("its submodules nest too deep to check".into());
        }
        populated = true;
        let sub_dir = sub
            .to_str()
            .ok_or_else(|| "a submodule's path is not valid UTF-8".to_string())?;
        let head = ask(
            runner,
            sub_dir,
            &["rev-parse", "--verify", "--quiet", "HEAD"],
        )?;
        if head.trim() != commit || has_changes(runner, &sub, depth + 1)? {
            return Ok(true);
        }
    }
    if populated {
        return Err(HOLDS_SUBMODULES.into());
    }
    Ok(false)
}

/// Whether the submodule at `sub` is a repository; `false` for one never
/// checked out. `Err` when it holds files but no repository: git sees nothing
/// in there, so they would go unnoticed.
pub(super) fn is_populated(sub: &Path) -> Result<bool, String> {
    match fs::symlink_metadata(sub.join(".git")) {
        Ok(_) => return Ok(true),
        Err(e) if e.kind() == io::ErrorKind::NotFound => {}
        // A file stands where the submodule was: git status tells of it.
        Err(e) if e.kind() == io::ErrorKind::NotADirectory => return Ok(false),
        Err(e) => return Err(e.to_string()),
    }
    let entries = match fs::read_dir(sub) {
        Ok(entries) => entries,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(false),
        Err(e) => return Err(e.to_string()),
    };
    for entry in entries {
        if entry.map_err(|e| e.to_string())?.file_name() != FINDER_FILE {
            return Err("a submodule's folder holds files git does not see".into());
        }
    }
    Ok(false)
}

/// `(commit, path)` of each submodule in `ls-files --stage -z` output.
pub(crate) fn gitlinks(staged: &str) -> Vec<(&str, &str)> {
    staged
        .split('\0')
        .filter_map(|line| {
            let (meta, path) = line.split_once('\t')?;
            let mut fields = meta.split(' ');
            (fields.next()? == GITLINK_MODE).then_some(())?;
            Some((fields.next()?, path))
        })
        .collect()
}

/// Whether `HEAD` has a commit no other branch, remote branch or tag has.
fn has_own_commits(
    runner: &dyn CommandRunner,
    dir: &str,
    branch: Option<&str>,
) -> Result<bool, String> {
    let exclude = branch.map(|b| format!("--exclude={b}"));
    let mut args = vec!["rev-list", "-n", "1", "HEAD", "--not"];
    args.extend(exclude.as_deref());
    args.extend(["--branches", "--remotes", "--tags", "--"]);
    Ok(!ask(runner, dir, &args)?.trim().is_empty())
}

/// The tool whose own folder holds the worktree.
fn managed_by(home: &Path, path: &Path) -> Option<ManagedBy> {
    let path = normalized(path).unwrap_or_else(|| path.to_path_buf());
    let codex = normalized(&home.join(CODEX_WORKTREES)).unwrap_or(home.join(CODEX_WORKTREES));
    if path.starts_with(&codex) {
        return Some(ManagedBy::Codex);
    }
    let names: Vec<&std::ffi::OsStr> = path
        .components()
        .filter_map(|c| match c {
            Component::Normal(name) => Some(name),
            _ => None,
        })
        .collect();
    names
        .windows(2)
        .any(|pair| pair[0] == CLAUDE_WORKTREES[0] && pair[1] == CLAUDE_WORKTREES[1])
        .then_some(ManagedBy::ClaudeCode)
}

/// Whether `path` is on the volume of `home`; false when either cannot be read.
fn on_volume_of(path: &Path, home: &Path) -> bool {
    match (fs::metadata(path), fs::metadata(home)) {
        (Ok(path), Ok(home)) => path.dev() == home.dev(),
        _ => false,
    }
}

/// `branch` has commits of its own (it moved since its reflog began) and its
/// tip is on `base`. A branch that is the base, or whose reflog git cannot
/// read, is not Merged.
pub(crate) fn merged(runner: &dyn CommandRunner, dir: &str, branch: &str, base: &str) -> bool {
    let reference = format!("{BRANCH_PREFIX}{branch}");
    if reference == base {
        return false;
    }
    let on_base = run_git(runner, dir, &["merge-base", "--is-ancestor", "HEAD", base]);
    if !on_base.is_ok_and(|outcome| outcome.success()) {
        return false;
    }
    let Ok(reflog) = ask(runner, dir, &["log", "-g", "--format=%H", &reference, "--"]) else {
        return false;
    };
    let Some(created) = reflog.lines().map(str::trim).rfind(|l| !l.is_empty()) else {
        return false;
    };
    let since = format!("{created}..HEAD");
    ask(runner, dir, &["rev-list", "-n", "1", &since, "--"]).is_ok_and(|own| !own.trim().is_empty())
}

/// The latest of `HEAD`'s commit time, the worktree's `HEAD` and index file
/// times, and the times of what lies directly in its folder, in Unix seconds:
/// a build or an install changes a folder git does not look at. `None` when
/// any of them cannot be read.
fn last_change(runner: &dyn CommandRunner, dir: &str, path: &Path) -> Option<i64> {
    let committed = ask(runner, dir, &["log", "-1", "--format=%ct", "HEAD", "--"])
        .ok()
        .and_then(|text| text.trim().parse::<i64>().ok())?;
    let admin = pointed_git_dir(path)?;
    let mut latest = committed;
    for file in ["HEAD", "index"] {
        latest = latest.max(modified_secs(&admin.join(file))?);
    }
    for entry in fs::read_dir(path).ok()? {
        let entry = entry.ok()?;
        if entry.file_name() != FINDER_FILE {
            latest = latest.max(modified_secs(&entry.path())?);
        }
    }
    Some(latest)
}

/// 0 for a path that is not there; `None` when its time cannot be read.
fn modified_secs(path: &Path) -> Option<i64> {
    let meta = match fs::symlink_metadata(path) {
        Ok(meta) => meta,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Some(0),
        Err(_) => return None,
    };
    let modified = meta.modified().ok()?.duration_since(UNIX_EPOCH).ok()?;
    i64::try_from(modified.as_secs()).ok()
}

/// The repository's base branch as a full ref, or `None` when it has none
/// of `origin/HEAD`, `main` and `master`.
pub(crate) fn base_branch(runner: &dyn CommandRunner, git_dir: &Path) -> Option<String> {
    let dir = git_dir.to_str()?;
    let exists = |reference: &str| {
        run_git(
            runner,
            dir,
            &["rev-parse", "--verify", "--quiet", reference],
        )
        .is_ok_and(|outcome| outcome.success())
    };
    if let Ok(target) = ask(runner, dir, &["symbolic-ref", "-q", ORIGIN_HEAD]) {
        let target = target.trim();
        if let Some(name) = target.strip_prefix(ORIGIN_PREFIX) {
            let local = format!("{BRANCH_PREFIX}{name}");
            if exists(&local) {
                return Some(local);
            }
            if exists(target) {
                return Some(target.to_string());
            }
        }
    }
    FALLBACK_BASES
        .iter()
        .map(|name| format!("{BRANCH_PREFIX}{name}"))
        .find(|local| exists(local))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_merged_and_last_change_can_be_ticked() {
        let all = [
            WorktreeStatus::ActiveSession,
            WorktreeStatus::AppOpen { name: "x".into() },
            WorktreeStatus::Uncommitted,
            WorktreeStatus::Unpushed,
            WorktreeStatus::DetachedCommits,
            WorktreeStatus::Managed(ManagedBy::Codex),
            WorktreeStatus::OtherVolume,
            WorktreeStatus::LockedByGit { reason: None },
            WorktreeStatus::NotChecked { reason: "x".into() },
            WorktreeStatus::UsedRecently { days: 3 },
            WorktreeStatus::Merged,
            WorktreeStatus::LastChange { days: 30 },
        ];
        let open: Vec<_> = all.iter().filter(|s| !s.is_locked()).collect();
        assert_eq!(
            open,
            [
                &WorktreeStatus::Merged,
                &WorktreeStatus::LastChange { days: 30 }
            ]
        );
    }

    #[test]
    fn submodules_are_read_from_the_index_by_mode() {
        let staged = ["100644 aaa 0\tREADME", "160000 bbb 0\tvendor/lib", ""].join("\0");
        assert_eq!(gitlinks(&staged), [("bbb", "vendor/lib")]);
    }

    #[test]
    fn tool_folders_are_told_apart_from_lookalikes() {
        let home = Path::new("/nonexistent-home");
        assert_eq!(
            managed_by(
                home,
                Path::new("/nonexistent-home/.codex/worktrees/a1/repo")
            ),
            Some(ManagedBy::Codex)
        );
        assert_eq!(
            managed_by(home, Path::new("/x/repo/.claude/worktrees/agent-1")),
            Some(ManagedBy::ClaudeCode)
        );
        assert_eq!(managed_by(home, Path::new("/x/.claude-worktrees/a")), None);
        assert_eq!(managed_by(home, Path::new("/x/repo/worktrees/a")), None);
    }
}
