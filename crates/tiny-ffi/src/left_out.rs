//! "Folders to leave alone": the session holds the list, so no scan, a
//! scheduled one included, can be started without it. Smart Clean, Large
//! Files and Duplicates list nothing in those folders.

use std::path::{Path, PathBuf};
use std::sync::PoisonError;

use tiny_core::clean::left_out::LeftOutFolders;

use crate::{FfiError, TinySession};

#[uniffi::export]
impl TinySession {
    /// Sets the folders every later Smart Clean, Projects, Browsers, Large
    /// Files and Duplicates scan leaves alone, and drops what those scans had listed and
    /// previewed, so nothing found under the old list can still be moved
    /// (Undo stays). A path that is not absolute is `InvalidInput`, and
    /// `Busy` while a scan or a write runs; the list is then unchanged.
    pub fn set_left_out_folders(&self, folders: Vec<String>) -> Result<(), FfiError> {
        let folders: Vec<PathBuf> = folders.into_iter().map(PathBuf::from).collect();
        if folders
            .iter()
            .any(|folder| !folder.is_absolute() || folder == Path::new("/"))
        {
            return Err(FfiError::InvalidInput {
                detail: "a folder to leave alone is an absolute path below the root".into(),
            });
        }
        let _write = self.begin()?;
        let mut held = self.left_out.lock().unwrap_or_else(PoisonError::into_inner);
        if *held == folders {
            return Ok(());
        }
        *held = folders;
        drop(held);
        self.forget_clean_results();
        self.forget_large_files_results();
        self.forget_duplicates_results();
        self.forget_browsers_scan();
        self.forget_worktrees();
        Ok(())
    }
}

impl TinySession {
    /// The list as a scan starting now reads it.
    pub(crate) fn left_out_folders(&self) -> LeftOutFolders {
        let held = self.left_out.lock().unwrap_or_else(PoisonError::into_inner);
        LeftOutFolders::new(&held)
    }
}

#[cfg(test)]
mod tests;
