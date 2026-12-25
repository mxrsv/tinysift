//! Hashes of files already read, so a second scan does not read them again.
//! Kept in memory for the session, never on disk. An entry answers only for
//! the same inode with the same length, modification time and change time;
//! the kernel sets the change time on every write, and no call sets it back.

use std::collections::HashMap;
use std::fs::Metadata;
use std::os::unix::fs::MetadataExt;
use std::sync::Mutex;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// More entries than this and the cache starts over.
const MAX_ENTRIES: usize = 200_000;
/// A file that changed this recently is not remembered: a second write could
/// carry the same time stamp.
const SETTLED: Duration = Duration::from_secs(2);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct FileState {
    device: u64,
    inode: u64,
    length: u64,
    modified: (i64, i64),
    changed: (i64, i64),
}

impl FileState {
    fn of(meta: &Metadata) -> Self {
        Self {
            device: meta.dev(),
            inode: meta.ino(),
            length: meta.len(),
            modified: (meta.mtime(), meta.mtime_nsec()),
            changed: (meta.ctime(), meta.ctime_nsec()),
        }
    }

    fn settled(&self, now: SystemTime) -> bool {
        let limit = now
            .checked_sub(SETTLED)
            .and_then(|at| at.duration_since(UNIX_EPOCH).ok())
            .map_or(0, |at| at.as_secs() as i64);
        self.modified.0 < limit && self.changed.0 < limit
    }
}

/// Which of a file's two hashes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub(super) enum Part {
    /// The first and last 16 KB.
    Edges,
    Whole,
}

#[derive(Debug, Default)]
pub struct HashCache(Mutex<HashMap<(FileState, Part), [u8; 32]>>);

impl HashCache {
    pub(super) fn get(&self, meta: &Metadata, part: Part) -> Option<[u8; 32]> {
        self.entries().get(&(FileState::of(meta), part)).copied()
    }

    /// Remembers `digest` when the file is the same `after` its bytes were
    /// read as `before`, and has been for a moment.
    pub(super) fn put(&self, before: &Metadata, after: &Metadata, part: Part, digest: [u8; 32]) {
        let state = FileState::of(before);
        if state != FileState::of(after) || !state.settled(SystemTime::now()) {
            return;
        }
        let mut entries = self.entries();
        if entries.len() >= MAX_ENTRIES {
            entries.clear();
        }
        entries.insert((state, part), digest);
    }

    fn entries(&self) -> std::sync::MutexGuard<'_, HashMap<(FileState, Part), [u8; 32]>> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }
}
