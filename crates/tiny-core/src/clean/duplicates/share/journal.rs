//! What a Share Space run was doing when it stopped short: one line per
//! swap, written and synced before the swap and taken off once no temporary
//! file is left. A line found later names a file TinySift made or set aside
//! under a temporary name; both files hold the same contents, so nothing is
//! replayed and nothing is deleted from it. The app only names the file.

use std::fs::{File, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::os::unix::fs::{MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::clean::fs_safe::FileIdentity;

const FILE_NAME: &str = "share-space.jsonl";
/// Longer than any run leaves; past it the file is not this journal.
const MAX_BYTES: u64 = 4 * 1024 * 1024;

/// One swap that may not have finished.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Interrupted {
    /// The user's file. It is whole, whichever side of the swap this is.
    pub path: PathBuf,
    /// The second file, beside it.
    pub temporary: PathBuf,
    pub old: FileIdentity,
    pub clone: FileIdentity,
}

/// Paths as bytes: a file name need not be UTF-8.
#[derive(Serialize, Deserialize)]
struct Line {
    path: Vec<u8>,
    temporary: Vec<u8>,
    device: u64,
    old: u64,
    clone: u64,
}

pub struct ShareJournal {
    file: PathBuf,
}

/// A written line, by where it starts.
pub(super) struct Entry(u64);

impl ShareJournal {
    /// The journal in `dir`, the app's own support folder.
    pub fn in_folder(dir: &Path) -> Self {
        Self {
            file: dir.join(FILE_NAME),
        }
    }

    /// Writes `what` and syncs it. The caller must not act on an error.
    pub(super) fn begin(&self, what: &Interrupted) -> io::Result<Entry> {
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
        // Lines whose file is gone need no naming any more.
        if file.metadata()?.len() > 0 && self.interrupted()?.is_empty() {
            file.set_len(0)?;
        }
        let start = file.seek(SeekFrom::End(0))?;
        let line = Line {
            path: what.path.as_os_str().as_bytes().to_vec(),
            temporary: what.temporary.as_os_str().as_bytes().to_vec(),
            device: what.old.device,
            old: what.old.inode,
            clone: what.clone.inode,
        };
        // A torn earlier line must not swallow this one.
        let mut bytes = b"\n".to_vec();
        serde_json::to_writer(&mut bytes, &line)?;
        bytes.push(b'\n');
        file.write_all(&bytes)?;
        file.sync_all()?;
        Ok(Entry(start))
    }

    /// Takes the line off. One that stays only names a file that is gone,
    /// which `interrupted` leaves out.
    pub(super) fn end(&self, entry: Entry) {
        if let Ok(file) = open(&self.file, OpenOptions::new().write(true)) {
            let _ = file.set_len(entry.0);
        }
    }

    /// The swaps whose temporary file is still there, as one of the two
    /// files the line named. Reads only.
    pub fn interrupted(&self) -> io::Result<Vec<Interrupted>> {
        let file = match open(&self.file, OpenOptions::new().read(true)) {
            Ok(file) => file,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Vec::new()),
            Err(e) => return Err(e),
        };
        let mut bytes = Vec::new();
        file.take(MAX_BYTES).read_to_end(&mut bytes)?;
        Ok(bytes
            .split(|&b| b == b'\n')
            .filter_map(|line| serde_json::from_slice::<Line>(line).ok())
            .map(|line| Interrupted {
                path: path_of(line.path),
                temporary: path_of(line.temporary),
                old: FileIdentity {
                    device: line.device,
                    inode: line.old,
                },
                clone: FileIdentity {
                    device: line.device,
                    inode: line.clone,
                },
            })
            .filter(|entry| {
                std::fs::symlink_metadata(&entry.temporary).is_ok_and(|meta| {
                    let now = FileIdentity {
                        device: meta.dev(),
                        inode: meta.ino(),
                    };
                    meta.is_file() && (now == entry.old || now == entry.clone)
                })
            })
            .collect())
    }
}

fn path_of(bytes: Vec<u8>) -> PathBuf {
    std::ffi::OsString::from_vec(bytes).into()
}

fn open(path: &Path, options: &mut OpenOptions) -> io::Result<File> {
    options
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
}
