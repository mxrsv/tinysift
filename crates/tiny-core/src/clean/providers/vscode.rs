use std::path::{Path, PathBuf};

use super::home;

use crate::error::Result;

use super::{execute_per_item, root_as_item, CleanProvider};
use crate::clean::fs_safe::is_dir_safe;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};

const ID: &str = "vscode";
const LABEL: &str = "VS Code caches";
/// Process name of the running editor (`pgrep -x`), not the bundle name.
const APP: &str = "Code";

pub(super) const VSCODE_SUBDIRS: &[&str] = &[
    "Library/Application Support/Code/Cache",
    "Library/Application Support/Code/CachedData",
    "Library/Application Support/Code/logs",
];

pub struct VsCode;

/// The folders that exist now, links left out: a size is read through none.
fn cache_folders(home: &Path) -> Vec<PathBuf> {
    VSCODE_SUBDIRS
        .iter()
        .map(|sub| home.join(sub))
        .filter(|path| is_dir_safe(path))
        .collect()
}

impl CleanProvider for VsCode {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "VS Code caches and logs the editor rebuilds".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn requires_app_quit(&self) -> Option<&'static str> {
        Some(APP)
    }
    fn folders_while_open(&self) -> Vec<PathBuf> {
        home().map(|h| cache_folders(&h)).unwrap_or_default()
    }
    fn available(&self) -> bool {
        let h = match home() {
            Some(h) => h,
            None => return false,
        };
        VSCODE_SUBDIRS.iter().any(|s| h.join(s).exists())
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let h = match home() {
            Some(h) => h,
            None => return Ok(Vec::new()),
        };
        let mut items = Vec::new();
        for sub in VSCODE_SUBDIRS {
            items.extend(root_as_item(
                ctx,
                &h.join(sub),
                ID,
                LABEL,
                RiskLevel::Review,
            ));
        }
        Ok(items)
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, ID)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::providers::known_category_ids;

    #[test]
    fn vscode_id_in_known_categories() {
        assert!(known_category_ids().contains(&ID));
    }

    #[test]
    fn vscode_gates_the_running_editor() {
        assert_eq!(VsCode.requires_app_quit(), Some("Code"));
    }

    #[test]
    fn the_folders_an_open_editor_holds_are_the_ones_a_scan_offers() {
        let home = tempfile::tempdir().unwrap();
        let support = home.path().join("Library/Application Support/Code");
        std::fs::create_dir_all(support.join("CachedData")).unwrap();
        std::fs::create_dir_all(support.join("User")).unwrap();
        std::os::unix::fs::symlink(support.join("User"), support.join("logs")).unwrap();
        assert_eq!(cache_folders(home.path()), [support.join("CachedData")]);
    }
}
