//! "Search for projects in": what a scan does with each folder the person
//! added (`FfiCleanOptions::project_folders`), so the app can say why one is
//! skipped. Every scan checks the folders again by the same rules.

use std::path::PathBuf;

use tiny_core::clean::providers::project_roots::{judge_added_folders, AddedFolder};

use crate::TinySession;

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiProjectFolder {
    Searched,
    /// It lies in a folder every scan looks in already.
    AlreadySearched,
    /// Nothing is there now, or it cannot be read.
    Missing,
    /// Not below the home folder, or on another volume.
    OutsideHome,
    /// It is a link, or is reached through one.
    Linked,
    /// It is hidden, or holds what apps or tools installed.
    Installed,
    /// A cloud app's folder.
    Cloud,
}

impl From<AddedFolder> for FfiProjectFolder {
    fn from(folder: AddedFolder) -> Self {
        match folder {
            AddedFolder::Searched => Self::Searched,
            AddedFolder::AlreadySearched => Self::AlreadySearched,
            AddedFolder::Missing => Self::Missing,
            AddedFolder::OutsideHome => Self::OutsideHome,
            AddedFolder::Linked => Self::Linked,
            AddedFolder::Installed => Self::Installed,
            AddedFolder::Cloud => Self::Cloud,
        }
    }
}

#[uniffi::export]
impl TinySession {
    /// What the next scan does with each of `folders`, in their order; an
    /// earlier one counts as looked in for a later one. Read-only, ungated.
    pub fn check_project_folders(&self, folders: Vec<String>) -> Vec<FfiProjectFolder> {
        let folders: Vec<PathBuf> = folders.into_iter().map(PathBuf::from).collect();
        judge_added_folders(&folders)
            .into_iter()
            .map(Into::into)
            .collect()
    }
}
