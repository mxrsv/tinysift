//! Plain names: what an app, a tool or a part of macOS on this Mac may call a
//! folder, and which folders of `~/Library` go by the name of a gone app (spec
//! 2026-12-25-uninstall-general-rules, L3 and L4). Names are compared
//! [`normalise`]d: letters and digits only, without case.

use std::collections::{HashMap, HashSet};
use std::ffi::OsStr;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

use super::{app_key, is_shared_label, Found, Group, PresentApps, Proof};
use crate::clean::providers::app_orphans::{app_names, normalise};
use crate::clean::scan_context::ScanContext;
use crate::plist::read_app_names;
use crate::uninstall::family::EDITIONS;
use crate::uninstall::named::{declared_folders, holds_games};
use crate::uninstall::ownership::valid_bundle_id;
use crate::uninstall::AppEntry;

/// Shorter names say too little about whose folder it is.
const MIN_NAME_CHARS: usize = 3;

/// Labels of many identifiers that name a kind of app, not one.
const GENERIC_LABELS: [&str; 30] = [
    "agent", "app", "apps", "backup", "biz", "browser", "cache", "client", "data", "desktop",
    "editor", "electron", "gui", "helper", "info", "launcher", "mac", "macos", "main", "osx",
    "player", "server", "share", "studio", "sync", "update", "updater", "viewer", "widget", "xyz",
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
const TOOL_DIRS: [&str; 6] = [
    "/opt/homebrew/bin",
    "/opt/homebrew/Cellar",
    "/opt/homebrew/sbin",
    "/opt/local/bin",
    "/usr/local/Cellar",
    "/usr/local/bin",
];
const HOME_TOOL_DIRS: [&str; 13] = [
    ".asdf/shims",
    ".bun/bin",
    ".cargo/bin",
    ".deno/bin",
    ".local/bin",
    ".local/share/mise/shims",
    ".nix-profile/bin",
    ".npm-global/bin",
    ".volta/bin",
    ".yarn/bin",
    "Library/pnpm",
    "bin",
    "go/bin",
];
/// Folders of the home with one folder of tools for each version: its place, and
/// the tools' in each version.
const VERSIONED_TOOL_DIRS: [(&str, &str); 3] = [
    (".local/share/fnm/node-versions", "installation/bin"),
    (".nvm/versions/node", "bin"),
    ("Library/Python", "bin"),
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

/// The command-line tools installed. A folder that cannot be read has none.
pub(super) fn installed_tools(home: &Path) -> Vec<PathBuf> {
    let versioned = VERSIONED_TOOL_DIRS.iter().flat_map(|(dir, tools)| {
        let versions = fs::read_dir(home.join(dir)).into_iter().flatten().flatten();
        versions.map(move |version| version.path().join(tools))
    });
    let folders = TOOL_DIRS
        .iter()
        .map(PathBuf::from)
        .chain(HOME_TOOL_DIRS.map(|dir| home.join(dir)))
        .chain(versioned);
    entries_of(folders)
}

/// The parts of macOS that may keep a folder under their own name.
pub(super) fn system_parts() -> Vec<PathBuf> {
    entries_of(SYSTEM_DIRS.iter().map(PathBuf::from))
}

fn entries_of(folders: impl Iterator<Item = PathBuf>) -> Vec<PathBuf> {
    folders
        .filter_map(|dir| fs::read_dir(dir).ok())
        .flat_map(|entries| entries.flatten())
        .map(|entry| entry.path())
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
                || present.runs_from(&entry.path())
                || (index == 0 && holds_games("Application Support", shown))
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

/// The one label that names a group's app: `Paint` in `com.acme.Paint.Share`,
/// and the one before it where that says nothing: `figma` in
/// `com.figma.Desktop`, `notion` in `notion.id`.
fn app_label(group: &Group) -> Option<String> {
    let key = app_key(&group.id);
    let mut labels = key.rsplit('.').take(2).map(normalise);
    labels.find(|label| {
        label.len() >= MIN_NAME_CHARS
            && !is_shared_label(label)
            && !GENERIC_LABELS.contains(&label.as_str())
            && !EDITIONS.contains(&label.as_str())
    })
}

/// Whether one of `tools` has a name that a group's identifier gives its app or
/// its vendor: `paintcli` and `com.robots.paintcli`, `docker` and
/// `com.docker.docker`.
pub(super) fn is_tools(group: &Group, tools: &HashSet<String>) -> bool {
    let key = app_key(&group.id);
    let mut labels = key.rsplit('.').take(2);
    labels.any(|label| {
        !is_shared_label(label)
            && !GENERIC_LABELS.contains(&label)
            && tools.contains(&normalise(label))
    })
}

/// Every label of a group's identifiers.
fn labels(group: &Group) -> HashSet<String> {
    let ids = group.found.iter().map(|found| found.id.as_str());
    ids.flat_map(|id| id.split('.')).map(normalise).collect()
}

/// Gives each group the folders the label of its app names, unless an identifier
/// of another group, `others` included, has that label too: the folder may be
/// that one's or their vendor's. Returns what no app's label names.
pub(super) fn join_folders(
    groups: &mut [Group],
    others: &[&Group],
    folders: Vec<PlainFolder>,
) -> Vec<PlainFolder> {
    let mut owners: HashMap<String, Option<usize>> = HashMap::new();
    for (index, group) in groups.iter().enumerate() {
        if let Some(label) = app_label(group) {
            owners
                .entry(label)
                .and_modify(|owner| *owner = None)
                .or_insert(Some(index));
        }
    }
    let all = groups.iter().map(labels).enumerate();
    let others = others
        .iter()
        .map(|group| labels(group))
        .map(|labels| (usize::MAX, labels));
    for (index, labels) in all.chain(others) {
        for label in labels {
            if let Some(owner) = owners.get_mut(&label) {
                owner.take_if(|owner| *owner != index);
            }
        }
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
