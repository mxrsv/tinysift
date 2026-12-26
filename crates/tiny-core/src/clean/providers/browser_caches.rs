use super::home;
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::{fs, io};

use crate::browsers::{discover, Browser, BrowserFamily, BrowserKind, BrowserProfile};
use crate::error::Result;

use super::browser_offline_data::CACHE_STORAGE;
use super::{execute_per_item, root_as_item, CleanProvider};
use crate::clean::fs_safe::{is_dir_safe, list_children};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};

const ID: &str = "browser-caches";
const LABEL: &str = "Browser caches";

/// Cache-only folders. NEVER include Cookies, Login Data, Preferences,
/// Secure Preferences, History, Local State, Extensions, Local Storage,
/// IndexedDB or anything under `Service Worker`: those carry user state
/// that is not cache. `Service Worker/CacheStorage` is
/// `browser-offline-data`'s; `ScriptCache` and `Database` are offered by
/// no category, since a worker's registration without its scripts can
/// lose the site's push subscription (B33). Tests below pin this.
///
/// Inside a Chromium profile's cache folder
/// (`~/Library/Caches/<vendor>/<browser>/<profile>`).
const CHROMIUM_CACHE_FOLDERS: &[&str] = &["Cache", "Code Cache", "Storage"];
/// Inside a Chromium profile's data folder (`Application Support`).
const CHROMIUM_DATA_FOLDERS: &[&str] = &["Cache", "Code Cache", "GPUCache"];
/// Safari's cache folders. Safari 27.4 has its network cache in the one
/// outside its container; the container is where a sandboxed app's
/// defaults put it.
const SAFARI_CACHE_ROOTS: &[&str] = &[
    "Library/Containers/com.apple.Safari/Data/Library/Caches",
    "Library/Caches/com.apple.Safari",
];
/// The network cache inside [`SAFARI_CACHE_ROOTS`], under each name Safari
/// and WebKit give it. Named one by one, never the folder around them:
/// WebKit's defaults put `ServiceWorkers`, `CacheStorage` (offline copies
/// of sites) and `HSTS` beside `NetworkCache`, and those are not cache.
const SAFARI_NETWORK_CACHES: &[&str] = &[
    "com.apple.Safari/WebKitCache",
    "com.apple.Safari/WebKit/NetworkCache",
    "WebKit/NetworkCache",
    "WebKitCache",
];
/// Firefox keeps its disk cache at `<profile>/cache2`, the profile under
/// either root (`Caches` on current versions).
const FIREFOX_CACHE: &str = "cache2";
const FIREFOX_PROFILES_ROOTS: &[&str] = &[
    "Library/Application Support/Firefox/Profiles",
    "Library/Caches/Firefox/Profiles",
];
const APPLICATION_SUPPORT: &str = "Library/Application Support";
const CACHES: &str = "Library/Caches";

/// One folder a browser category offers, with the browser and profile it
/// belongs to.
pub(super) struct ProfileFolder {
    pub path: PathBuf,
    pub kind: BrowserKind,
    pub profile_id: String,
    pub profile_name: String,
}

/// Where `kind` keeps its disk caches, relative to the home folder: its
/// data root moved from `Application Support` to `Caches` (Chromium and
/// Firefox), or [`SAFARI_CACHE_ROOTS`].
fn cache_roots(kind: BrowserKind) -> Vec<String> {
    match kind.family() {
        BrowserFamily::WebKit => SAFARI_CACHE_ROOTS.iter().map(|r| r.to_string()).collect(),
        _ => vec![match kind.data_root().strip_prefix(APPLICATION_SUPPORT) {
            Some(rest) => format!("{CACHES}{rest}"),
            None => kind.data_root().to_string(),
        }],
    }
}

/// Safari's network cache folders that exist under `home`.
fn safari_caches(home: &Path) -> Vec<PathBuf> {
    SAFARI_CACHE_ROOTS
        .iter()
        .flat_map(|root| {
            SAFARI_NETWORK_CACHES
                .iter()
                .map(move |cache| format!("{root}/{cache}"))
        })
        .filter_map(|relative| real_folder(home, &relative))
        .collect()
}

pub(super) const SAFARI_REFUSED: &str =
    "macOS keeps Safari's data private without Full Disk Access";

/// The [`SAFARI_CACHE_ROOTS`] holding a network cache macOS refuses to look
/// into, which is Safari's without Full Disk Access. macOS still answers for
/// the folder itself and refuses only its contents, so the folder is opened.
fn refused_safari_roots(home: &Path) -> Vec<PathBuf> {
    let denied = |error: io::Error| error.kind() == io::ErrorKind::PermissionDenied;
    SAFARI_CACHE_ROOTS
        .iter()
        .filter_map(|root| real_folder(home, root))
        .filter(|root| {
            SAFARI_NETWORK_CACHES.iter().any(|cache| {
                let cache = root.join(cache);
                match fs::symlink_metadata(&cache) {
                    Ok(meta) if meta.is_dir() => fs::read_dir(&cache).is_err_and(denied),
                    Ok(_) => false,
                    Err(error) => denied(error),
                }
            })
        })
        .collect()
}

/// The browser whose folders hold `path`, by its data root or cache root.
pub(super) fn browser_of(home: &Path, path: &Path) -> Option<BrowserKind> {
    BrowserKind::ALL.into_iter().find(|&kind| {
        path.starts_with(home.join(kind.data_root()))
            || cache_roots(kind)
                .iter()
                .any(|root| path.starts_with(home.join(root)))
    })
}

/// Process names that must not run while `path` is acted on: its
/// browser's, or every browser's for a path no browser claims.
pub(super) fn gate_apps(path: &Path) -> Vec<String> {
    let names: Vec<&str> = match home().and_then(|h| browser_of(&h, path)) {
        Some(kind) => kind.app_names().to_vec(),
        None => BrowserKind::ALL
            .iter()
            .flat_map(|kind| kind.app_names().iter().copied())
            .collect(),
    };
    names.into_iter().map(String::from).collect()
}

/// Every folder `browser-caches` offers under `home`, a running browser's
/// too. `user-caches` offers what is left of `~/Library/Caches` around
/// them, so one byte is never offered by both and none is left to neither, but
/// for what sits beside Safari's network cache: no category offers that.
pub(super) fn claimed_folders(ctx: &ScanContext<'_>, home: &Path) -> Vec<PathBuf> {
    cache_folders(ctx, home)
        .into_iter()
        .map(|folder| folder.path)
        .collect()
}

/// Items for `folders`; a running browser's are noted as held.
pub(super) fn offer(
    ctx: &ScanContext<'_>,
    folders: Vec<ProfileFolder>,
    id: &str,
    label: &str,
) -> Vec<CleanItem> {
    let mut items = Vec::new();
    for folder in folders {
        if let Some(app) = ctx.first_running(folder.kind.app_names()) {
            ctx.note_held(&folder.path, app);
            continue;
        }
        let evidence = Evidence::BrowserProfile {
            browser: folder.kind.display_name().to_string(),
            browser_kind: folder.kind,
            profile_id: folder.profile_id,
            profile_name: folder.profile_name,
        };
        items.extend(
            root_as_item(ctx, &folder.path, id, label, RiskLevel::Review)
                .into_iter()
                .map(|item| CleanItem {
                    evidence: vec![evidence.clone()],
                    ..item
                }),
        );
    }
    items
}

/// `base/relative` when it and every folder on the way are real folders,
/// so a symlinked `Service Worker` is not followed.
pub(super) fn real_folder(base: &Path, relative: &str) -> Option<PathBuf> {
    let mut path = base.to_path_buf();
    for part in relative.split('/') {
        path.push(part);
        if !is_dir_safe(&path) {
            return None;
        }
    }
    Some(path)
}

/// Which part of a profile's space a folder is, as the Browsers page
/// splits it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum SpacePart {
    /// Chromium's `Cache`, Safari's network cache, Firefox's `cache2`.
    Cache,
    /// Chromium's `Code Cache`.
    CodeCache,
    /// Chromium's `Storage` and `GPUCache`.
    Other,
    /// `Service Worker/CacheStorage`, the `browser-offline-data` category.
    Offline,
}

/// One folder of a profile that `browser-caches` or `browser-offline-data`
/// offers (when its browser is not running).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpaceFolder {
    pub part: SpacePart,
    pub path: PathBuf,
}

fn chromium_part(folder: &str) -> SpacePart {
    match folder {
        "Cache" => SpacePart::Cache,
        "Code Cache" => SpacePart::CodeCache,
        _ => SpacePart::Other,
    }
}

/// The folders of `profile`, a profile [`discover`] found under `home`,
/// that the two browser categories offer, by the same path rules, each
/// once: the cache folder's names, then the data folder's, then the
/// offline data. A running browser's folders are listed too; the
/// categories leave those out at discovery, the Browsers page measures
/// them for display.
pub fn profile_space_folders(
    home: &Path,
    kind: BrowserKind,
    profile: &BrowserProfile,
) -> Vec<SpaceFolder> {
    let mut out: Vec<SpaceFolder> = Vec::new();
    let mut push = |part, path: Option<PathBuf>| {
        if let Some(path) = path.filter(|p| out.iter().all(|f| &f.path != p)) {
            out.push(SpaceFolder { part, path });
        }
    };
    match kind.family() {
        BrowserFamily::Chromium => {
            if let Some(dir) = &profile.cache_dir {
                for folder in CHROMIUM_CACHE_FOLDERS {
                    push(chromium_part(folder), real_folder(dir, folder));
                }
            }
            for folder in CHROMIUM_DATA_FOLDERS {
                push(
                    chromium_part(folder),
                    real_folder(&profile.data_dir, folder),
                );
            }
            push(
                SpacePart::Offline,
                real_folder(&profile.data_dir, CACHE_STORAGE),
            );
        }
        BrowserFamily::WebKit => {
            for cache in safari_caches(home) {
                push(SpacePart::Cache, Some(cache));
            }
        }
        BrowserFamily::Gecko => {
            // `firefox_cache_dirs`' rule: `cache2` in a profile folder
            // that sits directly in one of the two roots.
            let roots: Vec<PathBuf> = FIREFOX_PROFILES_ROOTS
                .iter()
                .map(|root| home.join(root))
                .collect();
            for dir in std::iter::once(&profile.data_dir).chain(&profile.cache_dir) {
                if dir.parent().is_some_and(|p| roots.iter().any(|r| r == p)) && is_dir_safe(dir) {
                    push(SpacePart::Cache, real_folder(dir, FIREFOX_CACHE));
                }
            }
        }
    }
    out
}

/// Every cache folder of every installed browser and profile under `home`.
/// A Chromium browser or Firefox counts only when [`discover`] read its
/// profile list: one it cannot read (`Local State` or `profiles.ini`
/// missing, unreadable or malformed) offers nothing, and its folders stay
/// `user-caches`' as ordinary caches.
pub(super) fn cache_folders(ctx: &ScanContext<'_>, home: &Path) -> Vec<ProfileFolder> {
    let browsers: Vec<Browser> = discover(home)
        .into_iter()
        .filter(|b| b.issue.is_none())
        .collect();
    let mut seen: HashSet<PathBuf> = HashSet::new();
    let mut out = Vec::new();
    let mut push = |path: Option<PathBuf>, kind, id: &str, name: &str| {
        let Some(path) = path else { return };
        if seen.insert(path.clone()) {
            out.push(ProfileFolder {
                path,
                kind,
                profile_id: id.to_string(),
                profile_name: name.to_string(),
            });
        }
    };
    for browser in browsers
        .iter()
        .filter(|b| b.family == BrowserFamily::Chromium)
    {
        for profile in &browser.profiles {
            for folder in profile_space_folders(home, browser.kind, profile)
                .into_iter()
                .filter(|f| f.part != SpacePart::Offline)
            {
                push(Some(folder.path), browser.kind, &profile.id, &profile.name);
            }
        }
    }
    let safari = BrowserKind::Safari;
    for cache in safari_caches(home) {
        push(Some(cache), safari, "", safari.display_name());
    }
    let firefox = browsers.iter().any(|b| b.kind == BrowserKind::Firefox);
    for cache2 in FIREFOX_PROFILES_ROOTS
        .iter()
        .filter(|_| firefox)
        .flat_map(|root| firefox_cache_dirs(ctx, &home.join(root)))
    {
        let (id, name) = firefox_profile(&browsers, &cache2);
        push(Some(cache2), BrowserKind::Firefox, &id, &name);
    }
    out
}

/// The Firefox profile a `cache2` folder belongs to: the discovered one
/// whose data or cache folder holds it, else its folder name.
fn firefox_profile(browsers: &[Browser], cache2: &Path) -> (String, String) {
    let folder = cache2.parent();
    let found = browsers
        .iter()
        .filter(|b| b.kind == BrowserKind::Firefox)
        .flat_map(|b| b.profiles.iter())
        .find(|p| Some(p.data_dir.as_path()) == folder || p.cache_dir.as_deref() == folder);
    match found {
        Some(profile) => (profile.id.clone(), profile.name.clone()),
        None => {
            let name = folder
                .and_then(Path::file_name)
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_default();
            (name.clone(), name)
        }
    }
}

pub struct BrowserCaches;

impl BrowserCaches {
    pub fn new() -> Self {
        Self
    }

    fn discover_in(&self, ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
        // Refused, not unreadable: the other browsers' figures and Clean stand.
        let refused = refused_safari_roots(home);
        for root in &refused {
            ctx.note_refused(root, SAFARI_REFUSED.into());
        }
        let mut folders = cache_folders(ctx, home);
        folders.retain(|folder| !refused.iter().any(|root| folder.path.starts_with(root)));
        offer(ctx, folders, ID, LABEL)
    }
}

impl Default for BrowserCaches {
    fn default() -> Self {
        Self::new()
    }
}

impl CleanProvider for BrowserCaches {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Browser cache folders (never cookies, logins or history) the browser rebuilds".into()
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
        Ok(match home() {
            Some(h) => self.discover_in(ctx, &h),
            None => Vec::new(),
        })
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, ID)
    }
}

/// Resolves `<profiles_root>/<profile>/cache2` for every direct child
/// profile directory.
pub fn firefox_cache_dirs(ctx: &ScanContext<'_>, profiles_root: &Path) -> Vec<PathBuf> {
    let mut out = Vec::new();
    for p in list_children(profiles_root, ctx) {
        if !is_dir_safe(&p) {
            continue;
        }
        let cache2 = p.join(FIREFOX_CACHE);
        if is_dir_safe(&cache2) {
            out.push(cache2);
        }
    }
    out
}

#[cfg(test)]
mod tests;
