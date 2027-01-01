//! `electron-app-caches`: the cache folders a Chromium-based app (Electron,
//! CEF) keeps directly in its `~/Library/Application Support/<App>/`, by name
//! only: GPU, shader and V8 code caches, finished crash
//! reports, and the HTTP cache (`Cache`, `CachedData`) only beside one of the
//! GPU or code caches, which proves the folder is Chromium's. Never
//! `globalStorage`, `Local Storage`, `IndexedDB`, cookies, history or a login
//! store: nothing outside `CHROMIUM_CACHES`, `CRASHPAD_COMPLETED` and
//! `HTTP_CACHES` is ever offered.
//!
//! With `CleanOptions::web_app_profiles` the same folders are offered in the
//! profiles an app nests deeper (`web_profiles`), each proven on its own.
//!
//! An app is left alone while it runs (D4): its `SingletonLock` link
//! (`<host>-<pid>`) names a live process, another Mac, or cannot be read; a
//! process holds a file in its folder (`OpenFiles::holder_inside`); or a
//! process has the folder's name. All three are asked at scan and again
//! right before the removal. Browsers' data folders are `browser-caches`'
//! and `browser-profiles'`, and the paths `chat-caches`, `vscode` and
//! `streaming-caches` list are theirs, so no path is listed twice.

use std::collections::BTreeSet;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};

use super::{fully_read_item, home, pid_alive, web_profiles, CleanProvider};
use crate::browsers::BrowserKind;
use crate::clean::fs_safe::{is_dir_safe, list_children};
use crate::clean::open_files::{OpenFiles, ProcessOpenFiles, Running};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, RiskLevel};
use crate::error::Result;
use crate::options::CleanOptions;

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

/// The profiles seen to be Chromium's: a Clean takes the caches that prove a
/// profile, and neither the rest of that Clean nor a later scan or Clean may
/// lose the profile for that. Shared by the two categories that read the same
/// profiles. Keyed by the folder's device and inode too, so another folder at
/// the path has to prove itself.
#[derive(Clone, Default)]
pub(super) struct ProvenProfiles(Arc<Mutex<BTreeSet<(PathBuf, u64, u64)>>>);

impl ProvenProfiles {
    /// The one this process keeps for as long as it runs.
    pub(super) fn of_this_process() -> Self {
        static PROVEN: OnceLock<ProvenProfiles> = OnceLock::new();
        PROVEN.get_or_init(Self::default).clone()
    }

    /// Whether `profile` is Chromium's now, or was when last looked at.
    pub(super) fn check(&self, profile: &Path) -> bool {
        let Ok(meta) = std::fs::symlink_metadata(profile) else {
            return false;
        };
        let key = (profile.to_path_buf(), meta.dev(), meta.ino());
        let mut proven = self.0.lock().unwrap_or_else(|e| e.into_inner());
        if is_chromium(profile) {
            proven.insert(key);
            return true;
        }
        proven.contains(&key)
    }
}

pub struct ElectronAppCaches {
    open_files: Arc<dyn OpenFiles + Send + Sync>,
    proven: ProvenProfiles,
    /// Look in nested profiles too (`CleanOptions::web_app_profiles`).
    nested: bool,
}

impl ElectronAppCaches {
    pub fn new() -> Self {
        Self::with_open_files(Arc::new(ProcessOpenFiles::new()))
    }

    pub fn with_open_files(open_files: Arc<dyn OpenFiles + Send + Sync>) -> Self {
        Self {
            open_files,
            proven: ProvenProfiles::default(),
            nested: false,
        }
    }

    pub(super) fn with_options(
        opts: &CleanOptions,
        open_files: Arc<dyn OpenFiles + Send + Sync>,
        proven: ProvenProfiles,
    ) -> Self {
        Self {
            open_files,
            proven,
            nested: opts.web_app_profiles,
        }
    }

    fn offered(&self, home: &Path, app: &Path) -> Vec<PathBuf> {
        let mut caches = offered_caches(home, app, self.proven.check(app));
        if self.nested {
            // Crash reports alone prove nothing about a nested folder.
            let profiles = web_profiles::nested(app).into_iter();
            for profile in profiles.filter(|p| self.proven.check(p)) {
                caches.extend(offered_caches(home, &profile, true));
            }
        }
        caches
    }

    fn discover_in(&self, ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
        let open_files = self.open_files.as_ref();
        let asks = self.nested.then_some(is_nested as MustKnow);
        discover_app_folders(open_files, ctx, home, ID, LABEL, asks, &|app| {
            self.offered(home, app)
        })
    }

    fn check_in(&self, home: &Path, path: &Path) -> std::result::Result<(), String> {
        check_app_folder(self.open_files.as_ref(), home, path, &|app| {
            self.offered(home, app)
        })?;
        if !self.nested {
            return Ok(());
        }
        let app = app_of(home, path).ok_or("not an app cache folder")?;
        match self.open_files.started_from(&app) {
            Running::CannotTell(_) if !is_nested(&app, path) => Ok(()),
            _ => known_not_running(self.open_files.as_ref(), home, path),
        }
    }
}

/// Whether `folder` lies in a profile nested in `app`, not in the app's own.
fn is_nested(app: &Path, folder: &Path) -> bool {
    !CHROMIUM_CACHES
        .iter()
        .chain(HTTP_CACHES)
        .chain([&CRASHPAD_COMPLETED])
        .any(|name| app.join(name) == folder)
}

/// Refuses when the process list cannot be read: a nested profile's app, or
/// one whose offline copies are offered, may write
/// no `SingletonLock` and run under another name than its folder's, and
/// `holder_inside` then takes silence for nobody.
pub(super) fn known_not_running(
    open_files: &dyn OpenFiles,
    home: &Path,
    path: &Path,
) -> std::result::Result<(), String> {
    match app_of(home, path).map(|app| open_files.started_from(&app)) {
        Some(Running::Nobody) => Ok(()),
        Some(Running::By(process)) => Err(format!("a running process uses it ({process})")),
        Some(Running::CannotTell(why)) => Err(why),
        None => Err("not an app cache folder".into()),
    }
}

/// Why `app` must be left alone now, or `None` when it is not running.
fn in_use(open_files: &dyn OpenFiles, app: &Path) -> Option<String> {
    if let Some(why) = singleton_lock_in_use(app) {
        return Some(why);
    }
    open_files
        .holder_inside(app)
        .map(|process| format!("a running process uses it ({process})"))
}

/// The app a Chromium helper process belongs to, by the name Chromium gives
/// it (`Lark Helper (Renderer)`); any other process is its own.
fn without_helper(process: &str) -> &str {
    match process.split_once(" Helper") {
        Some((app, kind)) if !app.is_empty() && (kind.is_empty() || kind.starts_with(" (")) => app,
        _ => process,
    }
}

/// Whether a folder of an app (its data folder, then the folder) is offered
/// only when the process list can clear the app.
pub(super) type MustKnow = fn(&Path, &Path) -> bool;

/// Items for the folders `offered` names in each app's data folder, for the
/// two categories that read them. A running app's are held, or refused when only
/// its lock says it runs. With `must_know` the process list is asked too, and
/// a folder it names is refused when no answer can be given, as
/// `known_not_running` will: what a scan ticks, a Clean takes.
pub(super) fn discover_app_folders(
    open_files: &dyn OpenFiles,
    ctx: &ScanContext<'_>,
    home: &Path,
    id: &str,
    label: &str,
    must_know: Option<MustKnow>,
    offered: &dyn Fn(&Path) -> Vec<PathBuf>,
) -> Vec<CleanItem> {
    let root = home.join(APP_SUPPORT);
    let mut items = Vec::new();
    for app in list_children(&root, ctx) {
        if !is_dir_safe(&app) || is_excluded_app(home, &app) || ctx.is_cancelled() {
            continue;
        }
        let mut folders = offered(&app);
        if folders.is_empty() {
            continue;
        }
        let named = app_name(&app).filter(|name| ctx.known_running(name));
        // An app whose process is not called what its folder is (Lark keeps
        // `LarkShell`) is found by what it holds.
        let holder = match named {
            Some(name) => Some(name.to_string()),
            None => open_files.holder_inside(&app).map(|process| {
                // Only an app that runs under that name can be quit by it.
                let app = without_helper(&process);
                let known = app != process && ctx.known_running(app);
                if known { app } else { &process }.to_string()
            }),
        };
        if let Some(process) = holder {
            for folder in &folders {
                ctx.note_held(folder, &process);
            }
            continue;
        }
        if let Some(why) = singleton_lock_in_use(&app) {
            ctx.note_refused(&app, why);
            continue;
        }
        if let Some(must_know) = must_know {
            match open_files.started_from(&app) {
                Running::Nobody => {}
                Running::By(process) => {
                    for folder in &folders {
                        ctx.note_held(folder, &process);
                    }
                    continue;
                }
                Running::CannotTell(why) => {
                    let all = folders.len();
                    folders.retain(|folder| !must_know(&app, folder));
                    if folders.len() < all {
                        ctx.note_refused(&app, why);
                    }
                }
            }
        }
        // An empty folder is not worth a row.
        for folder in folders {
            let listed = fully_read_item(ctx, &folder, id, label, RiskLevel::Review);
            items.extend(listed.into_iter().filter(|item| item.size > 0));
        }
    }
    items
}

/// The same rules asked again right before `path` is removed.
pub(super) fn check_app_folder(
    open_files: &dyn OpenFiles,
    home: &Path,
    path: &Path,
    offered: &dyn Fn(&Path) -> Vec<PathBuf>,
) -> std::result::Result<(), String> {
    let app = app_of(home, path).ok_or("not an app cache folder")?;
    if is_excluded_app(home, &app) || !offered(&app).iter().any(|c| c == path) {
        return Err("not an app cache folder".into());
    }
    match in_use(open_files, &app) {
        Some(why) => Err(why),
        None => Ok(()),
    }
}

/// Whether the app whose data folder `path` goes back to runs, by its lock and
/// by what the process list says of that folder. With `must_know` an unread
/// list is no "nobody" (see `known_not_running`).
pub(super) fn app_blocks_put_back(
    open_files: &dyn OpenFiles,
    home: Option<&Path>,
    path: &Path,
    must_know: impl Fn(&Path) -> bool,
) -> Running {
    let Some(app) = home.and_then(|home| app_of(home, path)) else {
        return Running::CannotTell("not an app cache folder".into());
    };
    match singleton_lock(&app) {
        None => {}
        Some(Lock::Pid(_)) => return Running::By(app_name(&app).unwrap_or_default().into()),
        Some(Lock::Other(why)) => return Running::CannotTell(why),
    }
    if let Some(process) = open_files.holder_inside(&app) {
        return Running::By(without_helper(&process).into());
    }
    match open_files.started_from(&app) {
        Running::CannotTell(_) if !must_know(&app) => Running::Nobody,
        Running::By(process) => Running::By(without_helper(&process).into()),
        answer => answer,
    }
}

/// The app whose process must not run when `path` is acted on.
pub(super) fn item_app(path: &Path) -> Vec<String> {
    home()
        .and_then(|h| app_of(&h, path))
        .and_then(|app| app_name(&app).map(str::to_string))
        .into_iter()
        .collect()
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
    fn item_apps(&self, path: &Path) -> Vec<String> {
        item_app(path)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        self.check_in(&home, path)
    }
    fn blocks_put_back(&self, path: &Path) -> Running {
        app_blocks_put_back(self.open_files.as_ref(), home().as_deref(), path, |app| {
            is_nested(app, path)
        })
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

/// `base/relative` when every folder below `base` is a real folder.
pub(super) fn real_below(base: &Path, relative: &str) -> Option<PathBuf> {
    let mut at = base.to_path_buf();
    Path::new(relative)
        .components()
        .all(|c| {
            at.push(c);
            is_dir_safe(&at)
        })
        .then_some(at)
}

/// Whether one of Chromium's own caches proves `profile` is Chromium's.
pub(super) fn is_chromium(profile: &Path) -> bool {
    CHROMIUM_CACHES
        .iter()
        .any(|name| real_below(profile, name).is_some())
}

/// The allow-listed folders of `profile` (an app's data folder or a profile
/// in it) that exist as real folders, without the paths another category
/// lists. The HTTP caches only when it is `proven` Chromium's.
fn offered_caches(home: &Path, profile: &Path, proven: bool) -> Vec<PathBuf> {
    let real = |name: &&str| real_below(profile, name);
    let mut out: Vec<PathBuf> = CHROMIUM_CACHES.iter().filter_map(real).collect();
    if proven {
        out.extend(HTTP_CACHES.iter().filter_map(real));
    }
    out.extend(real(&CRASHPAD_COMPLETED));
    let listed = listed_elsewhere(home);
    out.retain(|path| !listed.iter().any(|l| l == path));
    out
}

/// Paths `chat-caches`, `vscode` and `streaming-caches` list.
pub(super) fn listed_elsewhere(home: &Path) -> Vec<PathBuf> {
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
    Some(match singleton_lock(dir)? {
        Lock::Pid(pid) => format!("it is running (pid {pid})"),
        Lock::Other(why) => why,
    })
}

/// What a `SingletonLock` that may be in use says.
pub(super) enum Lock {
    /// Its process is alive on this Mac.
    Pid(i32),
    /// Another Mac has the folder open, or the lock could not be read.
    Other(String),
}

/// `None` when there is no lock, or its process ended.
pub(super) fn singleton_lock(dir: &Path) -> Option<Lock> {
    let lock = dir.join(SINGLETON_LOCK);
    let meta = match std::fs::symlink_metadata(&lock) {
        Ok(meta) => meta,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return None,
        Err(e) => {
            return Some(Lock::Other(format!(
                "its SingletonLock could not be read ({e})"
            )))
        }
    };
    let unreadable = || Some(Lock::Other("its SingletonLock could not be read".into()));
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
        return Some(Lock::Other(format!("it is open on {host}")));
    }
    pid_alive(pid).then_some(Lock::Pid(pid))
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

    /// One for a scan that looks in nested profiles.
    fn asking(held: HeldPaths) -> ElectronAppCaches {
        let asked = CleanOptions {
            web_app_profiles: true,
            ..CleanOptions::default()
        };
        ElectronAppCaches::with_options(&asked, Arc::new(held), ProvenProfiles::default())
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
        assert!(!refused.contains_key(&held));
        assert_eq!(
            findings.held[&held.join("GPUCache")],
            "Cursor Helper",
            "no process is named Cursor, so its helper is"
        );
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

    #[test]
    fn a_helper_is_named_by_its_app() {
        assert_eq!(without_helper("Lark Helper (Renderer)"), "Lark");
        assert_eq!(without_helper("Lark Helper"), "Lark");
        for own in ["Lark", "node", "Mail Helpers", " Helper"] {
            assert_eq!(without_helper(own), own);
        }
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

    /// Notion's partition, Figma's versioned profile and a second profile,
    /// each proven by its own Chromium cache and offered only when asked.
    #[test]
    fn nested_profiles_are_offered_only_when_the_scan_asks() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let notion = app(
            h,
            "Notion",
            &[
                "Partitions/notion/Cache",
                "Partitions/notion/Code Cache/js",
                "Partitions/notion/IndexedDB",
                "Partitions/notion/Local Storage",
                "Partitions/notion/Service Worker/CacheStorage",
                // No Chromium cache beside it: another kind of folder.
                "Partitions/plain/Cache",
                // Not one of the places.
                "Workspaces/one/GPUCache",
            ],
        );
        fs::write(notion.join("Partitions/notion/Cookies"), b"c").unwrap();
        let figma = app(h, "Figma", &["DesktopProfile/v39/GPUCache"]);
        // Crash reports alone prove no Chromium in a nested folder.
        let tool = app(h, "Tool", &["Default/Crashpad/completed"]);
        let idle = MockChecker::none();
        let today = provider(HeldPaths::default());
        let ctx = ScanContext::new(None, &idle);
        assert!(today.discover_in(&ctx, h).is_empty());
        let cache = notion.join("Partitions/notion/Cache");
        assert!(today.check_in(h, &cache).is_err());

        let p = asking(HeldPaths::default());
        let items = p.discover_in(&ctx, h);
        assert_eq!(
            offered(&items, &notion),
            ["Partitions/notion/Cache", "Partitions/notion/Code Cache"]
        );
        assert_eq!(offered(&items, &figma), ["DesktopProfile/v39/GPUCache"]);
        assert!(offered(&items, &tool).is_empty());
        assert_eq!(p.check_in(h, &cache), Ok(()));
        let unread = HeldPaths::default().with_executables_unread("no process list");
        let blind = asking(unread);
        assert_eq!(blind.check_in(h, &cache), Err("no process list".into()));
        // A helper another app's update left without its file changes nothing.
        let updated = asking(HeldPaths::default().with_deleted_executables("1 process"));
        assert_eq!(updated.discover_in(&ctx, h).len(), 3);
        assert_eq!(updated.check_in(h, &cache), Ok(()));
        // What the check would refuse is not offered.
        let ctx = ScanContext::new(None, &idle);
        assert!(blind.discover_in(&ctx, h).is_empty());
        assert_eq!(ctx.take_findings().refused[&notion], "no process list");
        for state in ["Cookies", "IndexedDB", "Service Worker/CacheStorage"] {
            let path = notion.join("Partitions/notion").join(state);
            assert!(p.check_in(h, &path).is_err(), "{state}");
        }
        assert!(p
            .check_in(h, &notion.join("Partitions/plain/Cache"))
            .is_err());
        // The app's own lock covers its nested profiles.
        symlink("Other-Mac.local-12", notion.join(SINGLETON_LOCK)).unwrap();
        assert!(p.check_in(h, &cache).is_err());
    }

    /// The app's own caches never needed the process list, and an unread one
    /// must not take them off a list that had them.
    #[test]
    fn an_unread_process_list_leaves_out_only_nested_profiles() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let dirs = ["GPUCache", "Partitions/main/GPUCache"];
        let notion = app(h, "Notion", &dirs);
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        let blind = asking(HeldPaths::default().with_executables_unread("no process list"));
        let items = blind.discover_in(&ctx, h);
        assert_eq!(offered(&items, &notion), ["GPUCache"]);
        assert_eq!(ctx.take_findings().refused[&notion], "no process list");
        assert_eq!(blind.check_in(h, &notion.join(dirs[0])), Ok(()));
        assert!(blind.check_in(h, &notion.join(dirs[1])).is_err());
    }

    /// A Clean takes the caches that prove a profile before the HTTP cache
    /// beside them: that one is still what the scan listed.
    #[test]
    fn taking_the_caches_that_prove_a_profile_leaves_the_rest_allowed() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let dirs = ["Cache", "Code Cache", "Partitions/main/Cache"];
        let notion = app(h, "Notion", &dirs);
        app(
            h,
            "Notion",
            &["Partitions/main/GPUCache", "Crashpad/completed"],
        );
        app(h, "Notion", &["Partitions/main/Crashpad/completed"]);
        let idle = MockChecker::none();
        let p = asking(HeldPaths::default());
        let mut items = p.discover_in(&ScanContext::new(None, &idle), h);
        assert_eq!(items.len(), 6);
        items.sort_by_key(|item| !CHROMIUM_CACHES.iter().any(|c| item.path.ends_with(c)));
        for item in &items {
            assert_eq!(p.check_in(h, &item.path), Ok(()), "{:?}", item.path);
            fs::remove_dir_all(&item.path).unwrap();
        }
        // A run that never saw the proof still refuses.
        app(h, "Notion", &dirs[..1]);
        let later = asking(HeldPaths::default());
        assert!(later.check_in(h, &notion.join("Cache")).is_err());
    }

    /// The cache itself is in the Trash: only its app is asked about.
    #[test]
    fn an_app_that_runs_keeps_its_caches_in_the_trash() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let notion = app(h, "Notion", &["Partitions/main"]);
        let (own, nested) = (
            notion.join("GPUCache"),
            notion.join("Partitions/main/Cache"),
        );
        let asked = |held: HeldPaths, path: &Path, must_know: bool| {
            app_blocks_put_back(&held, Some(h), path, |app| {
                must_know || is_nested(app, path)
            })
        };
        let idle = HeldPaths::default;
        assert_eq!(asked(idle(), &own, true), Running::Nobody);
        let helper = (
            notion.join("Cookies"),
            "Notion Helper (Renderer)".to_string(),
        );
        assert_eq!(
            asked(HeldPaths::new([helper]), &own, false),
            Running::By("Notion".into())
        );
        let unread = || HeldPaths::default().with_executables_unread("no process list");
        assert_eq!(asked(unread(), &own, false), Running::Nobody);
        for (path, must_know) in [(&nested, false), (&own, true)] {
            let answer = asked(unread(), path, must_know);
            assert_eq!(answer, Running::CannotTell("no process list".into()));
        }
        let lock = notion.join(SINGLETON_LOCK);
        let me = format!("{}-{}", this_host().unwrap(), std::process::id());
        symlink(me, &lock).unwrap();
        assert_eq!(asked(idle(), &own, false), Running::By("Notion".into()));
        fs::remove_file(&lock).unwrap();
        symlink("Other-Mac.local-12", &lock).unwrap();
        assert!(matches!(asked(idle(), &own, false), Running::CannotTell(_)));
        assert!(matches!(
            asked(idle(), &h.join("elsewhere"), false),
            Running::CannotTell(_)
        ));
    }
}
