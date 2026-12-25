//! `electron-app-caches`: the cache folders a Chromium-based app (Electron,
//! CEF) keeps directly in its `~/Library/Application Support/<App>/`, by name
//! only: GPU, shader and V8 code caches, finished crash
//! reports, and the HTTP cache (`Cache`, `CachedData`) only beside one of the
//! GPU or code caches, which proves the folder is Chromium's. Never
//! `globalStorage`, `Local Storage`, `IndexedDB`, cookies, history or a login
//! store: nothing outside `CHROMIUM_CACHES`, `CRASHPAD_COMPLETED` and
//! `HTTP_CACHES` is ever offered.
//!
//! An app is left alone while it runs (D4): its `SingletonLock` link
//! (`<host>-<pid>`) names a live process, another Mac, or cannot be read; a
//! process holds a file in its folder (`OpenFiles::holder_inside`); or a
//! process has the folder's name. All three are asked at scan and again
//! right before the removal. Browsers' data folders are `browser-caches`'
//! and `browser-profiles'`, and the paths `chat-caches`, `vscode` and
//! `streaming-caches` list are theirs, so no path is listed twice.

use std::path::{Path, PathBuf};
use std::sync::Arc;

use super::{execute_per_item, fully_read_item, home, pid_alive, CleanProvider};
use crate::browsers::BrowserKind;
use crate::clean::fs_safe::{is_dir_safe, list_children};
use crate::clean::open_files::{OpenFiles, ProcessOpenFiles};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};
use crate::error::Result;

pub(crate) const ID: &str = "electron-app-caches";
const LABEL: &str = "App caches (Electron)";
const APP_SUPPORT: &str = "Library/Application Support";
const SINGLETON_LOCK: &str = "SingletonLock";

/// Chromium's GPU, shader and code caches and its finished crash reports.
/// Any one of them proves a folder is Chromium's (`Crashpad/completed`
/// excepted, since other apps use Crashpad too).
pub(crate) const CHROMIUM_CACHES: &[&str] = &[
    "Code Cache",
    "GPUCache",
    "DawnCache",
    "GrShaderCache",
    "GraphiteDawnCache",
    "DawnGraphiteCache",
    "DawnWebGPUCache",
];
pub(crate) const CRASHPAD_COMPLETED: &str = "Crashpad/completed";
/// The HTTP caches, offered only beside one of `CHROMIUM_CACHES`.
pub(crate) const HTTP_CACHES: &[&str] = &["Cache", "CachedData"];

pub struct ElectronAppCaches {
    open_files: Arc<dyn OpenFiles + Send + Sync>,
}

impl ElectronAppCaches {
    pub fn new() -> Self {
        Self::with_open_files(Arc::new(ProcessOpenFiles::new()))
    }

    pub fn with_open_files(open_files: Arc<dyn OpenFiles + Send + Sync>) -> Self {
        Self { open_files }
    }

    /// Why `app` must be left alone now, or `None` when it is not running.
    fn in_use(&self, app: &Path) -> Option<String> {
        if let Some(why) = singleton_lock_in_use(app) {
            return Some(why);
        }
        self.open_files
            .holder_inside(app)
            .map(|process| format!("a running process uses it ({process})"))
    }

    fn discover_in(&self, ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
        let root = home.join(APP_SUPPORT);
        let mut items = Vec::new();
        for app in list_children(&root, ctx) {
            if !is_dir_safe(&app) || is_excluded_app(home, &app) || ctx.is_cancelled() {
                continue;
            }
            let caches = offered_caches(home, &app);
            if caches.is_empty() {
                continue;
            }
            if let Some(name) = app_name(&app).filter(|name| ctx.known_running(name)) {
                for cache in &caches {
                    ctx.note_held(cache, name);
                }
                continue;
            }
            if let Some(why) = self.in_use(&app) {
                ctx.note_refused(&app, why);
                continue;
            }
            // An empty folder is not worth a row.
            for cache in caches {
                let listed = fully_read_item(ctx, &cache, ID, LABEL, RiskLevel::Review);
                items.extend(listed.into_iter().filter(|item| item.size > 0));
            }
        }
        items
    }

    fn check_in(&self, home: &Path, path: &Path) -> std::result::Result<(), String> {
        let app = app_of(home, path).ok_or("not an app cache folder")?;
        if !offered_caches(home, &app).iter().any(|c| c == path) {
            return Err("not an app cache folder".into());
        }
        match self.in_use(&app) {
            Some(why) => Err(why),
            None => Ok(()),
        }
    }
}

impl Default for ElectronAppCaches {
    fn default() -> Self {
        Self::new()
    }
}

impl CleanProvider for ElectronAppCaches {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "GPU, code and HTTP caches of Electron apps in Application Support, which the app rebuilds; never while it runs".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home()
            .map(|h| self.discover_in(ctx, &h))
            .unwrap_or_default())
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, ID)
    }
    fn item_apps(&self, path: &Path) -> Vec<String> {
        home()
            .and_then(|h| app_of(&h, path))
            .and_then(|app| app_name(&app).map(str::to_string))
            .into_iter()
            .collect()
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        self.check_in(&home, path)
    }
}

fn app_name(app: &Path) -> Option<&str> {
    app.file_name()?.to_str()
}

/// The app folder (`Application Support/<App>`) an offered `path` lies in.
fn app_of(home: &Path, path: &Path) -> Option<PathBuf> {
    let root = home.join(APP_SUPPORT);
    let first = path.strip_prefix(&root).ok()?.components().next()?;
    Some(root.join(first.as_os_str()))
}

/// The allow-listed folders of `app` that exist as real folders, without
/// the paths another category lists.
fn offered_caches(home: &Path, app: &Path) -> Vec<PathBuf> {
    let real = |name: &str| {
        let path = app.join(name);
        // Every component below `app` must be a real folder.
        let mut at = app.to_path_buf();
        Path::new(name)
            .components()
            .all(|c| {
                at.push(c);
                is_dir_safe(&at)
            })
            .then_some(path)
    };
    let chromium: Vec<PathBuf> = CHROMIUM_CACHES.iter().filter_map(|n| real(n)).collect();
    let mut out = chromium.clone();
    out.extend(real(CRASHPAD_COMPLETED));
    if !chromium.is_empty() {
        out.extend(HTTP_CACHES.iter().filter_map(|n| real(n)));
    }
    let listed = listed_elsewhere(home);
    out.retain(|path| !listed.iter().any(|l| l == path));
    out
}

/// Paths `chat-caches`, `vscode` and `streaming-caches` list.
fn listed_elsewhere(home: &Path) -> Vec<PathBuf> {
    super::chat_caches::CHAT_PATHS
        .iter()
        .map(|(rel, _)| *rel)
        .chain(
            super::streaming_caches::STREAMING_PATHS
                .iter()
                .map(|(rel, _)| *rel),
        )
        .map(|rel| home.join(rel))
        .chain(
            super::vscode::VSCODE_SUBDIRS
                .iter()
                .map(|rel| home.join(rel)),
        )
        .collect()
}

/// A browser's own data folder: `browser-caches` and `browser-profiles`
/// list its caches, profile by profile.
fn is_excluded_app(home: &Path, app: &Path) -> bool {
    BrowserKind::ALL.iter().any(|kind| {
        let root = home.join(kind.data_root());
        root.starts_with(app) || app.starts_with(&root)
    })
}

/// Why a Chromium `SingletonLock` in `dir` says its app runs: the link names
/// a live process on this Mac, another Mac, or cannot be read. `None` when
/// there is no lock or its process ended.
pub(crate) fn singleton_lock_in_use(dir: &Path) -> Option<String> {
    let lock = dir.join(SINGLETON_LOCK);
    let meta = match std::fs::symlink_metadata(&lock) {
        Ok(meta) => meta,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return None,
        Err(e) => return Some(format!("its SingletonLock could not be read ({e})")),
    };
    let unreadable = || Some("its SingletonLock could not be read".to_string());
    if !meta.file_type().is_symlink() {
        return unreadable();
    }
    let Ok(target) = std::fs::read_link(&lock) else {
        return unreadable();
    };
    let Some((host, pid)) = target.to_str().and_then(|t| t.rsplit_once('-')) else {
        return unreadable();
    };
    let Ok(pid) = pid.parse::<i32>() else {
        return unreadable();
    };
    if this_host().as_deref() != Some(host) {
        return Some(format!("it is open on {host}"));
    }
    pid_alive(pid).then(|| format!("it is running (pid {pid})"))
}

/// This Mac's host name, as Chromium writes it into `SingletonLock`.
fn this_host() -> Option<String> {
    let mut buf = [0u8; 256];
    // SAFETY: the buffer outlives the call and its length is passed.
    if unsafe { libc::gethostname(buf.as_mut_ptr().cast(), buf.len()) } != 0 {
        return None;
    }
    let end = buf.iter().position(|&b| b == 0)?;
    String::from_utf8(buf[..end].to_vec()).ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::open_files::HeldPaths;
    use crate::clean::process::test_support::MockChecker;
    use std::fs;
    use std::os::unix::fs::symlink;

    fn provider(held: HeldPaths) -> ElectronAppCaches {
        ElectronAppCaches::with_open_files(Arc::new(held))
    }

    /// `Application Support/<app>` with `dirs` (each holding a file).
    fn app(home: &Path, name: &str, dirs: &[&str]) -> PathBuf {
        let app = home.join(APP_SUPPORT).join(name);
        for dir in dirs {
            fs::create_dir_all(app.join(dir)).unwrap();
            fs::write(app.join(dir).join("data_0"), vec![1u8; 4096]).unwrap();
        }
        app
    }

    /// What Chromium keeps beside its caches: never offered.
    const STATE: &[&str] = &[
        "Local Storage/leveldb",
        "IndexedDB/https_app.example_0.indexeddb.leveldb",
        "Session Storage",
        "Service Worker/CacheStorage",
        "globalStorage",
        "Partitions/main/Cache",
        "blob_storage",
        "WebStorage",
        "Network",
        "Crashpad/pending",
        "logs",
    ];

    fn offered(items: &[CleanItem], app: &Path) -> Vec<String> {
        let mut names: Vec<String> = items
            .iter()
            .filter(|i| i.path.starts_with(app))
            .map(|i| i.path.strip_prefix(app).unwrap().display().to_string())
            .collect();
        names.sort();
        names
    }

    #[test]
    fn only_allow_listed_folders_are_offered() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let claude = app(
            h,
            "Claude",
            &[
                "Code Cache/js",
                "GPUCache",
                "DawnWebGPUCache",
                "Cache/Cache_Data",
                "Crashpad/completed",
            ],
        );
        app(h, "Claude", STATE);
        for file in ["Cookies", "Preferences", "Local State", "config.json"] {
            fs::write(claude.join(file), b"{}").unwrap();
        }
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        let items = provider(HeldPaths::default()).discover_in(&ctx, h);
        assert_eq!(
            offered(&items, &claude),
            [
                "Cache",
                "Code Cache",
                "Crashpad/completed",
                "DawnWebGPUCache",
                "GPUCache"
            ]
        );
        assert!(items
            .iter()
            .all(|i| i.risk == RiskLevel::Review && i.size > 0));
        let p = provider(HeldPaths::default());
        assert_eq!(p.check_in(h, &claude.join("GPUCache")), Ok(()));
        for state in STATE {
            assert!(p.check_in(h, &claude.join(state)).is_err(), "{state}");
        }
    }

    /// `Cache` alone, or beside crash reports only, does not prove Chromium.
    #[test]
    fn an_http_cache_needs_a_chromium_cache_beside_it() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let notion = app(h, "Notion", &["Cache"]);
        let superset = app(h, "Superset", &["Cache", "Crashpad/completed"]);
        let empty = h.join(APP_SUPPORT).join("Empty/GPUCache");
        fs::create_dir_all(&empty).unwrap();
        let idle = MockChecker::none();
        let items = provider(HeldPaths::default()).discover_in(&ScanContext::new(None, &idle), h);
        assert!(offered(&items, &notion).is_empty());
        assert_eq!(offered(&items, &superset), ["Crashpad/completed"]);
        assert!(!items.iter().any(|i| i.path == empty), "an empty folder");
    }

    #[test]
    fn a_running_app_is_left_out_by_its_lock_its_open_files_or_its_name() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let locked = app(h, "Grok Bot", &["GPUCache"]);
        let me = std::process::id();
        let host = this_host().unwrap();
        symlink(format!("{host}-{me}"), locked.join(SINGLETON_LOCK)).unwrap();
        let stale = app(h, "Electron", &["GPUCache"]);
        symlink(format!("{host}-999999"), stale.join(SINGLETON_LOCK)).unwrap();
        let elsewhere = app(h, "Deck", &["GPUCache"]);
        symlink("Other-Mac.local-12", elsewhere.join(SINGLETON_LOCK)).unwrap();
        let held = app(h, "Cursor", &["GPUCache", "Local Storage/leveldb"]);
        let named = app(h, "Linear", &["GPUCache"]);
        let holding = HeldPaths::new([(
            held.join("Local Storage/leveldb/LOCK"),
            "Cursor Helper".to_string(),
        )]);
        let running = MockChecker::with_running(["Linear"]);
        let ctx = ScanContext::new(None, &running);
        let p = provider(holding);
        let items = p.discover_in(&ctx, h);
        let apps: Vec<_> = items.iter().map(|i| app_of(h, &i.path).unwrap()).collect();
        assert_eq!(
            apps,
            std::slice::from_ref(&stale),
            "only the app whose lock's process ended"
        );
        let findings = ctx.take_findings();
        let refused = findings.refused;
        assert!(refused[&locked].contains(&format!("pid {me}")));
        assert!(refused[&elsewhere].contains("Other-Mac.local"));
        assert!(refused[&held].contains("Cursor Helper"));
        assert!(!refused.contains_key(&named));
        assert_eq!(findings.held[&named.join("GPUCache")], "Linear");
        // The same answers right before the removal.
        assert!(p.check_in(h, &locked.join("GPUCache")).is_err());
        assert!(p.check_in(h, &held.join("GPUCache")).is_err());
        assert_eq!(p.check_in(h, &stale.join("GPUCache")), Ok(()));
        assert_eq!(
            p.item_apps(&stale.join("GPUCache")),
            Vec::<String>::new(),
            "HOME is not the fixture"
        );
    }

    #[test]
    fn paths_other_categories_list_and_browser_folders_are_left_out() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let slack = app(h, "Slack", &["Cache", "Code Cache", "GPUCache"]);
        let code = app(
            h,
            "Code",
            &["Cache", "CachedData", "Code Cache", "GPUCache"],
        );
        let chrome = app(h, "Google/Chrome", &["GrShaderCache", "Default/Code Cache"]);
        let vivaldi = app(h, "Vivaldi", &["GrShaderCache"]);
        let idle = MockChecker::none();
        let items = provider(HeldPaths::default()).discover_in(&ScanContext::new(None, &idle), h);
        assert_eq!(offered(&items, &slack), ["Code Cache", "GPUCache"]);
        assert_eq!(offered(&items, &code), ["Code Cache", "GPUCache"]);
        assert!(offered(&items, &chrome).is_empty());
        assert!(offered(&items, &vivaldi).is_empty());
    }

    /// macOS refuses another app's folder without Full Disk Access (Discord's,
    /// on the owner's Mac): such a folder is refused, not a partial read that
    /// fails the CLI's whole scan.
    #[test]
    fn a_cache_folder_that_cannot_be_read_is_refused_not_partly_read() {
        use std::os::unix::fs::PermissionsExt;
        if unsafe { libc::geteuid() } == 0 {
            return;
        }
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let discord = app(h, "discord", &["GPUCache", "Code Cache/js"]);
        let locked = discord.join("Code Cache/js");
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o000)).unwrap();
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        let items = provider(HeldPaths::default()).discover_in(&ctx, h);
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o755)).unwrap();
        assert_eq!(offered(&items, &discord), ["GPUCache"]);
        let findings = ctx.take_findings();
        assert!(findings.unreadable.is_empty(), "{:?}", findings.unreadable);
        assert!(findings.refused[&discord.join("Code Cache")].contains("could not be read"));
    }

    #[test]
    fn a_symlinked_cache_folder_is_not_offered() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let outside = h.join("outside");
        fs::create_dir_all(&outside).unwrap();
        let a = app(h, "App", &["Code Cache", "Crashpad"]);
        symlink(&outside, a.join("GPUCache")).unwrap();
        symlink(&outside, a.join("Crashpad/completed")).unwrap();
        let idle = MockChecker::none();
        let items = provider(HeldPaths::default()).discover_in(&ScanContext::new(None, &idle), h);
        assert_eq!(offered(&items, &a), ["Code Cache"]);
    }
}
