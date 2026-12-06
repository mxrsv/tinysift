//! Open at Login apps: the session login items list behind a trait, so a
//! macOS without the deprecated `LSSharedFileList` only loses that
//! section's switches, and tests never touch the real list.

use std::path::{Path, PathBuf};

/// One app in the list. `path` is `None` when macOS could not resolve it
/// (the app is gone); `name` is then all there is.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ListedApp {
    pub path: Option<PathBuf>,
    pub name: Option<String>,
}

/// Which entry an action means: by path, or by name when it has none.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ListKey {
    Path(PathBuf),
    Name(String),
}

impl ListKey {
    pub fn matches(&self, app: &ListedApp) -> bool {
        match self {
            ListKey::Path(path) => app.path.as_deref() == Some(path.as_path()),
            ListKey::Name(name) => app.path.is_none() && app.name.as_deref() == Some(name),
        }
    }
}

/// The session's Open at Login list. An `Err` is the reason it could not
/// be used.
pub trait LoginItemsList: Send + Sync {
    fn apps(&self) -> Result<Vec<ListedApp>, String>;
    /// Removes the entries `key` names; `Ok(0)` when none matched.
    fn remove(&self, key: &ListKey) -> Result<usize, String>;
    /// Adds `app` at the end of the list.
    fn add(&self, app: &Path) -> Result<(), String>;
}

/// The real list through `LSSharedFileList`, opened afresh per call.
#[derive(Debug, Default, Clone, Copy)]
pub struct SessionList;

#[cfg(target_os = "macos")]
impl LoginItemsList for SessionList {
    fn apps(&self) -> Result<Vec<ListedApp>, String> {
        let list = super::cf::SessionLoginItems::open()?;
        Ok(list
            .entries()?
            .into_iter()
            .map(|entry| ListedApp {
                path: entry.path,
                name: entry.name,
            })
            .collect())
    }

    fn remove(&self, key: &ListKey) -> Result<usize, String> {
        let list = super::cf::SessionLoginItems::open()?;
        list.remove(&|entry| {
            key.matches(&ListedApp {
                path: entry.path.clone(),
                name: entry.name.clone(),
            })
        })
    }

    fn add(&self, app: &Path) -> Result<(), String> {
        super::cf::SessionLoginItems::open()?.insert(app)
    }
}

#[cfg(not(target_os = "macos"))]
impl LoginItemsList for SessionList {
    fn apps(&self) -> Result<Vec<ListedApp>, String> {
        Err("the login items list exists on macOS only".into())
    }
    fn remove(&self, _key: &ListKey) -> Result<usize, String> {
        Err("the login items list exists on macOS only".into())
    }
    fn add(&self, _app: &Path) -> Result<(), String> {
        Err("the login items list exists on macOS only".into())
    }
}

/// A list kept in memory, for tests and for callers that must not touch
/// the real one. `None` behaves like a macOS without the API.
#[derive(Debug, Default)]
pub struct MemoryList {
    pub apps: std::sync::Mutex<Option<Vec<ListedApp>>>,
    /// When set, `remove` and `add` fail with this reason.
    pub fail_writes: std::sync::Mutex<Option<String>>,
}

impl MemoryList {
    pub fn with(paths: &[&Path]) -> Self {
        let apps = paths
            .iter()
            .map(|path| ListedApp {
                path: Some(path.to_path_buf()),
                name: path.file_stem().map(|s| s.to_string_lossy().into_owned()),
            })
            .collect();
        Self {
            apps: std::sync::Mutex::new(Some(apps)),
            fail_writes: std::sync::Mutex::new(None),
        }
    }

    pub fn unavailable() -> Self {
        Self::default()
    }
}

impl LoginItemsList for MemoryList {
    fn apps(&self) -> Result<Vec<ListedApp>, String> {
        self.apps
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .clone()
            .ok_or_else(|| "no login items list".into())
    }

    fn remove(&self, key: &ListKey) -> Result<usize, String> {
        if let Some(reason) = self.fail_writes.lock().unwrap().clone() {
            return Err(reason);
        }
        let mut apps = self.apps.lock().unwrap();
        let apps = apps.as_mut().ok_or("no login items list")?;
        let before = apps.len();
        apps.retain(|app| !key.matches(app));
        Ok(before - apps.len())
    }

    fn add(&self, app: &Path) -> Result<(), String> {
        if let Some(reason) = self.fail_writes.lock().unwrap().clone() {
            return Err(reason);
        }
        let mut apps = self.apps.lock().unwrap();
        apps.as_mut().ok_or("no login items list")?.push(ListedApp {
            path: Some(app.to_path_buf()),
            name: app.file_stem().map(|s| s.to_string_lossy().into_owned()),
        });
        Ok(())
    }
}
