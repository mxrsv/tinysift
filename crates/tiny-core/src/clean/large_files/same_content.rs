//! Which large files have a copy (`HomeWalk::compare`): files of one length
//! are read whole with Duplicates' reader
//! ([`same_bytes`](crate::clean::duplicates::matcher::same_bytes)), and one
//! of each set of identical files stays. A file whose length no other has is
//! never read.

use std::collections::{HashMap, HashSet};
use std::fs::Metadata;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64};

use crate::clean::duplicates::keeper::suggest;
use crate::clean::duplicates::matcher::{members_of, read_pool, same_bytes};
use crate::clean::duplicates::Member;
use crate::progress::ProgressCallback;

use super::copies::KeepRule;

/// Compare what large files hold (`HomeWalk::compare`).
#[derive(Debug, Clone, Copy)]
pub struct CompareContents<'a> {
    /// Only files inside this folder are offered: a copy outside it is then
    /// the one that stays. `None` is the whole home.
    pub within: Option<&'a Path>,
}

/// A file that has an identical one which stays.
pub(super) struct ExactCopy {
    pub row: Member,
    pub keeper: Member,
    pub rule: KeepRule,
}

/// What the comparison can vouch for.
#[derive(Default)]
pub(super) struct Compared {
    pub copies: Vec<ExactCopy>,
    /// Files no other compared file is identical to.
    pub alone: HashSet<PathBuf>,
}

/// Compares `files`, all a walk met from the floor up. `may_go` says whether
/// a file can be offered; one that cannot may still be the copy that stays.
/// `None` when cancelled, or when no thread could be started to read on.
pub(super) fn compare(
    files: Vec<(PathBuf, Metadata)>,
    home: &Path,
    may_go: &dyn Fn(&Path) -> bool,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
) -> Option<Compared> {
    let mut by_length: HashMap<u64, Vec<(PathBuf, Metadata)>> = HashMap::new();
    for (path, meta) in files {
        by_length.entry(meta.len()).or_default().push((path, meta));
    }
    let mut found = Compared::default();
    let mut offered: HashSet<PathBuf> = HashSet::new();
    let mut buckets = Vec::new();
    for files in by_length.into_values() {
        let members = members_of(files);
        if members.len() < 2 {
            found.alone.extend(members.into_iter().map(|m| m.path));
            continue;
        }
        let before = offered.len();
        offered.extend(
            members
                .iter()
                .filter(|m| may_go(&m.path))
                .map(|m| m.path.clone()),
        );
        // None of them could be offered, so nothing is read and nothing said.
        if offered.len() > before {
            buckets.push(members);
        }
    }
    if buckets.is_empty() {
        return Some(found);
    }
    buckets.sort_by_key(|members| std::cmp::Reverse(members[0].length));
    let mut read: HashMap<u64, Vec<PathBuf>> = HashMap::new();
    for member in buckets.iter().flatten() {
        let paths = read.entry(member.length).or_default();
        paths.push(member.path.clone());
    }
    let same = same_bytes(&read_pool()?, buckets, &AtomicU64::new(0), cancel, progress)?;
    // Any of them may be the same as the one that could not be read.
    for member in &same.unread {
        read.remove(&member.length);
    }
    found.alone.extend(read.into_values().flatten());
    for mut members in same.groups {
        for member in &members {
            found.alone.remove(&member.path);
        }
        members.sort_by(|a, b| a.path.cmp(&b.path));
        found.copies.extend(copies_of(members, &offered, home));
    }
    found.copies.sort_by(|a, b| a.row.path.cmp(&b.row.path));
    Some(found)
}

/// One of identical `members` stays and every other that may go is a copy of
/// it. Duplicates' rule picks the one that stays, among those a tool keeps in
/// a hidden folder when there is one, and else among those that may go. A
/// file that may not go stays when it is all there is beside a single copy.
fn copies_of(members: Vec<Member>, offered: &HashSet<PathBuf>, home: &Path) -> Vec<ExactCopy> {
    let (mut free, fixed): (Vec<Member>, Vec<Member>) =
        members.into_iter().partition(|m| offered.contains(&m.path));
    let best = |of: &[Member]| match of.len() {
        1 => (0, KeepRule::NotOffered),
        _ => {
            let (at, reason) = suggest(of, home);
            (at, KeepRule::Place(reason))
        }
    };
    let (keeper, rule) = if free.len() < 2 {
        if fixed.is_empty() {
            return Vec::new();
        }
        (fixed[best(&fixed).0].clone(), KeepRule::NotOffered)
    } else {
        let tools: Vec<usize> = (0..free.len())
            .filter(|&i| in_hidden_folder(&free[i].path, home))
            .collect();
        if tools.is_empty() || tools.len() == free.len() {
            let (at, rule) = best(&free);
            (free.remove(at), rule)
        } else {
            let kept: Vec<Member> = tools.iter().map(|&i| free[i].clone()).collect();
            (free.remove(tools[best(&kept).0]), KeepRule::KeptByTool)
        }
    };
    free.into_iter()
        .map(|row| ExactCopy {
            row,
            keeper: keeper.clone(),
            rule,
        })
        .collect()
}

fn in_hidden_folder(path: &Path, home: &Path) -> bool {
    super::row_words::in_hidden_folder(path, home)
}
