use super::home;
use crate::error::Result;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};

use super::browser_caches::{browser_of, claimed_folders};
use super::dev_caches::tool_path;
use super::headless_chrome::{self, HEADLESS_CHROME};
use super::never_cache::holds_user_data;
use super::pnpm_stores::{self, SharedStores};
use super::purged_caches::{real_pip, PIP_FOLDER};
use super::{run_tool, CleanProvider};
use crate::clean::fs_safe::{is_dir_safe, list_children};
use crate::clean::open_files::Running;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, RiskLevel};
use crate::options::CleanOptions;
use crate::plist::fold_name;
use crate::runner::CommandRunner;
use crate::uninstall::{has_app_extension, updater_folder};

const ID: &str = "user-caches";
const LABEL: &str = "User caches";
const CACHES: &str = "Library/Caches";

/// Absolute paths: a Finder-launched app has a minimal `PATH`.
const MDFIND: &str = "/usr/bin/mdfind";
const PLUTIL: &str = "/usr/bin/plutil";
const BUNDLE_ID_ATTR: &str = "kMDItemCFBundleIdentifier";
const APPLE_PREFIX: &str = "com.apple.";
/// Apple caches whose folder name lacks the `com.apple.` prefix.
const APPLE_FOLDERS: &[&str] = &[
    "Animoji",
    "CloudKit",
    "FamilyCircle",
    "familycircled",
    "GeoServices",
    "PassKit",
];
/// Folders named after a vendor, not a bundle id, and the app that owns
/// them. While `browser-caches` offers folders inside one, only the rest
/// of it is offered here (`unclaimed`).
const VENDOR_APPS: &[(&str, &str)] = &[
    ("Google", "Google Chrome"),
    ("BraveSoftware", "Brave Browser"),
];
/// Whether `path` is one of those folders or lies in one. Its owner is then
/// read from the vendor's name alone: a cache of another Google app says
/// `Google Chrome` too, so nobody watching must not rely on it.
pub fn in_vendor_folder(path: &Path) -> bool {
    path.ancestors().any(|dir| {
        dir.parent().is_some_and(|parent| parent.ends_with(CACHES))
            && VENDOR_APPS
                .iter()
                .any(|(folder, _)| dir.file_name().is_some_and(|name| name == *folder))
    })
}

/// A `~/Library/Caches` folder that a known tool fills only with what it
/// downloads or builds again. The tool is its owner without asking
/// Spotlight, so Permanent mode deletes it (`Evidence::OwningApp`); a folder
/// no table and no app claims goes to the Trash in every mode.
pub(super) struct KnownTool {
    /// The folder's name, compared without case.
    pub folder: &'static str,
    /// The tool's name, shown as the owner.
    pub owner: &'static str,
    /// Process names that must not run while the folder is acted on.
    pub processes: &'static [&'static str],
}

const fn tool(
    folder: &'static str,
    owner: &'static str,
    processes: &'static [&'static str],
) -> KnownTool {
    KnownTool {
        folder,
        owner,
        processes,
    }
}

/// SwiftPM's commands, and Xcode, which resolves packages into the same
/// repository cache.
const SWIFTPM: &[&str] = &[
    "swift-package",
    "swift-build",
    "swift-test",
    "swift-run",
    "xcodebuild",
    "Xcode",
];

/// Every entry holds caches only: state a tool keeps beside its cache is
/// left out by `TOOL_STATE` and `never_cache`, which run first. Not here:
/// Coursier, whose `arc` folder holds the JDKs `cs java --setup` points
/// `JAVA_HOME` at.
pub(super) const KNOWN_TOOLS: &[KnownTool] = &[
    tool("Homebrew", "Homebrew", &["brew"]),
    tool("Yarn", "Yarn", &["yarn"]),
    tool("pnpm", "pnpm", &["pnpm"]),
    tool("bun", "Bun", &["bun"]),
    tool("deno", "Deno", &["deno"]),
    tool("node-gyp", "node-gyp", &["node-gyp"]),
    tool("pip", "pip", &["pip", "pip3"]),
    tool("pipenv", "Pipenv", &["pipenv"]),
    tool("pypoetry", "Poetry", &["poetry"]),
    tool("org.swift.swiftpm", "Swift Package Manager", SWIFTPM),
    tool("swift-package", "Swift Package Manager", SWIFTPM),
    tool("swift-build", "Swift Package Manager", SWIFTPM),
    tool("CocoaPods", "CocoaPods", &["pod"]),
    tool("ccache", "ccache", &["ccache"]),
    tool("Mozilla.sccache", "sccache", &["sccache"]),
    tool("zig", "Zig", &["zig"]),
    tool("gopls", "gopls", &["gopls"]),
    tool("golangci-lint", "golangci-lint", &["golangci-lint"]),
    tool("claude-cli-nodejs", "Claude Code", &["claude"]),
    tool("composer", "Composer", &["composer"]),
    tool("bazelisk", "Bazel", &["bazel", "bazelisk"]),
    // Electron releases `@electron/get` downloads, and the tools electron-builder fetches to package.
    tool("electron", "Electron", &["electron", "Electron"]),
    tool(
        "electron-builder",
        "electron-builder",
        &["electron-builder"],
    ),
    // Node's compile cache (`NODE_COMPILE_CACHE`) for Cursor's own scripts.
    tool("cursor-compile-cache", "Cursor", &["Cursor"]),
];

/// The known tool whose cache folder is `name`.
fn known_tool(name: &str) -> Option<&'static KnownTool> {
    KNOWN_TOOLS
        .iter()
        .find(|t| t.folder.eq_ignore_ascii_case(name))
}

/// Where a JetBrains-platform IDE keeps the user's edit history, inside its
/// system directory: `<vendor>/<product><version>`, or `<product><version>`
/// alone for older IDEs.
const LOCAL_HISTORY: &str = "LocalHistory";
/// The vendor folder `jetbrains` lists what the IDEs rebuild from.
const JETBRAINS: &str = "JetBrains";
/// Tools that keep state beside their caches by default, and where:
/// Poetry's virtualenvs (`virtualenvs.path` is `{cache-dir}/virtualenvs`)
/// and Deno's origin data (localStorage and Deno KV in `location_data`,
/// which Deno plans to rename `origin_data`). Nothing rebuilds them.
const TOOL_STATE: &[(&str, &[&str])] = &[
    ("pypoetry", &["virtualenvs"]),
    ("deno", &["location_data", "origin_data"]),
];
/// The commands that print where `go-cache` and `yarn` keep their caches.
const TOOL_CACHE_QUERIES: &[(&str, &[&str])] =
    &[("go", &["env", "GOCACHE"]), ("yarn", &["cache", "dir"])];
/// Where apps are installed: here, in the home folder's `Applications`, and
/// one folder below either (`/Applications/Setapp`).
const APPLICATIONS: &str = "/Applications";
/// Ids per Spotlight query, so hundreds of cache folders stay safe.
const QUERY_CHUNK: usize = 50;

/// The app that owns a cache folder.
#[derive(Clone)]
struct Owner {
    /// `CFBundleExecutable`, the process name `pgrep -x` matches.
    executable: String,
    /// Found through the parent id (`X.ShipIt` -> `X`), not the folder's own.
    via_parent: bool,
}

pub struct UserCaches {
    runner: Arc<dyn CommandRunner>,
    /// Folder name -> owning app (`None`: no app resolved). Filled once per
    /// discovery, so `item_apps` at execution time does not spawn again.
    owners: Mutex<HashMap<String, Option<Owner>>>,
    /// Chrome's headless cache is listed on its own (`CleanOptions::headless_chrome`).
    headless_chrome: bool,
    /// The pnpm stores of this scan, when `pnpm` lists every one
    /// (`CleanOptions::every_pnpm_store`).
    stores: Option<SharedStores>,
    /// Where the apps are whose updaters' folders are known.
    app_folders: Vec<PathBuf>,
    /// The folder each installed app's updater downloads to (`updater_folder`,
    /// its letter case folded) -> the process names of the apps that name it.
    /// Read once, when a folder no other rule knows asks for it.
    updaters: OnceLock<HashMap<String, Vec<String>>>,
}

impl UserCaches {
    /// Knows no updater's folder: `with_options` names where apps are.
    pub fn with_runner(runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            runner,
            owners: Mutex::new(HashMap::new()),
            headless_chrome: false,
            stores: None,
            app_folders: Vec::new(),
            updaters: OnceLock::new(),
        }
    }

    pub(super) fn with_options(
        opts: &CleanOptions,
        runner: Arc<dyn CommandRunner>,
        stores: SharedStores,
    ) -> Self {
        Self {
            headless_chrome: opts.headless_chrome,
            stores: opts.every_pnpm_store.then_some(stores),
            app_folders: std::iter::once(PathBuf::from(APPLICATIONS))
                .chain(home().map(|home| home.join("Applications")))
                .collect(),
            ..Self::with_runner(runner)
        }
    }

    /// Whether `path` is the headless cache this scan lists on its own.
    fn is_headless(&self, home: Option<&Path>, path: &Path) -> bool {
        self.headless_chrome && home.is_some_and(|home| path == home.join(HEADLESS_CHROME))
    }

    fn cached_owner(&self, id: &str) -> Option<Option<Owner>> {
        let owners = self.owners.lock().unwrap_or_else(|e| e.into_inner());
        owners.get(id).cloned()
    }

    /// Resolves every id (and its parent id, for `X.ShipIt`-style helper
    /// folders) with batched Spotlight queries plus one `plutil` per matched
    /// app, and replaces their cache entries. A failed tool leaves the
    /// affected ids unresolved; it never fails the category.
    fn resolve(&self, ids: &[&str]) {
        let mut queried: Vec<&str> = ids
            .iter()
            .copied()
            .chain(ids.iter().filter_map(|id| parent_id(id)))
            .collect();
        queried.sort_unstable();
        queried.dedup();
        let found = self.find_apps(&queried);
        // One `plutil` per queried id, shared by the folder and its helpers.
        let mut executables: HashMap<&str, Option<String>> = HashMap::new();
        let mut executable_of_id = |id| {
            executables
                .entry(id)
                .or_insert_with(|| {
                    let apps = found.get(id)?;
                    apps.iter().find_map(|app| self.executable_of(app))
                })
                .clone()
        };
        let resolved: Vec<_> = ids
            .iter()
            .map(|id| {
                let owner = match executable_of_id(id) {
                    Some(executable) => Some((executable, false)),
                    None => parent_id(id)
                        .and_then(&mut executable_of_id)
                        .map(|executable| (executable, true)),
                };
                let owner = owner.map(|(executable, via_parent)| Owner {
                    executable,
                    via_parent,
                });
                ((*id).to_string(), owner)
            })
            .collect();
        let mut owners = self.owners.lock().unwrap_or_else(|e| e.into_inner());
        owners.extend(resolved);
    }

    /// Bundle id -> paths of the `.app` bundles Spotlight lists for it.
    /// `ids` are validated by the caller, so they are safe to put in the query.
    fn find_apps(&self, ids: &[&str]) -> HashMap<String, Vec<String>> {
        let mut found: HashMap<String, Vec<String>> = HashMap::new();
        for chunk in ids.chunks(QUERY_CHUNK) {
            let query = chunk
                .iter()
                .map(|id| format!("{BUNDLE_ID_ATTR} == '{id}'"))
                .collect::<Vec<_>>()
                .join(" || ");
            let out = match run_tool(
                self.runner.as_ref(),
                MDFIND,
                &["-attr", BUNDLE_ID_ATTR, &query],
            ) {
                Ok(out) if out.success() => out,
                _ => continue,
            };
            let marker = format!(" {BUNDLE_ID_ATTR} = ");
            for line in out.stdout.lines() {
                let Some((app, id)) = line.rsplit_once(&marker) else {
                    continue;
                };
                let id = id.trim();
                if chunk.contains(&id) {
                    found
                        .entry(id.to_string())
                        .or_default()
                        .push(app.trim().to_string());
                }
            }
        }
        found
    }

    /// `CFBundleExecutable`: the process name `pgrep -x` matches (VS Code is
    /// `Code`, not `VSCode`). Reads `Info.plist` in-process on macOS when the
    /// file exists on disk, falling back to `plutil` for non-macOS or mocked paths.
    fn executable_of(&self, app: &str) -> Option<String> {
        let plist = format!("{app}/Contents/Info.plist");
        if self.runner.reads_local_plist() {
            let plist_path = Path::new(&plist);
            if let Some(exe) = crate::plist::read_string(plist_path, "CFBundleExecutable") {
                return Some(exe);
            }
            #[cfg(target_os = "macos")]
            if std::fs::symlink_metadata(plist_path).is_ok_and(|m| m.file_type().is_file()) {
                return None;
            }
        }
        let out = run_tool(
            self.runner.as_ref(),
            PLUTIL,
            &["-extract", "CFBundleExecutable", "raw", "-o", "-", &plist],
        )
        .ok()?;
        let exe = out.stdout.trim();
        (out.success() && !exe.is_empty()).then(|| exe.to_string())
    }

    /// The process names of the installed apps whose updater downloads to the
    /// cache folder `name`; empty when none does.
    fn updater_apps(&self, name: &str) -> &[String] {
        let updaters = self.updaters.get_or_init(|| {
            let mut updaters: HashMap<String, Vec<String>> = HashMap::new();
            for app in installed_apps(&self.app_folders) {
                let Some(folder) = updater_folder(&app) else {
                    continue;
                };
                let process = app.to_str().and_then(|app| self.executable_of(app));
                let file = app.file_stem().and_then(|stem| stem.to_str());
                let Some(process) = process.or_else(|| file.map(String::from)) else {
                    continue;
                };
                let apps = updaters.entry(fold_name(&folder)).or_default();
                if !apps.contains(&process) {
                    apps.push(process);
                }
            }
            updaters
        });
        updaters.get(&fold_name(name)).map_or(&[], Vec::as_slice)
    }

    /// The resolved owner of a cache folder name, resolving lazily
    /// when discovery has not seen it (a fresh provider at execution time).
    /// A vendor folder is owned by the app in `VENDOR_APPS`.
    fn owner(&self, name: &str) -> Option<Owner> {
        if let Some((_, app)) = VENDOR_APPS.iter().find(|(folder, _)| *folder == name) {
            return Some(Owner {
                executable: (*app).to_string(),
                via_parent: false,
            });
        }
        if !is_bundle_id(name) {
            return None;
        }
        if let Some(cached) = self.cached_owner(name) {
            return cached;
        }
        self.resolve(&[name]);
        self.cached_owner(name).flatten()
    }

    /// Process names to check for a cache folder: the resolved executable,
    /// plus the last-segment guess for a helper folder found through its
    /// parent, and the guess alone when nothing resolved, so the gate is
    /// never empty; then every app whose updater downloads there.
    fn gate_apps(&self, name: &str) -> Vec<String> {
        if let Some(tool) = known_tool(name) {
            return tool.processes.iter().map(|p| (*p).to_string()).collect();
        }
        let guess = guess_app(name).map(String::from);
        let mut apps: Vec<String> = match self.owner(name) {
            Some(Owner {
                executable,
                via_parent: false,
            }) => vec![executable],
            Some(Owner { executable, .. }) => {
                let guess = guess.filter(|g| *g != executable);
                std::iter::once(executable).chain(guess).collect()
            }
            None => guess.into_iter().collect(),
        };
        for app in self.updater_apps(name) {
            if !apps.contains(app) {
                apps.push(app.clone());
            }
        }
        apps
    }

    /// Process names to check for `path`, which lies in the cache folder
    /// `name`: that folder's app, plus the browser's whose cache root holds
    /// `path` (`Caches/Firefox` is `firefox`'s; case counts).
    fn path_gate_apps(&self, home: Option<&Path>, name: &str, path: &Path) -> Vec<String> {
        let mut apps = self.gate_apps(name);
        if let Some(kind) = home.and_then(|h| browser_of(h, path)) {
            for app in kind.app_names() {
                if !apps.iter().any(|a| a == app) {
                    apps.push((*app).to_string());
                }
            }
        }
        apps
    }

    /// Every offered child of `root`, with no browser folder left out.
    #[cfg(test)]
    pub(super) fn list_caches(&self, ctx: &ScanContext<'_>, root: &Path) -> Result<Vec<CleanItem>> {
        self.list_caches_except(ctx, None, root, &[])
    }

    /// The caches of `home` around the folders `browser-caches` offers
    /// ([`claimed_folders`]): one byte is never offered by two categories,
    /// and a vendor folder's other caches (a deleted profile's, another
    /// app's) are still offered here.
    pub(super) fn list_home_caches(
        &self,
        ctx: &ScanContext<'_>,
        home: &Path,
    ) -> Result<Vec<CleanItem>> {
        let mut claimed = claimed_folders(ctx, home);
        claimed.extend(self.tool_claimed());
        // A store kept in here is only ever pruned by its pnpm, a locked one
        // not at all: a folder around it must not carry it along.
        if let Some(stores) = &self.stores {
            let found = stores.get_or_init(|| {
                pnpm_stores::stores(self.runner.as_ref(), home, &|| ctx.is_cancelled())
            });
            claimed.extend(found.stores.iter().map(|store| store.path.clone()));
        }
        let headless = home.join(HEADLESS_CHROME);
        let mut own = None;
        // Both real folders: Clean refuses a path below a symlink.
        if self.headless_chrome
            && headless.parent().is_some_and(is_dir_safe)
            && is_dir_safe(&headless)
        {
            own = headless_chrome::list(self.runner.as_ref(), ctx, &headless);
            claimed.push(headless);
        }
        let mut items = self.list_caches_except(ctx, Some(home), &home.join(CACHES), &claimed)?;
        items.extend(own.map(|(path, size, newest)| {
            let owner = Evidence::OwningApp {
                name: headless_chrome::OWNER.to_string(),
            };
            cache_item(path, size, owner, newest)
        }));
        Ok(items)
    }

    /// What a tool's own category lists, as its tool prints it: Go's build
    /// cache (`go-cache`) and Yarn's (`yarn`), both in `~/Library/Caches` by
    /// default. Left out here, so one path is offered by one category (D4);
    /// the rest of a folder holding one is still offered (`unclaimed`). A
    /// tool that is missing or fails claims nothing, and its folder stays an
    /// ordinary cache here, as pip's does without a real pip3.
    fn tool_claimed(&self) -> Vec<PathBuf> {
        TOOL_CACHE_QUERIES
            .iter()
            .filter(|(bin, _)| self.runner.which(bin))
            .filter_map(|(bin, args)| tool_path(self.runner.as_ref(), bin, args).ok().flatten())
            .filter(|path| path.is_absolute())
            .collect()
    }

    fn list_caches_except(
        &self,
        ctx: &ScanContext<'_>,
        home: Option<&Path>,
        root: &Path,
        claimed: &[PathBuf],
    ) -> Result<Vec<CleanItem>> {
        // pip's folder is `pip-cache`'s when a real pip3 can empty it, so
        // one path never belongs to a tool and to a plain move at once.
        let pip_owned = real_pip(self.runner.as_ref()).is_some();
        let owned = |name: &str| pip_owned && name == PIP_FOLDER;
        // Each offered path with the name of the `root` child it lies in,
        // which names its app.
        let paths: Vec<(PathBuf, String)> = list_children(root, ctx)
            .into_iter()
            .filter_map(|path| {
                let name = path.file_name()?.to_str()?.to_string();
                let kept = is_apple_cache(&name) || owned(&name) || holds_tool_state(&path, &name);
                (!kept).then_some((path, name))
            })
            .flat_map(|(path, name)| {
                unclaimed(ctx, &path, claimed)
                    .into_iter()
                    .map(move |part| (part, name.clone()))
            })
            .filter(|(path, _)| {
                path.file_name().is_some_and(|n| n != LOCAL_HISTORY)
                    && !holds_ide_history(path)
                    && holds_user_data(path).is_none()
            })
            .collect();
        let ids: Vec<&str> = paths
            .iter()
            .map(|(_, name)| name.as_str())
            .filter(|name| is_bundle_id(name) && known_tool(name).is_none())
            .collect();
        self.resolve(&ids);
        let mut candidates = Vec::new();
        for (path, name) in paths {
            let apps = self.path_gate_apps(home, &name, &path);
            if let Some(app) = apps.iter().find(|app| ctx.known_running(app)) {
                ctx.note_held(&path, app);
                continue;
            }
            let owner = match known_tool(&name) {
                Some(tool) => Some(tool.owner.to_string()),
                None => self
                    .owner(&name)
                    .map(|owner| owner.executable)
                    .or_else(|| self.updater_apps(&name).first().cloned()),
            };
            let evidence = match owner {
                Some(name) => Evidence::OwningApp { name },
                None => Evidence::OwningAppUnknown,
            };
            candidates.push((path, evidence));
        }
        let path_refs: Vec<&Path> = candidates.iter().map(|(p, _)| p.as_path()).collect();
        let sizes = crate::clean::fs_safe::size_all_newest_checked(&path_refs, ctx);
        let out = candidates
            .into_iter()
            .zip(sizes)
            .map(|((path, owner), (size, newest))| cache_item(path, size, owner, newest))
            .collect();
        Ok(out)
    }
}

fn cache_item(path: PathBuf, size: u64, owner: Evidence, newest: Option<i64>) -> CleanItem {
    CleanItem {
        category_id: ID.to_string(),
        category_label: LABEL.to_string(),
        path,
        size,
        risk: RiskLevel::Review,
        // The newest file inside, so the Review row can say how long the cache sat unchanged.
        evidence: std::iter::once(owner)
            .chain(newest.map(|at| Evidence::Modified { at }))
            .collect(),
    }
}

impl CleanProvider for UserCaches {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Per-app caches in ~/Library/Caches that apps rebuild".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn item_apps(&self, path: &Path) -> Vec<String> {
        let home = home();
        // `check_item` looks for a headless Chrome; the one with windows keeps nothing here.
        if self.is_headless(home.as_deref(), path) {
            return Vec::new();
        }
        // A part of a vendor folder is gated by the vendor folder's name.
        let top = home
            .as_deref()
            .and_then(|h| path.strip_prefix(h.join(CACHES)).ok())
            .and_then(|rest| rest.components().next())
            .map(|first| first.as_os_str());
        match top.or(path.file_name()).and_then(|s| s.to_str()) {
            Some(name) => self.path_gate_apps(home.as_deref(), name, path),
            None => Vec::new(),
        }
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        if self.is_headless(home().as_deref(), path) {
            return headless_chrome::check(self.runner.as_ref(), path);
        }
        Ok(())
    }
    /// Asked whatever this scan lists: the run that moved it may have listed
    /// the headless cache.
    fn blocks_put_back(&self, path: &Path) -> Running {
        match home() {
            Some(home) if home.join(HEADLESS_CHROME).starts_with(path) => {
                headless_chrome::running(self.runner.as_ref())
            }
            _ => Running::Nobody,
        }
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let h = match home() {
            Some(h) => h,
            None => return Ok(Vec::new()),
        };
        self.list_home_caches(ctx, &h)
    }
}

/// The apps in `folders` and in the folders right below them. One that cannot
/// be read has no apps, so what they own stays unknown.
fn installed_apps(folders: &[PathBuf]) -> Vec<PathBuf> {
    let listed = |folder: &Path| -> Vec<PathBuf> {
        std::fs::read_dir(folder)
            .map(|entries| entries.flatten().map(|entry| entry.path()).collect())
            .unwrap_or_default()
    };
    let (mut apps, others): (Vec<_>, Vec<_>) = folders
        .iter()
        .flat_map(|folder| listed(folder))
        .partition(|path| has_app_extension(path));
    let below = others.iter().filter(|path| is_dir_safe(path));
    apps.extend(
        below
            .flat_map(|folder| listed(folder))
            .filter(|path| has_app_extension(path)),
    );
    // In one order, so the owner shown does not change between scans.
    apps.sort();
    apps
}

/// An IDE's system directory, or a vendor folder with one in it, is never
/// offered whole: beside caches that holds Local History, the user's edit
/// history, which nothing rebuilds. JetBrains' own is `jetbrains`'s to list;
/// any other (`Google/AndroidStudio*`) is found by the history folder itself.
/// A folder that cannot be listed could hold one, so it is not offered.
// ponytail: the vendor's other caches (`Google/Chrome`) go unoffered with
// it unless `browser-caches` claims folders inside it (`unclaimed` then
// lists it child by child); list it so always if that space is missed.
fn holds_ide_history(vendor: &Path) -> bool {
    vendor.file_name().is_some_and(|name| name == JETBRAINS)
        || is_dir_safe(&vendor.join(LOCAL_HISTORY))
        || (is_dir_safe(vendor)
            && std::fs::read_dir(vendor).map_or(true, |mut systems| {
                systems.any(|system| {
                    system.map_or(true, |s| is_dir_safe(&s.path().join(LOCAL_HISTORY)))
                })
            }))
}

/// `folder` when no `claimed` path is at, in or under it; nothing when it
/// is or lies in one; otherwise its children by the same rule, so only
/// what `browser-caches` does not offer is left. A folder that holds a
/// claimed path but is no real folder (a symlink) gives nothing.
fn unclaimed(ctx: &ScanContext<'_>, folder: &Path, claimed: &[PathBuf]) -> Vec<PathBuf> {
    if claimed.iter().any(|c| folder.starts_with(c)) {
        return Vec::new();
    }
    if !claimed.iter().any(|c| c.starts_with(folder)) {
        return vec![folder.to_path_buf()];
    }
    if !is_dir_safe(folder) {
        return Vec::new();
    }
    list_children(folder, ctx)
        .iter()
        .flat_map(|child| unclaimed(ctx, child, claimed))
        .collect()
}

/// A tool's cache folder holding its state (`TOOL_STATE`) is never offered
/// whole.
// ponytail: the tool's caches go unoffered with it; list such a folder's
// children one by one if that space is missed.
fn holds_tool_state(folder: &Path, name: &str) -> bool {
    TOOL_STATE
        .iter()
        .filter(|(tool, _)| tool.eq_ignore_ascii_case(name))
        .flat_map(|(_, state)| state.iter())
        .any(|state| std::fs::symlink_metadata(folder.join(state)).is_ok())
}

/// System daemon caches (`com.apple.bird`, `CloudKit`, ...) are not the
/// user's to clear.
pub(super) fn is_apple_cache(name: &str) -> bool {
    name.get(..APPLE_PREFIX.len())
        .is_some_and(|p| p.eq_ignore_ascii_case(APPLE_PREFIX))
        || APPLE_FOLDERS.iter().any(|f| f.eq_ignore_ascii_case(name))
}

/// Looks like a reverse-DNS bundle id. Checked before the name goes into a
/// Spotlight query, so only `[A-Za-z0-9.-]` ever reaches it.
pub(super) fn is_bundle_id(name: &str) -> bool {
    name.contains('.')
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'.' || b == b'-')
}

/// `com.microsoft.VSCode.ShipIt` -> `com.microsoft.VSCode`: one level up,
/// where a helper folder's app usually lives.
fn parent_id(id: &str) -> Option<&str> {
    id.rsplit_once('.')
        .map(|(parent, _)| parent)
        .filter(|parent| is_bundle_id(parent))
}

/// Fallback when no app resolves: the *last* dot segment of the folder name
/// (`pgrep -x` target) — best-effort, not airtight.
fn guess_app(name: &str) -> Option<&str> {
    let last_segment = name.rsplit('.').next().unwrap_or(name);
    (!last_segment.is_empty()).then_some(last_segment)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::process::test_support::MockChecker;
    use crate::runner::test_support::MockRunner;

    fn fixture(label: &str, names: &[&str]) -> PathBuf {
        let root =
            std::env::temp_dir().join(format!("tiny-user-caches-{label}-{}", std::process::id()));
        for name in names {
            std::fs::create_dir_all(root.join(name)).unwrap();
        }
        root
    }

    fn cleanup(root: &Path) {
        let _ = crate::clean::fs_safe::remove_recursive_safe(root);
    }

    /// The batched query for `ids`, as the provider builds it.
    fn query(ids: &[&str]) -> String {
        let clauses: Vec<_> = ids
            .iter()
            .map(|id| format!("kMDItemCFBundleIdentifier == '{id}'"))
            .collect();
        clauses.join(" || ")
    }

    /// Mocks the batched query for `ids` and one `plutil` read for VS Code.
    fn vscode_runner_for(ids: &[&str]) -> MockRunner {
        let query = query(ids);
        MockRunner::new()
            .with_exit(
                MDFIND,
                &["-attr", "kMDItemCFBundleIdentifier", &query],
                0,
                "/Applications/Visual Studio Code.app   kMDItemCFBundleIdentifier = com.microsoft.VSCode\n",
            )
            .with_exit(
                PLUTIL,
                &[
                    "-extract",
                    "CFBundleExecutable",
                    "raw",
                    "-o",
                    "-",
                    "/Applications/Visual Studio Code.app/Contents/Info.plist",
                ],
                0,
                "Code\n",
            )
    }

    /// VS Code's own folder: the queried ids are it and its parent.
    fn vscode_runner() -> MockRunner {
        vscode_runner_for(&["com.microsoft", "com.microsoft.VSCode"])
    }

    fn provider(runner: MockRunner) -> UserCaches {
        UserCaches::with_runner(Arc::new(runner))
    }

    fn names(items: &[CleanItem]) -> Vec<String> {
        items
            .iter()
            .map(|i| i.path.file_name().unwrap().to_string_lossy().into_owned())
            .collect()
    }

    #[test]
    fn apple_daemon_caches_are_never_offered() {
        let root = fixture(
            "apple",
            &[
                "com.apple.bird",
                "COM.APPLE.passd",
                "Animoji",
                "CloudKit",
                "FamilyCircle",
                "familycircled",
                "GeoServices",
                "PassKit",
                "Homebrew",
            ],
        );
        let m = MockChecker::none();
        let ctx = ScanContext::new(None, &m);
        let items = provider(MockRunner::new())
            .list_caches(&ctx, &root)
            .unwrap();
        assert_eq!(names(&items), vec!["Homebrew"]);
        cleanup(&root);
    }

    #[test]
    fn a_vendor_folder_holding_an_ides_local_history_is_never_offered() {
        let root = fixture(
            "ide-history",
            &["JetBrains", "Google", "Homebrew", "IdeaIC2019.3"],
        );
        let history = root.join("Google/AndroidStudio2025.1/LocalHistory");
        std::fs::create_dir_all(&history).unwrap();
        std::fs::create_dir_all(root.join("IdeaIC2019.3/LocalHistory")).unwrap();
        std::fs::create_dir_all(root.join("Google/Chrome")).unwrap();
        let m = MockChecker::none();
        let ctx = ScanContext::new(None, &m);
        let caches = provider(MockRunner::new());
        assert_eq!(
            names(&caches.list_caches(&ctx, &root).unwrap()),
            ["Homebrew"]
        );
        // A folder that cannot be listed might hold one: not offered either.
        let locked = root.join("Homebrew");
        let mode = |mode| std::fs::Permissions::from_mode(mode);
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&locked, mode(0o000)).unwrap();
        let listed = names(&caches.list_caches(&ctx, &root).unwrap());
        std::fs::set_permissions(&locked, mode(0o755)).unwrap();
        assert!(listed.is_empty(), "{listed:?}");
        // Without an IDE's history in it, the vendor's folder is a cache like any other.
        std::fs::remove_dir(&history).unwrap();
        assert_eq!(
            names(&caches.list_caches(&ctx, &root).unwrap()),
            ["Google", "Homebrew"]
        );
        cleanup(&root);
    }

    /// RP-04: Poetry's virtualenvs and Deno's localStorage and KV live in
    /// their cache folders by default.
    #[test]
    fn a_tool_folder_holding_its_state_is_never_offered() {
        let root = fixture("tool-state", &["pypoetry", "deno", "Homebrew"]);
        std::fs::create_dir_all(root.join("pypoetry/virtualenvs/app-py3.12")).unwrap();
        std::fs::create_dir_all(root.join("pypoetry/artifacts")).unwrap();
        std::fs::create_dir_all(root.join("deno/location_data/0a1b")).unwrap();
        std::fs::create_dir_all(root.join("deno/remote")).unwrap();
        let m = MockChecker::none();
        let ctx = ScanContext::new(None, &m);
        let caches = provider(MockRunner::new());
        assert_eq!(
            names(&caches.list_caches(&ctx, &root).unwrap()),
            ["Homebrew"]
        );
        // Without state in them, they are caches like any other.
        std::fs::remove_dir_all(root.join("pypoetry/virtualenvs")).unwrap();
        std::fs::remove_dir_all(root.join("deno/location_data")).unwrap();
        assert_eq!(
            names(&caches.list_caches(&ctx, &root).unwrap()),
            ["deno", "pypoetry", "Homebrew"]
        );
        cleanup(&root);
    }

    #[test]
    fn a_vendor_folder_is_gated_by_the_vendor_app() {
        let root = fixture("vendor", &["Google", "BraveSoftware"]);
        let chrome = MockChecker::with_running(["Google Chrome"]);
        let ctx = ScanContext::new(None, &chrome);
        let caches = provider(MockRunner::new());
        let items = caches.list_caches(&ctx, &root).unwrap();
        assert_eq!(names(&items), vec!["BraveSoftware"], "Chrome is running");
        assert_eq!(
            ctx.take_findings().held[&root.join("Google")],
            "Google Chrome"
        );
        assert_eq!(
            items[0].evidence,
            vec![Evidence::OwningApp {
                name: "Brave Browser".into()
            }]
        );
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        let items = caches.list_caches(&ctx, &root).unwrap();
        let google = items.iter().find(|i| i.path.ends_with("Google")).unwrap();
        assert_eq!(
            google.evidence,
            vec![Evidence::OwningApp {
                name: "Google Chrome".into()
            }]
        );
        assert_eq!(caches.item_apps(&google.path), vec!["Google Chrome"]);
        cleanup(&root);
    }

    #[test]
    fn a_running_sccache_server_holds_its_cache() {
        let root = fixture("sccache", &["Mozilla.sccache"]);
        let running = MockChecker::with_running(["sccache"]);
        let ctx = ScanContext::new(None, &running);
        let items = provider(MockRunner::new())
            .list_caches(&ctx, &root)
            .unwrap();
        assert!(items.is_empty());
        assert_eq!(
            ctx.take_findings().held[&root.join("Mozilla.sccache")],
            "sccache"
        );
        cleanup(&root);
    }

    #[test]
    fn a_resolved_executable_gates_the_cache_while_the_app_runs() {
        let root = fixture("running", &["com.microsoft.VSCode"]);
        let m = MockChecker::with_running(["Code"]);
        let ctx = ScanContext::new(None, &m);
        let items = provider(vscode_runner()).list_caches(&ctx, &root).unwrap();
        assert!(items.is_empty(), "Code is running");
        assert!(ctx.take_findings().roots.contains(&root));
        cleanup(&root);
    }

    #[test]
    fn a_resolved_app_that_is_idle_is_offered_with_its_executable() {
        let root = fixture("idle", &["com.microsoft.VSCode"]);
        let m = MockChecker::with_running(["VSCode"]);
        let ctx = ScanContext::new(None, &m);
        let items = provider(vscode_runner()).list_caches(&ctx, &root).unwrap();
        assert_eq!(names(&items), vec!["com.microsoft.VSCode"]);
        assert_eq!(
            items[0].evidence,
            vec![Evidence::OwningApp {
                name: "Code".into()
            }]
        );
        cleanup(&root);
    }

    #[test]
    fn a_cache_says_when_its_newest_file_changed() {
        use std::os::unix::fs::MetadataExt;
        let root = fixture("newest", &["com.example.Old", "com.example.Empty"]);
        let deep = root.join("com.example.Old/a/b");
        std::fs::create_dir_all(&deep).unwrap();
        std::fs::write(deep.join("blob"), b"cache").unwrap();
        let at = std::fs::symlink_metadata(deep.join("blob"))
            .unwrap()
            .mtime();
        let m = MockChecker::none();
        let ctx = ScanContext::new(None, &m);
        let items = provider(MockRunner::new())
            .list_caches(&ctx, &root)
            .unwrap();
        let old = items
            .iter()
            .find(|i| i.path.ends_with("com.example.Old"))
            .unwrap();
        assert_eq!(
            old.evidence,
            vec![Evidence::OwningAppUnknown, Evidence::Modified { at }]
        );
        // An empty folder has no file to date.
        let empty = items
            .iter()
            .find(|i| i.path.ends_with("com.example.Empty"))
            .unwrap();
        assert_eq!(empty.evidence, vec![Evidence::OwningAppUnknown]);
        cleanup(&root);
    }

    #[test]
    fn an_unresolved_name_is_offered_unknown_and_gated_by_the_guess() {
        let root = fixture("unknown", &["com.example.Idle", "com.example.Busy"]);
        let m = MockChecker::with_running(["Busy"]);
        let ctx = ScanContext::new(None, &m);
        let items = provider(MockRunner::new())
            .list_caches(&ctx, &root)
            .unwrap();
        assert_eq!(names(&items), vec!["com.example.Idle"]);
        assert_eq!(items[0].evidence, vec![Evidence::OwningAppUnknown]);
        cleanup(&root);
    }

    #[test]
    fn failed_tools_fall_back_to_the_guess_without_failing_the_category() {
        let root = fixture("fail", &["com.microsoft.VSCode"]);
        let query = query(&["com.microsoft", "com.microsoft.VSCode"]);
        let timeout = crate::runner::CommandError::Timeout {
            bin: MDFIND.into(),
            timeout_ms: 1,
        };
        let runner = MockRunner::new().with_output(
            MDFIND,
            &["-attr", "kMDItemCFBundleIdentifier", &query],
            Err(timeout),
        );
        let m = MockChecker::none();
        let ctx = ScanContext::new(None, &m);
        let caches = provider(runner);
        let items = caches.list_caches(&ctx, &root).unwrap();
        assert_eq!(items[0].evidence, vec![Evidence::OwningAppUnknown]);
        let path = root.join("com.microsoft.VSCode");
        assert_eq!(caches.item_apps(&path), vec!["VSCode"]);
        cleanup(&root);
    }

    #[test]
    fn a_failed_plutil_read_is_unresolved() {
        let query = query(&["com.microsoft", "com.microsoft.VSCode"]);
        let runner = MockRunner::new().with_exit(
            MDFIND,
            &["-attr", "kMDItemCFBundleIdentifier", &query],
            0,
            "/Applications/Visual Studio Code.app   kMDItemCFBundleIdentifier = com.microsoft.VSCode\n",
        );
        let caches = provider(runner);
        let path = Path::new("/c/com.microsoft.VSCode");
        assert_eq!(caches.item_apps(path), vec!["VSCode"]);
    }

    #[test]
    fn item_apps_names_the_executable_when_resolved_else_the_guess() {
        let caches = provider(vscode_runner());
        assert_eq!(
            caches.item_apps(Path::new("/c/com.microsoft.VSCode")),
            vec!["Code"]
        );
        assert_eq!(caches.item_apps(Path::new("/c/Homebrew")), vec!["brew"]);
        assert_eq!(
            caches.item_apps(Path::new("/c/Sparkle_generate_appcast")),
            vec!["Sparkle_generate_appcast"]
        );
        assert_eq!(
            caches.item_apps(Path::new("/c/com.apple.Safari")),
            vec!["Safari"]
        );
    }

    #[test]
    fn pips_folder_is_left_to_pip_cache_only_when_a_real_pip3_empties_it() {
        let root = fixture("tool-owned", &["pip", "Homebrew"]);
        let found = MockRunner::new().with_which("/opt/homebrew/bin/pip3");
        let caches = UserCaches::with_runner(Arc::new(found));
        let items = caches
            .list_caches(&ScanContext::unchecked(), &root)
            .unwrap();
        assert_eq!(names(&items), vec!["Homebrew"], "pip-cache owns it");
        // pyenv, conda or python.org: no real pip3, so it stays a plain cache.
        let shim_only = MockRunner::new()
            .with_which("pip3")
            .with_which("/usr/bin/pip3");
        let caches = UserCaches::with_runner(Arc::new(shim_only));
        let mut listed = names(
            &caches
                .list_caches(&ScanContext::unchecked(), &root)
                .unwrap(),
        );
        listed.sort();
        assert_eq!(listed, vec!["Homebrew", "pip"]);
    }

    #[test]
    fn discovery_resolves_all_ids_with_one_query_and_spawns_nothing_more_for_item_apps() {
        let root = fixture("spawns", &["com.example.A", "com.example.B", "Homebrew"]);
        let runner = Arc::new(MockRunner::new());
        let caches = UserCaches::with_runner(runner.clone());
        let m = MockChecker::none();
        let ctx = ScanContext::new(None, &m);
        let items = caches.list_caches(&ctx, &root).unwrap();
        for item in &items {
            caches.item_apps(&item.path);
        }
        let calls = runner.output_calls.lock().unwrap().clone();
        assert_eq!(calls.len(), 1, "{calls:?}");
        assert!(calls[0].contains("== 'com.example.A'"));
        assert!(calls[0].contains("== 'com.example.B'"));
        assert!(!calls[0].contains("Homebrew"));
        cleanup(&root);
    }

    fn shipit_runner() -> MockRunner {
        vscode_runner_for(&["com.microsoft.VSCode", "com.microsoft.VSCode.ShipIt"])
    }

    #[test]
    fn a_helper_folder_is_gated_by_its_parent_app_and_the_guess() {
        let root = fixture("shipit-run", &["com.microsoft.VSCode.ShipIt"]);
        let running = MockChecker::with_running(["Code"]);
        let ctx = ScanContext::new(None, &running);
        let items = provider(shipit_runner()).list_caches(&ctx, &root).unwrap();
        assert!(items.is_empty(), "Code is running");
        let running = MockChecker::with_running(["ShipIt"]);
        let ctx = ScanContext::new(None, &running);
        let items = provider(shipit_runner()).list_caches(&ctx, &root).unwrap();
        assert!(items.is_empty(), "the guess is checked too");
        cleanup(&root);
    }

    #[test]
    fn an_idle_helper_folder_is_offered_with_the_parent_executable() {
        let root = fixture("shipit-idle", &["com.microsoft.VSCode.ShipIt"]);
        let m = MockChecker::none();
        let ctx = ScanContext::new(None, &m);
        let caches = provider(shipit_runner());
        let items = caches.list_caches(&ctx, &root).unwrap();
        assert_eq!(
            items[0].evidence,
            vec![Evidence::OwningApp {
                name: "Code".into()
            }]
        );
        assert_eq!(caches.item_apps(&items[0].path), vec!["Code", "ShipIt"]);
        cleanup(&root);
    }

    #[test]
    fn a_folder_that_resolves_itself_ignores_its_parent() {
        let caches = provider(vscode_runner_for(&[
            "com.microsoft",
            "com.microsoft.VSCode",
        ]));
        let path = Path::new("/c/com.microsoft.VSCode");
        assert_eq!(caches.item_apps(path), vec!["Code"]);
    }

    #[test]
    fn long_id_lists_are_split_into_bounded_queries() {
        let runner = Arc::new(MockRunner::new());
        let caches = UserCaches::with_runner(runner.clone());
        let owned: Vec<String> = (0..120).map(|i| format!("com.example.App{i}")).collect();
        let ids: Vec<&str> = owned.iter().map(String::as_str).collect();
        caches.find_apps(&ids);
        let calls = runner.output_calls.lock().unwrap().clone();
        assert_eq!(calls.len(), 3, "{calls:?}");
        for call in &calls {
            assert!(call.matches(" == '").count() <= QUERY_CHUNK);
        }
    }

    #[test]
    fn only_bundle_id_shaped_names_reach_the_query() {
        assert!(is_bundle_id("com.microsoft.VSCode"));
        assert!(is_bundle_id("org.gonhanh.GoNhanh"));
        for bad in ["Homebrew", "a'b.c", "x.y z", "a.b') || ('1", "ünï.code", ""] {
            assert!(!is_bundle_id(bad), "{bad}");
        }
    }

    /// An app that electron-updater updates, as its bundle says where the
    /// updates go.
    fn electron_app(apps: &Path, file: &str, line: &str) {
        let resources = apps.join(file).join("Contents/Resources");
        std::fs::create_dir_all(&resources).unwrap();
        std::fs::write(
            resources.join("app-update.yml"),
            format!("provider: generic\n{line}\n"),
        )
        .unwrap();
    }

    fn knowing_apps(apps: &Path) -> UserCaches {
        UserCaches {
            app_folders: vec![apps.to_path_buf()],
            ..provider(MockRunner::new())
        }
    }

    #[test]
    fn an_installed_apps_updater_folder_is_that_apps() {
        let dir = tempfile::tempdir().unwrap();
        let (apps, root) = (dir.path().join("Applications"), dir.path().join("Caches"));
        electron_app(
            &apps,
            "Fixture Notes.app",
            "updaterCacheDirName: fixture-notes-updater",
        );
        // In a folder of its own, and another letter case than the disk's.
        electron_app(
            &apps,
            "Suite/Paint.app",
            "updaterCacheDirName: 'Paint-Updater'",
        );
        for name in ["fixture-notes-updater", "paint-updater", "gone-updater"] {
            std::fs::create_dir_all(root.join(name)).unwrap();
        }
        let none = MockChecker::none();
        let caches = knowing_apps(&apps);
        let items = caches
            .list_caches(&ScanContext::new(None, &none), &root)
            .unwrap();
        let owner = |name: &str| {
            let item = items.iter().find(|item| item.path.ends_with(name)).unwrap();
            item.evidence[0].clone()
        };
        let app = |name: &str| Evidence::OwningApp { name: name.into() };
        assert_eq!(owner("fixture-notes-updater"), app("Fixture Notes"));
        assert_eq!(owner("paint-updater"), app("Paint"));
        // No installed app names it: as unknown as before.
        assert_eq!(owner("gone-updater"), Evidence::OwningAppUnknown);
    }

    #[test]
    fn an_updater_folder_waits_for_every_app_that_names_it() {
        let dir = tempfile::tempdir().unwrap();
        let (apps, root) = (dir.path().join("Applications"), dir.path().join("Caches"));
        for file in ["Chat.app", "Chat Beta.app"] {
            electron_app(&apps, file, "updaterCacheDirName: chat-updater");
        }
        let folder = root.join("chat-updater");
        std::fs::create_dir_all(&folder).unwrap();
        // A fresh provider, as at the run.
        let gate = knowing_apps(&apps).item_apps(&folder);
        for app in ["Chat", "Chat Beta"] {
            assert!(gate.iter().any(|name| name == app), "{app}: {gate:?}");
            let running = MockChecker::with_running([app]);
            let ctx = ScanContext::new(None, &running);
            let items = knowing_apps(&apps).list_caches(&ctx, &root).unwrap();
            assert!(items.is_empty(), "{app} runs");
        }
    }

    #[test]
    fn an_updater_name_that_is_a_path_claims_nothing() {
        let dir = tempfile::tempdir().unwrap();
        let apps = dir.path().join("Applications");
        for (file, line) in [
            ("A.app", "updaterCacheDirName: ../victim"),
            ("B.app", "updaterCacheDirName: deep/victim"),
            ("C.app", "updaterCacheDirName:"),
            ("D.app", "  updaterCacheDirName: victim"),
        ] {
            electron_app(&apps, file, line);
        }
        assert!(knowing_apps(&apps).updater_apps("victim").is_empty());
    }

    /// F2: a folder a known tool owns names the tool, asks Spotlight
    /// nothing and is deleted in Permanent mode; one no table and no app
    /// claims still goes to the Trash in every mode (#32).
    #[test]
    fn a_known_tools_cache_has_an_owner_and_is_deleted_in_permanent_mode() {
        use crate::clean::trash_plan::{removal_for, DeleteMode, Removal};
        let mut names: Vec<&str> = KNOWN_TOOLS.iter().map(|t| t.folder).collect();
        names.extend(["tinysift-release", "Sparkle_generate_appcast"]);
        let root = fixture("known-tools", &names);
        let runner = Arc::new(MockRunner::new());
        let caches = UserCaches::with_runner(runner.clone());
        let m = MockChecker::none();
        let ctx = ScanContext::new(None, &m);
        let items = caches.list_caches(&ctx, &root).unwrap();
        let route = |item: &CleanItem| removal_for(item, &[], DeleteMode::Permanent, None);
        for tool in KNOWN_TOOLS {
            let item = items
                .iter()
                .find(|i| i.path.ends_with(tool.folder))
                .unwrap_or_else(|| panic!("{} not offered", tool.folder));
            assert_eq!(
                item.evidence,
                vec![Evidence::OwningApp {
                    name: tool.owner.into()
                }],
                "{}",
                tool.folder
            );
            assert_eq!(route(item), Removal::Delete, "{}", tool.folder);
            assert!(!tool.processes.is_empty(), "{} is never gated", tool.folder);
            assert_eq!(
                caches.item_apps(&item.path),
                tool.processes.to_vec(),
                "{}",
                tool.folder
            );
        }
        for unknown in ["tinysift-release", "Sparkle_generate_appcast"] {
            let item = items.iter().find(|i| i.path.ends_with(unknown)).unwrap();
            assert_eq!(item.evidence, vec![Evidence::OwningAppUnknown]);
            for mode in [DeleteMode::Trash, DeleteMode::Permanent] {
                assert_eq!(
                    removal_for(item, &[], mode, None),
                    Removal::MoveToTrash,
                    "{unknown}"
                );
            }
        }
        // `org.swift.swiftpm` looks like a bundle id, but the table answers.
        let calls = runner.output_calls.lock().unwrap().clone();
        assert!(calls.iter().all(|c| !c.contains("swiftpm")), "{calls:?}");
        cleanup(&root);
    }

    #[test]
    fn a_known_tools_cache_is_left_out_while_the_tool_runs() {
        let root = fixture("known-tool-running", &["org.swift.swiftpm", "Homebrew"]);
        let xcode = MockChecker::with_running(["Xcode"]);
        let ctx = ScanContext::new(None, &xcode);
        let items = provider(MockRunner::new())
            .list_caches(&ctx, &root)
            .unwrap();
        assert_eq!(names(&items), vec!["Homebrew"], "Xcode resolves packages");
        cleanup(&root);
    }

    /// D4: a path `go-cache` or `yarn` lists is not offered here too, and
    /// the rest of Yarn's folder still is. Fails when a `user-caches` item is,
    /// holds or lies in another category's item.
    #[test]
    fn no_item_overlaps_a_tool_categorys_path() {
        use crate::clean::providers::dev_caches::YarnCache;
        use crate::clean::providers::go_cache::GoCache;
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let caches = h.join(CACHES);
        for dir in [
            "go-build/00",
            "Yarn/v6/npm-x",
            "Yarn/other",
            "Homebrew/downloads",
        ] {
            std::fs::create_dir_all(caches.join(dir)).unwrap();
            std::fs::write(caches.join(dir).join("blob"), [1u8; 64]).unwrap();
        }
        std::fs::create_dir_all(h.join("go/pkg/mod")).unwrap();
        let printed = |rel: &str| format!("{}\n", h.join(rel).display());
        let runner = Arc::new(
            MockRunner::new()
                .with_which("go")
                .with_which("yarn")
                .with_exit(
                    "go",
                    &["env", "GOCACHE"],
                    0,
                    &printed("Library/Caches/go-build"),
                )
                .with_exit("go", &["env", "GOMODCACHE"], 0, &printed("go/pkg/mod"))
                .with_exit(
                    "yarn",
                    &["cache", "dir"],
                    0,
                    &printed("Library/Caches/Yarn/v6"),
                ),
        );
        let m = MockChecker::none();
        let ctx = ScanContext::new(None, &m);
        let ours = UserCaches::with_runner(runner.clone())
            .list_home_caches(&ctx, h)
            .unwrap();
        let mut theirs = GoCache::with_runner(runner.clone()).discover(&ctx).unwrap();
        theirs.extend(
            YarnCache::with_runner(runner.clone())
                .discover(&ctx)
                .unwrap(),
        );
        assert_eq!(theirs.len(), 3, "{theirs:?}");
        for mine in &ours {
            for other in &theirs {
                assert!(
                    !mine.path.starts_with(&other.path) && !other.path.starts_with(&mine.path),
                    "{} overlaps {}'s {}",
                    mine.path.display(),
                    other.category_id,
                    other.path.display()
                );
            }
        }
        let mut offered: Vec<_> = ours
            .iter()
            .map(|i| i.path.strip_prefix(&caches).unwrap().display().to_string())
            .collect();
        offered.sort();
        assert_eq!(offered, ["Homebrew", "Yarn/other"]);
        // Without the tools, nobody else lists them: they stay ordinary caches.
        let alone = UserCaches::with_runner(Arc::new(MockRunner::new()))
            .list_home_caches(&ctx, h)
            .unwrap();
        assert_eq!(names(&alone).len(), 3, "{:?}", names(&alone));
    }

    /// A store kept in `~/Library/Caches` goes with no folder around it, also
    /// when no pnpm can clean it.
    #[test]
    fn a_pnpm_store_in_the_caches_is_never_part_of_an_item() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let folder = h.join(CACHES).join("pnpm");
        let (v10, v11) = (folder.join("store/v10"), folder.join("store/v11"));
        for part in [
            v10.join("files"),
            v11.join("files"),
            folder.join("metadata"),
        ] {
            std::fs::create_dir_all(&part).unwrap();
            std::fs::write(part.join("f"), [1u8; 8192]).unwrap();
        }
        let runner = || {
            let path = format!("{}\n", v11.display());
            Arc::new(MockRunner::new().with_which("pnpm").with_exit(
                "pnpm",
                &["store", "path"],
                0,
                &path,
            ))
        };
        let scan = |every: bool| {
            let options = CleanOptions {
                every_pnpm_store: every,
                ..CleanOptions::default()
            };
            let caches = UserCaches::with_options(&options, runner(), SharedStores::default());
            let items = caches
                .list_home_caches(&ScanContext::unchecked(), h)
                .unwrap();
            items.into_iter().map(|item| item.path).collect::<Vec<_>>()
        };
        assert_eq!(scan(false), std::slice::from_ref(&folder));
        assert_eq!(scan(true), [folder.join("metadata")]);
    }

    /// An open Chrome holds its own caches, not what headless runs left, once
    /// the scan asks for those on their own.
    #[test]
    fn headless_leftovers_are_listed_apart_from_an_open_chrome() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let headless = h.join(HEADLESS_CHROME);
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(2 * 86_400);
        for folder in [
            headless.join("scoped_dir1/Default/Cache"),
            h.join(CACHES).join("Google/Other"),
        ] {
            std::fs::create_dir_all(&folder).unwrap();
            let file = std::fs::File::create(folder.join("data_0")).unwrap();
            std::io::Write::write_all(&mut &file, &[1u8; 8192]).unwrap();
            file.set_modified(old).unwrap();
        }
        let chrome = MockChecker::with_running(["Google Chrome"]);
        let scan = |on: bool, pgrep: i32| {
            let options = CleanOptions {
                headless_chrome: on,
                ..CleanOptions::default()
            };
            let runner = MockRunner::new().with_exit(
                crate::clean::process::PGREP,
                &["-a", "-f", "--", headless_chrome::HEADLESS_COMMAND_LINE],
                pgrep,
                "",
            );
            let caches =
                UserCaches::with_options(&options, Arc::new(runner), SharedStores::default());
            let ctx = ScanContext::new(None, &chrome);
            let items = caches.list_home_caches(&ctx, h).unwrap();
            let paths: Vec<PathBuf> = items.into_iter().map(|item| item.path).collect();
            (caches, paths, ctx.take_findings())
        };
        let google = h.join(CACHES).join("Google");
        let (off, offered, findings) = scan(false, 1);
        assert!(offered.is_empty());
        assert_eq!(findings.held.keys().collect::<Vec<_>>(), [&google]);
        assert!(!off.is_headless(Some(h), &headless));

        let (on, offered, findings) = scan(true, 1);
        assert_eq!(offered, std::slice::from_ref(&headless));
        assert_eq!(
            findings.held.keys().collect::<Vec<_>>(),
            [&google.join("Other")]
        );
        assert!(on.is_headless(Some(h), &headless));
        assert!(!on.is_headless(Some(h), &google.join("Other")));

        let (_, offered, findings) = scan(true, 0);
        assert!(offered.is_empty());
        assert_eq!(findings.locked[0].path, headless);
        assert!(!findings.held.contains_key(&headless));
    }

    #[test]
    fn a_failed_probe_keeps_the_path_for_execution_to_recheck() {
        use crate::clean::process::test_support::FailingProbe;
        let root = fixture("probe", &["com.example.Safari"]);
        let ctx = ScanContext::new(None, &FailingProbe);
        let items = provider(MockRunner::new())
            .list_caches(&ctx, &root)
            .unwrap();
        assert_eq!(items.len(), 1);
        cleanup(&root);
    }
}
