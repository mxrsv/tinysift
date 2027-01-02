//! Group 1 of Large Files (CP1): one recording saved twice. Two video files
//! with the same stem, in one folder or in sibling folders (the same parent's
//! parent), count as a pair only when they hold the same bytes, read whole.
//! Matching headers prove nothing: cameras restart their numbering, so two
//! recordings can share a name, a length and a picture size. One file of the
//! pair stays, the other is the row. A file whose facts
//! ([`super::video_facts`]) cannot be read is never in a pair.

use std::collections::HashMap;
use std::fs::{File, OpenOptions};
use std::io::{self, Read};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use crate::clean::duplicates::KeepReason;
use crate::clean::fs_safe::PathFingerprint;

use super::discovery::{is_dataless, lower_extension};
use super::video_facts::{read_video_facts, VideoFacts};

/// 100 MB, decimal (GR3), judged on private bytes for the row.
pub const COPY_MIN_BYTES: u64 = 100_000_000;
/// Bytes read from each file between two looks at the cancel flag.
const CHUNK_BYTES: usize = 1 << 20;

/// Why this file is the one that stays.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeepRule {
    /// The `.mp4` stays.
    Mp4,
    /// No `.mp4` in the pair: the `.mov` stays.
    Mov,
    /// Two files of one kind: either could stay, and the first path does.
    Either,
    /// Compared by content: Duplicates' rule, by where each file lies.
    Place(KeepReason),
    /// Compared by content: it stays by Duplicates' rule over the whole set,
    /// which gives no reason between it and this row.
    Unsaid,
    /// Compared by content: it has an installer's row of its own.
    Installer,
    /// Compared by content: it lies in a hidden folder, where a tool keeps it.
    KeptByTool,
    /// Compared by content: it cannot be offered itself (git tracks it, it
    /// shares its blocks, or it lies outside the folder asked for).
    NotOffered,
}

impl KeepRule {
    pub fn id(self) -> &'static str {
        match self {
            Self::Mp4 => "mp4",
            Self::Mov => "mov",
            Self::Either => "either",
            Self::Place(reason) => reason.id(),
            Self::Unsaid => "unsaid",
            Self::Installer => "installer",
            Self::KeptByTool => "kept_by_tool",
            Self::NotOffered => "not_offered",
        }
    }
}

/// The facts behind a Copies row, beside the row's own file. They describe
/// both files, which hold the same bytes (that is CP1).
#[derive(Debug, Clone)]
pub struct CopyOf {
    /// The file that stays.
    pub keeper: PathBuf,
    pub keeper_bytes: u64,
    /// The keeper as the scan saw it: a move proceeds only while it still is.
    pub keeper_fingerprint: PathFingerprint,
    pub keep_rule: KeepRule,
    /// Always known for a pair found by name; a file compared by content may
    /// be no video.
    pub facts: Option<VideoFacts>,
    /// The keeper's own length.
    pub keeper_duration_ms: Option<u64>,
}

/// A video the walk met that is big enough to be half of a pair.
#[derive(Debug, Clone)]
pub struct VideoEntry {
    pub path: PathBuf,
    pub bytes: u64,
    pub fingerprint: PathFingerprint,
}

/// One pair: `row` goes, `keeper` stays.
#[derive(Debug, Clone)]
pub struct CopyPair {
    pub row: VideoEntry,
    pub keeper: VideoEntry,
    pub keep_rule: KeepRule,
    pub facts: VideoFacts,
    pub keeper_duration_ms: u64,
}

/// Pairs among `videos`. Only files that share a stem, a (parent's parent)
/// folder and a size with another video are read. `can_go` says whether a file
/// is worth offering; one that is not is never compared as the row. A
/// cancelled search returns what it had proved.
pub fn find_pairs(
    videos: &[VideoEntry],
    can_go: &dyn Fn(&Path) -> bool,
    cancel: Option<&AtomicBool>,
) -> Vec<CopyPair> {
    let mut by_key: HashMap<(PathBuf, String, u64), Vec<&VideoEntry>> = HashMap::new();
    for video in videos {
        if let Some((folder, stem)) = pair_key(&video.path) {
            by_key
                .entry((folder, stem, video.bytes))
                .or_default()
                .push(video);
        }
    }
    let mut pairs = Vec::new();
    for group in by_key.into_values().filter(|g| g.len() > 1) {
        let mut readable: Vec<(&VideoEntry, VideoFacts)> = group
            .into_iter()
            .filter_map(|v| read_video_facts(&v.path).map(|f| (v, f)))
            .collect();
        // The keeper is the first of what is left: `.mp4`, then `.mov`, then by path.
        readable.sort_by(|(a, _), (b, _)| {
            keep_rank(&a.path)
                .cmp(&keep_rank(&b.path))
                .then(a.path.cmp(&b.path))
        });
        while readable.len() > 1 {
            let (keeper, keeper_facts) = readable.remove(0);
            let (matching, rest): (Vec<_>, Vec<_>) = readable
                .into_iter()
                .partition(|(row, _)| can_go(&row.path) && same_content(keeper, row, cancel));
            readable = rest;
            // One file met under two spellings of its folder is no copy.
            let copies = matching
                .into_iter()
                .filter(|(row, _)| row.fingerprint.identity() != keeper.fingerprint.identity());
            pairs.extend(copies.map(|(row, facts)| CopyPair {
                row: row.clone(),
                keeper: keeper.clone(),
                keep_rule: keep_rule(&keeper.path, &row.path),
                facts,
                keeper_duration_ms: keeper_facts.duration_ms,
            }));
        }
    }
    pairs.sort_by(|a, b| a.row.path.cmp(&b.row.path));
    pairs
}

/// Same stem and the same parent's parent: one folder or sibling folders.
fn pair_key(path: &Path) -> Option<(PathBuf, String)> {
    let stem = path.file_stem()?.to_str()?.to_string();
    let grandparent = path.parent()?.parent()?.to_path_buf();
    Some((grandparent, stem))
}

/// Whether both files hold the same bytes, start to end. Anything short of
/// that proof is "no": a file that cannot be read, one that is no longer the
/// file the walk saw, a cancelled read.
fn same_content(a: &VideoEntry, b: &VideoEntry, cancel: Option<&AtomicBool>) -> bool {
    compare(a, b, cancel).unwrap_or(false)
}

fn compare(a: &VideoEntry, b: &VideoEntry, cancel: Option<&AtomicBool>) -> io::Result<bool> {
    if a.bytes != b.bytes {
        return Ok(false);
    }
    let (mut left, mut right) = (open_as_scanned(a)?, open_as_scanned(b)?);
    let (mut from_left, mut from_right) = (vec![0u8; CHUNK_BYTES], vec![0u8; CHUNK_BYTES]);
    let mut remaining = a.bytes;
    while remaining > 0 {
        if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
            return Ok(false);
        }
        let n = remaining.min(CHUNK_BYTES as u64) as usize;
        left.read_exact(&mut from_left[..n])?;
        right.read_exact(&mut from_right[..n])?;
        if from_left[..n] != from_right[..n] {
            return Ok(false);
        }
        remaining -= n as u64;
    }
    // A file written to while it was read was not compared as it is now.
    Ok(is_as_scanned(&left, a)? && is_as_scanned(&right, b)?)
}

/// Opens the file without following a symlink and checks it is still the one
/// the walk saw.
fn open_as_scanned(entry: &VideoEntry) -> io::Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW)
        .open(&entry.path)?;
    // iCloud may have taken the bytes since the walk; reading would fetch them.
    if !is_as_scanned(&file, entry)? || is_dataless(&file.metadata()?) {
        return Err(io::Error::other("changed since the walk"));
    }
    Ok(file)
}

fn is_as_scanned(file: &File, entry: &VideoEntry) -> io::Result<bool> {
    Ok(PathFingerprint::of(&file.metadata()?) == entry.fingerprint)
}

fn keep_rank(path: &Path) -> u8 {
    match lower_extension(path).as_deref() {
        Some("mp4") => 0,
        Some("mov") => 1,
        _ => 2,
    }
}

/// Which rule picked `keeper` over `row`: their kinds when those differ.
fn keep_rule(keeper: &Path, row: &Path) -> KeepRule {
    match (keep_rank(keeper), keep_rank(row)) {
        (0, r) if r != 0 => KeepRule::Mp4,
        (1, r) if r > 1 => KeepRule::Mov,
        _ => KeepRule::Either,
    }
}
