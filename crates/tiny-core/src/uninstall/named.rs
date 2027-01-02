//! Leftovers an app keeps under its own name (spec
//! 2026-12-22-uninstall-leftovers-by-name, D1 to D3 and D6).
//!
//! Many apps name their data folder after themselves, not after their bundle
//! identifier. A folder is a candidate only when its whole name equals a name
//! the app declares: no prefix, suffix or spacing variant. Besides its
//! Info.plist's names, that is the folder a Chromium browser, a JetBrains tool
//! or an Electron app's updater reads from its own bundle
//! ([`declared_folders`], spec 2026-12-25-uninstall-general-rules, U4). The
//! rules that hold one back read more broadly than the rule that offers it:
//! an app can use a folder called like its file, its executable or its
//! identifier, so any of those in another app locks it.

use std::ffi::OsStr;
use std::fs;
use std::path::{Component, Path, PathBuf};

use super::family::OtherParts;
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
pub const NAMED_KEPT_REASON: &str = "matched only by its name, so sift never removes it";

const REASON_SHARED: &str = "a folder with this name is used by macOS or by several apps";
const REASON_GAMES: &str = "it also holds the games Steam installed";
pub(super) const REASON_UNREAD_APPS: &str =
    "a folder of apps could not be read, so another app that uses this name cannot be ruled out";
const REASON_TWO_SPELLINGS: &str =
    "two folders here differ only in letter case, so whose is whose is unknown";

/// Folders macOS or several products keep in the searched places, whatever
/// app declares the name. Apps in `/System/Applications` claim theirs through
/// the inventory; this list holds the names no installed app speaks for.
pub(super) const SHARED_NAMES: &[&str] = &[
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
        || declared_folders(entry)
            .iter()
            .flat_map(|(_, below)| below.iter())
            .filter_map(OsStr::to_str)
            // An app that keeps `Acme/Paint` uses `Acme` too.
            .any(|name| same_name(name, folder))
}

fn last_name(path: &Path) -> Option<&str> {
    path.file_name()?.to_str()
}

/// Larger than any of the files read here, which are a few kilobytes.
const MAX_DECLARATION_BYTES: u64 = 1 << 20;

/// A text file of the bundle at `app`; `None` for a link.
fn read_text(app: &Path, below: &str) -> Option<String> {
    let path = app.join(below);
    let meta = fs::symlink_metadata(&path).ok()?;
    (meta.is_file() && meta.len() <= MAX_DECLARATION_BYTES)
        .then(|| fs::read_to_string(&path).ok())
        .flatten()
}

/// The folders the app's own files say it keeps, each with the place it is in:
///
/// - `CrProductDirName`, which Chromium reads for its profiles and their
///   caches: `Google/Chrome`;
/// - `dataDirectoryName` in a JetBrains tool's `product-info.json`:
///   `JetBrains/IntelliJIdea2026.3`;
/// - `updaterCacheDirName` in the `app-update.yml` of electron-updater.
///
/// Never a vendor's folder itself: only what the app names below it.
pub(super) fn declared_folders(app: &AppEntry) -> Vec<(&'static str, PathBuf)> {
    let mut found = Vec::new();
    let plist = app.path.join("Contents/Info.plist");
    if let Some(product) = crate::plist::read_string(&plist, "CrProductDirName") {
        for place in ["Application Support", "Caches"] {
            found.push((place, PathBuf::from(&product)));
        }
    }
    let is_jetbrains = app
        .bundle_id
        .as_deref()
        .is_some_and(|id| id.to_ascii_lowercase().starts_with("com.jetbrains."));
    if is_jetbrains {
        let info = read_text(&app.path, "Contents/Resources/product-info.json");
        let info = info.and_then(|text| serde_json::from_str::<serde_json::Value>(&text).ok());
        if let Some(folder) = info.as_ref().and_then(|v| v["dataDirectoryName"].as_str()) {
            for place in PLACES {
                found.push((place, Path::new("JetBrains").join(folder)));
            }
        }
    }
    found.extend(declared_updater(&app.path).map(|folder| ("Caches", PathBuf::from(folder))));
    found.retain(|(_, below)| {
        let parts: Vec<_> = below.components().collect();
        // `Google/Chrome` is the deepest an app is known to declare.
        (1..=2).contains(&parts.len())
            && parts.iter().all(
                |part| matches!(part, Component::Normal(name) if name.to_str().is_some_and(usable)),
            )
    });
    found
}

/// The folder of `~/Library/Caches` that electron-updater fills with the app's
/// downloaded updates, as the app's own `app-update.yml` names it. Only a name
/// a folder may be looked up under, never a path.
pub(crate) fn updater_folder(app: &Path) -> Option<String> {
    declared_updater(app).filter(|name| usable(name))
}

/// The same as the file says it, which may be a path.
fn declared_updater(app: &Path) -> Option<String> {
    read_text(app, "Contents/Resources/app-update.yml")?
        .lines()
        .find_map(|line| line.strip_prefix("updaterCacheDirName:"))
        .map(|value| value.trim().trim_matches(['"', '\'']).to_string())
}

/// The other installed apps that may own a leftover of the app `id` at
/// `app_path`, asked again right before a run.
pub struct LeftoverClaims<'a> {
    parts: OtherParts<'a>,
    app_path: &'a Path,
    inventory: &'a [AppEntry],
}

impl<'a> LeftoverClaims<'a> {
    pub fn new(id: &'a str, app_path: &'a Path, inventory: &'a [AppEntry]) -> Self {
        Self {
            parts: OtherParts::new(id, app_path, inventory),
            app_path,
            inventory,
        }
    }

    /// The app that `path` belongs to now: one that has the identifier the
    /// entry is named with or, for an item found `by_name`, one that uses its
    /// name.
    pub fn claimant(&self, path: &Path, by_name: bool) -> Option<String> {
        self.parts.path_claimant(path).or_else(|| {
            let folder = path.file_name().filter(|_| by_name)?.to_str()?;
            name_claimant(folder, self.app_path, self.inventory)
        })
    }
}

/// The other installed app that claims a folder called `folder`, by its file
/// name; `None` when no app but the one at `app_path` does.
fn name_claimant(folder: &str, app_path: &Path, inventory: &[AppEntry]) -> Option<String> {
    inventory
        .iter()
        .find(|entry| claims(entry, folder) && !same_entry(&entry.path, app_path))
        .map(|entry| entry.name.clone())
}

/// Whether the folder called `folder` in `place` holds what Steam installed, and
/// not only Steam's data.
pub(super) fn holds_games(place: &str, folder: &str) -> bool {
    place == "Application Support" && same_name("Steam", folder)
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
    if holds_games(place, folder) {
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
    let app = AppEntry {
        name: String::new(),
        path: app_path.to_path_buf(),
        bundle_id: Some(id.to_string()),
        size: 0,
        last_used_days: None,
    };
    let declared: Vec<String> = read_app_names(&app_path.join("Contents/Info.plist"))
        .declared
        .into_iter()
        .filter(|name| usable(name) && !same_name(name, id))
        .collect();
    // The folder looked in, below its place, and the name looked for.
    let mut wanted: Vec<(&str, PathBuf, String)> = Vec::new();
    for place in PLACES {
        wanted.extend(
            declared
                .iter()
                .map(|name| (place, PathBuf::new(), name.clone())),
        );
    }
    for (place, below) in declared_folders(&app) {
        let (Some(parent), Some(name)) = (below.parent(), last_name(&below)) else {
            continue;
        };
        match parent.to_str().unwrap_or_default() {
            "" if same_name(name, id) => {}
            "" => wanted.push((place, PathBuf::new(), name.to_string())),
            // As the disk spells it, so that one path is one item.
            parent => wanted.extend(
                matching_entries(&library.join(place), |entry| same_name(entry, parent))
                    .iter()
                    .filter_map(|found| found.file_name())
                    .map(|found| (place, PathBuf::from(found), name.to_string())),
            ),
        }
    }
    let mut items: Vec<RemovalItem> = Vec::new();
    for (place, parent, name) in wanted {
        let paths = matching_entries(&library.join(place).join(parent), |entry| {
            fold_name(&name) == fold_name(entry)
        });
        let found: Vec<String> = paths
            .iter()
            .filter_map(|path| Some(path.file_name()?.to_str()?.to_string()))
            .collect();
        for (path, name) in paths.into_iter().zip(&found) {
            // Two names an app declares can differ only in letter case.
            if items.iter().any(|item| item.path == path) {
                continue;
            }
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
