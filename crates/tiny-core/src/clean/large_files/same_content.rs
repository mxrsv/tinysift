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
use crate::clean::fs_safe::PathFingerprint;
use crate::progress::ProgressCallback;

use super::copies::KeepRule;
use super::row_words::in_hidden_folder;

/// Compare what large files hold (`HomeWalk::compare`).
#[derive(Debug, Clone, Copy)]
pub struct CompareContents<'a> {
    /// Only files inside this folder are offered; one outside it can be the
    /// one that stays. `None` is the whole home.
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
/// `claimed` are the installers' rows, and `in_icloud` the lengths of files
/// only in iCloud: any of them may be the same as a file of its length.
/// `None` when cancelled, or when no thread could be started to read on.
pub(super) fn compare(
    files: Vec<(PathBuf, Metadata)>,
    home: &Path,
    may_go: &dyn Fn(&Path) -> bool,
    claimed: &HashSet<PathBuf>,
    in_icloud: &[u64],
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
) -> Option<Compared> {
    let mut by_length: HashMap<u64, Vec<(PathBuf, Metadata)>> = HashMap::new();
    let mut lengths: HashMap<PathBuf, u64> = HashMap::new();
    for (path, meta) in files {
        lengths.insert(path.clone(), meta.len());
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
    let unsure: HashSet<u64> = in_icloud.iter().copied().collect();
    found.alone.retain(|path| !unsure.contains(&lengths[path]));
    if buckets.is_empty() {
        return Some(found);
    }
    buckets.sort_by_key(|members| std::cmp::Reverse(members[0].length));
    let mut read: HashMap<u64, Vec<(PathBuf, PathFingerprint)>> = HashMap::new();
    for member in buckets.iter().flatten() {
        let files = read.entry(member.length).or_default();
        files.push((member.path.clone(), member.fingerprint.clone()));
    }
    let same = same_bytes(&read_pool()?, buckets, &AtomicU64::new(0), cancel, progress)?;
    // Any of them may be the same as the one that could not be read.
    for member in &same.unread {
        read.remove(&member.length);
    }
    // Nor was a file written to since the walk compared as it is now: a move
    // would refuse its copy. The reader itself looks at inode and length only.
    let as_walked = |path: &Path, walked: &PathFingerprint| {
        std::fs::symlink_metadata(path).is_ok_and(|meta| PathFingerprint::of(&meta) == *walked)
    };
    read.retain(|length, files| {
        !unsure.contains(length) && files.iter().all(|(path, walked)| as_walked(path, walked))
    });
    let settled = read.into_values().flatten().map(|(path, _)| path);
    found.alone.extend(settled);
    for mut members in same.groups {
        members.retain(|member| as_walked(&member.path, &member.fingerprint));
        if members.len() < 2 {
            continue;
        }
        for member in &members {
            found.alone.remove(&member.path);
        }
        members.sort_by(|a, b| a.path.cmp(&b.path));
        found
            .copies
            .extend(copies_of(members, &offered, claimed, home));
    }
    found.copies.sort_by(|a, b| a.row.path.cmp(&b.row.path));
    Some(found)
}

/// One of identical `members` stays and every other that may go is a copy of
/// it. A file a tool keeps in a hidden folder stays first, since the tool
/// looks for it there; then Duplicates' rule picks among those that may go,
/// and a file that may not stays when only one of them may.
fn copies_of(
    members: Vec<Member>,
    offered: &HashSet<PathBuf>,
    claimed: &HashSet<PathBuf>,
    home: &Path,
) -> Vec<ExactCopy> {
    let (mut free, fixed): (Vec<Member>, Vec<Member>) =
        members.into_iter().partition(|m| offered.contains(&m.path));
    let stays = if let Some(tools) = fixed.iter().find(|m| in_hidden_folder(&m.path, home)) {
        Some((tools.clone(), KeepRule::KeptByTool))
    } else if free.len() > 1 {
        let keeper = free.remove(suggest(&free, home).0);
        return free
            .into_iter()
            .map(|row| ExactCopy {
                rule: between(&keeper, &row, home),
                keeper: keeper.clone(),
                row,
            })
            .collect();
    } else {
        fixed.into_iter().next().map(|keeper| {
            let rule = match claimed.contains(&keeper.path) {
                true => KeepRule::Installer,
                false => KeepRule::NotOffered,
            };
            (keeper, rule)
        })
    };
    let Some((keeper, rule)) = stays else {
        return Vec::new();
    };
    free.into_iter()
        .map(|row| ExactCopy {
            row,
            keeper: keeper.clone(),
            rule,
        })
        .collect()
}

/// Why `keeper` stays and `row` goes. The rule ranks the whole set, so
/// between these two alone it may choose the other way: no reason is then
/// given.
fn between(keeper: &Member, row: &Member, home: &Path) -> KeepRule {
    match suggest(&[keeper.clone(), row.clone()], home) {
        (0, reason) => KeepRule::Place(reason),
        _ => KeepRule::Unsaid,
    }
}
