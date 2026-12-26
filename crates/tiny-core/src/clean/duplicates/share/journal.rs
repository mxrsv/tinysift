//! What a Share Space run was doing when it stopped short. A line goes in
//! before the clone is made and again before the names are swapped, each
//! synced, and both come off once no temporary file is left. A line found
//! later names a file under a temporary name beside the user's own. Nothing
//! is replayed and nothing is deleted from it: the app only names the file,
//! and says whether it can hold anything the user wrote.

use std::fs::{File, Metadata, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::os::unix::fs::{MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

const FILE_NAME: &str = "share-space.jsonl";
/// Longer than any run leaves; past it the file is not this journal.
const MAX_BYTES: u64 = 4 * 1024 * 1024;

/// A temporary file a run left, still there.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Interrupted {
    /// The user's file.
    pub path: PathBuf,
    /// The second file, beside it.
    pub temporary: PathBuf,
    /// The second file is the clone TinySift made or the old copy, as it was
    /// compared: the user loses nothing with it. False when it changed since,
    /// so it may hold the only copy of an edit.
    pub safe_to_delete: bool,
}

/// One file at one moment, by what a rename leaves alone.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Mark {
    device: u64,
    inode: u64,
    length: u64,
    seconds: i64,
    nanoseconds: i64,
}

impl Mark {
    pub(super) fn of(meta: &Metadata) -> Self {
        Self {
            device: meta.dev(),
            inode: meta.ino(),
            length: meta.len(),
            seconds: meta.mtime(),
            nanoseconds: meta.mtime_nsec(),
        }
    }
}

/// Paths as bytes: a file name need not be UTF-8.
#[derive(Clone, Serialize, Deserialize)]
struct Line {
    path: Vec<u8>,
    temporary: Vec<u8>,
    /// The old copy and the clone, once they may trade names. Until then the
    /// temporary file is the clone alone, which no one else knows of.
    swapping: Option<Swap>,
    /// What the run itself said of a file it left; none after a crash.
    safe_to_delete: Option<bool>,
}

#[derive(Clone, Copy, Serialize, Deserialize)]
struct Swap {
    old: Mark,
    clone: Mark,
}

impl Line {
    /// Whether the file now at the temporary name can go. A crash right
    /// after the swap leaves the old copy unchecked, so only the run's own
    /// word, or the clone as it was made, is enough.
    fn is_safe(&self, now: Mark) -> bool {
        match (self.swapping, self.safe_to_delete) {
            (None, said) => said.unwrap_or(true),
            (Some(swap), Some(said)) => said && [swap.old, swap.clone].contains(&now),
            (Some(swap), None) => now == swap.clone,
        }
    }
}

pub struct ShareJournal {
    file: PathBuf,
}

/// A run's lines for one copy, by where they start.
pub(super) struct Entry {
    start: u64,
    line: Line,
}

impl ShareJournal {
    /// The journal in `dir`, the app's own support folder.
    pub fn in_folder(dir: &Path) -> Self {
        Self {
            file: dir.join(FILE_NAME),
        }
    }

    /// Records that a clone is about to be made at `temporary`. The caller
    /// must not make it on an error.
    pub(super) fn begin(&self, path: &Path, temporary: &Path) -> io::Result<Entry> {
        if let Some(dir) = self.file.parent() {
            std::fs::create_dir_all(dir)?;
        }
        let mut file = open(
            &self.file,
            OpenOptions::new()
                .read(true)
                .write(true)
                .create(true)
                .truncate(false)
                .mode(0o600),
        )?;
        // Lines whose file is gone need no naming any more. One that cannot
        // be read now, such as in a folder macOS closed, stays.
        let gone = |line: &Line| {
            matches!(std::fs::symlink_metadata(path_of(&line.temporary)),
                Err(e) if matches!(e.kind(), io::ErrorKind::NotFound | io::ErrorKind::NotADirectory))
        };
        if file.metadata()?.len() > 0 && self.lines()?.iter().all(gone) {
            file.set_len(0)?;
        }
        let entry = Entry {
            start: file.seek(SeekFrom::End(0))?,
            line: Line {
                path: path.as_os_str().as_bytes().to_vec(),
                temporary: temporary.as_os_str().as_bytes().to_vec(),
                swapping: None,
                safe_to_delete: None,
            },
        };
        append(&mut file, &entry.line)?;
        Ok(entry)
    }

    /// Records that `old` and `clone` are about to trade names. The caller
    /// must not swap them on an error.
    pub(super) fn swapping(&self, entry: &mut Entry, old: Mark, clone: Mark) -> io::Result<()> {
        entry.line.swapping = Some(Swap { old, clone });
        self.again(entry)
    }

    /// Records what the run said of the file it left. Without it a later
    /// reading says no more than after a crash.
    pub(super) fn settle(&self, entry: &mut Entry, safe_to_delete: bool) {
        entry.line.safe_to_delete = Some(safe_to_delete);
        let _ = self.again(entry);
    }

    fn again(&self, entry: &Entry) -> io::Result<()> {
        let mut file = open(&self.file, OpenOptions::new().write(true))?;
        file.seek(SeekFrom::End(0))?;
        append(&mut file, &entry.line)
    }

    /// Takes the lines off. Ones that stay only name a file that is gone,
    /// which `interrupted` leaves out.
    pub(super) fn end(&self, entry: Entry) {
        if let Ok(file) = open(&self.file, OpenOptions::new().write(true)) {
            let _ = file.set_len(entry.start);
        }
    }

    /// The last line of each temporary file.
    fn lines(&self) -> io::Result<Vec<Line>> {
        let file = match open(&self.file, OpenOptions::new().read(true)) {
            Ok(file) => file,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Vec::new()),
            Err(e) => return Err(e),
        };
        let mut bytes = Vec::new();
        file.take(MAX_BYTES).read_to_end(&mut bytes)?;
        let mut lines: Vec<Line> = Vec::new();
        for line in bytes.split(|&b| b == b'\n') {
            let Ok(line) = serde_json::from_slice::<Line>(line) else {
                continue;
            };
            lines.retain(|earlier| earlier.temporary != line.temporary);
            lines.push(line);
        }
        Ok(lines)
    }

    /// The temporary files that are still there, whatever is in them. Reads
    /// only.
    pub fn interrupted(&self) -> io::Result<Vec<Interrupted>> {
        Ok(self
            .lines()?
            .into_iter()
            .filter_map(|line| {
                let temporary = path_of(&line.temporary);
                let meta = std::fs::symlink_metadata(&temporary).ok()?;
                meta.is_file().then(|| Interrupted {
                    path: path_of(&line.path),
                    temporary,
                    safe_to_delete: line.is_safe(Mark::of(&meta)),
                })
            })
            .collect())
    }
}

/// Writes one line and syncs it.
fn append(file: &mut File, line: &Line) -> io::Result<()> {
    // A torn earlier line must not swallow this one.
    let mut bytes = b"\n".to_vec();
    serde_json::to_writer(&mut bytes, line)?;
    bytes.push(b'\n');
    file.write_all(&bytes)?;
    file.sync_all()
}

fn path_of(bytes: &[u8]) -> PathBuf {
    std::ffi::OsString::from_vec(bytes.to_vec()).into()
}

fn open(path: &Path, options: &mut OpenOptions) -> io::Result<File> {
    options
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
}
