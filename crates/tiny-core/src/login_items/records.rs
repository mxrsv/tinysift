//! What TinySift turned off (D16), so Undo survives a relaunch: one
//! owner-only JSON file, `~/Library/Application Support/Tiny/login-items/
//! turned-off.json`, beside the other stores core keeps there. An Open at
//! Login app leaves no trace in macOS once removed; this record is how the
//! next read still lists it, Off, with a working switch.
//!
//! A missing file is no record. A file that cannot be read or parsed is an
//! error: reads report it and list without records, writes refuse rather
//! than overwrite what a user may still want back.

use std::fs::{self, DirBuilder, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use serde::{Deserialize, Serialize};

use super::ItemKind;

const HOME_RELATIVE: &str = "Library/Application Support/Tiny/login-items";
const FILE_NAME: &str = "turned-off.json";
const LOCK_NAME: &str = "turned-off.json.lock";
const VERSION: u32 = 1;
const MAX_BYTES: u64 = 1 << 20;
const DIR_MODE: u32 = 0o700;
const FILE_MODE: u32 = 0o600;

/// One item TinySift turned off.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TurnedOff {
    /// The item's id ([`super::LoginItem::id`]).
    pub id: String,
    pub kind: ItemKind,
    /// The launchd label, for a background item.
    pub label: Option<String>,
    /// The app, for an Open at Login app.
    pub app_path: Option<PathBuf>,
    /// The app's name as the list showed it, for an entry with no path.
    pub name: Option<String>,
    /// Seconds since the epoch.
    pub turned_off_at: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
struct Document {
    version: u32,
    items: Vec<TurnedOff>,
}

/// The record store of one account.
#[derive(Debug, Clone)]
pub struct RecordStore {
    dir: PathBuf,
}

impl RecordStore {
    pub fn at(dir: PathBuf) -> Self {
        Self { dir }
    }

    pub fn for_home(home: &Path) -> Self {
        Self::at(home.join(HOME_RELATIVE))
    }

    /// Every record; empty when none was ever written.
    pub fn read(&self) -> Result<Vec<TurnedOff>, String> {
        Ok(self.load()?.items)
    }

    /// Adds or replaces the record with `record.id`.
    pub fn put(&self, record: TurnedOff) -> Result<(), String> {
        let _lock = self.lock()?;
        let mut document = self.load()?;
        document.items.retain(|r| r.id != record.id);
        document.items.push(record);
        self.save(&document)
    }

    /// Drops the record with `id`, if any.
    pub fn remove(&self, id: &str) -> Result<(), String> {
        if !self.dir.join(FILE_NAME).exists() {
            return Ok(());
        }
        let _lock = self.lock()?;
        let mut document = self.load()?;
        let before = document.items.len();
        document.items.retain(|r| r.id != id);
        if document.items.len() == before {
            return Ok(());
        }
        self.save(&document)
    }

    fn lock(&self) -> Result<File, String> {
        DirBuilder::new()
            .recursive(true)
            .mode(DIR_MODE)
            .create(&self.dir)
            .map_err(|e| failed("could not make the Login Items folder", &e))?;
        if !fs::symlink_metadata(&self.dir).is_ok_and(|m| m.file_type().is_dir()) {
            return Err(format!("{} is not a plain folder", self.dir.display()));
        }
        let file = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .mode(FILE_MODE)
            .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC)
            .open(self.dir.join(LOCK_NAME))
            .map_err(|e| failed("could not open the Login Items lock", &e))?;
        file.lock()
            .map_err(|e| failed("could not lock the Login Items record", &e))?;
        Ok(file)
    }

    fn load(&self) -> Result<Document, String> {
        let file = match OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC)
            .open(self.dir.join(FILE_NAME))
        {
            Ok(file) => file,
            Err(e) if e.kind() == io::ErrorKind::NotFound => {
                return Ok(Document {
                    version: VERSION,
                    items: Vec::new(),
                })
            }
            Err(e) => return Err(failed("could not read the Login Items record", &e)),
        };
        let mut bytes = Vec::new();
        file.take(MAX_BYTES + 1)
            .read_to_end(&mut bytes)
            .map_err(|e| failed("could not read the Login Items record", &e))?;
        if bytes.len() as u64 > MAX_BYTES {
            return Err("the Login Items record is too large".into());
        }
        let document: Document = serde_json::from_slice(&bytes)
            .map_err(|e| format!("the Login Items record is malformed: {e}"))?;
        if document.version != VERSION {
            return Err(format!(
                "the Login Items record has version {}, not {VERSION}",
                document.version
            ));
        }
        Ok(document)
    }

    /// Replaces the file through a synced temporary file and a rename.
    fn save(&self, document: &Document) -> Result<(), String> {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let path = self.dir.join(FILE_NAME);
        let temp = self.dir.join(format!(
            ".{FILE_NAME}.{}.{}.tmp",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let bytes = serde_json::to_vec_pretty(document)
            .map_err(|e| format!("could not encode the Login Items record: {e}"))?;
        let written = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(FILE_MODE)
            .custom_flags(libc::O_CLOEXEC)
            .open(&temp)
            .and_then(|mut file| {
                file.write_all(&bytes)?;
                file.sync_all()
            })
            .and_then(|()| fs::rename(&temp, &path));
        if written.is_err() {
            // Made above with `create_new`: this call's own file.
            let _ = fs::remove_file(&temp);
        }
        written.map_err(|e| failed("could not save the Login Items record", &e))
    }
}

fn failed(what: &str, error: &io::Error) -> String {
    format!("{what}: {error}")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn record(id: &str) -> TurnedOff {
        TurnedOff {
            id: id.into(),
            kind: ItemKind::OpenAtLogin,
            label: None,
            app_path: Some("/Applications/A.app".into()),
            name: None,
            turned_off_at: 1,
        }
    }

    #[test]
    fn put_replaces_and_remove_drops() {
        let dir = tempfile::tempdir().unwrap();
        let store = RecordStore::at(dir.path().join("s"));
        assert!(store.read().unwrap().is_empty());
        store.put(record("a")).unwrap();
        store.put(record("b")).unwrap();
        store.put(record("a")).unwrap();
        assert_eq!(store.read().unwrap().len(), 2);
        store.remove("a").unwrap();
        let left = store.read().unwrap();
        assert_eq!(left.len(), 1);
        assert_eq!(left[0].id, "b");
    }

    #[test]
    fn a_malformed_record_is_an_error_and_is_not_overwritten() {
        let dir = tempfile::tempdir().unwrap();
        let store = RecordStore::at(dir.path().join("s"));
        fs::create_dir_all(dir.path().join("s")).unwrap();
        fs::write(dir.path().join("s").join(FILE_NAME), b"{nope").unwrap();
        assert!(store.read().is_err());
        assert!(store.put(record("a")).is_err());
        assert_eq!(
            fs::read(dir.path().join("s").join(FILE_NAME)).unwrap(),
            b"{nope"
        );
    }
}
