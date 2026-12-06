//! Which copy of a group stays (R5, rule K1), and the reason shown for it.
//! The first rule that separates the keeper from the next best copy names
//! the reason: (a) outside Downloads, Desktop and a folder named like a copy
//! beats inside; (b) the oldest creation date; (c) the shortest path;
//! (d) path order.

use super::Member;
use std::path::{Component, Path};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeepReason {
    /// Not in Downloads, Desktop or a backup folder, unlike the others.
    NotInDownloadsOrBackup,
    OldestCopy,
    ShortestPath,
    /// Nothing else separated them: the first in path order.
    FirstByPath,
}

impl KeepReason {
    /// The stable identifier the clients key on.
    pub fn id(self) -> &'static str {
        match self {
            Self::NotInDownloadsOrBackup => "not_in_downloads_or_backup",
            Self::OldestCopy => "oldest_copy",
            Self::ShortestPath => "shortest_path",
            Self::FirstByPath => "first_by_path",
        }
    }
}

/// The suggested keeper of `members` (at least two) and why.
pub(crate) fn suggest(members: &[Member], home: &Path) -> (usize, KeepReason) {
    let mut order: Vec<usize> = (0..members.len()).collect();
    let key = |i: usize| {
        let m = &members[i];
        (
            in_low_place(&m.path, home),
            // An unknown date sorts after every known one.
            (m.created.is_none(), m.created),
            m.path.as_os_str().len(),
            m.path.clone(),
        )
    };
    order.sort_by_key(|&i| key(i));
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
