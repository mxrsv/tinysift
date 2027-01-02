//! Startup files apps left in `~/Library/LaunchAgents` when they were
//! removed, and moving them to the Trash.
//!
//! [`left_behind`] is the one rule for what may be offered and it is strict:
//! the job names an app no longer on this Mac, its program is known to be
//! gone from a folder apps install into, nothing runs under its label, and no
//! app anywhere on this Mac has its vendor or name ([`apps_anywhere`]). A file
//! only an administrator may change is never offered.
//!
//! A move never takes a path from its caller. [`freeze`] keeps what was
//! listed, [`move_to_trash`] reads everything again and moves a file only
//! when it is the same file, still left behind, and passes the path checks
//! uninstall uses. Nothing is deleted for good, retried or done as root.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Duration;

use super::{
    discover_startup_files, AppIndex, Control, Env, ItemKind, Location, LoginItem, OwnerState,
    Roots,
};
use crate::clean::checked_execute::{
    ancestors_are_real_dirs, policy_unchanged, protection_skip, ItemOutcome, SkipReason, StopReason,
};
use crate::clean::finder_trash::Trash;
use crate::clean::fs_safe::PathFingerprint;
use crate::clean::protection_store::StoreLease;
use crate::clean::providers::app_orphans::spotlight_bundle_ids_within;
use crate::runner::CommandRunner;
use crate::uninstall::{check_file, is_gone, PresentApps};

/// The list waits for Spotlight, so a slow one means nothing is offered.
const SPOTLIGHT_LIMIT: Duration = Duration::from_secs(5);

/// What [`left_behind`] judges an item by.
pub(super) struct Evidence<'a> {
    pub roots: &'a Roots,
    pub index: &'a AppIndex,
    /// The plist's `AssociatedBundleIdentifiers`.
    pub associated: &'a [String],
    /// False when launchd's table of this session could not be read, so
    /// nothing is known not to run.
    pub launchd_read: bool,
    /// [`apps_anywhere`], asked for only when all else holds. `None` when it
    /// is not known.
    pub apps: &'a dyn Fn() -> Option<&'a PresentApps>,
}

/// The apps on this Mac wherever they are: Spotlight's, those of `index` and
/// the running ones. An app moved to Downloads, a deeper folder or another
/// disk is not gone. `None` when Spotlight lists no app or is slow: every app
/// would then look gone.
pub(super) fn apps_anywhere<'a>(
    runner: &dyn CommandRunner,
    index: &AppIndex,
    running: impl Iterator<Item = &'a String>,
) -> Option<PresentApps> {
    let spotlight = spotlight_bundle_ids_within(runner, SPOTLIGHT_LIMIT).ok()?;
    if spotlight.ids.is_empty() {
        return None;
    }
    let mut ids = spotlight.ids;
    ids.extend(index.apps.iter().filter_map(|app| app.bundle_id.clone()));
    ids.extend(running.cloned());
    let listed = index.apps.iter().map(|app| &app.path);
    let paths = spotlight.paths.iter().chain(listed).map(PathBuf::as_path);
    Some(PresentApps::from_ids(ids).with_names_of(paths))
}

/// Whether `item` is a startup file its removed app left behind, which
/// TinySift may move to the Trash.
pub(super) fn left_behind(item: &LoginItem, evidence: &Evidence<'_>) -> bool {
    let (roots, index) = (evidence.roots, evidence.index);
    let (Some(plist), Some(program), Some(label)) =
        (&item.plist_path, &item.program, item.label.as_deref())
    else {
        return false;
    };
    item.kind == ItemKind::LaunchAgent
        && item.location == Location::UserLaunchAgents
        && plist.parent() == Some(roots.user_agents.as_path())
        && item.control == Control::Switchable
        && item.owner.state == OwnerState::Gone
        && !item.deferred
        && !item.is_tinysift
        && evidence.launchd_read
        && item.pid.is_none()
        && names_one_job(label)
        && !label.to_ascii_lowercase().starts_with("com.apple.")
        && index.by_bundle_id(label).is_none()
        && index.by_label_prefix(label).is_none()
        && ancestors_are_real_dirs(plist)
        && in_app_folder(program, roots)
        && names_a_product(program, evidence)
        && is_gone(program)
        && (evidence.apps)().is_some_and(|apps| {
            let owner = item.owner.name.as_deref();
            !apps.claims(label)
                && !evidence.associated.iter().any(|id| apps.claims(id))
                && !owner.is_some_and(|name| apps.goes_by(name))
        })
}

/// Whether the app the job names is one a person installs: in an app folder, or
/// named by its id. An `Updater.app` in a `Library` says nothing of the app it
/// updates.
fn names_a_product(program: &Path, evidence: &Evidence<'_>) -> bool {
    let mut app_dirs = evidence.roots.app_dirs.iter();
    !evidence.associated.is_empty() || app_dirs.any(|dir| program.starts_with(dir))
}

/// A label that is one name to launchd: an empty one would make
/// `gui/<uid>/<label>` name the whole session.
fn names_one_job(label: &str) -> bool {
    !label.trim().is_empty() && !label.contains('/')
}

/// Whether `program` lies where apps and their helpers are installed: an app
/// folder, `/Library` or `~/Library`. A program missing from anywhere else
/// may be a build that comes back or a disk that is not connected. The folder
/// itself must be readable, or everything in it looks gone.
fn in_app_folder(program: &Path, roots: &Roots) -> bool {
    let libraries = [&roots.global_agents, &roots.user_agents]
        .into_iter()
        .filter_map(|agents| agents.parent());
    roots
        .app_dirs
        .iter()
        .map(PathBuf::as_path)
        .chain(libraries)
        .any(|folder| {
            program.starts_with(folder)
                && !program.iter().any(|part| part == "..")
                && fs::read_dir(folder).is_ok()
        })
}

/// One file as the person was shown it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StartupFile {
    /// The item's id ([`LoginItem::id`]).
    pub id: String,
    /// The removed app's name, else its bundle id.
    pub app: String,
    pub path: PathBuf,
    label: String,
    program: PathBuf,
    fingerprint: Result<PathFingerprint, SkipReason>,
}

/// What [`freeze`] refuses: an id that is not a file left behind now.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[error("{0} is not a startup file of an app that is gone")]
pub struct NotLeftBehind(pub String);

/// The files behind `ids`, read fresh. Fails as a whole when one of them may
/// not be moved.
pub fn freeze(env: &Env, ids: &[String]) -> Result<Vec<StartupFile>, NotLeftBehind> {
    let mut found = removable(env);
    ids.iter()
        .map(|id| found.remove(id).ok_or_else(|| NotLeftBehind(id.clone())))
        .collect()
}

fn removable(env: &Env) -> HashMap<String, StartupFile> {
    discover_startup_files(env)
        .items
        .into_iter()
        .filter(|item| item.removable)
        .filter_map(|item| {
            let path = item.plist_path?;
            let label = item.label?;
            Some((
                item.id.clone(),
                StartupFile {
                    id: item.id,
                    app: item
                        .owner
                        .name
                        .or(item.owner.bundle_id)
                        .unwrap_or_else(|| label.clone()),
                    fingerprint: fs::symlink_metadata(&path)
                        .map(|meta| PathFingerprint::of(&meta))
                        .map_err(|e| SkipReason::SafetyCheckFailed(e.to_string())),
                    path,
                    label,
                    program: item.program?,
                },
            ))
        })
        .collect()
}

/// Everything a move needs besides the files.
pub struct MoveContext<'a> {
    pub home: &'a Path,
    pub trash: &'a dyn Trash,
    /// The saved "always keep" rules, locked for the whole run.
    pub policy: &'a StoreLease<'a>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StartupFileResult {
    pub id: String,
    pub path: PathBuf,
    pub outcome: ItemOutcome,
    /// The file moved and launchd still holds the job it had read from it, or
    /// may: it ends with the login session.
    pub still_loaded: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct StartupFilesReport {
    /// One entry per file, in the order given.
    pub results: Vec<StartupFileResult>,
    pub stopped: Option<StopReason>,
}

/// Moves `files` to the Trash, each only while it is still what was listed.
/// launchd then forgets a job it had loaded from a moved file. The record of
/// one TinySift had turned off stays, as launchd's `disable` does: the same
/// file put back is still off, and its row says who did it.
pub fn move_to_trash(
    env: &Env,
    files: &[StartupFile],
    ctx: &MoveContext<'_>,
) -> StartupFilesReport {
    let now = removable(env);
    let mut report = StartupFilesReport::default();
    for file in files {
        let outcome = if report.stopped.is_some() {
            ItemOutcome::NotAttempted
        } else {
            match policy_unchanged(ctx.policy) {
                Err(stop) => {
                    report.stopped = Some(stop);
                    ItemOutcome::NotAttempted
                }
                Ok(()) => match check(file, now.get(&file.id), env, ctx) {
                    Err(reason) => ItemOutcome::Skipped(reason),
                    Ok(()) => move_one(file, ctx.trash),
                },
            }
        };
        let moved = outcome == ItemOutcome::MovedToTrash;
        report.results.push(StartupFileResult {
            id: file.id.clone(),
            path: file.path.clone(),
            outcome,
            still_loaded: moved && !unload(env, file),
        });
    }
    report
}

/// Everything that must hold right before `file` moves, its identity last.
fn check(
    file: &StartupFile,
    now: Option<&StartupFile>,
    env: &Env,
    ctx: &MoveContext<'_>,
) -> Result<(), SkipReason> {
    // Left behind by another rule, another app or another file than listed.
    if now != Some(file) || !is_gone(&file.program) {
        return Err(SkipReason::Changed);
    }
    protection_skip(ctx.policy, &file.path)?;
    check_file(
        &file.path,
        &file.fingerprint,
        &env.roots.user_agents,
        ctx.home,
    )
}

fn move_one(file: &StartupFile, trash: &dyn Trash) -> ItemOutcome {
    match trash.move_to_trash(&file.path) {
        Ok(()) => ItemOutcome::MovedToTrash,
        Err(error) => ItemOutcome::Failed {
            error,
            source_present: fs::symlink_metadata(&file.path).is_ok(),
        },
    }
}

/// Whether launchd holds no job read from `file` any more. Two files may
/// share one label, so a job read from another file is left alone.
fn unload(env: &Env, file: &StartupFile) -> bool {
    let launchctl = env.launchctl();
    let holds_it = || match launchctl.gui_services() {
        Ok(services) if !services.contains_key(&file.label) => Some(false),
        Ok(_) => launchctl
            .job_file(&file.label)
            .ok()
            .map(|path| path.as_deref() == Some(file.path.as_path())),
        Err(_) => None,
    };
    match holds_it() {
        Some(false) => true,
        Some(true) => {
            // Its exit code says little, so the table is read again.
            let _ = launchctl.bootout(&file.label);
            holds_it() == Some(false)
        }
        None => false,
    }
}
