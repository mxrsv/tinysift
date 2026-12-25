//! Which copy of a group stays (R5, rule K1), and the reason shown for it.
//! The first rule that separates the keeper from the next best copy names
//! the reason: a copy on the home's drive beats one on another, which can be
//! unplugged and is never moved; then (a) outside Downloads, Desktop and a folder named like a copy
//! beats inside; (b) the original name beats one that marks a copy of it
//! (`report (1).pdf` beside `report.pdf`); (c) the oldest creation date;
//! (d) a copy in iCloud Drive, whose move would reach the user's other
//! devices; (e) the shortest path; (f) path order. When that keeper frees nothing because the other copies'
//! blocks are also held outside the scan, the first of those copies is kept
//! instead, unless it lies in a worse place by rule (a).

use super::{icloud_drive, DuplicateGroup, Lock, Member};
use std::collections::HashMap;
use std::path::{Component, Path};
use std::time::SystemTime;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeepReason {
    /// The next best is on another drive.
    OnThisMac,
    /// Not in Downloads, Desktop or a backup folder, unlike the others.
    NotInDownloadsOrBackup,
    /// The next best is named as a copy of it.
    OriginalName,
    OldestCopy,
    /// In iCloud Drive: moving it takes it off the other devices too.
    InICloudDrive,
    ShortestPath,
    /// Nothing else separated them: the first in path order.
    FirstByPath,
    /// Its blocks stay whatever moves (a hard link or a clone of it lies
    /// outside the scan), so keeping it is what lets the others free space.
    SharesSpaceOutside,
    /// It lies in one of several identical folders and goes only with it, so
    /// keeping it is what lets the others go.
    InIdenticalFolder,
}

impl KeepReason {
    /// The stable identifier the clients key on.
    pub fn id(self) -> &'static str {
        match self {
            Self::OnThisMac => "on_this_mac",
            Self::NotInDownloadsOrBackup => "not_in_downloads_or_backup",
            Self::OriginalName => "original_name",
            Self::OldestCopy => "oldest_copy",
            Self::InICloudDrive => "in_icloud_drive",
            Self::ShortestPath => "shortest_path",
            Self::FirstByPath => "first_by_path",
            Self::SharesSpaceOutside => "shares_space_outside",
            Self::InIdenticalFolder => "in_identical_folder",
        }
    }
}

/// What K1 compares, best first: another drive, a low place, a copy's name, the creation
/// date (an unknown one after every known one), outside iCloud Drive, the
/// path's length, the path.
type Rank<'a> = (
    bool,
    bool,
    bool,
    (bool, Option<SystemTime>),
    bool,
    usize,
    &'a Path,
);

/// What the rules read of one copy, a file or a folder.
#[derive(Clone, Copy)]
pub(super) struct Place<'a> {
    pub path: &'a Path,
    pub created: Option<SystemTime>,
    pub is_folder: bool,
    pub in_icloud_drive: bool,
    pub on_another_drive: bool,
}

impl Place<'_> {
    /// `in_low_place`; a folder is what its own name says too, as each file
    /// in it would be.
    pub(super) fn is_low(&self, home: &Path) -> bool {
        match self.is_folder {
            true => in_low_place(&self.path.join("file"), home),
            false => in_low_place(self.path, home),
        }
    }
}

fn places(members: &[Member]) -> Vec<Place<'_>> {
    members
        .iter()
        .map(|m| Place {
            path: &m.path,
            created: m.created,
            is_folder: false,
            in_icloud_drive: m.in_icloud_drive,
            on_another_drive: m.on_another_drive,
        })
        .collect()
}

/// Every copy's rank, in `places` order.
fn ranks<'a>(places: &[Place<'a>], home: &Path) -> Vec<Rank<'a>> {
    // Whether every member of a name lies in a low place: a copy ranks below
    // its original, unless the original itself is only in a worse place.
    let mut names: HashMap<String, bool> = HashMap::new();
    for place in places {
        let low = place.is_low(home);
        names
            .entry(name_of(place.path))
            .and_modify(|all| *all &= low)
            .or_insert(low);
    }
    places
        .iter()
        .map(|place| {
            let low = place.is_low(home);
            let is_copy = original_name(&name_of(place.path))
                .and_then(|name| names.get(&name))
                .is_some_and(|&original_is_low| low || !original_is_low);
            (
                place.on_another_drive,
                low,
                is_copy,
                (place.created.is_none(), place.created),
                !place.in_icloud_drive,
                place.path.as_os_str().len(),
                place.path,
            )
        })
        .collect()
}

/// The copies, the best to keep first.
pub(super) fn order(places: &[Place<'_>], home: &Path) -> Vec<usize> {
    let ranks = ranks(places, home);
    let mut order: Vec<usize> = (0..places.len()).collect();
    order.sort_by_key(|&i| ranks[i]);
    order
}

fn name_of(path: &Path) -> String {
    path.file_name()
        .map(|name| name.to_string_lossy().to_lowercase())
        .unwrap_or_default()
}

/// The name a lower-case `name` marks itself a copy of: `a (1).pdf`,
/// `a(1).pdf`, `a 2.pdf`, `a-1.pdf`, `a copy.pdf`, `a copy 2.pdf` and `copy of a.pdf`
/// give `a.pdf`. A number of three digits or more is a year, a date or a
/// serial number, never a copy's.
fn original_name(name: &str) -> Option<String> {
    let (stem, extension) = match name.rfind('.') {
        Some(dot) if dot > 0 => name.split_at(dot),
        _ => (name, ""),
    };
    if let Some(rest) = stem.strip_prefix("copy of ") {
        return Some(format!("{rest}{extension}"));
    }
    let digits = |s: &str| matches!(s.len(), 1..=2) && s.bytes().all(|b| b.is_ascii_digit());
    let unnumbered = stem
        .strip_suffix(')')
        .and_then(|s| s.rsplit_once('('))
        .or_else(|| stem.rsplit_once(' '))
        .filter(|(_, number)| digits(number))
        .or_else(|| stem.rsplit_once('-').filter(|(_, number)| digits(number)))
        .map(|(rest, _)| rest.trim_end());
    let rest = unnumbered.unwrap_or(stem);
    let rest = rest.strip_suffix(" copy").or(unnumbered)?;
    (!rest.is_empty()).then(|| format!("{rest}{extension}"))
}

/// The keeper to suggest in place of `group`'s own when that one frees
/// nothing: the first copy in K1's order whose blocks are held outside the
/// scan, if its stay frees something. Never a copy in Downloads, on the
/// Desktop or in a backup folder in place of one that is not: the user's
/// well-placed file would go. Any such copy frees the same bytes, so only
/// the first is measured.
pub(crate) fn suggest_shared_outside(group: &DuplicateGroup, home: &Path) -> Option<usize> {
    let low = |i: usize| in_low_place(&group.members[i].path, home);
    let keeper_is_low = low(group.keeper);
    let locks = group.evaluate(group.keeper, &[]).members;
    let ranks = ranks(&places(&group.members), home);
    let other = (0..group.members.len())
        .filter(|&i| locks[i].lock == Some(Lock::SharesBlocksOutside))
        .filter(|&i| keeper_is_low || !low(i))
        .min_by_key(|&i| ranks[i])?;
    let frees = group.evaluate(other, &group.all_copies(other)).frees;
    (frees.bytes > 0).then_some(other)
}

/// The suggested keeper of `members` (at least two) and why.
pub(crate) fn suggest(members: &[Member], home: &Path) -> (usize, KeepReason) {
    suggest_places(&places(members), home)
}

/// `suggest` for anything with a place.
pub(super) fn suggest_places(places: &[Place<'_>], home: &Path) -> (usize, KeepReason) {
    let ranks = ranks(places, home);
    let order = order(places, home);
    let (first, second) = (ranks[order[0]], ranks[order[1]]);
    let reason = if first.0 != second.0 {
        KeepReason::OnThisMac
    } else if first.1 != second.1 {
        KeepReason::NotInDownloadsOrBackup
    } else if first.2 != second.2 {
        KeepReason::OriginalName
    } else if first.3 != second.3 {
        KeepReason::OldestCopy
    } else if first.4 != second.4 {
        KeepReason::InICloudDrive
    } else if first.5 != second.5 {
        KeepReason::ShortestPath
    } else {
        KeepReason::FirstByPath
    };
    (order[0], reason)
}

/// Suggests a keeper again for a group one member of which now goes only
/// with its folder. That member is kept when the usual keeper would free
/// nothing, unless it lies in a worse place. `false` when nothing is left to
/// free.
pub(super) fn suggest_unlocked(group: &mut DuplicateGroup, home: &Path) -> bool {
    let frees = |group: &DuplicateGroup, keeper: usize| {
        group
            .evaluate(keeper, &group.all_copies(keeper))
            .frees
            .bytes
            > 0
    };
    (group.keeper, group.keep_reason) = suggest(&group.members, home);
    if frees(group, group.keeper) {
        return true;
    }
    let low = |i: usize| in_low_place(&group.members[i].path, home);
    let Some(other) = group.members.iter().position(|m| m.in_folder_group) else {
        return false;
    };
    if (low(other) && !low(group.keeper)) || !frees(group, other) {
        return false;
    }
    group.keeper = other;
    group.keep_reason = KeepReason::InIdenticalFolder;
    true
}

/// True inside `~/Downloads`, `~/Desktop` or iCloud Drive's folders of those
/// names, or under a folder named like a copy (`Old`, or a name holding
/// `copy` or `backup`).
fn in_low_place(path: &Path, home: &Path) -> bool {
    let icloud = icloud_drive(home);
    let Ok(rel) = path
        .strip_prefix(&icloud)
        .or_else(|_| path.strip_prefix(home))
    else {
        return false;
    };
    let folders: Vec<String> = rel
        .parent()
        .into_iter()
        .flat_map(Path::components)
        .filter_map(|c| match c {
            Component::Normal(name) => Some(name.to_string_lossy().to_lowercase()),
            _ => None,
        })
        .collect();
    if folders
        .first()
        .is_some_and(|top| top == "downloads" || top == "desktop")
    {
        return true;
    }
    folders
        .iter()
        .any(|name| name == "old" || name.contains("copy") || name.contains("backup"))
}
