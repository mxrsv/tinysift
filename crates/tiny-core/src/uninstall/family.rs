//! Leftovers under the app's own identifier in the places the exact rule
//! leaves out, and under the identifiers of its parts (spec
//! 2026-12-25-uninstall-general-rules, U1 to U3).
//!
//! An app's helpers and extensions have identifiers of their own that start
//! with the app's: `com.acme.Paint.Share`. One found inside the bundle is the
//! app's as surely as its own. One only a name in `~/Library` shows may be an
//! older part, or another edition: it goes only when picked by itself.

use std::cell::OnceCell;
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};

use rayon::prelude::*;

use super::gone::{app_labels, bundle_ids_inside, is_macos_own, vendor};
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
pub(super) const EDITIONS: [&str; 15] = [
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
const REASON_UNREAD_PART: &str =
    "another app of the same maker could not be read in full, so it may use this too";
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

/// The identifiers under `id` that the other installed apps have, their own and
/// those of the helpers and extensions inside them: two apps of one maker can
/// carry the same helper.
pub(super) struct OtherParts<'a> {
    id: &'a str,
    app_path: &'a Path,
    inventory: &'a [AppEntry],
    /// Read once, and only when something is asked:
    /// it walks every installed app.
    read: OnceCell<Vec<OtherPart>>,
}

struct OtherPart {
    id: String,
    /// The name of the app that has it.
    app: String,
    /// The app could not be read in full, so it is only not ruled out.
    is_guess: bool,
}

impl<'a> OtherParts<'a> {
    pub(super) fn new(id: &'a str, app_path: &'a Path, inventory: &'a [AppEntry]) -> Self {
        Self {
            id,
            app_path,
            inventory,
            read: OnceCell::new(),
        }
    }

    fn read(&self) -> &[OtherPart] {
        self.read.get_or_init(|| {
            self.inventory
                .par_iter()
                .filter(|entry| !same_entry(&entry.path, self.app_path))
                // Apple's own hold only Apple's.
                .filter(|entry| {
                    is_macos_own(self.id) || !entry.bundle_id.as_deref().is_some_and(is_macos_own)
                })
                .flat_map_iter(|entry| {
                    let (mut ids, complete) = bundle_ids_inside(&entry.path);
                    ids.extend(entry.bundle_id.clone());
                    // One of the same maker may hold any of them.
                    let is_guess =
                        !complete && ids.iter().any(|other| vendor(other) == vendor(self.id));
                    // A suite can hold a copy of the app itself.
                    let own = ids.into_iter().filter(|other| {
                        other.eq_ignore_ascii_case(self.id) || extends(other, self.id)
                    });
                    let guess = is_guess.then(|| self.id.to_string());
                    own.map(|id| (id, false))
                        .chain(guess.map(|id| (id, true)))
                        .map(|(id, is_guess)| OtherPart {
                            id,
                            app: entry.name.clone(),
                            is_guess,
                        })
                })
                .collect()
        })
    }

    /// The other app that `part`, an identifier that extends `id`, belongs to:
    /// one that has it, one it extends in turn, or one that extends it.
    fn claimant(&self, part: &str) -> Option<&OtherPart> {
        let claims = |other: &&OtherPart| {
            other.id.eq_ignore_ascii_case(part)
                || extends(part, &other.id)
                || extends(&other.id, part)
        };
        let mut known = self.read().iter().filter(|other| !other.is_guess);
        known
            .find(claims)
            .or_else(|| self.read().iter().find(claims))
    }

    /// The other app that a leftover found under a part's identifier belongs to
    /// now; `None` for a path named otherwise.
    pub(super) fn path_claimant(&self, path: &Path) -> Option<String> {
        let name = path.file_name()?.to_str()?;
        let place = path.parent()?.file_name()?.to_str()?;
        PLACES
            .iter()
            .filter(|(folder, _)| *folder == place)
            .filter_map(|(_, suffix)| part_in(name, suffix, self.id))
            .find_map(|part| self.claimant(part))
            .map(|other| other.app.clone())
    }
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
    let others = OtherParts::new(id, app_path, inventory.unwrap_or_default());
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
            let is_inside = inside.contains(&part.to_ascii_lowercase());
            let is_updater =
                folder == "Caches" && part[id.len() + 1..].eq_ignore_ascii_case(UPDATER_PART);
            if !names_an_app && !is_inside && !is_updater {
                continue;
            }
            let found_as = if let Some(other) = others.claimant(part) {
                Match::Named(Some(match other.is_guess {
                    true => REASON_UNREAD_PART.into(),
                    false => format!("{} uses this name too", other.app),
                }))
            } else if is_updater || (is_inside && names_an_app && search == NameSearch::On) {
                Match::Exact(class)
            } else if EDITIONS
                .iter()
                .any(|edition| edition.eq_ignore_ascii_case(next))
                && !is_inside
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
