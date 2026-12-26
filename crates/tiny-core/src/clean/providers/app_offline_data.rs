//! `app-offline-data`: the `Service Worker/CacheStorage` of Chromium-based
//! apps (Notion, Lark), in the app's own data folder and its nested profiles.
//! Apart from `electron-app-caches` for the reason `browser-offline-data` is
//! apart from `browser-caches`: it can hold a page the user saved to read
//! offline. Review, never ticked ahead, and only to the Trash. Never the
//! sibling `ScriptCache` or `Database`.
//!
//! Slack's is `chat-caches`' and a browser's `browser-offline-data`'s.

use std::path::{Path, PathBuf};
use std::sync::Arc;

use super::browser_offline_data::CACHE_STORAGE;
use super::electron_app_caches::{
    check_app_folder, discover_app_folders, is_chromium, item_app, known_not_running,
    listed_elsewhere, real_below,
};
use super::{execute_per_item, home, web_profiles, CleanProvider};
use crate::clean::open_files::OpenFiles;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};
use crate::error::Result;
use crate::options::CleanOptions;

pub(crate) const ID: &str = "app-offline-data";
const LABEL: &str = "Offline app data";
const TRASH_ONLY: &str = "offline copies only move to the Trash";

pub struct AppOfflineData {
    open_files: Arc<dyn OpenFiles + Send + Sync>,
}

impl AppOfflineData {
    pub fn new(open_files: Arc<dyn OpenFiles + Send + Sync>) -> Self {
        Self { open_files }
    }

    fn discover_in(&self, ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
        discover_app_folders(self.open_files.as_ref(), ctx, home, ID, LABEL, &|app| {
            offline_copies(home, app)
        })
    }

    fn check_in(&self, home: &Path, path: &Path) -> std::result::Result<(), String> {
        check_app_folder(self.open_files.as_ref(), home, path, &|app| {
            offline_copies(home, app)
        })?;
        known_not_running(self.open_files.as_ref(), home, path)
    }
}

/// The offline copies in every profile of `app` that a Chromium cache beside
/// them proves to be one.
fn offline_copies(home: &Path, app: &Path) -> Vec<PathBuf> {
    if web_profiles::is_kept(app) {
        return Vec::new();
    }
    let listed = listed_elsewhere(home);
    std::iter::once(app.to_path_buf())
        .chain(web_profiles::nested(app))
        .filter(|profile| is_chromium(profile) && !web_profiles::is_browsers(profile))
        .filter_map(|profile| real_below(&profile, CACHE_STORAGE))
        .filter(|path| !listed.contains(path))
        .collect()
}

impl CleanProvider for AppOfflineData {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Offline copies web-based apps keep; the app downloads them again, but pages saved for offline use go with them".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn allowed_by(&self, opts: &CleanOptions) -> bool {
        opts.web_app_profiles
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home()
            .map(|h| self.discover_in(ctx, &h))
            .unwrap_or_default())
    }
    /// Only ever to the Trash, from the CLI too: it can hold a saved page.
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        if action == ExecAction::HardDelete {
            return super::refuse_every_item(items, action, ID, TRASH_ONLY);
        }
        execute_per_item(items, action, ID)
    }
    fn item_apps(&self, path: &Path) -> Vec<String> {
        item_app(path)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        self.check_in(&home, path)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::open_files::HeldPaths;
    use crate::clean::process::test_support::MockChecker;
    use std::fs;

    fn write(home: &Path, rel: &str) -> PathBuf {
        let dir = home.join("Library/Application Support").join(rel);
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("data"), vec![1u8; 4096]).unwrap();
        dir
    }

    fn paths(items: &[CleanItem]) -> Vec<PathBuf> {
        let mut paths: Vec<_> = items.iter().map(|i| i.path.clone()).collect();
        paths.sort();
        paths
    }

    /// `sift clean --hard` reaches `execute` too.
    #[test]
    fn a_permanent_deletion_is_refused_and_removes_nothing() {
        let home = tempfile::tempdir().unwrap();
        let copies = write(home.path(), "Notion/Service Worker/CacheStorage");
        let item = CleanItem {
            category_id: ID.into(),
            category_label: LABEL.into(),
            path: copies.clone(),
            size: 4096,
            risk: RiskLevel::Review,
            evidence: Vec::new(),
        };
        let report = AppOfflineData::new(Arc::new(HeldPaths::default()))
            .execute(&[item], ExecAction::HardDelete)
            .unwrap();
        assert!(report.removed_paths.is_empty());
        assert_eq!(report.failed, [(copies.clone(), TRASH_ONLY.to_string())]);
        assert!(copies.join("data").exists());
    }

    #[test]
    fn a_kept_app_an_unlisted_browser_and_an_unread_process_list_are_left_alone() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let kept = [
            "Bitwarden",
            "Authy Desktop",
            "Docker Desktop",
            "Box",
            "Exodus",
            "Min",
        ];
        for profile in kept.into_iter().chain(["Chromium/Default", "Notion"]) {
            write(h, &format!("{profile}/GPUCache"));
            write(h, &format!("{profile}/Service Worker/CacheStorage"));
        }
        let support = h.join("Library/Application Support");
        fs::write(support.join("Chromium/Default/History"), b"x").unwrap();
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        let notion = support.join("Notion/Service Worker/CacheStorage");
        let data = AppOfflineData::new(Arc::new(HeldPaths::default()));
        assert_eq!(
            paths(&data.discover_in(&ctx, h)),
            std::slice::from_ref(&notion)
        );
        assert_eq!(data.check_in(h, &notion), Ok(()));
        let blind = AppOfflineData::new(Arc::new(
            HeldPaths::default().with_executables_unread("no process list"),
        ));
        assert_eq!(blind.check_in(h, &notion), Err("no process list".into()));
    }

    #[test]
    fn only_the_offline_copies_of_a_proven_profile_are_offered() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        write(h, "Notion/Partitions/notion/Code Cache");
        let copies = write(h, "Notion/Partitions/notion/Service Worker/CacheStorage");
        for beside in [
            "Service Worker/ScriptCache",
            "Service Worker/Database",
            "IndexedDB",
            "Local Storage",
        ] {
            write(h, &format!("Notion/Partitions/notion/{beside}"));
        }
        // No Chromium cache beside it, and Slack's, which `chat-caches` lists.
        write(h, "Other/Service Worker/CacheStorage");
        write(h, "Slack/GPUCache");
        write(h, "Slack/Service Worker/CacheStorage");
        // A browser's.
        write(h, "Google/Chrome/Default/Code Cache");
        write(h, "Google/Chrome/Default/Service Worker/CacheStorage");
        let idle = MockChecker::none();
        let provider = AppOfflineData::new(Arc::new(HeldPaths::default()));
        let items = provider.discover_in(&ScanContext::new(None, &idle), h);
        assert_eq!(paths(&items), std::slice::from_ref(&copies));
        assert_eq!(provider.check_in(h, &copies), Ok(()));
        let scripts = copies.with_file_name("ScriptCache");
        assert!(provider.check_in(h, &scripts).is_err());
    }

    /// Lark's process is `Lark` and its folder `LarkShell`.
    #[test]
    fn an_open_app_not_named_as_its_folder_is_held_with_its_name() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let cache = write(h, "LarkShell/GPUCache");
        let copies = write(h, "LarkShell/Service Worker/CacheStorage");
        let open = HeldPaths::new([(cache.join("data"), "Lark Helper (Renderer)".to_string())]);
        let running = MockChecker::with_running(["Lark"]);
        let ctx = ScanContext::new(None, &running);
        let provider = AppOfflineData::new(Arc::new(open));
        assert!(provider.discover_in(&ctx, h).is_empty());
        let findings = ctx.take_findings();
        assert_eq!(findings.held[&copies], "Lark");
        assert!(findings.refused.is_empty());
        assert!(provider.check_in(h, &copies).is_err());
    }

    #[test]
    fn a_running_apps_copies_are_held_and_refused_right_before_removal() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        write(h, "Notion/GPUCache");
        let copies = write(h, "Notion/Service Worker/CacheStorage");
        let running = MockChecker::with_running(["Notion"]);
        let ctx = ScanContext::new(None, &running);
        let provider = AppOfflineData::new(Arc::new(HeldPaths::default()));
        assert!(provider.discover_in(&ctx, h).is_empty());
        assert_eq!(ctx.take_findings().held[&copies], "Notion");
        let open = HeldPaths::new([(copies.join("data"), "Notion Helper".to_string())]);
        let provider = AppOfflineData::new(Arc::new(open));
        assert!(provider.check_in(h, &copies).is_err());
    }
}
