//! What Chrome's headless runs leave in `~/Library/Caches`: a script or an
//! agent that starts Chrome with no window gives each run a profile of its own
//! here, and nothing removes it (`CleanOptions::headless_chrome`).
//!
//! The Chrome with windows keeps its cache beside this folder, never in it, so
//! an open Chrome is no reason to hold it. A headless one is, and so is a file
//! changed within the last day.

use std::path::{Path, PathBuf};

use crate::clean::fs_safe::dir_size_newest_checked;
use crate::clean::open_files::Running;
use crate::clean::process::{command_line_running, running_by_command_line};
use crate::clean::scan_context::{LockReason, ScanContext};
use crate::runner::CommandRunner;
use crate::unix_time::now_secs;

/// Below the home.
pub(super) const HEADLESS_CHROME: &str = "Library/Caches/Google/Chrome-headless";
pub(super) const OWNER: &str = "Google Chrome";
/// `pgrep -f` pattern for a Chrome started with no window. It may match more
/// (another program given both words), which only holds the folder back.
pub(super) const HEADLESS_COMMAND_LINE: &str =
    "Google Chrome.* --?headless( |=|$)|chrome-headless-shell";
const DAY: i64 = 24 * 60 * 60;

/// The folder with its size and newest file, or nothing once it is noted as
/// locked.
pub(super) fn list(
    runner: &dyn CommandRunner,
    ctx: &ScanContext<'_>,
    folder: &Path,
) -> Option<(PathBuf, u64, Option<i64>)> {
    let (size, newest) = dir_size_newest_checked(folder, ctx);
    if size == 0 {
        return None;
    }
    if let Some(reason) = lock(runner, newest) {
        ctx.note_locked(folder, reason, size);
        return None;
    }
    ctx.add_root(folder);
    Some((folder.to_path_buf(), size, newest))
}

/// The same rules right before the folder is removed. What cannot be read may
/// be new, so it refuses.
pub(super) fn check(runner: &dyn CommandRunner, folder: &Path) -> Result<(), String> {
    let ctx = ScanContext::worker(None);
    let (_, newest) = dir_size_newest_checked(folder, &ctx);
    if !ctx.take_findings().unreadable.is_empty() {
        return Err("part of it could not be read".into());
    }
    match lock(runner, newest) {
        None => Ok(()),
        Some(LockReason::HeadlessChromeRunning) => Err("headless Chrome is running".into()),
        Some(LockReason::UsedRecently) => Err("it was used in the last 24 hours".into()),
        Some(reason) => Err(format!("{reason:?}")),
    }
}

/// Whether a headless Chrome runs, for a cache folder coming back.
pub(super) fn running(runner: &dyn CommandRunner) -> Running {
    running_by_command_line(runner, HEADLESS_COMMAND_LINE, "headless Chrome")
}

fn lock(runner: &dyn CommandRunner, newest: Option<i64>) -> Option<LockReason> {
    match command_line_running(runner, HEADLESS_COMMAND_LINE) {
        Ok(false) => {}
        Ok(true) => return Some(LockReason::HeadlessChromeRunning),
        Err(detail) => return Some(LockReason::Unknown { detail }),
    }
    let now = now_secs();
    newest
        .is_some_and(|at| at > now - DAY)
        .then_some(LockReason::UsedRecently)
}

#[cfg(test)]
mod tests;
