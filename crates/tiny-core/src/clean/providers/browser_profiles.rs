//! `browser-profiles`: the Chromium cache folders `browser-caches` does not
//! offer, in every profile of Chrome, Brave, Edge, Arc and Vivaldi and at
//! each browser's data root: the Dawn and shader caches (`CHROMIUM_CACHES`
//! less `browser-caches`' own `Code Cache` and `GPUCache`) and, at the root,
//! `Crashpad/completed`. The same allow-list as `electron-app-caches`, so
//! never a cookie, history, login or storage folder. Gated on the browser:
//! its process names, and its `SingletonLock`, at scan and before removal.

use std::path::{Path, PathBuf};

use super::browser_caches::{browser_of, gate_apps, offer, real_folder, ProfileFolder};
use super::electron_app_caches::{
    singleton_lock, singleton_lock_in_use, Lock, CHROMIUM_CACHES, CRASHPAD_COMPLETED,
};
use super::{home, CleanProvider};
use crate::browsers::{discover, BrowserFamily, BrowserKind};
use crate::clean::open_files::Running;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, RiskLevel};
use crate::error::Result;

pub(crate) const ID: &str = "browser-profiles";
const LABEL: &str = "Browser GPU and shader caches";

/// The browsers this category reads.
const BROWSERS: &[BrowserKind] = &[
    BrowserKind::Chrome,
    BrowserKind::Brave,
    BrowserKind::Edge,
    BrowserKind::Arc,
    BrowserKind::Vivaldi,
];

/// What `browser-caches` already offers inside a profile's data folder.
const BROWSER_CACHES_OWN: &[&str] = &["Code Cache", "GPUCache"];

/// The allow-listed names this category offers inside a profile.
fn profile_names() -> impl Iterator<Item = &'static str> {
    CHROMIUM_CACHES
        .iter()
        .copied()
        .filter(|name| !BROWSER_CACHES_OWN.contains(name))
}

/// The allow-listed names this category offers at a data root.
fn root_names() -> impl Iterator<Item = &'static str> {
    CHROMIUM_CACHES.iter().copied().chain([CRASHPAD_COMPLETED])
}

/// Every folder of `home` this category may offer, its browser running
/// or not, with the browser's data root.
fn folders(home: &Path) -> Vec<(ProfileFolder, PathBuf)> {
    let mut out = Vec::new();
    for browser in discover(home) {
        if browser.issue.is_some()
            || browser.family != BrowserFamily::Chromium
            || !BROWSERS.contains(&browser.kind)
        {
            continue;
        }
        let root = browser.data_root.clone();
        let mut push = |path: Option<PathBuf>, id: &str, name: &str| {
            if let Some(path) = path {
                if !out
                    .iter()
                    .any(|(f, _): &(ProfileFolder, PathBuf)| f.path == path)
                {
                    out.push((
                        ProfileFolder {
                            path,
                            kind: browser.kind,
                            profile_id: id.to_string(),
                            profile_name: name.to_string(),
                        },
                        root.clone(),
                    ));
                }
            }
        };
        for profile in &browser.profiles {
            for name in profile_names() {
                push(
                    real_folder(&profile.data_dir, name),
                    &profile.id,
                    &profile.name,
                );
            }
        }
        for name in root_names() {
            push(real_folder(&root, name), "", browser.kind.display_name());
        }
    }
    out
}

pub struct BrowserProfiles;

impl BrowserProfiles {
    fn discover_in(&self, ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
        let mut offered = Vec::new();
        for (folder, root) in folders(home) {
            if let Some(why) = singleton_lock_in_use(&root) {
                ctx.note_refused(&folder.path, why);
                continue;
            }
            offered.push(folder);
        }
        offer(ctx, offered, ID, LABEL)
            .into_iter()
            .filter(|item| item.size > 0)
            .collect()
    }

    fn check_in(&self, home: &Path, path: &Path) -> std::result::Result<(), String> {
        let (_, root) = folders(home)
            .into_iter()
            .find(|(folder, _)| folder.path == path)
            .ok_or("not a browser cache folder")?;
        match singleton_lock_in_use(&root) {
            Some(why) => Err(why),
            None => Ok(()),
        }
    }
}

/// Whether the browser of the data folder `path` goes back to runs, by the lock
/// in that folder: it runs under its own name, which `item_apps` asks about,
/// or under another.
fn blocks_put_back(home: &Path, path: &Path) -> Running {
    let Some(kind) = browser_of(home, path) else {
        return Running::CannotTell("not a browser cache folder".into());
    };
    let above = path.ancestors().skip(1);
    match above
        .take_while(|dir| *dir != home)
        .find_map(singleton_lock)
    {
        None => Running::Nobody,
        Some(Lock::Pid(_)) => Running::By(kind.app_names()[0].into()),
        Some(Lock::Other(why)) => Running::CannotTell(why),
    }
}

impl CleanProvider for BrowserProfiles {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "GPU and shader caches in Chrome, Brave, Edge, Arc and Vivaldi profiles (never cookies, logins, history or storage), which the browser rebuilds".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn item_apps(&self, path: &Path) -> Vec<String> {
        gate_apps(path)
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home()
            .map(|h| self.discover_in(ctx, &h))
            .unwrap_or_default())
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        self.check_in(&home, path)
    }
    fn blocks_put_back(&self, path: &Path) -> Running {
        home().map_or_else(
            || Running::CannotTell("HOME is not set".into()),
            |home| blocks_put_back(&home, path),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::process::test_support::MockChecker;
    use crate::clean::providers::browser_caches::cache_folders;
    use crate::clean::types::Evidence;
    use std::fs;
    use std::os::unix::fs::symlink;

    const CHROME: &str = "Library/Application Support/Google/Chrome";
    const EDGE: &str = "Library/Application Support/Microsoft Edge";
    const OPERA: &str = "Library/Application Support/com.operasoftware.Opera";

    /// What a profile or data root keeps that is not cache: never offered,
    /// whole or inside an offered folder.
    const STATE: &[&str] = &[
        "Cookies",
        "Login Data",
        "Preferences",
        "Secure Preferences",
        "History",
        "Bookmarks",
        "Web Data",
        "Extensions/abc/1.0/manifest.json",
        "Local Storage/leveldb/000003.log",
        "IndexedDB/https_x_0.indexeddb.leveldb/LOG",
        "Session Storage/LOG",
        "Network/Cookies",
        "Service Worker/ScriptCache/a",
        "Service Worker/CacheStorage/0a/index",
        "Crashpad/pending/x.dmp",
        "Local State",
    ];
    const FORBIDDEN: &[&str] = &[
        "cookies",
        "login data",
        "preferences",
        "history",
        "bookmarks",
        "web data",
        "extensions",
        "local storage",
        "indexeddb",
        "session storage",
        "service worker",
        "local state",
        "network",
        "pending",
    ];

    fn file(path: &Path) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, vec![1u8; 2048]).unwrap();
    }

    fn browser(home: &Path, data: &str, profiles: &[&str]) -> PathBuf {
        let root = home.join(data);
        let cache: Vec<String> = profiles
            .iter()
            .map(|id| format!("\"{id}\": {{\"name\": \"{id} name\"}}"))
            .collect();
        file(&root.join("Local State"));
        fs::write(
            root.join("Local State"),
            format!(
                "{{\"profile\": {{\"info_cache\": {{{}}}}}}}",
                cache.join(", ")
            ),
        )
        .unwrap();
        for name in [
            "GrShaderCache/data_1",
            "GraphiteDawnCache/data_0",
            "Crashpad/completed/a.dmp",
        ] {
            file(&root.join(name));
        }
        for profile in profiles {
            let dir = root.join(profile);
            for name in STATE.iter().chain(&[
                "GPUCache/data_0",
                "Code Cache/js/index",
                "DawnWebGPUCache/data_0",
                "DawnGraphiteCache/data_0",
                "Cache/Cache_Data/f_1",
            ]) {
                file(&dir.join(name));
            }
        }
        root
    }

    fn names(items: &[CleanItem], home: &Path) -> Vec<String> {
        let mut names: Vec<String> = items
            .iter()
            .map(|i| i.path.strip_prefix(home).unwrap().display().to_string())
            .collect();
        names.sort();
        names
    }

    #[test]
    fn offers_the_allow_list_in_each_profile_and_at_the_root_and_nothing_else() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        browser(h, CHROME, &["Default", "Profile 1"]);
        browser(h, OPERA, &["Default"]);
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        let items = BrowserProfiles.discover_in(&ctx, h);
        let expected = [
            "Default/DawnGraphiteCache",
            "Default/DawnWebGPUCache",
            "Profile 1/DawnGraphiteCache",
            "Profile 1/DawnWebGPUCache",
            "Crashpad/completed",
            "GrShaderCache",
            "GraphiteDawnCache",
        ];
        let mut expected: Vec<String> = expected.iter().map(|e| format!("{CHROME}/{e}")).collect();
        expected.sort();
        assert_eq!(names(&items, h), expected, "Opera is not read");
        let profile = items
            .iter()
            .find(|i| i.path.ends_with("Profile 1/DawnWebGPUCache"))
            .unwrap();
        assert!(
            matches!(&profile.evidence[..], [Evidence::BrowserProfile { profile_id, .. }] if profile_id == "Profile 1")
        );
        // The invariant: no state at or under an offered path.
        for item in &items {
            for part in item.path.strip_prefix(h).unwrap().components() {
                let part = part.as_os_str().to_string_lossy().to_lowercase();
                assert!(!FORBIDDEN.contains(&part.as_str()), "{:?}", item.path);
            }
            for state in STATE {
                for profile in ["Default", "Profile 1", ""] {
                    let kept = h.join(CHROME).join(profile).join(state);
                    assert!(
                        !kept.starts_with(&item.path),
                        "{kept:?} under {:?}",
                        item.path
                    );
                }
            }
        }
        // No path is offered by `browser-caches` too.
        let cached = cache_folders(&ctx, h);
        assert!(!cached.is_empty());
        assert!(cached
            .iter()
            .all(|c| !items.iter().any(|i| i.path == c.path)));
        let theirs = ["Code Cache", "GPUCache", "Cache"];
        assert!(items
            .iter()
            .all(|i| !theirs.iter().any(|t| i.path.ends_with(t))));
    }

    #[test]
    fn a_running_or_locked_browser_is_left_out() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        browser(h, CHROME, &["Default"]);
        let edge = browser(h, EDGE, &["Default"]);
        let chrome = MockChecker::with_running(["Google Chrome"]);
        let ctx = ScanContext::new(None, &chrome);
        let items = BrowserProfiles.discover_in(&ctx, h);
        assert!(
            items.iter().all(|i| i.path.starts_with(&edge)),
            "Chrome runs"
        );
        assert!(!items.is_empty());
        // Edge's lock names this live process: it is open.
        let me = std::process::id();
        symlink(format!("Other.local-{me}"), edge.join("SingletonLock")).unwrap();
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        let items = BrowserProfiles.discover_in(&ctx, h);
        assert!(items.iter().all(|i| !i.path.starts_with(&edge)));
        assert!(BrowserProfiles
            .check_in(h, &edge.join("GrShaderCache"))
            .is_err());
        assert_eq!(
            BrowserProfiles.check_in(h, &h.join(CHROME).join("GrShaderCache")),
            Ok(())
        );
        assert!(BrowserProfiles
            .check_in(h, &h.join(CHROME).join("Default/Cookies"))
            .is_err());
    }

    /// The cache itself is in the Trash: only the browser's lock is asked.
    #[test]
    fn an_open_browser_keeps_its_caches_in_the_trash() {
        let home = tempfile::tempdir().unwrap();
        let edge = home.path().join(EDGE);
        fs::create_dir_all(edge.join("Default")).unwrap();
        let caches = [edge.join("GrShaderCache"), edge.join("Default/DawnCache")];
        for cache in &caches {
            assert_eq!(blocks_put_back(home.path(), cache), Running::Nobody);
        }
        symlink("Other.local-1", edge.join("SingletonLock")).unwrap();
        for cache in &caches {
            let answer = blocks_put_back(home.path(), cache);
            assert!(matches!(answer, Running::CannotTell(_)), "{answer:?}");
        }
        let chrome = home.path().join(CHROME).join("GrShaderCache");
        assert_eq!(blocks_put_back(home.path(), &chrome), Running::Nobody);
    }
}
