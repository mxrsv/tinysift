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
use std::path::{Path, PathBuf};

use super::dev_caches::tool_path;
use super::run_tool;
use crate::clean::fs_safe::is_dir_safe;
use crate::runner::{is_executable, CommandRunner};

/// pnpm's home on macOS, and its default store in it.
const PNPM_HOME: &str = "Library/pnpm";
pub(super) const DEFAULT_STORES: &str = "Library/pnpm/store";
const STORE_PATH: &[&str] = &["store", "path"];

/// Where installs live that carry their version in their path: the folder of
/// versions, and what to run below one. Corepack's pnpm 12 is a script that
/// downloads the program beside it, so only the program counts.
const VERSIONED: &[(&str, &[&str])] = &[
    (
        ".cache/node/corepack/v1/pnpm",
        &["bin/pnpm-native", "bin/pnpm.mjs", "bin/pnpm.cjs"],
    ),
    ("Library/pnpm/.tools/pnpm", &["bin/pnpm"]),
    (
        "Library/pnpm/.tools/@pnpm+macos-arm64",
        &["bin/pnpm", "pnpm"],
    ),
    ("Library/pnpm/.tools/@pnpm+macos-x64", &["bin/pnpm", "pnpm"]),
    (".local/share/mise/installs/pnpm", &["pnpm", "bin/pnpm"]),
];

/// A store and the pnpm that names it as its own; `None` when no installed
/// pnpm does.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) struct Store {
    pub path: PathBuf,
    pub pnpm: Option<String>,
}

/// Every store found, sorted by path. Installed pnpms are asked until each
/// store on disk has one, so a Mac with one store runs one command.
pub(super) fn stores(
    runner: &dyn CommandRunner,
    home: &Path,
    cancelled: &dyn Fn() -> bool,
) -> Vec<Store> {
    let mut folders = BTreeSet::from([home.join(DEFAULT_STORES)]);
    let mut owned: Vec<Store> = Vec::new();
    ask(runner, home, &mut |pnpm, path| {
        if let Some(parent) = path.parent() {
            folders.insert(parent.to_path_buf());
        }
        if is_dir_safe(&path) && !owned.iter().any(|store| store.path == path) {
            owned.push(Store {
                path,
                pnpm: Some(pnpm.to_string()),
            });
        }
        let all_owned = folders
            .iter()
            .flat_map(|folder| stores_in(folder))
            .all(|found| owned.iter().any(|store| store.path == found));
        cancelled() || all_owned
    });
    for path in folders.iter().flat_map(|folder| stores_in(folder)) {
        if !owned.iter().any(|store| store.path == path) {
            owned.push(Store { path, pnpm: None });
        }
    }
    owned.sort_by(|a, b| a.path.cmp(&b.path));
    owned
}

/// The installed pnpm that names `store` as its own now.
pub(super) fn pnpm_of(runner: &dyn CommandRunner, home: &Path, store: &Path) -> Option<String> {
    let mut found = None;
    ask(runner, home, &mut |pnpm, path| {
        if path == store {
            found = Some(pnpm.to_string());
        }
        found.is_some()
    });
    found
}

/// `12.18`, the release `pnpm` is; `None` when it does not say.
pub(super) fn release(runner: &dyn CommandRunner, pnpm: &str) -> Option<String> {
    let output = run_tool(runner, pnpm, &["--version"]).ok()?;
    let version = version(output.stdout.trim()).filter(|_| output.success())?;
    match version[..] {
        [major, minor, ..] => Some(format!("{major}.{minor}")),
        _ => None,
    }
}

/// The drive a project registered in `store` is on, when that drive is not
/// connected: a prune would forget the project and drop the packages it links
/// to. `Err` when the store's list of projects cannot be read.
pub(super) fn disconnected_drive(store: &Path, volumes: &Path) -> io::Result<Option<String>> {
    let projects = match std::fs::read_dir(store.join("projects")) {
        Ok(projects) => projects,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error),
    };
    for entry in projects {
        // Each entry is a link to the project's folder; anything else names none.
        let Ok(project) = std::fs::read_link(entry?.path()) else {
            continue;
        };
        let Some(drive) = project
            .strip_prefix(volumes)
            .ok()
            .and_then(|inside| inside.components().next())
        else {
            continue;
        };
        if std::fs::symlink_metadata(volumes.join(drive)).is_err() {
            return Ok(Some(drive.as_os_str().to_string_lossy().into_owned()));
        }
    }
    Ok(None)
}

/// Asks the installed pnpms for their store, one after another, until `done`
/// says so: the one the app finds first, then the newest of each major
/// version, then the ones whose path does not say a version. A pnpm that does
/// not answer gives way to the next newest of its major version.
fn ask(runner: &dyn CommandRunner, home: &Path, done: &mut dyn FnMut(&str, PathBuf) -> bool) {
    let mut answered: BTreeSet<u64> = BTreeSet::new();
    let bare = runner.which("pnpm").then(|| (None, "pnpm".to_string()));
    let versioned = versioned(home)
        .into_iter()
        .map(|(version, path)| (version.first().copied(), path));
    let plain = plain(home).into_iter().map(|path| (None, path));
    for (major, pnpm) in bare.into_iter().chain(versioned).chain(plain) {
        if major.is_some_and(|major| answered.contains(&major)) {
            continue;
        }
        let Ok(Some(path)) = tool_path(runner, &pnpm, STORE_PATH) else {
            continue;
        };
        if !path.is_absolute() {
            continue;
        }
        answered.extend(major);
        if done(&pnpm, path) {
            return;
        }
    }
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
    // pnpm 11 and later keep the releases projects pin in a store of their own.
    for format in children(&home.join(PNPM_HOME).join("package-manager-store")) {
        add(&format.join("links/@pnpm/exe"), &|folder| {
            children(folder)
                .into_iter()
                .map(|build| build.join("bin/pnpm"))
                .collect()
        });
    }
    found.sort_by(|a, b| b.cmp(a));
    found
}

/// Installs at a fixed path that says no version.
fn plain(home: &Path) -> Vec<String> {
    [
        home.join(PNPM_HOME).join("pnpm"),
        home.join(PNPM_HOME).join("bin/pnpm"),
        PathBuf::from("/opt/homebrew/bin/pnpm"),
        PathBuf::from("/usr/local/bin/pnpm"),
    ]
    .iter()
    .filter(|path| is_executable(path))
    .filter_map(|path| path.to_str().map(String::from))
    .collect()
}

/// The stores in `folder`: real folders named by their format (`v11`) that
/// hold what every pnpm store holds.
fn stores_in(folder: &Path) -> Vec<PathBuf> {
    children(folder)
        .into_iter()
        .filter(|path| {
            let format = path
                .file_name()
                .and_then(|name| name.to_str())
                .and_then(|name| name.strip_prefix('v'));
            format.is_some_and(|n| !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit()))
                && is_dir_safe(path)
                && is_dir_safe(&path.join("files"))
        })
        .collect()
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
