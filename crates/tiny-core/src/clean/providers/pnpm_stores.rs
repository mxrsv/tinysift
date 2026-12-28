//! Every pnpm store on this Mac, each with an installed pnpm that prunes it
//! (`CleanOptions::every_pnpm_store`).
//!
//! pnpm keeps one store per format (`store/v10`, `store/v11`) and each release
//! reads only its own, so the pnpm found first leaves the others growing. A
//! store is never deleted as a folder: from `v11` on, its `links` holds the
//! packages that global installs and some projects point into. Only the
//! `store prune` of a pnpm that names the store as its own knows what is
//! still used there. Nothing here downloads a pnpm.

use std::collections::BTreeSet;
use std::io;
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, OnceLock};

use super::dev_caches::tool_path;
use super::run_tool;
use crate::clean::fs_safe::is_dir_safe;
use crate::clean::scan_context::LockReason;
use crate::runner::{is_executable, CommandRunner};

/// pnpm's home on macOS, and its default store in it.
const PNPM_HOME: &str = "Library/pnpm";
pub(super) const DEFAULT_STORES: &str = "Library/pnpm/store";
const STORE_PATH: &[&str] = &["store", "path"];

/// Where installs live that carry their version in their path: the folder of
/// versions, and what to run below one. Corepack's pnpm 12 is a script, not
/// executable, that downloads the program into its package's own folder, so
/// only the program counts.
const VERSIONED: &[(&str, &[&str])] = &[
    (
        ".cache/node/corepack/v1/pnpm",
        &["pnpm-native", "bin/pnpm.mjs", "bin/pnpm.cjs"],
    ),
    ("Library/pnpm/.tools/pnpm", &["bin/pnpm"]),
    (
        "Library/pnpm/.tools/@pnpm+macos-arm64",
        &["bin/pnpm", "pnpm"],
    ),
    ("Library/pnpm/.tools/@pnpm+macos-x64", &["bin/pnpm", "pnpm"]),
    (".local/share/mise/installs/pnpm", &["pnpm", "bin/pnpm"]),
];

/// Installs outside the home. The tests see none, so that one on the Mac that
/// runs them never answers.
const SYSTEM: &[&str] = if cfg!(test) {
    &[]
} else {
    &["/opt/homebrew/bin/pnpm", "/usr/local/bin/pnpm"]
};

/// A store and the pnpm that names it as its own; `None` when no installed
/// pnpm does.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) struct Store {
    pub path: PathBuf,
    pub pnpm: Option<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub(super) struct Found {
    /// Sorted by path.
    pub stores: Vec<Store>,
    pub unasked: Unasked,
}

/// What came of the pnpms that named no store: one without a pnpm may be theirs.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub(super) struct Unasked {
    /// Why one could not run or was stopped.
    pub failed: Option<String>,
    /// One ran and gave no path: its Node is missing, or its program was never
    /// downloaded.
    pub silent: Option<String>,
}

impl Unasked {
    pub fn why(&self) -> Option<String> {
        let silent = || Some(format!("{} did not name its store", self.silent.as_ref()?));
        self.failed.clone().or_else(silent)
    }
}

/// One scan's search, which the store's own category and the one that lists
/// the folder a store may lie in both need.
pub(super) type SharedStores = Arc<OnceLock<Found>>;

/// Every store found. Installed pnpms are asked until each store on disk has
/// one, so a Mac with one store runs one command.
pub(super) fn stores(
    runner: &dyn CommandRunner,
    home: &Path,
    cancelled: &dyn Fn() -> bool,
) -> Found {
    let mut folders = BTreeSet::from([home.join(DEFAULT_STORES)]);
    let in_caches = cache_stores(home);
    let on_disk = |folders: &BTreeSet<PathBuf>| {
        let mut stores: BTreeSet<PathBuf> = in_caches.iter().cloned().collect();
        stores.extend(folders.iter().flat_map(|folder| stores_in(folder)));
        stores
    };
    let mut owned: Vec<Store> = Vec::new();
    let unasked = ask(runner, home, cancelled, &mut |pnpm, path| {
        if let Some(parent) = path.parent() {
            folders.insert(parent.to_path_buf());
        }
        if is_dir_safe(&path) && !owned.iter().any(|store| store.path == path) {
            owned.push(Store {
                path,
                pnpm: Some(pnpm.to_string()),
            });
        }
        on_disk(&folders)
            .iter()
            .all(|found| owned.iter().any(|store| store.path == *found))
    });
    for path in on_disk(&folders) {
        if !owned.iter().any(|store| store.path == path) {
            owned.push(Store { path, pnpm: None });
        }
    }
    owned.sort_by(|a, b| a.path.cmp(&b.path));
    Found {
        stores: owned,
        unasked,
    }
}

/// Whether [`stores`] could find one: a store where it looks, or an installed
/// pnpm to ask. Runs nothing.
pub(super) fn may_exist(home: &Path) -> bool {
    is_dir_safe(&home.join(DEFAULT_STORES))
        || !versioned(home).is_empty()
        || !plain(home).is_empty()
        || !cache_stores(home).is_empty()
}

/// The installed pnpm that names `store` as its own now, or why none does.
pub(super) fn pnpm_of(
    runner: &dyn CommandRunner,
    home: &Path,
    store: &Path,
) -> Result<String, String> {
    let mut found = None;
    let unasked = ask(runner, home, &|| false, &mut |pnpm, path| {
        if path == store {
            found = Some(pnpm.to_string());
        }
        found.is_some()
    });
    found.ok_or_else(|| {
        let none = || "no installed pnpm uses this store now".to_string();
        unasked.why().unwrap_or_else(none)
    })
}

/// The release each of `pnpms` is, asked at the same time.
pub(super) fn releases(runner: &dyn CommandRunner, pnpms: &[&str]) -> Vec<Option<String>> {
    at_once(pnpms, |pnpm| release(runner, pnpm))
}

/// `12.18`, the release `pnpm` is; `None` when it does not say.
fn release(runner: &dyn CommandRunner, pnpm: &str) -> Option<String> {
    let output = run_tool(runner, pnpm, &["--version"]).ok()?;
    let version = version(output.stdout.trim()).filter(|_| output.success())?;
    match version[..] {
        [major, minor, ..] => Some(format!("{major}.{minor}")),
        _ => None,
    }
}

/// Why a prune of `store` could drop packages a project still needs. A prune
/// removes what no project in the store's list links to, and drops from that
/// list each project whose folder it cannot find.
pub(super) fn unsafe_to_prune(
    store: &Path,
    volumes: &Path,
    is_mounted: &dyn Fn(&Path) -> bool,
) -> Option<LockReason> {
    let unknown = |detail: String| Some(LockReason::Unknown { detail });
    // pnpm 10 fills `links` only only for who asks, and not every release of it
    // writes the project down.
    let format = store.file_name().and_then(|name| format_of(name.to_str()?));
    if format.is_none_or(|format| format < 11) && !children(&store.join("links")).is_empty() {
        return unknown("projects its pnpm did not record may link into it".into());
    }
    let list = store.join("projects");
    let projects = match std::fs::read_dir(&list) {
        Ok(projects) => projects,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return None,
        Err(error) => return unknown(format!("its list of projects could not be read: {error}")),
    };
    for entry in projects {
        let entry = match entry {
            Ok(entry) => entry,
            Err(error) => {
                return unknown(format!("its list of projects could not be read: {error}"))
            }
        };
        // Each entry is a link to the project's folder, absolute or relative
        // to the list by release; anything else names no project.
        let Ok(link) = std::fs::read_link(entry.path()) else {
            continue;
        };
        let project = follow(&list.join(link));
        if let Ok(inside) = project.strip_prefix(volumes) {
            if let Some(drive) = inside.components().next() {
                if !is_mounted(&volumes.join(drive)) {
                    return Some(LockReason::DriveDisconnected {
                        drive: drive.as_os_str().to_string_lossy().into_owned(),
                    });
                }
            }
        }
        // A pnpm before 11.29 takes a project it may not read for one that
        // uses nothing.
        for folder in [project.join("node_modules"), project] {
            match std::fs::read_dir(&folder) {
                Ok(_) => {}
                Err(error) if is_absent(&error) => {}
                Err(error) => {
                    return unknown(format!("{} could not be read: {error}", folder.display()))
                }
            }
        }
    }
    None
}

fn is_absent(error: &io::Error) -> bool {
    matches!(
        error.kind(),
        io::ErrorKind::NotFound | io::ErrorKind::NotADirectory
    )
}

/// Whether another drive is mounted at `drive`, a folder of `/Volumes`: a
/// plain folder left there by a program that wrote to a missing drive is not
/// one. The startup disk is a link to `/`.
pub(super) fn is_mounted(drive: &Path) -> bool {
    let (Ok(found), Some(Ok(parent))) = (
        std::fs::symlink_metadata(drive),
        drive.parent().map(std::fs::symlink_metadata),
    ) else {
        return false;
    };
    found.file_type().is_symlink() || found.dev() != parent.dev()
}

/// `path` with its links and `..` followed as far as folders exist, and the
/// rest kept as written: where a folder on a missing drive would be.
fn follow(path: &Path) -> PathBuf {
    /// As many as macOS follows (`MAXSYMLINKS`).
    const MOST_LINKS: usize = 32;
    let mut links = 0;
    let mut at = PathBuf::new();
    let mut rest: Vec<PathBuf> = parts(path);
    while let Some(part) = rest.pop() {
        if part == Path::new("..") {
            at.pop();
            continue;
        }
        let next = at.join(&part);
        match std::fs::read_link(&next) {
            Ok(target) if links < MOST_LINKS => {
                links += 1;
                rest.extend(parts(&target));
            }
            _ => at = next,
        }
    }
    at
}

/// The components of `path`, last first; joining `/` starts over from the root.
fn parts(path: &Path) -> Vec<PathBuf> {
    path.components()
        .rev()
        .filter(|part| *part != Component::CurDir)
        .map(|part| PathBuf::from(part.as_os_str()))
        .collect()
}

/// Asks the installed pnpms for their store until `done` says so: the first
/// alone (the one the app finds, if any), then in one round the newest of each
/// major version and the ones whose path does not say a version. A pnpm that does not answer
/// gives way, in a round after it, to the next newest of its major version. A
/// round lasts as long as its slowest pnpm, at most `TOOL_TIMEOUT`.
fn ask(
    runner: &dyn CommandRunner,
    home: &Path,
    cancelled: &dyn Fn() -> bool,
    done: &mut dyn FnMut(&str, PathBuf) -> bool,
) -> Unasked {
    let mut unasked = Unasked::default();
    let bare = runner.which("pnpm").then(|| (None, "pnpm".to_string()));
    let versioned = versioned(home)
        .into_iter()
        .map(|(version, path)| (version.first().copied(), path));
    let plain = plain(home).into_iter().map(|path| (None, path));
    let mut waiting: Vec<(Option<u64>, String)> =
        bare.into_iter().chain(versioned).chain(plain).collect();
    let mut first = true;
    while !waiting.is_empty() && !cancelled() {
        let mut majors: BTreeSet<u64> = BTreeSet::new();
        let (round, later): (Vec<_>, Vec<_>) =
            waiting
                .into_iter()
                .enumerate()
                .partition(|(at, (major, _))| {
                    if first {
                        *at == 0
                    } else {
                        major.is_none_or(|major| majors.insert(major))
                    }
                });
        first = false;
        waiting = later.into_iter().map(|(_, pnpm)| pnpm).collect();
        let answers = at_once(&round, |(_, (_, pnpm))| {
            tool_path(runner, pnpm, STORE_PATH).map_err(|error| error.to_string())
        });
        for ((_, (major, pnpm)), answer) in round.into_iter().zip(answers) {
            let path = match answer {
                Ok(Some(path)) if path.is_absolute() => path,
                Ok(_) => {
                    unasked.silent.get_or_insert(pnpm);
                    continue;
                }
                Err(error) => {
                    unasked.failed.get_or_insert(error);
                    continue;
                }
            };
            if major.is_some() {
                waiting.retain(|(other, _)| *other != major);
            }
            if done(&pnpm, path) {
                return unasked;
            }
        }
    }
    unasked
}

/// `ask` of each of `these` at the same time, answers in their order: each
/// starts a pnpm, most of whose time is Node's start.
fn at_once<T: Sync, A: Send>(these: &[T], ask: impl Fn(&T) -> A + Sync) -> Vec<A> {
    let ask = &ask;
    std::thread::scope(|scope| {
        let running: Vec<_> = these
            .iter()
            .map(|one| scope.spawn(move || ask(one)))
            .collect();
        running
            .into_iter()
            .map(|thread| {
                thread
                    .join()
                    .unwrap_or_else(|panic| std::panic::resume_unwind(panic))
            })
            .collect()
    })
}

/// Installs whose path names their version, newest first.
fn versioned(home: &Path) -> Vec<(Vec<u64>, String)> {
    let mut found = Vec::new();
    let mut add = |versions: &Path, programs: &dyn Fn(&Path) -> Vec<PathBuf>| {
        for folder in children(versions) {
            let Some(version) = folder
                .file_name()
                .and_then(|n| n.to_str())
                .and_then(version)
            else {
                continue;
            };
            let program = programs(&folder).into_iter().find(|p| is_executable(p));
            if let Some(path) = program.as_deref().and_then(Path::to_str) {
                found.push((version, path.to_string()));
            }
        }
    };
    for (versions, programs) in VERSIONED {
        add(&home.join(versions), &|folder| {
            programs
                .iter()
                .map(|program| folder.join(program))
                .collect()
        });
    }
    // The releases projects pin: pnpm 12 keeps them in a store of their own,
    // pnpm 11 in the usual one.
    let pinned = ["package-manager-store", "store"].map(|store| home.join(PNPM_HOME).join(store));
    for format in pinned.iter().flat_map(|store| children(store)) {
        // pnpm 12 is the package `pnpm`; the programs before it were `@pnpm/exe`.
        for package in ["links/@pnpm/exe", "links/@/pnpm"] {
            add(&format.join(package), &|folder| {
                children(folder)
                    .into_iter()
                    .map(|build| build.join("bin/pnpm"))
                    .collect()
            });
        }
    }
    found.sort_by(|a, b| b.cmp(a));
    found
}

/// Installs at a fixed path that says no version.
fn plain(home: &Path) -> Vec<String> {
    ["pnpm", "bin/pnpm"]
        .iter()
        .map(|program| home.join(PNPM_HOME).join(program))
        .chain(SYSTEM.iter().map(PathBuf::from))
        .filter(|path| is_executable(path))
        .filter_map(|path| path.to_str().map(String::from))
        .collect()
}

/// The stores in `~/Library/Caches` by their shape. No pnpm may name one any
/// more, and App Caches must not take it for a plain cache.
fn cache_stores(home: &Path) -> Vec<PathBuf> {
    let caches = home.join("Library/Caches");
    let named = |path: &PathBuf| {
        let name = path.file_name().unwrap_or_default().to_string_lossy();
        name == "store" || name.contains("pnpm")
    };
    let mut stores = stores_in(&caches);
    for folder in children(&caches).iter().filter(|path| is_dir_safe(path)) {
        let inside = children(folder);
        // Below the first level by name only: some caches hold thousands of folders.
        let nested = inside
            .iter()
            .filter(|path| named(path) && is_dir_safe(path));
        stores.extend(nested.flat_map(|path| stores_in(path)));
        stores.extend(inside.into_iter().filter(|path| is_store(path)));
    }
    stores.retain(|store| holds_packages(store));
    stores
}

/// Whether `store` files its content as pnpm does, by the first two digits
/// of its hash (`files/0a`): any app may keep a cache in `v1/files`.
fn holds_packages(store: &Path) -> bool {
    children(&store.join("files")).iter().any(|path| {
        let name = path.file_name().unwrap_or_default().as_encoded_bytes();
        name.len() == 2 && name.iter().all(u8::is_ascii_hexdigit) && is_dir_safe(path)
    })
}

/// The stores in `folder`: real folders named by their format (`v11`) that
/// hold what every pnpm store holds.
fn stores_in(folder: &Path) -> Vec<PathBuf> {
    children(folder)
        .into_iter()
        .filter(|path| is_store(path))
        .collect()
}

fn is_store(path: &Path) -> bool {
    path.file_name()
        .and_then(|name| format_of(name.to_str()?))
        .is_some()
        && is_dir_safe(path)
        && is_dir_safe(&path.join("files"))
}

/// 11 for `v11`.
fn format_of(name: &str) -> Option<u32> {
    let digits = name.strip_prefix('v')?;
    let is_number = digits.bytes().all(|b| b.is_ascii_digit());
    is_number.then(|| digits.parse().ok()).flatten()
}

/// `12.18.0` as numbers; `None` for a pre-release or anything else.
fn version(name: &str) -> Option<Vec<u64>> {
    name.split('.').map(|part| part.parse().ok()).collect()
}

/// What `folder` lists, sorted; nothing when it cannot be read.
fn children(folder: &Path) -> Vec<PathBuf> {
    let mut paths: Vec<PathBuf> = std::fs::read_dir(folder)
        .map(|entries| entries.flatten().map(|entry| entry.path()).collect())
        .unwrap_or_default();
    paths.sort();
    paths
}

#[cfg(test)]
mod tests;
