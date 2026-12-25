//! Which copy of a group stays (R5, rule K1), and the reason shown for it.
//! The first rule that separates the keeper from the next best copy names
//! the reason: (a) outside Downloads, Desktop and a folder named like a copy
//! beats inside; (b) the oldest creation date; (c) the shortest path;
//! (d) path order. When that keeper frees nothing because the other copies'
//! blocks are also held outside the scan, the first of those copies is kept
//! instead, unless it lies in a worse place by rule (a).

use super::{DuplicateGroup, Lock, Member};
use std::path::{Component, Path};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeepReason {
    /// Not in Downloads, Desktop or a backup folder, unlike the others.
    NotInDownloadsOrBackup,
    OldestCopy,
    ShortestPath,
    /// Nothing else separated them: the first in path order.
    FirstByPath,
    /// Its blocks stay whatever moves (a hard link or a clone of it lies
    /// outside the scan), so keeping it is what lets the others free space.
    SharesSpaceOutside,
}

impl KeepReason {
    /// The stable identifier the clients key on.
    pub fn id(self) -> &'static str {
        match self {
            Self::NotInDownloadsOrBackup => "not_in_downloads_or_backup",
            Self::OldestCopy => "oldest_copy",
            Self::ShortestPath => "shortest_path",
            Self::FirstByPath => "first_by_path",
            Self::SharesSpaceOutside => "shares_space_outside",
        }
    }
}

/// What K1 compares, best first.
fn rank<'a>(
    m: &'a Member,
    home: &Path,
) -> (bool, (bool, Option<std::time::SystemTime>), usize, &'a Path) {
    (
        in_low_place(&m.path, home),
        // An unknown date sorts after every known one.
        (m.created.is_none(), m.created),
        m.path.as_os_str().len(),
        &m.path,
    )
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
    let other = (0..group.members.len())
        .filter(|&i| locks[i].lock == Some(Lock::SharesBlocksOutside))
        .filter(|&i| keeper_is_low || !low(i))
        .min_by(|&a, &b| rank(&group.members[a], home).cmp(&rank(&group.members[b], home)))?;
    let frees = group.evaluate(other, &group.all_copies(other)).frees;
    (frees.bytes > 0).then_some(other)
}

/// The suggested keeper of `members` (at least two) and why.
pub(crate) fn suggest(members: &[Member], home: &Path) -> (usize, KeepReason) {
    let mut order: Vec<usize> = (0..members.len()).collect();
    let key = |i: usize| rank(&members[i], home);
    order.sort_by(|&a, &b| key(a).cmp(&key(b)));
    let (first, second) = (key(order[0]), key(order[1]));
    let reason = if first.0 != second.0 {
        KeepReason::NotInDownloadsOrBackup
    } else if first.1 != second.1 {
        KeepReason::OldestCopy
    } else if first.2 != second.2 {
        KeepReason::ShortestPath
    } else {
        KeepReason::FirstByPath
    };
    (order[0], reason)
}

/// True inside `~/Downloads`, `~/Desktop`, or under a folder named like a
/// copy (`Old`, or a name holding `copy` or `backup`).
pub(crate) fn in_low_place(path: &Path, home: &Path) -> bool {
    let Ok(rel) = path.strip_prefix(home) else {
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
