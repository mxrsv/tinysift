//! Plain names: what an app, a tool or a part of macOS on this Mac may call a
//! folder, and which folders of `~/Library` go by the name of a gone app (spec
//! 2026-12-25-uninstall-general-rules, L3 and L4). Names are compared
//! [`normalise`]d: letters and digits only, without case.

use std::collections::{HashMap, HashSet};
use std::ffi::OsStr;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

use super::{is_shared_label, Found, Group, PresentApps, Proof};
use crate::clean::providers::app_orphans::{app_names, normalise};
use crate::clean::scan_context::ScanContext;
use crate::plist::read_app_names;
use crate::uninstall::named::{declared_folders, SHARED_NAMES};
use crate::uninstall::ownership::valid_bundle_id;
use crate::uninstall::AppEntry;

/// Shorter names say too little about whose folder it is.
const MIN_NAME_CHARS: usize = 3;

/// Labels of many identifiers that name a kind of app, not one.
const GENERIC_LABELS: [&str; 18] = [
    "agent", "app", "apps", "browser", "cache", "client", "data", "desktop", "electron", "helper",
    "launcher", "mac", "macos", "main", "osx", "player", "server", "studio",
];

/// Every name the app at `path` may give a folder.
pub(super) fn names_of(path: &Path, bundle_id: Option<String>) -> Vec<String> {
    let declared = read_app_names(&path.join("Contents/Info.plist")).declared;
    let folders = declared_folders(&AppEntry {
        name: String::new(),
        path: path.to_path_buf(),
        bundle_id,
        size: 0,
        last_used_days: None,
    });
    // `Google/Chrome` speaks for both.
    let folders = folders.iter().flat_map(|(_, below)| below.iter());
    app_names(path)
        .into_iter()
        .chain(declared.iter().map(|name| normalise(name)))
        .chain(folders.filter_map(OsStr::to_str).map(normalise))
        .collect()
}

/// A file's name without its extension.
pub(super) fn plain_name(path: &Path) -> Option<String> {
    path.file_stem().and_then(OsStr::to_str).map(normalise)
}

/// Folders of command-line tools, which may keep a folder under their own name.
const TOOL_DIRS: [&str; 3] = [
    "/opt/homebrew/bin",
    "/opt/homebrew/Cellar",
    "/usr/local/bin",
];
const HOME_TOOL_DIRS: [&str; 6] = [
    ".bun/bin",
    ".cargo/bin",
    ".local/bin",
    "Library/pnpm",
    "bin",
    "go/bin",
];
/// Where macOS keeps the parts that write to `~/Library` under their own name.
const SYSTEM_DIRS: [&str; 7] = [
    "/System/Library/CoreServices",
    "/System/Library/Frameworks",
    "/System/Library/PreferencePanes",
    "/System/Library/PrivateFrameworks",
    "/usr/bin",
    "/usr/libexec",
    "/usr/sbin",
];

/// The names of the tools installed and of the parts of macOS. A folder that
/// cannot be read has none.
pub(super) fn tool_and_system_names(home: &Path) -> HashSet<String> {
    TOOL_DIRS
        .iter()
        .chain(&SYSTEM_DIRS)
        .map(PathBuf::from)
        .chain(HOME_TOOL_DIRS.map(|dir| home.join(dir)))
        .filter_map(|dir| fs::read_dir(dir).ok())
        .flat_map(|entries| entries.flatten())
        .filter_map(|entry| plain_name(&entry.path()))
        .chain(SHARED_NAMES.iter().map(|name| normalise(name)))
        .collect()
}

/// The places apps keep folders under a plain name. The first is the only one
/// whose folders are shown when no app explains them: the others hold what is
/// made again.
const PLACES: [&str; 3] = [
    "Library/Application Support",
    "Library/Caches",
    "Library/Logs",
];

/// A folder with a plain name that nothing on this Mac goes by.
pub(super) struct PlainFolder {
    name: String,
    pub(super) in_support: bool,
    pub(super) found: Found,
}

/// Those folders. A place that is missing or a link has none.
pub(super) fn plain_folders(
    home: &Path,
    present: &PresentApps,
    listing: &ScanContext<'_>,
) -> Vec<PlainFolder> {
    let mut folders = Vec::new();
    for (index, place) in PLACES.iter().enumerate() {
        let place = home.join(place);
        if !fs::symlink_metadata(&place).is_ok_and(|meta| meta.is_dir()) {
            continue;
        }
        let entries = match fs::read_dir(&place) {
            Ok(entries) => entries,
            Err(e) => {
                listing.note_unreadable(&place, &e);
                continue;
            }
        };
        for entry in entries.flatten() {
            let file_name = entry.file_name();
            let Some(shown) = file_name.to_str() else {
                continue;
            };
            let name = normalise(shown);
            // A name in other letters normalises to nothing or to a part of
            // itself, which would be compared as the whole.
            if !shown.is_ascii()
                || shown.starts_with('.')
                || valid_bundle_id(shown)
                || name.len() < MIN_NAME_CHARS
                || present.uses_name(shown)
            {
                continue;
            }
            if let Ok(meta) = fs::symlink_metadata(entry.path()) {
                if meta.is_dir() {
                    folders.push(PlainFolder {
                        name,
                        in_support: index == 0,
                        found: Found {
                            id: shown.to_string(),
                            path: entry.path(),
                            proof: Proof::Data,
                            changed: meta.mtime(),
                        },
                    });
                }
            }
        }
    }
    folders
}

/// The labels of a group's identifiers that can name its folder.
fn labels(group: &Group) -> HashSet<String> {
    group
        .found
        .iter()
        .flat_map(|found| found.id.split('.').skip(1))
        .filter(|label| !is_shared_label(label))
        .map(normalise)
        .filter(|label| label.len() >= MIN_NAME_CHARS && !GENERIC_LABELS.contains(&label.as_str()))
        .collect()
}

/// Gives each group the folders one of its labels names. A label of two groups
/// names neither's: the folder may be their vendor's. Returns what no group's
/// label names, `others` included.
pub(super) fn join_folders(
    groups: &mut [Group],
    others: &[Group],
    folders: Vec<PlainFolder>,
) -> Vec<PlainFolder> {
    let mut owners: HashMap<String, Option<usize>> = HashMap::new();
    for (index, group) in groups.iter().enumerate() {
        for label in labels(group) {
            owners
                .entry(label)
                .and_modify(|owner| *owner = None)
                .or_insert(Some(index));
        }
    }
    for label in others.iter().flat_map(labels) {
        owners.insert(label, None);
    }
    let mut left = Vec::new();
    for folder in folders {
        match owners.get(&folder.name) {
            Some(Some(index)) => {
                let group = &mut groups[*index];
                group.name.get_or_insert_with(|| folder.found.id.clone());
                group.found.push(folder.found);
            }
            Some(None) => {}
            None => left.push(folder),
        }
    }
    left
}
