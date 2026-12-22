//! Leftovers an app keeps under its own name (spec
//! 2026-12-22-uninstall-leftovers-by-name, D1 to D3 and D6).
//!
//! Many apps name their data folder after themselves, not after their bundle
//! identifier. A folder is a candidate only when its whole name equals a name
//! the app's Info.plist declares: no prefix, suffix or spacing variant. The
//! rules that hold one back read more broadly than the rule that offers it:
//! an app can use a folder called like its file, its executable or its
//! identifier, so any of those in another app locks it.

use std::fs;
use std::path::Path;

use super::ownership::{leftover_item, matching_entries, same_entry, Match};
use super::{AppEntry, RemovalItem};
use crate::options::NameSearch;
use crate::plist::{fold_name, read_app_names};

/// The only folders of `~/Library` searched by name.
const PLACES: [&str; 3] = ["Application Support", "Caches", "Logs"];

/// Shorter names say too little about whose folder it is.
const MIN_NAME_CHARS: usize = 3;

/// Why `sift uninstall` leaves a folder found by name where it is: its menu
/// has one answer for every item, and a name alone needs one of its own.
pub const NAMED_KEPT_REASON: &str =
    "matched only by the name the app gives itself, so sift never removes it";

const REASON_SHARED: &str = "a folder with this name is used by macOS or by several apps";
const REASON_GAMES: &str = "it also holds the games Steam installed";
const REASON_UNREAD_APPS: &str =
    "a folder of apps could not be read, so another app that uses this name cannot be ruled out";
const REASON_TWO_SPELLINGS: &str =
    "two folders here differ only in letter case, so whose is whose is unknown";

/// Folders macOS or several products keep in the searched places, whatever
/// app declares the name. Apps in `/System/Applications` claim theirs through
/// the inventory; this list holds the names no installed app speaks for.
const SHARED_NAMES: &[&str] = &[
    // macOS.
    "AddressBook",
    "Animoji",
    "Apple",
    "Caches",
    "CallHistoryDB",
    "CallHistoryTransactions",
    "CloudDocs",
    "ControlCenter",
    "CoreSimulator",
    "CrashReporter",
    "DiagnosticReports",
    "DifferentialPrivacy",
    "DiskImages",
    "Dock",
    "FileProvider",
    "iCloud",
    "iTunes",
    "Knowledge",
    "MobileSync",
    "Quick Look",
    "SyncServices",
    "Xcode",
    // Runtimes many apps run on.
    "CEF",
    "Electron",
    "Homebrew",
    "Java",
    "Node",
    "Python",
    // Vendors with one folder for all their products.
    "Adobe",
    "Autodesk",
    "BraveSoftware",
    "Google",
    "JetBrains",
    "Logitech",
    "Microsoft",
    "Mozilla",
];

/// Whether two names can be one entry on the disk. Broader than the match
/// that offers a folder: APFS folds letters that change length ("ß" is "SS"),
/// which only the upper case shows, and a claim must not be missed for it.
fn same_name(a: &str, b: &str) -> bool {
    fold_name(a).to_uppercase() == fold_name(b).to_uppercase()
}

/// True when a folder may be looked up under a declared name.
fn usable(name: &str) -> bool {
    name.chars().count() >= MIN_NAME_CHARS
        && !name.starts_with('.')
        && !name.contains(['/', ':'])
        && !name.chars().any(char::is_control)
}

/// Whether the installed app `entry` may keep a folder called `folder`.
fn claims(entry: &AppEntry, folder: &str) -> bool {
    let names = read_app_names(&entry.path.join("Contents/Info.plist"));
    let file = entry.path.file_stem().and_then(|stem| stem.to_str());
    // A background-only helper has no data of its own under the name of its
    // executable alone (D6: Claude Code's link handler runs as `claude`).
    let executable = names
        .executable
        .as_deref()
        .filter(|_| !names.background_only);
    names
        .declared
        .iter()
        .map(String::as_str)
        .chain(file)
        .chain(executable)
        .chain(entry.bundle_id.as_deref())
        .any(|name| same_name(name, folder))
}

/// The other installed app that claims a folder called `folder`, by its file
/// name; `None` when no app but the one at `app_path` does.
pub fn name_claimant(folder: &str, app_path: &Path, inventory: &[AppEntry]) -> Option<String> {
    inventory
        .iter()
        .find(|entry| claims(entry, folder) && !same_entry(&entry.path, app_path))
        .map(|entry| entry.name.clone())
}

/// What holds back a folder called `folder`, if anything (D2). `siblings` are
/// the folders found beside it in `place`.
fn hold(
    place: &str,
    folder: &str,
    siblings: &[String],
    app_path: &Path,
    inventory: Option<&[AppEntry]>,
) -> Option<String> {
    if SHARED_NAMES.iter().any(|shared| same_name(shared, folder)) {
        return Some(REASON_SHARED.into());
    }
    if place == "Application Support" && same_name("Steam", folder) {
        return Some(REASON_GAMES.into());
    }
    if siblings
        .iter()
        .filter(|name| same_name(name, folder))
        .count()
        > 1
    {
        return Some(REASON_TWO_SPELLINGS.into());
    }
    // No inventory is `doubt_reason`'s to report: it holds every leftover.
    let claimant = name_claimant(folder, app_path, inventory?)?;
    Some(format!("{claimant} uses this name too"))
}

/// The folders under `library` named as the app at `app_path` declares itself,
/// each measured and tagged. `id` is its valid bundle identifier, whose own
/// folders the exact rule lists; `doubt` holds every leftover (O5).
pub(super) fn find_named(
    home: &Path,
    library: &Path,
    id: &str,
    app_path: &Path,
    inventory: Option<&[AppEntry]>,
    doubt: Option<&str>,
    search: NameSearch,
) -> Vec<RemovalItem> {
    let declared: Vec<String> = read_app_names(&app_path.join("Contents/Info.plist"))
        .declared
        .into_iter()
        .filter(|name| usable(name) && !same_name(name, id))
        .collect();
    if declared.is_empty() {
        return Vec::new();
    }
    let mut items = Vec::new();
    for place in PLACES {
        let paths = matching_entries(&library.join(place), |entry| {
            declared
                .iter()
                .any(|name| fold_name(name) == fold_name(entry))
        });
        let found: Vec<String> = paths
            .iter()
            .filter_map(|path| Some(path.file_name()?.to_str()?.to_string()))
            .collect();
        for (path, name) in paths.into_iter().zip(&found) {
            // A folder, or a link that `leftover_item` lists as uncertain.
            let listed = fs::symlink_metadata(&path)
                .is_ok_and(|meta| meta.is_dir() || meta.file_type().is_symlink());
            if listed {
                let held = hold(place, name, &found, app_path, inventory).or_else(|| {
                    (search == NameSearch::Hold).then(|| REASON_UNREAD_APPS.to_string())
                });
                items.extend(leftover_item(
                    home,
                    library,
                    path,
                    Match::Named(held),
                    doubt,
                ));
            }
        }
    }
    items
}

#[cfg(test)]
mod tests;
