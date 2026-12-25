//! Leftovers under the app's own identifier in the places the exact rule
//! leaves out, and under the identifiers of its parts (spec
//! 2026-12-25-uninstall-general-rules, U1 to U3).
//!
//! An app's helpers and extensions have identifiers of their own that start
//! with the app's: `com.acme.Paint.Share`. One found inside the bundle is the
//! app's as surely as its own. One only a name in `~/Library` shows may be an
//! older part, or another edition: it goes only when picked by itself.

use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};

use super::gone::{app_labels, bundle_ids_inside, is_macos_own};
use super::ownership::{
    leftover_item, matching_entries, same_entry, valid_bundle_id, LeftoverClass, Match,
};
use super::{AppEntry, RemovalItem};
use crate::options::NameSearch;
use crate::plist::{read_launch_program, LaunchProgram};

/// Where macOS and the app write under an identifier, and what follows it.
const PLACES: [(&str, &str); 11] = [
    ("Application Scripts", ""),
    ("Application Support", ""),
    ("Caches", ""),
    ("Containers", ""),
    ("Cookies", COOKIES),
    ("HTTPStorages", ""),
    ("HTTPStorages", COOKIES),
    ("Logs", ""),
    ("Preferences", ".plist"),
    ("Saved Application State", ".savedState"),
    ("WebKit", ""),
];
const COOKIES: &str = ".binarycookies";

/// The places of [`PLACES`] the exact rule does not look in.
const OWN_PLACES: [(&str, &str); 3] = [
    ("Application Scripts", ""),
    ("Cookies", COOKIES),
    ("Logs", ""),
];

/// Settings for this Mac only: `<id>.<hardware identifier>.plist`.
const BY_HOST: &str = "Preferences/ByHost";
/// macOS's list of the documents an app opened last: `<id>.sfl3`.
const RECENT_DOCUMENTS: &str =
    "Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments";

/// What Squirrel, an updater many apps carry, adds to their identifier.
const UPDATER_PART: &str = "ShipIt";

/// First words after an app's identifier that name another edition of it, an
/// app of its own: `com.brave.Browser.nightly`.
const EDITIONS: [&str; 15] = [
    "alpha",
    "beta",
    "canary",
    "community",
    "debug",
    "dev",
    "enterprise",
    "insiders",
    "lite",
    "mas",
    "nightly",
    "preview",
    "pro",
    "setapp",
    "stable",
];

const REASON_EDITION: &str = "it may belong to another edition of this app";
const REASON_JOB: &str = "a background job that runs a program inside this app";

/// `id` with a dot and more after it, without letter case.
fn extends(longer: &str, id: &str) -> bool {
    let (longer, id) = (longer.as_bytes(), id.as_bytes());
    longer.len() > id.len() + 1
        && longer[id.len()] == b'.'
        && longer[..id.len()].eq_ignore_ascii_case(id)
}

/// The identifier in an entry's name, when it extends `id`.
fn part_in<'a>(name: &'a str, suffix: &str, id: &str) -> Option<&'a str> {
    let part = name.strip_suffix(suffix)?;
    // `HTTPStorages/<id>.binarycookies` is the app's own.
    (extends(part, id) && valid_bundle_id(part) && !(suffix.is_empty() && name.ends_with(COOKIES)))
        .then_some(part)
}

/// The other installed app that `part`, an identifier that extends `id`,
/// belongs to: one with that identifier, one it extends in turn, or one that
/// extends it.
fn part_claimant(part: &str, id: &str, app_path: &Path, inventory: &[AppEntry]) -> Option<String> {
    inventory
        .iter()
        .find(|entry| {
            entry.bundle_id.as_deref().is_some_and(|other| {
                extends(other, id)
                    && (other.eq_ignore_ascii_case(part)
                        || extends(part, other)
                        || extends(other, part))
            }) && !same_entry(&entry.path, app_path)
        })
        .map(|entry| entry.name.clone())
}

/// The other installed app that a leftover found under a part's identifier
/// belongs to now; `None` for a path named otherwise.
pub(super) fn path_claimant(
    path: &Path,
    id: &str,
    app_path: &Path,
    inventory: &[AppEntry],
) -> Option<String> {
    let name = path.file_name()?.to_str()?;
    let place = path.parent()?.file_name()?.to_str()?;
    PLACES
        .iter()
        .filter(|(folder, _)| *folder == place)
        .filter_map(|(_, suffix)| part_in(name, suffix, id))
        .find_map(|part| part_claimant(part, id, app_path, inventory))
}

/// `<id>.<UUID or hardware address>.plist`: nothing but this Mac's own
/// identifier may stand between, or it is a part's.
fn is_by_host(name: &str, id: &str) -> bool {
    name.strip_suffix(".plist")
        .filter(|stem| extends(stem, id))
        .is_some_and(|stem| {
            let host = &stem[id.len() + 1..];
            matches!(host.len(), 12 | 36)
                && host.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-')
        })
}

fn is_recent_documents(name: &str, id: &str) -> bool {
    extends(name, id)
        && matches!(
            name[id.len() + 1..].to_ascii_lowercase().as_str(),
            "sfl" | "sfl2" | "sfl3" | "sfl4"
        )
}

fn own_candidates(library: &Path, id: &str) -> Vec<PathBuf> {
    let mut paths: Vec<PathBuf> = OWN_PLACES
        .iter()
        .map(|(folder, suffix)| library.join(folder).join(format!("{id}{suffix}")))
        .collect();
    paths.extend(matching_entries(&library.join(BY_HOST), |name| {
        is_by_host(name, id)
    }));
    paths.extend(matching_entries(&library.join(RECENT_DOCUMENTS), |name| {
        is_recent_documents(name, id)
    }));
    paths
}

/// The launch jobs not named after the app that run a program inside it.
fn jobs_inside(library: &Path, id: &str, app_path: &Path) -> Vec<PathBuf> {
    let mut paths = matching_entries(&library.join("LaunchAgents"), |name| {
        // Those the identifier finds are listed already.
        name.strip_suffix(".plist")
            .is_some_and(|stem| !stem.eq_ignore_ascii_case(id) && !extends(stem, id))
    });
    paths.retain(|path| {
        matches!(read_launch_program(path), LaunchProgram::Runs(program) if program.starts_with(app_path))
    });
    paths
}

/// The leftovers [`exact_candidates`](super::ownership) and the names the app
/// declares do not reach. `doubt` holds every leftover (O5).
pub(super) fn find_family(
    home: &Path,
    library: &Path,
    id: &str,
    app_path: &Path,
    inventory: Option<&[AppEntry]>,
    doubt: Option<&str>,
    search: NameSearch,
) -> Vec<RemovalItem> {
    let data = Match::Exact(LeftoverClass::DataRisk);
    let mut found: Vec<(PathBuf, Match)> = own_candidates(library, id)
        .into_iter()
        .map(|path| (path, data.clone()))
        .collect();
    found.extend(
        jobs_inside(library, id, app_path)
            .into_iter()
            .map(|path| (path, Match::Boundary(REASON_JOB))),
    );
    let inside: HashSet<String> = bundle_ids_inside(app_path)
        .0
        .into_iter()
        .filter(|part| extends(part, id) && !is_macos_own(part))
        .map(|part| part.to_ascii_lowercase())
        .collect();
    // `com.acme` alone names a vendor, whose every app extends it.
    let names_an_app = id.split('.').count() >= app_labels(id);
    for (folder, suffix) in PLACES {
        let place = library.join(folder);
        for path in matching_entries(&place, |name| part_in(name, suffix, id).is_some()) {
            let Some(part) = path
                .file_name()
                .and_then(|name| part_in(name.to_str()?, suffix, id))
            else {
                continue;
            };
            let next = part[id.len() + 1..].split('.').next().unwrap_or_default();
            let class = match folder {
                "Caches" => LeftoverClass::Regenerable,
                _ => LeftoverClass::DataRisk,
            };
            let claimant = inventory.and_then(|apps| part_claimant(part, id, app_path, apps));
            let found_as = if let Some(app) = claimant {
                Match::Named(Some(format!("{app} uses this name too")))
            } else if inside.contains(&part.to_ascii_lowercase())
                || (folder == "Caches" && part[id.len() + 1..].eq_ignore_ascii_case(UPDATER_PART))
            {
                Match::Exact(class)
            } else if !names_an_app {
                continue;
            } else if EDITIONS
                .iter()
                .any(|edition| edition.eq_ignore_ascii_case(next))
            {
                Match::Named(Some(REASON_EDITION.into()))
            } else {
                Match::Named(
                    (search == NameSearch::Hold)
                        .then(|| super::named::REASON_UNREAD_APPS.to_string()),
                )
            };
            found.push((path, found_as));
        }
    }
    found
        .into_iter()
        .filter(|(path, _)| fs::symlink_metadata(path).is_ok())
        .filter_map(|(path, found_as)| leftover_item(home, library, path, found_as, doubt))
        .collect()
}

#[cfg(test)]
mod tests;
