//! Put Back for Smart Clean: an item a run moved to the Trash goes back to
//! where it was, from what the run recorded (`ItemResult::trashed`). The move
//! itself is [`undo_moves`]: nothing is replaced, no folder is created, and
//! each item answers for itself. On top of it, an item whose app is running
//! stays in the Trash: the apps a provider names (`CleanProvider::item_apps`)
//! and the programs only it knows how to look for
//! (`CleanProvider::blocks_put_back`).

pub mod store;

use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use super::checked_execute::ancestors_are_real_dirs;
use super::fs_safe::PathFingerprint;
use super::open_files::Running;
use super::process::AppProbe;
use super::providers::trash::added_at;
use super::providers::CleanProvider;
use super::undo::{in_a_trash, is_missing, refused, undo_moves, UndoItem, UndoOutcome};

/// One item in the Trash, as the run that moved it recorded it.
#[derive(Debug, Clone)]
pub struct TrashedItem {
    pub moved: UndoItem,
    /// The apps that had to be closed for the move (`CleanProvider::item_apps`
    /// of the item and all it carried), and have to be for its way back.
    pub apps: Vec<String>,
    /// The item, then everything it carried. Each category is asked whether a
    /// program it knows runs (`CleanProvider::blocks_put_back`).
    pub parts: Vec<MovedPart>,
    /// When it arrived in the Trash, in Unix seconds, read right after the
    /// move. Another date there now is another move, made by someone else.
    pub added: Option<i64>,
}

/// A category's share of what moved, by its original path.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MovedPart {
    pub category_id: String,
    pub path: PathBuf,
}

/// What the Trash holds at an item's location now.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InTrash {
    /// The item that moved.
    Yes,
    /// Nothing, or the item again after someone else moved it there.
    No,
    /// Something else, or the item with its content changed since the move.
    Replaced,
    /// macOS did not let TinySift look, or the look failed.
    Unreadable,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PutBackOutcome {
    /// This app is running; it could be using or remaking the item.
    AppRunning(String),
    /// Whether an app is running could not be told.
    AppCheckFailed(String),
    Moved(UndoOutcome),
}

/// Read-only: whether `item` is still where its move left it.
pub fn in_trash(item: &TrashedItem) -> InTrash {
    let moved = &item.moved;
    if !in_a_trash(&moved.trashed) {
        return InTrash::No;
    }
    match fs::symlink_metadata(&moved.trashed) {
        Ok(meta) if PathFingerprint::of(&meta) == moved.fingerprint => {
            match (item.added, added_at(&moved.trashed)) {
                (Some(then), Some(now)) if then != now => InTrash::No,
                _ => InTrash::Yes,
            }
        }
        Ok(_) => InTrash::Replaced,
        Err(error) if is_missing(&error) => InTrash::No,
        Err(_) => InTrash::Unreadable,
    }
}

/// Puts each item back, in order. Returns one outcome per item; one that
/// stays never stops the others. `providers` are all a full scan has: an item
/// of a category that is not among them stays too.
pub fn put_back(
    items: &[TrashedItem],
    providers: &[Box<dyn CleanProvider>],
    probe: &dyn AppProbe,
) -> Vec<PutBackOutcome> {
    items
        .iter()
        .map(|item| put_back_one(item, providers, probe))
        .collect()
}

fn put_back_one(
    item: &TrashedItem,
    providers: &[Box<dyn CleanProvider>],
    probe: &dyn AppProbe,
) -> PutBackOutcome {
    // Said first: quitting a program would not change it.
    if let Some(outcome) = cannot_go_back(item) {
        return PutBackOutcome::Moved(outcome);
    }
    for app in &item.apps {
        match probe.probe(app) {
            Ok(false) => {}
            Ok(true) => return PutBackOutcome::AppRunning(app.clone()),
            Err(error) => {
                return PutBackOutcome::AppCheckFailed(format!(
                    "running-app check for {app} failed: {error}"
                ))
            }
        }
    }
    for part in &item.parts {
        let provider = providers.iter().find(|p| p.id() == part.category_id);
        let running = provider.map_or_else(
            || Running::CannotTell(format!("unknown category {}", part.category_id)),
            |provider| provider.blocks_put_back(&part.path),
        );
        match running {
            Running::Nobody => {}
            Running::By(program) => return PutBackOutcome::AppRunning(program),
            Running::CannotTell(why) => return PutBackOutcome::AppCheckFailed(why),
        }
    }
    let outcome = match in_trash(item) {
        // The move out went through real folders only. A link on the way back
        // would put the item somewhere else, so its folder counts as gone.
        InTrash::Yes if symlinked_folder(item) => UndoOutcome::FolderMissing,
        // Gone, or the same file moved there again by someone else.
        InTrash::No => UndoOutcome::NotInTrash,
        _ => undo_moves(std::slice::from_ref(&item.moved)).remove(0),
    };
    PutBackOutcome::Moved(outcome)
}

/// What is certain before any program is asked about; the move itself looks
/// again.
fn cannot_go_back(item: &TrashedItem) -> Option<UndoOutcome> {
    let original = &item.moved.original;
    let missing = |path: &Path| fs::symlink_metadata(path).is_err_and(|error| is_missing(&error));
    match in_trash(item) {
        InTrash::Yes => {}
        InTrash::No => return Some(UndoOutcome::NotInTrash),
        InTrash::Replaced => return Some(UndoOutcome::Replaced),
        InTrash::Unreadable => {
            let error = fs::symlink_metadata(&item.moved.trashed).err();
            return error.as_ref().map(refused);
        }
    }
    if original.parent().is_some_and(missing) || symlinked_folder(item) {
        return Some(UndoOutcome::FolderMissing);
    }
    fs::symlink_metadata(original)
        .is_ok()
        .then_some(UndoOutcome::OriginalExists)
}

/// The item's folder is there, but only through a symlink or as one. A folder
/// that cannot be read is left to `undo_moves`, which says why.
fn symlinked_folder(item: &TrashedItem) -> bool {
    let original = &item.moved.original;
    original
        .parent()
        .is_some_and(|folder| fs::symlink_metadata(folder).is_ok())
        && !ancestors_are_real_dirs(original)
}

#[cfg(test)]
mod tests;
