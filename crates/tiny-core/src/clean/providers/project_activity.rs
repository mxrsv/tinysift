//! Whether a project folder is still in use: its git activity alongside
//! the manifest mtime. Shared by the idle providers (`node-modules`,
//! `rust-targets`, `python-caches`); the build output ones also never offer
//! a folder holding files git tracks or a program keypair, nor one a
//! background job runs from.

use std::os::unix::ffi::OsStrExt;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

use super::build_guards::repository_refusal;
use super::launch_agents::LaunchAgents;
use super::project_quiet::{judge, refuse_if_in_use, Project};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{Evidence, RiskLevel};
use crate::engine_error;
use crate::error::Result;
use crate::runner::{CommandError, CommandOutcome, CommandRunner, TOOL_TIMEOUT};

/// Absolute on purpose: a Finder-launched app has a minimal `PATH`.
pub(crate) const GIT: &str = "/usr/bin/git";
/// Options for every git call on a repository we only inspect. It must not
/// write the index (`--no-optional-locks`), and no program its own config
/// names may run: a filesystem monitor, a hook or a signature check. `-c`
/// outranks the repository's config and reaches the processes git starts.
/// Fetching is ruled out apart from these: by `TOOL_ENV` and `LAZY_FETCH`.
const INSPECT_ONLY: [&str; 7] = [
    "--no-optional-locks",
    "-c",
    "core.fsmonitor=false",
    "-c",
    "core.hooksPath=/dev/null",
    "-c",
    "log.showSignature=false",
];
/// `status` without submodules: their worktrees and config are not ours to run.
pub(crate) const STATUS: [&str; 5] = [
    "status",
    "--porcelain",
    "--ignore-submodules=all",
    "--",
    ".",
];
/// Filter drivers `status` would run on a file it has to re-read.
const FILTER_DRIVERS: &str = r"^filter\..*\.(clean|process)$";
/// Config that names a promisor remote. With one, a command that reads an
/// object the repository lacks fetches it, through whatever transport that
/// config names. A git too old for `TOOL_ENV`'s switch still obeys this
/// check, so such a repository is never asked anything that reads objects.
// ponytail: this also turns away the user's own partial clones; ask git's
// version once and trust `GIT_NO_LAZY_FETCH` alone if they should be read.
const LAZY_FETCH: &str = r"^(extensions\.partialclone|remote\..*\.(promisor|partialclonefilter))$";
/// Why git is not asked about such a repository.
const FETCHES: &str = "its git config lets git fetch missing objects, so git was not asked";
pub(super) const SECS_PER_DAY: i64 = 86_400;

/// The default and the fewest days without edits, commits or uncommitted
/// changes after which the desktop's build output inside a git work tree is
/// Safe, so the app preselects it (`CleanOptions::build_output_safe_days`).
/// Outside git it stays Review: a manifest's age alone does not prove a
/// project idle.
pub const BUILD_OUTPUT_SAFE_DAYS: u64 = 7;

pub(crate) const JOB_MAY_NEED_IT: &str =
    "a background job or a linked command may need it since the scan";
/// Why build output is not offered when git cannot list its tracked files.
/// The app shows refusal reasons as they are.
/// Why a build folder that holds a file git tracks is never offered.
pub(crate) const TRACKED: &str = "git tracks files inside it";
const UNLISTED: &str = "git could not tell whether it holds tracked files";
/// Why an item offered as idle is refused at run time.
pub(super) const USED_SINCE: &str = "its project was used since the scan; scan again";
/// The folder `anchor build` and `cargo build-sbf` write program keypairs to.
const DEPLOY: &str = "deploy";
/// A Solana program keypair's file name ends so (`<program>-keypair.json`).
const KEYPAIR_SUFFIX: &[u8] = b"-keypair.json";
/// Why build output holding a program keypair is never offered.
const HOLDS_KEYPAIR: &str =
    "deploy/ holds a program keypair, which is the program's id; a rebuild makes a new one";
/// Why build output whose `deploy/` cannot be listed is never offered.
const DEPLOY_UNREADABLE: &str = "deploy/ could not be read to check it for a program keypair";
/// Bound on the git error quoted in that reason.
const DETAIL_CHARS: usize = 200;

/// When the desktop lists a project's build output as Safe, so the app
/// preselects it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SafeRule {
    /// In git, with no manifest edit, commit or uncommitted change for more
    /// than `days`.
    Untouched { days: u64 },
    /// In git, with nobody working in it: `project_quiet`. `days` is what a
    /// main checkout needs; a linked worktree needs hours.
    Quiet { days: u64 },
}

impl SafeRule {
    /// The rule `opts` asks for.
    pub(crate) fn of(opts: &crate::options::CleanOptions) -> Self {
        let days = opts.build_output_safe_days;
        match opts.quiet_worktrees {
            true => Self::Quiet { days },
            false => Self::Untouched { days },
        }
    }

    /// The end of a category's reason.
    pub(crate) fn sentence(self) -> String {
        match self {
            Self::Untouched { days } => format!("Safe once a project in git has no edits, commits or uncommitted changes for {days} days"),
            Self::Quiet { days } => format!("Safe once nobody has worked in a project in git: a merged worktree for 4 hours, another worktree for a day, a main checkout for {days} days"),
        }
    }

    /// `recheck_idle` for `output` offered as idle: the project of `manifest`
    /// must still pass this rule, judged now, and no job may have come to need it.
    pub(crate) fn recheck(
        self,
        runner: &dyn CommandRunner,
        output: &Path,
        manifest: &Path,
        run: &ScanContext<'_>,
    ) -> std::result::Result<(), String> {
        refuse_if_may_be_needed(output, run)?;
        match self {
            Self::Untouched { days } => refuse_if_used_since(runner, manifest, days, run),
            Self::Quiet { days } => {
                let project = Project::of_output(output, manifest).ok_or(USED_SINCE)?;
                refuse_if_in_use(runner, project, days, run)
            }
        }
    }
}

/// What the manifest and git say about a project.
#[derive(Debug, Default, Clone, PartialEq)]
pub(crate) struct Activity {
    /// The facts gathered, in order; partial when activity could not be told.
    pub evidence: Vec<Evidence>,
    /// No manifest edit, commit or uncommitted change for more than the
    /// asked days, every fact checked.
    pub idle: bool,
}

/// Evidence for a project whose manifest already passed the idle filter, or
/// `None` when git says the project is still active or cannot say. Inside a
/// git work tree its last commit must be older than `idle_days` and it must
/// have no uncommitted changes: the whole work tree's, not just the
/// manifest's folder, since `ios/Pods` or `packages/ui/dist` serve the rest of
/// the repository. `Err` only
/// when git cannot run at all for a project that needs it.
pub(crate) fn assess(
    runner: &dyn CommandRunner,
    manifest: &Path,
    idle_days: u64,
    ctx: &ScanContext<'_>,
) -> Result<Option<Vec<Evidence>>> {
    let activity = activity(runner, manifest, idle_days, ctx)?;
    Ok(activity.idle.then_some(activity.evidence))
}

/// Whether the project of `manifest` is idle for more than `idle_days`, with
/// the facts behind the answer. Anything that cannot be told (unreadable
/// manifest, git without an answer, cancellation) is not idle. `Err` only
/// when git cannot run at all for a project that needs it. Asked once per
/// scan: `node-modules` and `build-folders` share a `package.json`, so the
/// second asks no git again.
pub(crate) fn activity(
    runner: &dyn CommandRunner,
    manifest: &Path,
    idle_days: u64,
    ctx: &ScanContext<'_>,
) -> Result<Activity> {
    if let Some(known) = ctx.known_activity(manifest, idle_days) {
        return Ok(known);
    }
    let answer = activity_now(runner, manifest, idle_days, ctx)?;
    if !ctx.is_cancelled() {
        ctx.note_activity(manifest, idle_days, answer.clone());
    }
    Ok(answer)
}

fn activity_now(
    runner: &dyn CommandRunner,
    manifest: &Path,
    idle_days: u64,
    ctx: &ScanContext<'_>,
) -> Result<Activity> {
    let active = |evidence| {
        Ok(Activity {
            evidence,
            idle: false,
        })
    };
    if ctx.is_cancelled() {
        return active(Vec::new());
    }
    let (Some(project), Some(file)) = (manifest.parent(), manifest.file_name()) else {
        return active(Vec::new());
    };
    let Some(modified) = unix_secs(manifest) else {
        return active(Vec::new());
    };
    let mut evidence = vec![Evidence::ManifestModified {
        file: file.to_string_lossy().into_owned(),
        at: modified,
    }];
    if !older_than(modified, idle_days) {
        return active(evidence);
    }
    let Some(root) = work_tree_root(project) else {
        evidence.push(Evidence::NotGitRepo);
        return Ok(Activity {
            evidence,
            idle: true,
        });
    };
    let repository = repository_activity(runner, root, idle_days, ctx)?;
    evidence.extend(repository.evidence);
    Ok(Activity {
        evidence,
        idle: repository.idle,
    })
}

/// The git half of `activity`, for the work tree at `root`: asked once per
/// scan, however many manifests the repository holds.
fn repository_activity(
    runner: &dyn CommandRunner,
    root: &Path,
    idle_days: u64,
    ctx: &ScanContext<'_>,
) -> Result<Activity> {
    if let Some(known) = ctx.known_repository(root, idle_days) {
        return Ok(known);
    }
    let answer = repository_activity_now(runner, root, idle_days, ctx)?;
    if !ctx.is_cancelled() {
        ctx.note_repository(root, idle_days, answer.clone());
    }
    Ok(answer)
}

fn repository_activity_now(
    runner: &dyn CommandRunner,
    root: &Path,
    idle_days: u64,
    ctx: &ScanContext<'_>,
) -> Result<Activity> {
    let active = |evidence| {
        Ok(Activity {
            evidence,
            idle: false,
        })
    };
    let Some(root_arg) = root.to_str() else {
        return active(Vec::new());
    };
    let Some(commit) = last_commit_cached(runner, root, root_arg, ctx)? else {
        return active(Vec::new());
    };
    let mut evidence = vec![Evidence::LastCommit { at: commit }];
    if ctx.is_cancelled() || !older_than(commit, idle_days) {
        return active(evidence);
    }
    if !work_tree_clean_cached(runner, root, root_arg, ctx)? {
        return active(evidence);
    }
    evidence.push(Evidence::WorkTreeClean);
    Ok(Activity {
        evidence,
        idle: true,
    })
}

/// Risk and evidence for a project's build output `folder` (`target/`,
/// `node_modules`) beside `manifest`, or `None` when it is not offered.
/// `Some(days)` (the CLI) offers only a project idle for more than `days`,
/// as Review. `None` (the desktop) offers every project: Safe when git shows
/// it passes `safe` with every fact checked, Review when active, outside
/// git, or when that cannot be told. Either way a folder
/// holding a file git tracks is never offered, nor one whose tracked files
/// git cannot list, nor one holding a program keypair (`keypair_refusal`),
/// nor one a background job runs from or a command links into
/// (`LaunchAgents::refusal`);
/// all are noted as refused, with why. The keypair and the jobs are looked
/// for first, so such a project runs no git. Nothing a job
/// may need is Safe (`LaunchAgents::may_need`).
pub(crate) fn assess_build_output(
    runner: &dyn CommandRunner,
    folder: &Path,
    manifest: &Path,
    idle_days: Option<u64>,
    safe: SafeRule,
    ctx: &ScanContext<'_>,
) -> Result<Option<(RiskLevel, Vec<Evidence>)>> {
    if let Some(reason) = keypair_refusal(folder) {
        ctx.note_refused(folder, reason);
        return Ok(None);
    }
    let agents = ctx.launch_agents();
    if let Some(reason) = agents.refusal(folder) {
        ctx.note_refused(folder, reason.into());
        return Ok(None);
    }
    let offered = match (idle_days, safe) {
        (Some(days), _) => assess(runner, manifest, days, ctx)?.map(|e| (RiskLevel::Review, e)),
        (None, SafeRule::Quiet { days }) => match Project::of_output(folder, manifest) {
            Some(project) => Some(judge(runner, project, days, ctx)?),
            None => None,
        },
        (None, SafeRule::Untouched { days }) => {
            let Activity { evidence, idle } = activity(runner, manifest, days, ctx)?;
            // Outside git only the manifest's age is known (`NotGitRepo`).
            let risk = if idle && !evidence.contains(&Evidence::NotGitRepo) {
                RiskLevel::Safe
            } else {
                RiskLevel::Review
            };
            Some((risk, evidence))
        }
    };
    let Some(mut offered) = offered else {
        return Ok(None);
    };
    if ctx.is_cancelled() {
        return Ok(None);
    }
    if agents.may_need(folder) {
        offered.0 = RiskLevel::Review;
        offered.1.push(Evidence::JobMayNeedIt);
    }
    match tracked_files_cached(runner, folder, ctx)? {
        Tracked::No => Ok(Some(offered)),
        // Never offered, but named: the Projects page shows it as kept output.
        Tracked::Yes => {
            ctx.note_refused(folder, TRACKED.to_string());
            Ok(None)
        }
        // Fail closed, but say why rather than drop the project silently.
        Tracked::Unknown(detail) => {
            ctx.note_refused(folder, unlisted(&detail));
            Ok(None)
        }
    }
}

/// Where a project's last activity came from.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum ActivitySource {
    /// The manifest edit is the newest fact (or the only one: outside git).
    Manifest,
    /// The last commit of the work tree.
    Commit,
    /// The work tree holds uncommitted changes.
    Uncommitted,
}

/// Everything the Projects page shows about a project's activity, read
/// without the early exits `activity` takes (a fresh manifest, a fresh
/// commit), so a recent project has a date too.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct FullActivity {
    /// Unix seconds of the newest of manifest edit and last commit; `None`
    /// when the manifest cannot be read.
    pub last_at: Option<i64>,
    pub source: ActivitySource,
    /// Git answered: the work tree is known clean or known dirty. False
    /// outside git, or when git could not say (no `git`, a timeout, a filter).
    pub proven: bool,
}

/// The manifest and git facts of the project of `manifest`: manifest mtime,
/// the work tree's last commit and whether it holds uncommitted changes. Git
/// is asked once per repository per scan (the scan's cache). Anything git
/// cannot answer leaves `proven` false and the project active. `Err` only
/// when git cannot run at all for a project inside a work tree.
pub(crate) fn full_activity(
    runner: &dyn CommandRunner,
    manifest: &Path,
    ctx: &ScanContext<'_>,
) -> Result<FullActivity> {
    let manifest_at = unix_secs(manifest);
    let unknown = FullActivity {
        last_at: manifest_at,
        source: ActivitySource::Manifest,
        proven: false,
    };
    let Some(root) = manifest.parent().and_then(work_tree_root) else {
        return Ok(unknown);
    };
    let Some(root_arg) = root.to_str() else {
        return Ok(unknown);
    };
    let Some(commit) = last_commit_cached(runner, root, root_arg, ctx)? else {
        return Ok(unknown);
    };
    if !work_tree_clean_cached(runner, root, root_arg, ctx)? {
        // Dirty, or git could not say: either way not known idle.
        return Ok(FullActivity {
            last_at: Some(now_secs()),
            source: ActivitySource::Uncommitted,
            proven: true,
        });
    }
    let (last_at, source) = match manifest_at {
        Some(at) if at > commit => (at, ActivitySource::Manifest),
        _ => (commit, ActivitySource::Commit),
    };
    Ok(FullActivity {
        last_at: Some(last_at),
        source,
        proven: true,
    })
}

/// What git says about the files it tracks inside a build output folder.
enum Tracked {
    No,
    Yes,
    /// Git did not answer; the detail says why.
    Unknown(String),
}

/// A folder outside every git work tree holds no tracked file and runs no
/// git. `Err` only when git cannot run at all.
fn tracked_files(runner: &dyn CommandRunner, folder: &Path) -> Result<Tracked> {
    tracked_files_cached(runner, folder, &ScanContext::unchecked())
}

fn tracked_files_cached(
    runner: &dyn CommandRunner,
    folder: &Path,
    ctx: &ScanContext<'_>,
) -> Result<Tracked> {
    // The folder's own `.git` counts: a `node_modules` may itself be a repo.
    let Some(repo_root) = work_tree_root(folder) else {
        return Ok(Tracked::No);
    };
    let Some(folder_arg) = folder.to_str() else {
        return Ok(Tracked::Unknown(
            "its path is not UTF-8, so git was not asked".into(),
        ));
    };
    let listed = git_answer_cached(runner, repo_root, folder_arg, &["ls-files", "--", "."], ctx)?;
    Ok(match listed {
        Ok(files) if files.trim().is_empty() => Tracked::No,
        Ok(_) => Tracked::Yes,
        Err(detail) => Tracked::Unknown(detail),
    })
}

fn unlisted(detail: &str) -> String {
    format!("{UNLISTED} ({detail})")
}

/// Why build output `folder` must stay: its `deploy/` is a real directory
/// holding a program keypair, or one that cannot be listed (fail closed).
/// `anchor build` and `cargo build-sbf` write `<program>-keypair.json` there
/// once and reuse it as the program's on-chain id, and git ignores `target/`,
/// so neither a rebuild nor the tracked-files test would bring it back.
/// A `deploy` that is absent, a symlink or a file passes: removal never
/// follows a symlink. Nothing here follows one either. A `folder` replaced
/// by a file has no `deploy` either; the fingerprint check reports the change.
/// A folder named `deploy` is itself looked into too, so the guard refuses
/// it although no provider offers it (`around_program_keypair`).
fn keypair_refusal(folder: &Path) -> Option<String> {
    let own = (folder.file_name() == Some(DEPLOY.as_ref())).then(|| deploy_keypair(folder));
    match own.unwrap_or(Keypair::Absent) {
        Keypair::Absent => deploy_keypair(&folder.join(DEPLOY)).refusal(),
        held => held.refusal(),
    }
}

/// Whether a `deploy` folder holds a program keypair.
#[derive(Debug, PartialEq)]
enum Keypair {
    /// Absent, a symlink, a file, or a real folder without one.
    Absent,
    Held,
    /// It could not be listed; the error says why.
    Unreadable(String),
}

impl Keypair {
    fn refusal(self) -> Option<String> {
        match self {
            Keypair::Absent => None,
            Keypair::Held => Some(HOLDS_KEYPAIR.into()),
            Keypair::Unreadable(e) => Some(format!("{DEPLOY_UNREADABLE} ({e})")),
        }
    }
}

/// Reads `deploy` itself (only a real directory) for `<program>-keypair.json`.
fn deploy_keypair(deploy: &Path) -> Keypair {
    use std::io::ErrorKind::{NotADirectory, NotFound};
    let unreadable = |e: std::io::Error| Keypair::Unreadable(e.to_string());
    let meta = match std::fs::symlink_metadata(deploy) {
        Ok(meta) => meta,
        Err(e) if matches!(e.kind(), NotFound | NotADirectory) => return Keypair::Absent,
        Err(e) => return unreadable(e),
    };
    if !meta.file_type().is_dir() {
        return Keypair::Absent;
    }
    let entries = match std::fs::read_dir(deploy) {
        Ok(entries) => entries,
        Err(e) => return unreadable(e),
    };
    for entry in entries {
        match entry {
            Ok(entry) if entry.file_name().as_bytes().ends_with(KEYPAIR_SUFFIX) => {
                return Keypair::Held;
            }
            Ok(_) => {}
            Err(e) => return unreadable(e),
        }
    }
    Keypair::Absent
}

/// F1: when build output `folder`'s `deploy/` holds a program keypair, the
/// real folders beside `deploy/` (`debug`, `release`, `sbf-solana-solana`,
/// `idl`, `types`, ...), to offer instead of `folder` whole; `deploy/` is
/// noted as refused, with why. `None` when `deploy/` holds none, or cannot
/// be listed: `assess_build_output` then judges or refuses `folder` whole.
/// Loose files (`.rustc_info.json`, `CACHEDIR.TAG`) are not offered.
pub(crate) fn around_program_keypair(
    folder: &Path,
    ctx: &ScanContext<'_>,
) -> Option<Vec<std::path::PathBuf>> {
    let deploy = folder.join(DEPLOY);
    if deploy_keypair(&deploy) != Keypair::Held {
        return None;
    }
    ctx.note_refused(&deploy, HOLDS_KEYPAIR.into());
    let parts = super::super::fs_safe::list_children(folder, ctx)
        .into_iter()
        .filter(|child| child.file_name() != Some(DEPLOY.as_ref()))
        .filter(|child| std::fs::symlink_metadata(child).is_ok_and(|m| m.file_type().is_dir()))
        .collect();
    Some(parts)
}

/// `recheck_idle`'s half of `LaunchAgents::may_need`, for `output` offered as
/// idle. The jobs and links are read once for the run.
pub(crate) fn refuse_if_may_be_needed(
    output: &Path,
    run: &ScanContext<'_>,
) -> std::result::Result<(), String> {
    match run.launch_agents().may_need(output) {
        true => Err(JOB_MAY_NEED_IT.into()),
        false => Ok(()),
    }
}

/// `check_item` for build output: `refuse_tracked`, and refuses a folder a
/// background job runs from or a command links into. The jobs are read again for each folder, since
/// a run can start days after the scan.
pub(crate) fn refuse_needed(
    runner: &dyn CommandRunner,
    folder: &Path,
) -> std::result::Result<(), String> {
    if let Some(reason) = LaunchAgents::read_now().refusal(folder) {
        return Err(reason.into());
    }
    refuse_tracked(runner, folder)
}

/// Refuses a folder that holds a program keypair (`keypair_refusal`), a git
/// repository (`repository_refusal`) or a file git tracks, or whose tracked
/// files git cannot list, right before it is acted on. A folder that cannot
/// be stat'ed passes: the path checks report it.
pub(crate) fn refuse_tracked(
    runner: &dyn CommandRunner,
    folder: &Path,
) -> std::result::Result<(), String> {
    if std::fs::symlink_metadata(folder).is_err() {
        return Ok(());
    }
    if let Some(reason) = keypair_refusal(folder) {
        return Err(reason);
    }
    if let Some(reason) = repository_refusal(folder) {
        return Err(reason);
    }
    match tracked_files(runner, folder) {
        Ok(Tracked::No) => Ok(()),
        Ok(Tracked::Yes) => Err("git tracks files inside it".into()),
        Ok(Tracked::Unknown(detail)) => Err(unlisted(&detail)),
        Err(e) => Err(e.to_string()),
    }
}

/// The `__pycache__` folders git tracks in the work tree at `repo_root`, from
/// one `git ls-files` for the whole repository (a project can hold hundreds of
/// them, so one call per folder would not do). `None` when git cannot say,
/// which the caller treats as "any of them may be tracked". `Err` only when git
/// cannot run at all.
pub(crate) fn tracked_pycache_dirs(
    runner: &dyn CommandRunner,
    repo_root: &Path,
    ctx: &ScanContext<'_>,
) -> Result<Option<std::collections::HashSet<std::path::PathBuf>>> {
    let Some(root_arg) = repo_root.to_str() else {
        return Ok(None);
    };
    let listed = git_answer_cached(
        runner,
        repo_root,
        root_arg,
        &["ls-files", "--", ":(glob)**/__pycache__/**"],
        ctx,
    )?;
    Ok(listed.ok().map(|files| {
        files
            .lines()
            .filter_map(|file| {
                let mut dir = repo_root.join(file);
                // Up to the `__pycache__` folder itself.
                while dir.file_name().is_some_and(|n| n != "__pycache__") {
                    if !dir.pop() {
                        return None;
                    }
                }
                Some(dir)
            })
            .collect()
    }))
}

/// The top of the git work tree holding `dir`, if any.
pub(crate) fn repository_root(dir: &Path) -> Option<&Path> {
    work_tree_root(dir)
}

/// `recheck_idle` for an item offered because its project was idle: the
/// project of `manifest` must still be idle for `idle_days`, judged now,
/// once per `run`. `npm install` keeps a folder's inode, so the fingerprint
/// does not notice a project that came back into use after the scan.
pub(crate) fn refuse_if_used_since(
    runner: &dyn CommandRunner,
    manifest: &Path,
    idle_days: u64,
    run: &ScanContext<'_>,
) -> std::result::Result<(), String> {
    match activity(runner, manifest, idle_days, run) {
        Ok(now) if now.idle => Ok(()),
        Ok(_) => Err(USED_SINCE.into()),
        Err(e) => Err(e.to_string()),
    }
}

/// The nearest of `dir` and its ancestors holding `.git`: the top of the
/// work tree git finds from `dir`.
pub(super) fn work_tree_root(dir: &Path) -> Option<&Path> {
    dir.ancestors()
        .find(|dir| std::fs::symlink_metadata(dir.join(".git")).is_ok())
}

/// More than `days` days between the Unix time `at` and now.
/// Saturates, so days too many to count are never reached rather than
/// wrapping to a past that every project is older than.
fn older_than(at: i64, days: u64) -> bool {
    let threshold = i64::try_from(days)
        .unwrap_or(i64::MAX)
        .saturating_mul(SECS_PER_DAY);
    now_secs() - at > threshold
}

/// Unix time of the last commit touching `project` (a work tree's root: any
#[cfg(test)]
fn last_commit(runner: &dyn CommandRunner, project: &str) -> Result<Option<i64>> {
    last_commit_cached(
        runner,
        Path::new(project),
        project,
        &ScanContext::unchecked(),
    )
}

#[cfg(test)]
fn work_tree_clean(runner: &dyn CommandRunner, project: &str) -> Result<bool> {
    work_tree_clean_cached(
        runner,
        Path::new(project),
        project,
        &ScanContext::unchecked(),
    )
}

/// commit); `None` when git cannot answer or no commit touches it.
pub(super) fn last_commit_cached(
    runner: &dyn CommandRunner,
    repo_root: &Path,
    project: &str,
    ctx: &ScanContext<'_>,
) -> Result<Option<i64>> {
    let out = git_answer_cached(
        runner,
        repo_root,
        project,
        &["log", "-1", "--format=%ct", "--", "."],
        ctx,
    )?
    .ok();
    Ok(out.and_then(|text| text.trim().parse().ok()))
}

/// False when there are uncommitted changes or git cannot answer, and when
/// the repository's own config defines a filter `status` could run.
fn work_tree_clean_cached(
    runner: &dyn CommandRunner,
    repo_root: &Path,
    project: &str,
    ctx: &ScanContext<'_>,
) -> Result<bool> {
    if !status_runs_no_filter(runner, repo_root, project, ctx)? {
        return Ok(false);
    }
    let out = git_answer_cached(runner, repo_root, project, &STATUS, ctx)?.ok();
    Ok(out.is_some_and(|text| text.trim().is_empty()))
}

/// `no_repository_filter`, asked once per work tree and scan.
pub(super) fn status_runs_no_filter(
    runner: &dyn CommandRunner,
    repo_root: &Path,
    project: &str,
    ctx: &ScanContext<'_>,
) -> Result<bool> {
    if let Some(known) = ctx.known_git_no_filter(repo_root) {
        return Ok(known);
    }
    let answer = no_repository_filter(runner, project)?;
    ctx.note_git_no_filter(repo_root, answer);
    Ok(answer)
}

/// True when no `clean` or `process` filter comes from the repository's own
/// config (local or worktree, includes followed). Filters from the user's
/// global or system config, such as Git LFS, are the user's own. False when
/// git cannot tell.
pub(crate) fn no_repository_filter(runner: &dyn CommandRunner, project: &str) -> Result<bool> {
    let args = ["config", "--show-scope", "--get-regexp", FILTER_DRIVERS];
    match run_git(runner, project, &args) {
        Ok(outcome) if outcome.success() => Ok(outcome
            .stdout
            .lines()
            .all(|line| line.starts_with("global\t") || line.starts_with("system\t"))),
        // `--get-regexp` exits 1 when nothing matches.
        Ok(outcome) => Ok(outcome.status == Some(1)),
        Err(CommandError::Timeout { .. } | CommandError::NonUtf8(_)) => Ok(false),
        Err(CommandError::NotFound(_) | CommandError::Spawn { .. }) => Err(unavailable()),
    }
}

/// Why git is not asked about `project`: a config git reads for it names a
/// promisor remote (`LAZY_FETCH`), whatever its scope, or git could not say.
/// `None` when it names none.
pub(crate) fn fetch_refusal(runner: &dyn CommandRunner, project: &str) -> Result<Option<String>> {
    match run_git(runner, project, &["config", "--get-regexp", LAZY_FETCH]) {
        // `--get-regexp` exits 1 when nothing matches.
        Ok(outcome) if outcome.status == Some(1) => Ok(None),
        Ok(outcome) if outcome.success() => Ok(Some(FETCHES.into())),
        Ok(outcome) => Ok(Some(exit_detail(&outcome))),
        Err(e @ (CommandError::Timeout { .. } | CommandError::NonUtf8(_))) => {
            Ok(Some(e.to_string()))
        }
        Err(CommandError::NotFound(_) | CommandError::Spawn { .. }) => Err(unavailable()),
    }
}

/// `git` for a command that reads objects (`log`, `status`, `ls-files`),
/// caching `fetch_refusal` per git work-tree root in `ctx`.
pub(super) fn git_answer_cached(
    runner: &dyn CommandRunner,
    repo_root: &Path,
    project: &str,
    args: &[&str],
    ctx: &ScanContext<'_>,
) -> Result<std::result::Result<String, String>> {
    let refusal = match ctx.known_git_fetch_refusal(repo_root) {
        Some(cached) => cached,
        None => {
            let value = fetch_refusal(runner, project)?;
            // Only cache the clean "no lazy-fetch config" outcome so transient
            // timeouts/refusals are re-checked if another idle window queries.
            if value.is_none() {
                ctx.note_git_fetch_refusal(repo_root, None);
            }
            value
        }
    };
    if let Some(why) = refusal {
        return Ok(Err(why));
    }
    match run_git(runner, project, args) {
        Ok(outcome) if outcome.success() => Ok(Ok(outcome.stdout)),
        Ok(outcome) => Ok(Err(exit_detail(&outcome))),
        Err(e @ (CommandError::Timeout { .. } | CommandError::NonUtf8(_))) => {
            Ok(Err(e.to_string()))
        }
        Err(CommandError::NotFound(_) | CommandError::Spawn { .. }) => Err(unavailable()),
    }
}

/// `git <INSPECT_ONLY> -C <project> <args>`.
pub(crate) fn run_git(
    runner: &dyn CommandRunner,
    project: &str,
    args: &[&str],
) -> std::result::Result<CommandOutcome, CommandError> {
    let mut full = INSPECT_ONLY.to_vec();
    full.extend_from_slice(&["-C", project]);
    full.extend_from_slice(args);
    runner.output(GIT, &full, TOOL_TIMEOUT)
}

fn unavailable() -> crate::error::Error {
    engine_error!("git is unavailable, so projects inside git repositories cannot be checked")
}

/// The exit status and git's first stderr line, e.g. the `/usr/bin/git`
/// shim's "xcrun: error: invalid active developer path" without the
/// Command Line Tools.
pub(crate) fn exit_detail(outcome: &CommandOutcome) -> String {
    let status = match outcome.status {
        Some(code) => format!("git exited with status {code}"),
        None => "git was stopped by a signal".into(),
    };
    let first_line = outcome
        .stderr
        .lines()
        .map(str::trim)
        .find(|l| !l.is_empty());
    match first_line {
        Some(line) => {
            let line: String = line.chars().take(DETAIL_CHARS).collect();
            format!("{status}: {line}")
        }
        None => status,
    }
}

pub(super) fn unix_secs(path: &Path) -> Option<i64> {
    let modified = std::fs::symlink_metadata(path).ok()?.modified().ok()?;
    Some(modified.duration_since(UNIX_EPOCH).ok()?.as_secs() as i64)
}

pub(super) fn now_secs() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs() as i64)
}

/// Git argument lists for mocks in this module and its providers.
#[cfg(test)]
pub(crate) mod test_support {
    use std::path::Path;

    use super::{FILTER_DRIVERS, GIT, INSPECT_ONLY, LAZY_FETCH};
    use crate::runner::test_support::MockRunner;

    /// `args` as `git_answer` sends them for `project`.
    pub(crate) fn git_args(project: &Path, args: &[&str]) -> Vec<String> {
        let project = project.to_str().unwrap();
        INSPECT_ONLY
            .iter()
            .chain(&["-C", project])
            .chain(args)
            .map(|s| s.to_string())
            .collect()
    }

    /// `runner`, answering that `project`'s config defines no filter and
    /// names no promisor remote.
    pub(crate) fn no_filters(runner: MockRunner, project: &Path) -> MockRunner {
        let args = git_args(
            project,
            &["config", "--show-scope", "--get-regexp", FILTER_DRIVERS],
        );
        let args: Vec<&str> = args.iter().map(String::as_str).collect();
        never_fetches(runner, project).with_exit(GIT, &args, 1, "")
    }

    /// `runner`, answering that `dir`'s config names no promisor remote.
    pub(crate) fn never_fetches(runner: MockRunner, dir: &Path) -> MockRunner {
        let args = git_args(dir, &["config", "--get-regexp", LAZY_FETCH]);
        let args: Vec<&str> = args.iter().map(String::as_str).collect();
        runner.with_exit(GIT, &args, 1, "")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::types::CleanItem;
    use crate::runner::test_support::MockRunner;
    use std::fs;
    use std::path::PathBuf;

    use crate::clean::discover::discover_checked;
    use crate::clean::process::test_support::MockChecker;
    use crate::clean::providers::{
        build_folders::BuildFolders, node_modules::NodeModules, python_caches::PythonCaches,
        rust_targets::RustTargets, CleanProvider,
    };
    use crate::clean::scan_context::ScanContext;
    use std::sync::{
        atomic::{AtomicBool, AtomicUsize, Ordering},
        Arc,
    };
    const IDLE_DAYS: u64 = 30;
    const UNTOUCHED: SafeRule = SafeRule::Untouched {
        days: BUILD_OUTPUT_SAFE_DAYS,
    };

    struct CancellingRunner {
        flag: AtomicBool,
        calls: AtomicUsize,
    }
    impl CommandRunner for CancellingRunner {
        fn which(&self, _: &str) -> bool {
            true
        }
        fn run(&self, _: &str, _: &[&str]) -> crate::runner::CommandOutput {
            panic!("unbounded runner must not be used")
        }
        fn output(
            &self,
            _: &str,
            _: &[&str],
            _: std::time::Duration,
        ) -> std::result::Result<crate::runner::CommandOutcome, CommandError> {
            self.calls.fetch_add(1, Ordering::SeqCst);
            self.flag.store(true, Ordering::Release);
            Ok(crate::runner::CommandOutcome {
                status: Some(0),
                stdout: "1".into(),
                stderr: String::new(),
            })
        }
    }

    fn cancellation_fixture() -> tempfile::TempDir {
        let root = tempfile::tempdir().unwrap();
        for index in 0..3 {
            let project = root.path().join(format!("project-{index}"));
            for dir in [".git", "node_modules", "target", ".venv"] {
                fs::create_dir_all(project.join(dir)).unwrap();
            }
            fs::write(project.join(".venv/pyvenv.cfg"), "home = fixture").unwrap();
            for manifest in ["package.json", "Cargo.toml", "pyproject.toml"] {
                let file = fs::File::create(project.join(manifest)).unwrap();
                file.set_modified(UNIX_EPOCH + std::time::Duration::from_secs(1))
                    .unwrap();
            }
        }
        root
    }

    /// Kinds 0 to 2 list idle projects (the CLI); 3 and 4 list every
    /// project's build output (the desktop).
    fn cancelling_provider(
        kind: usize,
        root: &Path,
        runner: Arc<CancellingRunner>,
    ) -> Box<dyn CleanProvider> {
        match kind {
            0 | 3 => {
                let mut p = NodeModules::with_runner(IDLE_DAYS, runner.clone());
                p.search_roots = vec![root.into()];
                p.all_projects = kind == 3;
                Box::new(p)
            }
            1 | 4 => {
                let mut p = RustTargets::with_runner(IDLE_DAYS, runner.clone());
                p.search_roots = vec![root.into()];
                p.all_projects = kind == 4;
                Box::new(p)
            }
            _ => {
                let mut p = PythonCaches::with_runner(IDLE_DAYS, runner.clone());
                p.search_roots = vec![root.into()];
                Box::new(p)
            }
        }
    }

    /// `node-modules` and `build-folders` judge the same `package.json`: git
    /// is asked once per scan, and again by the next scan.
    #[test]
    fn a_projects_activity_is_asked_of_git_once_per_scan() {
        let root = cancellation_fixture();
        let manifest = root.path().join("project-0/package.json");
        let runner = CancellingRunner {
            flag: AtomicBool::new(false),
            calls: AtomicUsize::new(0),
        };
        let ctx = ScanContext::unchecked();
        let first = activity(&runner, &manifest, IDLE_DAYS, &ctx).unwrap();
        let asked = runner.calls.load(Ordering::SeqCst);
        assert!(asked > 0);
        assert_eq!(
            activity(&runner, &manifest, IDLE_DAYS, &ctx).unwrap(),
            first
        );
        assert_eq!(
            runner.calls.load(Ordering::SeqCst),
            asked,
            "no git the second time"
        );
        activity(&runner, &manifest, 7, &ctx).unwrap();
        assert!(
            runner.calls.load(Ordering::SeqCst) > asked,
            "other idle days ask again"
        );
        let next = runner.calls.load(Ordering::SeqCst);
        activity(&runner, &manifest, IDLE_DAYS, &ScanContext::unchecked()).unwrap();
        assert!(
            runner.calls.load(Ordering::SeqCst) > next,
            "a new scan asks again"
        );
    }

    #[test]
    fn idle_providers_stop_git_requests_after_cancellation() {
        let root = cancellation_fixture();
        for kind in 0..5 {
            let runner = Arc::new(CancellingRunner {
                flag: AtomicBool::new(false),
                calls: AtomicUsize::new(0),
            });
            let providers = vec![cancelling_provider(kind, root.path(), runner.clone())];
            let probe = MockChecker::none();
            let ctx = ScanContext::new(Some(&runner.flag), &probe);
            let report = discover_checked(&providers, &ctx, None);
            assert!(report.cancelled);
            assert_eq!(
                runner.calls.load(Ordering::SeqCst),
                1,
                "{} must not start status or another project's log after cancellation",
                providers[0].id()
            );
        }
    }

    fn tempdir(label: &str) -> PathBuf {
        let base = std::env::temp_dir().join(format!(
            "tiny-clean-activity-{}-{}",
            label,
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&base).unwrap();
        base
    }

    /// `<root>/proj/Cargo.toml`, 90 days old.
    fn old_manifest(root: &Path) -> PathBuf {
        let proj = root.join("proj");
        fs::create_dir_all(&proj).unwrap();
        let manifest = proj.join("Cargo.toml");
        fs::write(&manifest, b"[package]\n").unwrap();
        let old = SystemTime::now() - std::time::Duration::from_secs(90 * 86_400);
        fs::File::open(&manifest)
            .unwrap()
            .set_modified(old)
            .unwrap();
        manifest
    }

    use super::test_support::{git_args, never_fetches, no_filters};

    /// Mock git answering `log` with `commit_secs_ago` and `status` with `dirty`.
    fn mock_git(project: &Path, commit_days_ago: i64, status: &str) -> MockRunner {
        let log = git_args(project, &["log", "-1", "--format=%ct", "--", "."]);
        let st = git_args(project, &STATUS);
        let ct = now_secs() - commit_days_ago * SECS_PER_DAY;
        no_filters(MockRunner::new(), project)
            .with_exit(GIT, &as_strs(&log), 0, &format!("{ct}\n"))
            .with_exit(GIT, &as_strs(&st), 0, status)
    }

    fn as_strs(args: &[String]) -> Vec<&str> {
        args.iter().map(String::as_str).collect()
    }

    fn mark_repo(root: &Path) {
        fs::create_dir_all(root.join(".git")).unwrap();
    }

    fn run(runner: &MockRunner, manifest: &Path) -> Result<Option<Vec<Evidence>>> {
        assess(runner, manifest, IDLE_DAYS, &ScanContext::unchecked())
    }

    #[test]
    fn no_repo_is_decided_by_manifest_and_says_so() {
        let root = tempdir("norepo");
        let manifest = old_manifest(&root);
        let runner = MockRunner::new();
        let evidence = run(&runner, &manifest).unwrap().expect("offered");
        assert!(matches!(
            evidence.as_slice(),
            [Evidence::ManifestModified { file, .. }, Evidence::NotGitRepo] if file == "Cargo.toml"
        ));
        assert!(runner.output_calls.lock().unwrap().is_empty());
    }

    #[test]
    fn old_commit_and_clean_tree_is_offered_with_git_evidence() {
        let root = tempdir("clean");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let runner = mock_git(&root, 60, "");
        let evidence = run(&runner, &manifest).unwrap().expect("offered");
        assert!(matches!(evidence[0], Evidence::ManifestModified { .. }));
        assert!(matches!(evidence[1], Evidence::LastCommit { .. }));
        assert_eq!(evidence[2], Evidence::WorkTreeClean);
        assert_eq!(evidence.len(), 3);
    }

    #[test]
    fn recent_commit_is_not_offered() {
        let root = tempdir("recent");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let runner = mock_git(&root, 2, "");
        assert_eq!(run(&runner, &manifest).unwrap(), None);
    }

    #[test]
    fn dirty_tree_is_not_offered() {
        let root = tempdir("dirty");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let runner = mock_git(&root, 60, " M src/main.rs\n");
        assert_eq!(run(&runner, &manifest).unwrap(), None);
    }

    #[test]
    fn git_non_zero_exit_is_not_offered() {
        let root = tempdir("nonzero");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let log = git_args(&root, &["log", "-1", "--format=%ct", "--", "."]);
        let old = format!("{}\n", now_secs() - 60 * SECS_PER_DAY);
        let runner =
            never_fetches(MockRunner::new(), &root).with_exit(GIT, &as_strs(&log), 128, &old);
        assert_eq!(run(&runner, &manifest).unwrap(), None);
    }

    /// A committed repository whose config runs `.git/probe.sh` as a
    /// filesystem monitor and, with `filter`, as a clean filter for every
    /// file. The script leaves `.git/ran` behind.
    /// Fixture git, away from the user's own config and hooks.
    fn setup(dir: &Path, args: &[&str]) -> String {
        setup_at(dir, args, None)
    }

    /// `setup`, committing at Unix time `at` when given.
    fn setup_at(dir: &Path, args: &[&str], at: Option<i64>) -> String {
        let date = at.map(|at| format!("@{at} +0000"));
        let out = std::process::Command::new(GIT)
            .args([
                "-c",
                "core.hooksPath=/dev/null",
                "-c",
                "commit.gpgSign=false",
                "-c",
                "user.name=t",
                "-c",
                "user.email=t@t",
            ])
            .arg("-C")
            .arg(dir)
            .args(args)
            .env("GIT_CONFIG_GLOBAL", "/dev/null")
            .env("GIT_CONFIG_NOSYSTEM", "1")
            .envs(
                date.iter()
                    .flat_map(|d| [("GIT_AUTHOR_DATE", d), ("GIT_COMMITTER_DATE", d)]),
            )
            .output()
            .unwrap();
        assert!(out.status.success(), "git {args:?}");
        String::from_utf8(out.stdout).unwrap()
    }

    /// `script` in `dir/.git`, executable, leaving `.git/ran` behind and
    /// then running `then`.
    fn probe_script(dir: &Path, then: &str) -> String {
        let script = dir.join(".git/probe.sh");
        let ran = dir.join(".git/ran");
        fs::write(
            &script,
            format!("#!/bin/sh\ntouch '{}'\n{then}\n", ran.display()),
        )
        .unwrap();
        let mut perms = fs::metadata(&script).unwrap().permissions();
        std::os::unix::fs::PermissionsExt::set_mode(&mut perms, 0o755);
        fs::set_permissions(&script, perms).unwrap();
        script.to_str().unwrap().to_string()
    }

    fn hostile_repo(filter: bool) -> tempfile::TempDir {
        let repo = tempfile::tempdir().unwrap();
        let dir = repo.path();
        let setup = |args: &[&str]| setup(dir, args);
        fs::write(dir.join("file.txt"), "kept\n").unwrap();
        setup(&["init", "-q"]);
        setup(&["add", "file.txt"]);
        setup(&["commit", "-qm", "init"]);
        let script = probe_script(dir, "cat");
        setup(&["config", "core.fsmonitor", &script]);
        if filter {
            fs::write(dir.join(".git/info/attributes"), "* filter=probe\n").unwrap();
            setup(&["config", "filter.probe.clean", &script]);
        }
        // An mtime equal to the index's makes git re-read the file through filters.
        let index = fs::metadata(dir.join(".git/index"))
            .unwrap()
            .modified()
            .unwrap();
        fs::File::open(dir.join("file.txt"))
            .unwrap()
            .set_modified(index)
            .unwrap();
        repo
    }

    /// RP-05: `ios/Pods` serves the app whose `src/` changes daily, however
    /// long `ios/` has gone without a commit.
    #[test]
    fn a_folder_untouched_in_a_repository_in_use_is_not_idle() {
        if !Path::new(GIT).exists() {
            return;
        }
        let repo = tempfile::tempdir().unwrap();
        let dir = repo.path();
        let podfile = dir.join("ios/Podfile");
        fs::create_dir_all(dir.join("ios")).unwrap();
        fs::create_dir_all(dir.join("src")).unwrap();
        fs::write(&podfile, "platform :ios\n").unwrap();
        fs::write(dir.join("src/app.js"), "x\n").unwrap();
        let long_ago = now_secs() - 60 * SECS_PER_DAY;
        setup(dir, &["init", "-q"]);
        setup(dir, &["add", "ios/Podfile"]);
        setup_at(dir, &["commit", "-qm", "ios"], Some(long_ago));
        setup(dir, &["add", "src/app.js"]);
        setup(dir, &["commit", "-qm", "today"]);
        fs::File::open(&podfile)
            .unwrap()
            .set_modified(UNIX_EPOCH + std::time::Duration::from_secs(long_ago as u64))
            .unwrap();
        let ctx = ScanContext::unchecked();
        let found = activity(&crate::runner::RealRunner, &podfile, 7, &ctx).unwrap();
        assert!(!found.idle, "{:?}", found.evidence);
        assert!(
            found
                .evidence
                .iter()
                .any(|e| matches!(e, Evidence::LastCommit { at } if !older_than(*at, 1))),
            "{:?}",
            found.evidence
        );
    }

    /// Git is asked once per repository, however many manifests it holds.
    #[test]
    fn a_repository_is_asked_once_for_all_its_projects() {
        let root = tempdir("one-repo");
        mark_repo(&root);
        let first = old_manifest(&root);
        let second = root.join("web/package.json");
        fs::create_dir_all(second.parent().unwrap()).unwrap();
        fs::write(&second, b"{}").unwrap();
        fs::File::open(&second)
            .unwrap()
            .set_modified(SystemTime::now() - std::time::Duration::from_secs(90 * 86_400))
            .unwrap();
        let runner = mock_git(&root, 60, "");
        let ctx = ScanContext::unchecked();
        for manifest in [&first, &second] {
            assert!(activity(&runner, manifest, IDLE_DAYS, &ctx).unwrap().idle);
        }
        let logs = runner
            .output_calls
            .lock()
            .unwrap()
            .iter()
            .filter(|call| call.contains("--format=%ct"))
            .count();
        assert_eq!(logs, 1);
    }

    #[test]
    fn inspecting_a_repository_runs_no_program_its_config_names() {
        if !Path::new(GIT).exists() {
            return;
        }
        let repo = hostile_repo(false);
        let dir = repo.path().to_str().unwrap();
        let runner = crate::runner::RealRunner;
        assert!(last_commit(&runner, dir).unwrap().is_some());
        assert!(work_tree_clean(&runner, dir).unwrap());
        assert!(!repo.path().join(".git/ran").exists(), "the fsmonitor ran");
    }

    #[test]
    fn a_repository_defining_its_own_filter_is_not_asked_for_status() {
        if !Path::new(GIT).exists() {
            return;
        }
        let repo = hostile_repo(true);
        let dir = repo.path().to_str().unwrap();
        assert!(!work_tree_clean(&crate::runner::RealRunner, dir).unwrap());
        assert!(
            !repo.path().join(".git/ran").exists(),
            "the clean filter ran"
        );
    }

    /// A repository that lacks the commit `HEAD` names and whose config,
    /// through `key`, names a promisor remote reached by `.git/probe.sh`.
    fn promisor_repo(key: &str, value: &str) -> tempfile::TempDir {
        let repo = tempfile::tempdir().unwrap();
        let dir = repo.path();
        setup(dir, &["init", "-q"]);
        setup(dir, &["commit", "-q", "--allow-empty", "-m", "init"]);
        let head = setup(dir, &["rev-parse", "HEAD"]);
        let (fan, rest) = head.trim().split_at(2);
        fs::remove_file(dir.join(".git/objects").join(fan).join(rest)).unwrap();
        setup(
            dir,
            &["config", "remote.origin.url", "ssh://probe.invalid/x"],
        );
        setup(
            dir,
            &["config", "core.sshCommand", &probe_script(dir, "exit 1")],
        );
        setup(dir, &["config", key, value]);
        repo
    }

    #[test]
    fn a_repository_that_could_fetch_is_asked_nothing_that_reads_objects() {
        if !Path::new(GIT).exists() {
            return;
        }
        for (key, value) in [
            ("extensions.partialClone", "origin"),
            ("remote.origin.promisor", "true"),
            ("remote.origin.partialCloneFilter", "blob:none"),
        ] {
            let repo = promisor_repo(key, value);
            let dir = repo.path().to_str().unwrap();
            let runner = crate::runner::RealRunner;
            assert_eq!(last_commit(&runner, dir).unwrap(), None, "{key}");
            assert!(!work_tree_clean(&runner, dir).unwrap(), "{key}");
            assert!(
                matches!(tracked_files(&runner, repo.path()).unwrap(), Tracked::Unknown(why) if why == FETCHES),
                "{key}"
            );
            assert!(!repo.path().join(".git/ran").exists(), "{key}: it fetched");
        }
    }

    /// A git too old for `GIT_NO_LAZY_FETCH` has this check alone.
    #[test]
    fn a_repository_naming_a_promisor_remote_is_asked_only_for_its_config() {
        let root = tempdir("promisor");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let check = git_args(&root, &["config", "--get-regexp", LAZY_FETCH]);
        let found = "remote.origin.promisor true\n";
        let runner = MockRunner::new().with_exit(GIT, &as_strs(&check), 0, found);
        assert_eq!(run(&runner, &manifest).unwrap(), None);
        assert_eq!(
            *runner.output_calls.lock().unwrap(),
            [format!("{GIT} {}", check.join(" "))]
        );
    }

    /// A config git cannot read is refused for that reason, not as a fetch.
    #[test]
    fn a_config_git_cannot_read_is_refused_with_gits_own_reason() {
        let root = tempdir("bad-config");
        mark_repo(&root);
        let (folder, _) = rust_project(&root, 40);
        let check = git_args(&folder, &["config", "--get-regexp", LAZY_FETCH]);
        let broken = CommandOutcome {
            status: Some(128),
            stdout: String::new(),
            stderr: "fatal: bad config line 1 in file .git/config\n".into(),
        };
        let runner = MockRunner::new().with_output(GIT, &as_strs(&check), Ok(broken));
        let why = refuse_tracked(&runner, &folder).unwrap_err();
        assert!(
            why.contains("status 128: fatal: bad config line 1"),
            "{why}"
        );
        assert!(!why.contains(FETCHES), "{why}");
    }

    /// The transport lock, which every git obeys: with no protocol allowed
    /// the fetch is refused before the remote's command starts. The control
    /// run shows the fixture does fetch when nothing stops it.
    #[test]
    fn no_transport_is_allowed_to_git() {
        if !Path::new(GIT).exists() {
            return;
        }
        let repo = promisor_repo("remote.origin.promisor", "true");
        let ran = repo.path().join(".git/ran");
        let log = |allow_no_protocol: bool| {
            let mut git = std::process::Command::new(GIT);
            git.arg("-C").arg(repo.path());
            git.args(["log", "-1", "--format=%ct", "--", "."]);
            git.env_remove("GIT_NO_LAZY_FETCH");
            if allow_no_protocol {
                git.env("GIT_ALLOW_PROTOCOL", "");
            } else {
                git.env_remove("GIT_ALLOW_PROTOCOL");
            }
            git.output().unwrap();
        };
        log(false);
        assert!(ran.exists(), "the fixture no longer fetches by itself");
        fs::remove_file(&ran).unwrap();
        log(true);
        assert!(!ran.exists(), "it fetched");
        let git = crate::runner::TOOL_ENV
            .iter()
            .find(|(tool, _)| *tool == "git");
        assert!(git.is_some_and(|(_, env)| env.contains(&("GIT_ALLOW_PROTOCOL", ""))));
    }

    /// The second lock: even asked, a git that knows `GIT_NO_LAZY_FETCH`
    /// (2.45 on) fetches nothing, because every git the runner starts has it.
    #[test]
    fn git_started_by_the_runner_never_fetches_a_missing_object() {
        let knows_the_switch = std::process::Command::new(GIT)
            .args(["--no-lazy-fetch", "version"])
            .output()
            .is_ok_and(|out| out.status.success());
        if !knows_the_switch {
            return;
        }
        let repo = promisor_repo("remote.origin.promisor", "true");
        let dir = repo.path().to_str().unwrap();
        let log = ["log", "-1", "--format=%ct", "--", "."];
        let asked = run_git(&crate::runner::RealRunner, dir, &log).unwrap();
        assert!(!asked.success(), "the commit is missing");
        assert!(!repo.path().join(".git/ran").exists(), "it fetched");
    }

    #[test]
    fn filters_from_the_users_own_config_still_allow_status() {
        let project = Path::new("/p");
        let args = git_args(
            project,
            &["config", "--show-scope", "--get-regexp", FILTER_DRIVERS],
        );
        let answer = |stdout: &str| {
            let runner = never_fetches(MockRunner::new(), project)
                .with_exit(GIT, &as_strs(&args), 0, stdout)
                .with_exit(GIT, &as_strs(&git_args(project, &STATUS)), 0, "");
            work_tree_clean(&runner, "/p").unwrap()
        };
        assert!(answer("global\tfilter.lfs.clean git-lfs clean -- %f\nsystem\tfilter.lfs.process git-lfs filter-process\n"));
        assert!(!answer(
            "global\tfilter.lfs.clean git-lfs clean -- %f\nlocal\tfilter.x.clean ./x\n"
        ));
        assert!(!answer("worktree\tfilter.x.process ./x\n"));
    }

    #[test]
    fn git_status_failure_is_not_offered() {
        let root = tempdir("status-fails");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let project = root.as_path();
        let st = git_args(project, &STATUS);
        let runner = mock_git(project, 60, "").with_exit(GIT, &as_strs(&st), 128, "");
        assert_eq!(run(&runner, &manifest).unwrap(), None);
    }

    #[test]
    fn git_timeout_is_not_offered() {
        let root = tempdir("timeout");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let log = git_args(&root, &["log", "-1", "--format=%ct", "--", "."]);
        let timeout = CommandError::Timeout {
            bin: GIT.to_string(),
            timeout_ms: 30_000,
        };
        let runner =
            never_fetches(MockRunner::new(), &root).with_output(GIT, &as_strs(&log), Err(timeout));
        assert_eq!(run(&runner, &manifest).unwrap(), None);
    }

    #[test]
    fn unparsable_commit_time_is_not_offered() {
        let root = tempdir("garbage");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let log = git_args(&root, &["log", "-1", "--format=%ct", "--", "."]);
        let runner = never_fetches(MockRunner::new(), &root).with_exit(
            GIT,
            &as_strs(&log),
            0,
            "not a number\n",
        );
        assert_eq!(run(&runner, &manifest).unwrap(), None);
    }

    #[test]
    fn unavailable_git_inside_a_repo_is_an_error() {
        let root = tempdir("nogit");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let err = run(&MockRunner::new(), &manifest).unwrap_err();
        assert!(err.to_string().contains("git is unavailable"), "{err}");
    }

    #[test]
    fn git_file_marks_a_linked_work_tree() {
        let root = tempdir("worktree");
        fs::write(root.join(".git"), b"gitdir: /elsewhere/.git/worktrees/x\n").unwrap();
        let manifest = old_manifest(&root);
        let runner = mock_git(&root, 2, "");
        // Recent commit proves git was consulted, so the .git file was detected.
        assert_eq!(run(&runner, &manifest).unwrap(), None);
        assert!(!runner.output_calls.lock().unwrap().is_empty());
    }

    // ---------- build output (spec OC16, OC17) ----------

    /// `<root>/proj/<manifest>`, `days` old, beside an empty `<folder>/`.
    /// Returns (folder, manifest). Never exactly 7 days: the rules are strict.
    fn build_project(root: &Path, manifest: &str, folder: &str, days: u64) -> (PathBuf, PathBuf) {
        let proj = root.join("proj");
        fs::create_dir_all(proj.join(folder)).unwrap();
        fs::write(proj.join("package-lock.json"), b"{}").unwrap();
        let manifest = proj.join(manifest);
        fs::write(&manifest, b"{}").unwrap();
        let when = SystemTime::now() - std::time::Duration::from_secs(days * 86_400);
        fs::File::open(&manifest)
            .unwrap()
            .set_modified(when)
            .unwrap();
        (proj.join(folder), manifest)
    }

    fn rust_project(root: &Path, days: u64) -> (PathBuf, PathBuf) {
        build_project(root, "Cargo.toml", "target", days)
    }

    fn ls_files(runner: MockRunner, folder: &Path, status: i32, stdout: &str) -> MockRunner {
        let args = git_args(folder, &["ls-files", "--", "."]);
        never_fetches(runner, folder).with_exit(GIT, &as_strs(&args), status, stdout)
    }

    /// The desktop's listing: every project.
    fn desktop(
        runner: &MockRunner,
        project: &(PathBuf, PathBuf),
    ) -> Result<Option<(RiskLevel, Vec<Evidence>)>> {
        desktop_after(runner, project, BUILD_OUTPUT_SAFE_DAYS)
    }

    /// The desktop's listing with `safe_days` chosen.
    fn desktop_after(
        runner: &MockRunner,
        (folder, manifest): &(PathBuf, PathBuf),
        safe_days: u64,
    ) -> Result<Option<(RiskLevel, Vec<Evidence>)>> {
        let ctx = ScanContext::unchecked();
        let safe = SafeRule::Untouched { days: safe_days };
        assess_build_output(runner, folder, manifest, None, safe, &ctx)
    }

    /// The CLI's listing: projects idle for `IDLE_DAYS`.
    fn cli(
        runner: &MockRunner,
        (folder, manifest): &(PathBuf, PathBuf),
    ) -> Result<Option<(RiskLevel, Vec<Evidence>)>> {
        let ctx = ScanContext::unchecked();
        let days = Some(IDLE_DAYS);
        assess_build_output(runner, folder, manifest, days, UNTOUCHED, &ctx)
    }

    fn risk_of(found: Option<(RiskLevel, Vec<Evidence>)>) -> Option<RiskLevel> {
        found.map(|(risk, _)| risk)
    }

    #[test]
    fn desktop_lists_an_idle_project_outside_git_as_review_without_running_git() {
        // Only the manifest's age is known outside git; it does not prove idle.
        let project = rust_project(&tempdir("bo-idle"), 40);
        let runner = MockRunner::new();
        let (risk, evidence) = desktop(&runner, &project).unwrap().expect("listed");
        assert_eq!(risk, RiskLevel::Review);
        assert!(matches!(
            evidence.as_slice(),
            [Evidence::ManifestModified { .. }, Evidence::NotGitRepo]
        ));
        assert!(runner.output_calls.lock().unwrap().is_empty());
        // The CLI still offers it, as before.
        let (risk, evidence) = cli(&runner, &project).unwrap().expect("offered");
        assert_eq!(risk, RiskLevel::Review);
        assert_eq!(evidence.last(), Some(&Evidence::NotGitRepo));
    }

    #[test]
    fn desktop_lists_an_active_project_as_review() {
        let project = rust_project(&tempdir("bo-active"), 2);
        let (risk, evidence) = desktop(&MockRunner::new(), &project)
            .unwrap()
            .expect("listed");
        assert_eq!(risk, RiskLevel::Review);
        assert!(matches!(
            evidence.as_slice(),
            [Evidence::ManifestModified { .. }]
        ));
        // The CLI still lists only projects idle for `--idle-days`.
        assert_eq!(cli(&MockRunner::new(), &project).unwrap(), None);
    }

    #[test]
    fn desktop_marks_an_idle_repo_project_safe_with_every_git_fact() {
        let root = tempdir("bo-repo-idle");
        mark_repo(&root);
        let project = rust_project(&root, 40);
        let runner = ls_files(mock_git(&root, 8, ""), &project.0, 0, "");
        let (risk, evidence) = desktop(&runner, &project).unwrap().expect("offered");
        assert_eq!(risk, RiskLevel::Safe);
        assert!(matches!(
            evidence.as_slice(),
            [
                Evidence::ManifestModified { .. },
                Evidence::LastCommit { .. },
                Evidence::WorkTreeClean
            ]
        ));
    }

    /// SC2, RP-13: the scan can be days old, so a project judged idle then
    /// is judged again right before its build output goes.
    #[test]
    fn a_project_used_since_the_scan_is_refused_at_run_time() {
        let root = tempdir("bo-recheck");
        mark_repo(&root);
        let project = rust_project(&root, 40);
        let recheck = |runner: &MockRunner| {
            refuse_if_used_since(
                runner,
                &project.1,
                BUILD_OUTPUT_SAFE_DAYS,
                &ScanContext::unchecked(),
            )
        };
        assert_eq!(recheck(&mock_git(&root, 40, "")), Ok(()));
        assert_eq!(recheck(&mock_git(&root, 1, "")), Err(USED_SINCE.into()));
        assert_eq!(
            recheck(&mock_git(&root, 40, " M src/lib.rs\n")),
            Err(USED_SINCE.into())
        );
        let safe = CleanItem {
            category_id: "rust-targets".into(),
            category_label: "rust-targets".into(),
            path: project.0.clone(),
            size: 1,
            risk: RiskLevel::Safe,
            evidence: Vec::new(),
        };
        let used = Arc::new(mock_git(&root, 1, ""));
        let provider = RustTargets::with_runner(IDLE_DAYS, used.clone());
        assert_eq!(
            provider.recheck_idle(&safe, &ScanContext::unchecked()),
            Err(USED_SINCE.into())
        );
        // Review build output is an active project the user ticked on purpose.
        let review = CleanItem {
            risk: RiskLevel::Review,
            ..safe
        };
        let calls = used.output_calls.lock().unwrap().len();
        assert_eq!(
            provider.recheck_idle(&review, &ScanContext::unchecked()),
            Ok(())
        );
        assert_eq!(used.output_calls.lock().unwrap().len(), calls);
    }

    /// RP-13: one run asks git about a project once, however many of its
    /// folders go (`node_modules` and `.next` share a `package.json`).
    #[test]
    fn a_run_judges_each_project_once() {
        let root = tempdir("bo-recheck-once");
        mark_repo(&root);
        let project = rust_project(&root, 40);
        let runner = mock_git(&root, 40, "");
        let calls = || runner.output_calls.lock().unwrap().len();
        let run = ScanContext::unchecked();
        let recheck = |run: &ScanContext<'_>| {
            refuse_if_used_since(&runner, &project.1, BUILD_OUTPUT_SAFE_DAYS, run)
        };
        assert_eq!(recheck(&run), Ok(()));
        let per_project = calls();
        assert!(per_project > 0);
        assert_eq!(recheck(&run), Ok(()));
        assert_eq!(calls(), per_project, "the second folder asks no git");
        assert_eq!(recheck(&ScanContext::unchecked()), Ok(()));
        assert_eq!(calls(), 2 * per_project, "another run asks again");
    }

    /// CA1: the days chosen draw the Safe line for the manifest and the last
    /// commit alike. A project in git is Safe once idle for more than the
    /// days chosen; never exactly N days, as the rule is strict.
    #[test]
    fn the_days_chosen_decide_when_build_output_is_safe() {
        use RiskLevel::{Review, Safe};
        // (manifest days old, last commit days ago, days chosen, risk)
        let cases = [
            // The same project, idle for 10 days.
            (10, 10, 7, Safe),
            (10, 10, 14, Review),
            (10, 10, 30, Review),
            // Either side of each boundary.
            (6, 6, 7, Review),
            (8, 8, 7, Safe),
            (13, 13, 14, Review),
            (15, 15, 14, Safe),
            (29, 29, 30, Review),
            (31, 31, 30, Safe),
            // An old manifest with a recent commit.
            (40, 13, 14, Review),
            (40, 15, 14, Safe),
            (40, 29, 30, Review),
            (40, 31, 30, Safe),
            // Days too many to count are never reached.
            (40, 40, u64::MAX, Review),
            (40, 40, 1 << 62, Review),
        ];
        for (manifest_days, commit_days, safe_days, expected) in cases {
            let root = tempfile::tempdir().unwrap();
            mark_repo(root.path());
            let project = rust_project(root.path(), manifest_days);
            let runner = ls_files(mock_git(root.path(), commit_days, ""), &project.0, 0, "");
            assert_eq!(
                risk_of(desktop_after(&runner, &project, safe_days).unwrap()),
                Some(expected),
                "manifest {manifest_days} days, commit {commit_days} days, {safe_days} chosen"
            );
        }
    }

    #[test]
    fn desktop_lists_a_recent_commit_or_uncommitted_changes_as_review() {
        let root = tempdir("bo-repo-active");
        mark_repo(&root);
        let project = rust_project(&root, 40);
        let dir = root.as_path();
        let recent = ls_files(mock_git(dir, 2, ""), &project.0, 0, "");
        assert_eq!(
            risk_of(desktop(&recent, &project).unwrap()),
            Some(RiskLevel::Review)
        );
        let dirty = ls_files(mock_git(dir, 40, " M src/lib.rs\n"), &project.0, 0, "");
        let (risk, evidence) = desktop(&dirty, &project).unwrap().expect("listed");
        assert_eq!(risk, RiskLevel::Review);
        assert!(!evidence.contains(&Evidence::WorkTreeClean));
    }

    #[test]
    fn desktop_lists_a_project_whose_activity_git_cannot_tell_as_review() {
        let root = tempdir("bo-unknown");
        mark_repo(&root);
        let project = rust_project(&root, 40);
        let dir = root.as_path();
        let log = git_args(dir, &["log", "-1", "--format=%ct", "--", "."]);
        let failed_log = ls_files(never_fetches(MockRunner::new(), dir), &project.0, 0, "")
            .with_exit(GIT, &as_strs(&log), 128, "");
        let (risk, evidence) = desktop(&failed_log, &project).unwrap().expect("listed");
        assert_eq!(risk, RiskLevel::Review);
        assert!(matches!(
            evidence.as_slice(),
            [Evidence::ManifestModified { .. }]
        ));
        let st = git_args(dir, &STATUS);
        let timeout = CommandError::Timeout {
            bin: GIT.to_string(),
            timeout_ms: 30_000,
        };
        let status_timeout = ls_files(mock_git(dir, 40, ""), &project.0, 0, "").with_output(
            GIT,
            &as_strs(&st),
            Err(timeout),
        );
        assert_eq!(
            risk_of(desktop(&status_timeout, &project).unwrap()),
            Some(RiskLevel::Review)
        );
    }

    #[test]
    fn build_output_holding_tracked_files_is_never_offered() {
        let root = tempdir("bo-tracked");
        mark_repo(&root);
        let project = rust_project(&root, 40);
        let dir = root.as_path();
        let runner = ls_files(mock_git(dir, 40, ""), &project.0, 0, "fixture.bin\n");
        let ctx = ScanContext::unchecked();
        assert_eq!(
            assess_build_output(&runner, &project.0, &project.1, None, UNTOUCHED, &ctx).unwrap(),
            None
        );
        assert_eq!(cli(&runner, &project).unwrap(), None);
        // The user's own files: never offered, but named, so the Projects page can show them as kept.
        let refused = ctx.take_findings().refused;
        assert_eq!(refused.get(&project.0).map(String::as_str), Some(TRACKED));
    }

    /// `ls-files` in `folder` exits 1 the way the `/usr/bin/git` shim does
    /// without the Command Line Tools.
    fn ls_files_without_clt(runner: MockRunner, folder: &Path) -> MockRunner {
        let args = git_args(folder, &["ls-files", "--", "."]);
        let outcome = CommandOutcome {
            status: Some(1),
            stdout: String::new(),
            stderr: format!("{XCRUN_ERROR}\nsecond line\n"),
        };
        never_fetches(runner, folder).with_output(GIT, &as_strs(&args), Ok(outcome))
    }

    const XCRUN_ERROR: &str =
        "xcrun: error: invalid active developer path (/Library/Developer/CommandLineTools)";

    #[test]
    fn build_output_git_cannot_list_is_refused_with_the_reason() {
        let root = tempdir("bo-ls-fails");
        mark_repo(&root);
        let project = rust_project(&root, 40);
        let dir = root.as_path();
        let refusals = |runner: &MockRunner, idle_days| {
            let ctx = ScanContext::unchecked();
            let listed =
                assess_build_output(runner, &project.0, &project.1, idle_days, UNTOUCHED, &ctx)
                    .unwrap();
            assert_eq!(listed, None, "never offered");
            ctx.take_findings().refused
        };
        let shim = ls_files_without_clt(mock_git(dir, 40, ""), &project.0);
        for idle_days in [None, Some(IDLE_DAYS)] {
            let refused = refusals(&shim, idle_days);
            let reason = &refused[&project.0];
            assert!(reason.starts_with(UNLISTED), "{reason}");
            assert!(reason.contains(XCRUN_ERROR), "{reason}");
            assert!(!reason.contains("second line"), "{reason}");
        }
        let failed = ls_files(mock_git(dir, 40, ""), &project.0, 128, "");
        assert!(refusals(&failed, None)[&project.0].contains("status 128"));
        let ls = git_args(&project.0, &["ls-files", "--", "."]);
        let timeout = CommandError::Timeout {
            bin: GIT.to_string(),
            timeout_ms: 30_000,
        };
        let timed_out = never_fetches(mock_git(dir, 40, ""), &project.0).with_output(
            GIT,
            &as_strs(&ls),
            Err(timeout),
        );
        assert!(refusals(&timed_out, None)[&project.0].contains("did not finish"));
    }

    #[test]
    fn a_category_says_which_projects_git_could_not_check() {
        let root = tempdir("bo-refused-category");
        mark_repo(&root);
        let (folder, _) = rust_project(&root, 40);
        let runner = ls_files_without_clt(mock_git(&root, 40, ""), &folder);
        let opts = crate::options::CleanOptions {
            all_build_output: true,
            ..Default::default()
        };
        let mut provider = RustTargets::with_options(&opts, Arc::new(runner));
        provider.search_roots = vec![root.clone()];
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(provider)];
        let probe = MockChecker::none();
        let report = discover_checked(&providers, &ScanContext::new(None, &probe), None);
        match &report.categories[0].outcome {
            crate::clean::discover::CategoryOutcome::Found { items, refused, .. } => {
                assert!(items.is_empty());
                assert_eq!(refused.len(), 1);
                assert_eq!(refused[0].0, folder);
                assert!(refused[0].1.contains(XCRUN_ERROR), "{}", refused[0].1);
            }
            other => panic!("unexpected {other:?}"),
        }
    }

    /// CA1: each build output provider judges its projects by the days its
    /// options carry, here a project in git idle for 10 days.
    #[test]
    fn build_output_providers_take_the_days_from_their_options() {
        use RiskLevel::{Review, Safe};
        let projects = [
            ("Cargo.toml", "target"),
            ("package.json", "node_modules"),
            ("package.json", ".next"),
        ];
        for (manifest, folder) in projects {
            for (build_output_safe_days, expected) in [(7, Safe), (14, Review), (30, Review)] {
                let root = tempfile::tempdir().unwrap();
                mark_repo(root.path());
                let project = build_project(root.path(), manifest, folder, 10);
                let runner = Arc::new(ls_files(mock_git(root.path(), 10, ""), &project.0, 0, ""));
                let opts = crate::options::CleanOptions {
                    all_build_output: true,
                    build_output_safe_days,
                    ..Default::default()
                };
                let roots = vec![root.path().to_path_buf()];
                let provider: Box<dyn CleanProvider> = match folder {
                    "target" => {
                        let mut p = RustTargets::with_options(&opts, runner);
                        p.search_roots = roots;
                        Box::new(p)
                    }
                    "node_modules" => {
                        let mut p = NodeModules::with_options(&opts, runner);
                        p.search_roots = roots;
                        Box::new(p)
                    }
                    _ => {
                        let mut p = BuildFolders::with_options(&opts, runner);
                        p.search_roots = roots;
                        Box::new(p)
                    }
                };
                let items = provider.discover(&ScanContext::unchecked()).unwrap();
                let found: Vec<_> = items.iter().map(|i| (&i.path, i.risk)).collect();
                assert_eq!(
                    found,
                    [(&project.0, expected)],
                    "{folder} at {build_output_safe_days} days"
                );
                // SC2 with CA1: the run-time recheck judges by the same days.
                let safe = CleanItem {
                    risk: Safe,
                    ..items[0].clone()
                };
                let rechecked = provider.recheck_idle(&safe, &ScanContext::unchecked());
                let still_idle = if expected == Safe {
                    Ok(())
                } else {
                    Err(USED_SINCE.into())
                };
                assert_eq!(
                    rechecked, still_idle,
                    "{folder} rechecked at {build_output_safe_days} days"
                );
            }
        }
    }

    #[test]
    fn a_build_output_folder_that_is_its_own_repo_is_checked() {
        let (folder, manifest) =
            build_project(&tempdir("bo-own-repo"), "package.json", "node_modules", 40);
        mark_repo(&folder);
        let runner = ls_files(MockRunner::new(), &folder, 0, "index.js\n");
        assert_eq!(desktop(&runner, &(folder, manifest)).unwrap(), None);
    }

    #[test]
    fn unavailable_git_fails_the_desktop_listing_of_a_repo_project() {
        let root = tempdir("bo-nogit");
        mark_repo(&root);
        let project = rust_project(&root, 40);
        let err = desktop(&MockRunner::new(), &project).unwrap_err();
        assert!(err.to_string().contains("git is unavailable"), "{err}");
    }

    #[test]
    fn the_cli_keeps_idle_build_output_review_with_the_same_evidence() {
        let root = tempdir("bo-cli");
        mark_repo(&root);
        let project = rust_project(&root, 40);
        let runner = ls_files(mock_git(&root, 40, ""), &project.0, 0, "");
        let (risk, evidence) = cli(&runner, &project).unwrap().expect("offered");
        assert_eq!(risk, RiskLevel::Review);
        assert_eq!(
            Some(evidence),
            assess(&runner, &project.1, IDLE_DAYS, &ScanContext::unchecked()).unwrap()
        );
    }

    #[test]
    fn the_guard_refuses_tracked_build_output_before_acting() {
        let root = tempdir("bo-guard");
        mark_repo(&root);
        let (folder, _) = rust_project(&root, 40);
        assert!(refuse_tracked(&ls_files(MockRunner::new(), &folder, 0, ""), &folder).is_ok());
        let tracked = ls_files(MockRunner::new(), &folder, 0, "fixture.bin\n");
        assert!(refuse_tracked(&tracked, &folder).is_err());
        let failed = ls_files_without_clt(MockRunner::new(), &folder);
        assert!(refuse_tracked(&failed, &folder)
            .unwrap_err()
            .starts_with(UNLISTED));
        assert!(refuse_tracked(&MockRunner::new(), &folder)
            .unwrap_err()
            .contains("git is unavailable"));
        // A missing folder is left to the path checks, which report it.
        assert!(refuse_tracked(&MockRunner::new(), &root.join("gone")).is_ok());
    }

    /// `<folder>/deploy/<program>-keypair.json`, as `anchor build` leaves it.
    fn add_keypair(folder: &Path) -> PathBuf {
        let deploy = folder.join(DEPLOY);
        fs::create_dir_all(&deploy).unwrap();
        fs::write(deploy.join("my_program.so"), b"elf").unwrap();
        let keypair = deploy.join("my_program-keypair.json");
        fs::write(&keypair, b"[1,2,3]").unwrap();
        keypair
    }

    /// An idle project in git that would be Safe, but its `target/deploy`
    /// holds the program's keypair: never offered, noted as refused, and no
    /// git is asked.
    #[test]
    fn build_output_holding_a_program_keypair_is_never_offered() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().to_path_buf();
        mark_repo(&root);
        let project = rust_project(&root, 40);
        add_keypair(&project.0);
        let runner = MockRunner::new();
        for idle_days in [None, Some(IDLE_DAYS)] {
            let ctx = ScanContext::unchecked();
            let listed =
                assess_build_output(&runner, &project.0, &project.1, idle_days, UNTOUCHED, &ctx)
                    .unwrap();
            assert_eq!(listed, None, "never offered ({idle_days:?})");
            assert_eq!(ctx.take_findings().refused[&project.0], HOLDS_KEYPAIR);
        }
        assert!(runner.output_calls.lock().unwrap().is_empty(), "no git");
    }

    /// Every build output provider (`check_item`) refuses a folder holding
    /// a program keypair right before acting, even one git says is clean.
    #[test]
    fn the_guard_refuses_build_output_holding_a_program_keypair() {
        let projects = [
            ("Cargo.toml", "target"),
            ("package.json", "node_modules"),
            ("package.json", ".next"),
        ];
        for (manifest, folder) in projects {
            let temp = tempfile::tempdir().unwrap();
            let root = temp.path().to_path_buf();
            mark_repo(&root);
            let (folder, _) = build_project(&root, manifest, folder, 40);
            let runner = Arc::new(ls_files(MockRunner::new(), &folder, 0, ""));
            let opts = crate::options::CleanOptions::default();
            let provider: Box<dyn CleanProvider> = match manifest {
                "Cargo.toml" => Box::new(RustTargets::with_options(&opts, runner)),
                _ if folder.ends_with("node_modules") => {
                    Box::new(NodeModules::with_options(&opts, runner))
                }
                _ => Box::new(BuildFolders::with_options(&opts, runner)),
            };
            assert_eq!(provider.check_item(&folder), Ok(()), "{}", provider.id());
            let keypair = add_keypair(&folder);
            assert_eq!(
                provider.check_item(&folder),
                Err(HOLDS_KEYPAIR.into()),
                "{}",
                provider.id()
            );
            assert!(keypair.exists(), "a check removes nothing");
        }
    }

    /// Only a real `deploy` directory is read: a symlink or a file named
    /// `deploy` is removed as itself, never followed. A keypair-like name
    /// elsewhere in the folder does not count.
    #[test]
    fn only_a_real_deploy_directory_is_looked_into() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().to_path_buf();
        let (folder, _) = rust_project(&root, 40);
        let outside = root.join("keys");
        add_keypair(&outside);
        std::os::unix::fs::symlink(outside.join(DEPLOY), folder.join(DEPLOY)).unwrap();
        fs::write(folder.join("other-keypair.json"), b"[]").unwrap();
        assert_eq!(keypair_refusal(&folder), None, "a symlinked deploy");
        fs::remove_file(folder.join(DEPLOY)).unwrap();
        fs::write(folder.join(DEPLOY), b"not a folder").unwrap();
        assert_eq!(keypair_refusal(&folder), None, "a file named deploy");
        fs::remove_file(folder.join(DEPLOY)).unwrap();
        fs::create_dir(folder.join(DEPLOY)).unwrap();
        fs::write(folder.join("deploy/my_program.so"), b"elf").unwrap();
        assert_eq!(keypair_refusal(&folder), None, "no keypair in deploy");
        assert!(refuse_tracked(&MockRunner::new(), &folder).is_ok());
        // A build folder replaced by a file is the fingerprint's to report.
        let replaced = root.join("replaced");
        fs::write(&replaced, b"a file now").unwrap();
        assert_eq!(keypair_refusal(&replaced), None, "not a directory");
    }

    /// Fail closed: a `deploy` that cannot be listed may hold a keypair.
    #[test]
    fn build_output_whose_deploy_cannot_be_listed_is_refused() {
        use std::os::unix::fs::PermissionsExt;
        if unsafe { libc::geteuid() } == 0 {
            eprintln!("skipped: root lists every folder");
            return;
        }
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().to_path_buf();
        let project = rust_project(&root, 40);
        let deploy = add_keypair(&project.0).parent().unwrap().to_path_buf();
        fs::set_permissions(&deploy, fs::Permissions::from_mode(0o000)).unwrap();
        let ctx = ScanContext::unchecked();
        let runner = MockRunner::new();
        let listed = assess_build_output(&runner, &project.0, &project.1, None, UNTOUCHED, &ctx);
        let guarded = refuse_tracked(&runner, &project.0);
        fs::set_permissions(&deploy, fs::Permissions::from_mode(0o755)).unwrap();
        assert_eq!(listed.unwrap(), None);
        let reason = &ctx.take_findings().refused[&project.0];
        assert!(reason.starts_with(DEPLOY_UNREADABLE), "{reason}");
        assert!(guarded.unwrap_err().starts_with(DEPLOY_UNREADABLE));
    }

    fn full(runner: &MockRunner, manifest: &Path) -> FullActivity {
        full_activity(runner, manifest, &ScanContext::unchecked()).unwrap()
    }

    #[test]
    fn full_activity_dates_a_project_with_a_fresh_commit() {
        let root = tempdir("full-recent");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let got = full(&mock_git(&root, 2, ""), &manifest);
        assert_eq!(got.source, ActivitySource::Commit);
        assert!(got.proven);
        let age = now_secs() - got.last_at.unwrap();
        assert!((2 * SECS_PER_DAY..3 * SECS_PER_DAY).contains(&age));
    }

    #[test]
    fn full_activity_takes_the_newer_of_manifest_and_commit() {
        let root = tempdir("full-manifest-newer");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        // The manifest is 90 days old, the last commit 200.
        let got = full(&mock_git(&root, 200, ""), &manifest);
        assert_eq!(got.source, ActivitySource::Manifest);
        assert!(got.proven);
        assert_eq!(got.last_at, unix_secs(&manifest));
    }

    #[test]
    fn full_activity_reads_uncommitted_changes_as_active_now() {
        let root = tempdir("full-dirty");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let got = full(&mock_git(&root, 400, " M src/lib.rs\n"), &manifest);
        assert_eq!(got.source, ActivitySource::Uncommitted);
        assert!(now_secs() - got.last_at.unwrap() < 60);
    }

    #[test]
    fn full_activity_outside_git_has_only_the_manifest_and_is_unproven() {
        let root = tempdir("full-nogit");
        let manifest = old_manifest(&root);
        let runner = MockRunner::new();
        let got = full(&runner, &manifest);
        assert_eq!(got.source, ActivitySource::Manifest);
        assert!(!got.proven);
        assert_eq!(got.last_at, unix_secs(&manifest));
        assert!(runner.output_calls.lock().unwrap().is_empty());
    }

    #[test]
    fn full_activity_with_a_git_that_cannot_answer_is_unproven() {
        let root = tempdir("full-unknown");
        mark_repo(&root);
        let manifest = old_manifest(&root);
        let log = git_args(&root, &["log", "-1", "--format=%ct", "--", "."]);
        let runner =
            never_fetches(MockRunner::new(), &root).with_exit(GIT, &as_strs(&log), 128, "");
        let got = full(&runner, &manifest);
        assert!(!got.proven);
        assert_eq!(got.source, ActivitySource::Manifest);
    }

    #[test]
    fn output_a_background_job_runs_from_is_refused_with_why() {
        let home = tempdir("bo-job");
        let (target, manifest) = rust_project(&home, 40);
        let jobs = home.join("Library/LaunchAgents");
        let judged = || {
            let agents = LaunchAgents::read(Some(home.clone()), &[]);
            let ctx = ScanContext::unchecked().with_launch_agents(agents);
            let runner = MockRunner::new();
            let judged =
                assess_build_output(&runner, &target, &manifest, None, UNTOUCHED, &ctx).unwrap();
            (
                judged.is_some(),
                ctx.take_findings().refused.remove(&target),
            )
        };
        assert_eq!(judged(), (true, None));
        fs::create_dir_all(&jobs).unwrap();
        let program = target.join("release/app");
        fs::write(jobs.join("a.plist"), program.to_str().unwrap()).unwrap();
        assert_eq!(
            judged(),
            (
                false,
                Some(crate::clean::providers::launch_agents::RUNS_FROM_IT.to_string())
            )
        );
        let _ = fs::remove_dir_all(&home);
    }

    #[test]
    fn nothing_is_safe_while_the_jobs_cannot_be_read() {
        let home = tempdir("bo-jobs-unread");
        fs::create_dir_all(home.join(".git")).unwrap();
        let (target, manifest) = rust_project(&home, 40);
        let root_args = |args: &[&str]| git_args(&home, args);
        let runner = no_filters(MockRunner::new(), &home)
            .with_exit(
                GIT,
                &as_strs(&root_args(&["log", "-1", "--format=%ct", "--", "."])),
                0,
                "1",
            )
            .with_exit(GIT, &as_strs(&root_args(&STATUS)), 0, "");
        let runner = ls_files(runner, &target, 0, "");
        let risk = || {
            let agents = LaunchAgents::read(Some(home.clone()), &[]);
            let ctx = ScanContext::unchecked().with_launch_agents(agents);
            let judged = assess_build_output(&runner, &target, &manifest, None, UNTOUCHED, &ctx);
            let (risk, evidence) = judged.unwrap().unwrap();
            let held = evidence.contains(&Evidence::JobMayNeedIt);
            assert_eq!(held, risk == RiskLevel::Review);
            risk
        };
        assert_eq!(risk(), RiskLevel::Safe);
        fs::create_dir_all(home.join("Library")).unwrap();
        fs::write(home.join("Library/LaunchAgents"), "not a folder").unwrap();
        assert_eq!(risk(), RiskLevel::Review);
        let _ = fs::remove_dir_all(&home);
    }

    #[test]
    fn a_safe_folder_a_job_came_to_need_is_refused_before_acting() {
        let dir = tempfile::tempdir().unwrap();
        let output = dir.path().join("app/dist");
        fs::create_dir_all(&output).unwrap();
        fs::create_dir_all(dir.path().join("Library/LaunchAgents")).unwrap();
        let refused = |job: &str| {
            let plist = dir
                .path()
                .join("Library/LaunchAgents/com.example.job.plist");
            fs::write(plist, dir.path().join(job).display().to_string()).unwrap();
            let agents = LaunchAgents::read(Some(dir.path().to_path_buf()), &[]);
            let run = ScanContext::unchecked().with_launch_agents(agents);
            let rule = SafeRule::Quiet { days: 7 };
            let manifest = dir.path().join("app/package.json");
            let result = rule.recheck(&MockRunner::new(), &output, &manifest, &run);
            result == Err(JOB_MAY_NEED_IT.to_string())
        };
        assert!(refused("app/run.sh"));
        assert!(!refused("other/run.sh"));
    }
}
