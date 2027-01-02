//! One small owner-only JSON file in TinySift's folder, for the lists the
//! worktree code and Clean's Put Back keep. A write replaces the file whole through a synced
//! temporary file of its own and a rename; a caller that reads, edits and
//! writes holds the exclusive `flock` on `<name>.lock` around all three.

use std::fs::{self, DirBuilder, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use serde::de::DeserializeOwned;
use serde::Serialize;

/// TinySift's folder in a home.
pub(crate) const HOME_RELATIVE: &str = "Library/Application Support/Tiny";
const TEMP_SUFFIX: &str = ".tmp";
const LOCK_SUFFIX: &str = ".lock";
/// Far above what the lists hold: a file past it is not one of them.
const MAX_BYTES: u64 = 16 << 20;
const DIR_MODE: u32 = 0o700;
const FILE_MODE: u32 = 0o600;

#[derive(Debug, Clone)]
pub(crate) struct JsonFile {
    pub path: PathBuf,
}

impl JsonFile {
    /// `None` when the file is not there; an error when it cannot be read or
    /// does not hold a `T`.
    pub(crate) fn read<T: DeserializeOwned>(&self) -> io::Result<Option<T>> {
        let file = match File::open(&self.path) {
            Ok(file) => file,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(e) => return Err(e),
        };
        let mut bytes = Vec::new();
        file.take(MAX_BYTES + 1).read_to_end(&mut bytes)?;
        if bytes.len() as u64 > MAX_BYTES {
            return Err(io::Error::other("the file is too large"));
        }
        serde_json::from_slice(&bytes)
            .map(Some)
            .map_err(io::Error::other)
    }

    /// The folder, made owner-only when missing.
    fn dir(&self) -> io::Result<&Path> {
        let dir = self
            .path
            .parent()
            .ok_or_else(|| io::Error::other("the file has no folder"))?;
        DirBuilder::new()
            .recursive(true)
            .mode(DIR_MODE)
            .create(dir)?;
        Ok(dir)
    }

    /// `path` with `suffix` added to its name.
    fn sibling(&self, suffix: &str) -> PathBuf {
        let mut name = self.path.as_os_str().to_os_string();
        name.push(suffix);
        PathBuf::from(name)
    }

    /// The exclusive lock for a read, edit and write; held until dropped.
    pub(crate) fn lock(&self) -> io::Result<File> {
        self.dir()?;
        let file = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .mode(FILE_MODE)
            .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC)
            .open(self.sibling(LOCK_SUFFIX))?;
        file.lock()?;
        Ok(file)
    }

    /// Whether `read` would take the document back.
    pub(crate) fn fits<T: Serialize>(document: &T) -> io::Result<bool> {
        Ok(Self::bytes(document)?.len() as u64 <= MAX_BYTES)
    }

    fn bytes<T: Serialize>(document: &T) -> io::Result<Vec<u8>> {
        serde_json::to_vec_pretty(document).map_err(io::Error::other)
    }

    /// Refuses a document `read` would not take back; the file stays as it was.
    pub(crate) fn write<T: Serialize>(&self, document: &T) -> io::Result<()> {
        let bytes = Self::bytes(document)?;
        if bytes.len() as u64 > MAX_BYTES {
            return Err(io::Error::other("the list is too large to keep"));
        }
        self.dir()?;
        // A temporary file of this write's own: a writer that does not hold
        // the lock can only lose its own change, never tear the file.
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let temp = self.sibling(&format!(
            ".{}.{}{TEMP_SUFFIX}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let written = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(FILE_MODE)
            .open(&temp)
            .and_then(|mut file| {
                file.write_all(&bytes)?;
                file.sync_all()
            })
            .and_then(|()| fs::rename(&temp, &self.path));
        if written.is_err() {
            let _ = fs::remove_file(&temp);
        }
        written
    }
}
