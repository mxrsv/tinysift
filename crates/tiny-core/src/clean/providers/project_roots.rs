//! Where the project providers search: the folders people and coding agents
//! usually keep projects in, and any other folder of the home that holds one.
//! Only the home's own top-level folders are looked at, never a hidden one,
//! and a folder that is an app's, a tool's or a cloud's is left out: the
//! project rules would offer the files it ships as build output.

use std::collections::VecDeque;
use std::ffi::OsStr;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use super::{home, is_node_modules, is_project};
use crate::clean::large_files::discovery::is_dataless;
use crate::clean::large_files::package_dir::is_package;

/// Project folders under the home folder that the walking providers search.
/// Go's old layout keeps projects in `go/src`; the rest of `go` is its cache.
const PROJECT_ROOTS: &[&str] = &[
    "Documents",
    "Projects",
    "Code",
    "Developer",
    "Workspace",
    "go/src",
];

/// Where coding agents keep their copies of a project: a scratch folder and
/// the worktree folders of agent apps (Conductor, Orca, the Codex app,
/// Superset, T3 Code, Claude Code, Cursor). Their build output is offered by
/// the same rules as a project's.
const AGENT_ROOTS: &[&str] = &[
    "scratch",
    "conductor/workspaces",
    "orca/workspaces",
    ".codex/worktrees",
    ".superset/worktrees",
    ".t3/worktrees",
    ".claude/worktrees",
    ".cursor/worktrees",
];

/// macOS's own home folders, in lowercase, never looked into for projects
/// unless the person adds one: reading `Desktop` or `Downloads` also asks for
/// access.
const NEVER_ROOTS: &[&str] = &[
    "desktop",
    "downloads",
    "movies",
    "music",
    "pictures",
    "public",
];

/// Home folders that hold what apps and tools installed, in lowercase. The
/// project rules would offer the files those ship as build output, so not
/// even a person's own choice opens them.
const INSTALLED_ROOTS: &[&str] = &[
    "applications",
    "library",
    "anaconda3",
    "android-sdk",
    "emsdk",
    "flutter",
    "fvm",
    "go",
    "google-cloud-sdk",
    "homebrew",
    "miniconda3",
    "miniforge3",
    "mambaforge",
    "parallels",
    "virtualbox vms",
];
/// How the folders of cloud apps start (`OneDrive - Company`), in lowercase:
/// a removal there reaches every device, and a file may be on none.
const CLOUD_FOLDERS: &[&str] = &[
    "box",
    "creative cloud files",
    "dropbox",
    "google drive",
    "googledrive",
    "icloud",
    "mega",
    "nextcloud",
    "onedrive",
    "owncloud",
    "pcloud",
    "proton drive",
    "protondrive",
    "seafile",
    "synologydrive",
    "tresorit",
    "yandex.disk",
];
/// Conda keeps this at the top of an installation or an environment.
const CONDA: &str = "conda-meta";

/// How deep below a home folder a project may start: `ghq` and Go keep theirs
/// at `src/<host>/<owner>/<project>`.
const PROJECT_DEPTH: usize = 3;
/// How many folders are listed to find one before a home folder is passed over.
const MOST_LISTED: usize = 1_000;
/// Every project provider asks for the roots when it is made, and one scan
/// makes them all at once.
const FRESH_FOR: Duration = Duration::from_secs(30);

/// Canonical set of dev project roots scanned by walking providers
/// (`node_modules`, `rust_targets`, `python_caches`, `build_folders`). Only
/// roots that exist are returned. Order is stable so test discovery is
/// deterministic.
pub(crate) fn dev_search_roots() -> Vec<PathBuf> {
    static KNOWN: Mutex<Option<(Instant, PathBuf, Vec<PathBuf>)>> = Mutex::new(None);
    let Some(home) = home() else {
        return Vec::new();
    };
    let mut known = KNOWN.lock().unwrap_or_else(|e| e.into_inner());
    match known.as_ref() {
        Some((at, of, roots)) if *of == home && at.elapsed() < FRESH_FOR => roots.clone(),
        _ => {
            let roots = dev_search_roots_in(&home);
            *known = Some((Instant::now(), home, roots.clone()));
            roots
        }
    }
}

/// `dev_search_roots` for the home folder `home`: the roots that are real
/// folders, reached from `home` through real folders only. A symlinked root
/// is never walked (`project_walk`), and an item below a symlinked folder is
/// refused at clean time (`checked_execute::same_file`), so such a root
/// would only list what Clean cannot take. With no symlink below `home`, two
/// roots cannot be the same folder or overlap.
pub(super) fn dev_search_roots_in(home: &Path) -> Vec<PathBuf> {
    let real_dir = |p: &Path| fs::symlink_metadata(p).is_ok_and(|m| m.file_type().is_dir());
    let mut roots: Vec<PathBuf> = PROJECT_ROOTS
        .iter()
        .chain(AGENT_ROOTS)
        .filter(|rel| {
            let mut path = home.to_path_buf();
            Path::new(rel).components().all(|part| {
                path.push(part);
                real_dir(&path)
            })
        })
        .map(|rel| home.join(rel))
        .collect();
    let others = other_project_folders(home, &roots);
    roots.extend(others);
    roots
}

/// The home's other folders that hold a project, by name.
fn other_project_folders(home: &Path, roots: &[PathBuf]) -> Vec<PathBuf> {
    let (Ok(entries), Ok(home_meta)) = (fs::read_dir(home), fs::metadata(home)) else {
        return Vec::new();
    };
    // A root may be spelled in another case than the folder on disk, so the
    // top-level folder it is in is told by identity.
    let taken: Vec<(u64, u64)> = roots
        .iter()
        .filter_map(|root| Some(home.join(root.strip_prefix(home).ok()?.components().next()?)))
        .filter_map(|top| fs::symlink_metadata(top).ok())
        .map(|meta| (meta.dev(), meta.ino()))
        .collect();
    let mut found: Vec<PathBuf> = entries
        .flatten()
        .filter(|entry| entry.file_name().to_str().is_some_and(may_hold_projects))
        .map(|entry| entry.path())
        .filter(|path| {
            fs::symlink_metadata(path).is_ok_and(|meta| {
                meta.file_type().is_dir()
                    // A disk or a share mounted in the home is not the home's.
                    && meta.dev() == home_meta.dev()
                    && !is_dataless(&meta)
                    && !taken.contains(&(meta.dev(), meta.ino()))
            })
        })
        .filter(|path| !path.join(CONDA).exists() && !is_package(path))
        .filter(|path| holds_project(path))
        .collect();
    found.sort();
    found
}

/// Whether the top-level home folder that `folder` is in is one the project
/// providers search when it holds a project.
pub(crate) fn may_hold_projects_at(folder: &Path, home: &Path) -> bool {
    let Ok(inside) = folder.strip_prefix(home) else {
        return false;
    };
    inside.starts_with("go/src")
        || inside
            .iter()
            .next()
            .and_then(|top| top.to_str())
            .is_some_and(may_hold_projects)
}

fn may_hold_projects(name: &str) -> bool {
    let name = name.to_lowercase();
    !name.starts_with('.')
        && !NEVER_ROOTS.contains(&name.as_str())
        && !INSTALLED_ROOTS.contains(&name.as_str())
        && !is_cloud_folder(&name)
        && !is_node_modules(Path::new(&name))
}

/// Whether a folder anywhere in the home is named as a cloud app names its
/// own: `Dropbox`, `Dropbox (Personal)`, `OneDrive - Company`. A project next
/// to it may be called `dropbox-sdk`.
pub(super) fn is_named_like_a_cloud(name: &OsStr) -> bool {
    name.to_str().is_some_and(|name| {
        let name = name.to_lowercase();
        CLOUD_FOLDERS.iter().any(|cloud| {
            name.strip_prefix(cloud).is_some_and(|rest| {
                rest.is_empty() || rest.starts_with(' ') || rest == ".localized"
            })
        })
    })
}

/// Whether a folder's name, in lowercase, is a cloud app's.
fn is_cloud_folder(name: &str) -> bool {
    CLOUD_FOLDERS.iter().any(|cloud| {
        name.strip_prefix(cloud)
            .is_some_and(|rest| !rest.starts_with(char::is_alphanumeric))
    })
}

/// What a scan does with a folder the person added to the project folders.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AddedFolder {
    /// The project categories walk it.
    Searched,
    /// It lies in a folder they walk already.
    AlreadySearched,
    /// Nothing is there now, or it cannot be read.
    Missing,
    /// It is not below the home folder, or is on another volume: Clean takes
    /// nothing there.
    OutsideHome,
    /// It is a link, or is reached through one: Clean refuses what is below.
    Linked,
    /// It is hidden, or holds what apps or tools installed.
    Installed,
    /// A cloud app's: a removal reaches every device, and a file may be on none.
    Cloud,
}

type Identity = (u64, u64);

/// The identity of `folder` and of every folder above it, up to and without
/// `home`.
fn identities_up_to(home: &Path, folder: &Path) -> Vec<Identity> {
    folder
        .ancestors()
        .take_while(|dir| *dir != home)
        .filter_map(|dir| fs::symlink_metadata(dir).ok())
        .map(|meta| (meta.dev(), meta.ino()))
        .collect()
}

/// What a scan does with `folder`, given the roots it walks already. It is
/// asked on every scan, so a folder replaced by a link since it was added is
/// no longer walked.
pub fn judge_added(home: &Path, folder: &Path, roots: &[PathBuf]) -> AddedFolder {
    let Ok(inside) = folder.strip_prefix(home) else {
        return AddedFolder::OutsideHome;
    };
    let names: Option<Vec<&str>> = inside
        .components()
        .map(|part| match part {
            Component::Normal(name) => name.to_str(),
            _ => None,
        })
        .collect();
    let (Some(names), Ok(home_meta)) = (names, fs::metadata(home)) else {
        return AddedFolder::OutsideHome;
    };
    let Some(top) = names.first().map(|name| name.to_lowercase()) else {
        return AddedFolder::OutsideHome;
    };
    // Dropbox and others let a person keep their folder anywhere.
    if is_cloud_folder(&top)
        || names
            .iter()
            .any(|name| is_named_like_a_cloud(OsStr::new(name)))
    {
        return AddedFolder::Cloud;
    }
    // `go/src`, where Go's old layout keeps projects, is a root of its own.
    if INSTALLED_ROOTS.contains(&top.as_str()) && !inside.starts_with("go/src") {
        return AddedFolder::Installed;
    }
    let mut at = home.to_path_buf();
    for name in &names {
        at.push(name);
        let Ok(found) = fs::symlink_metadata(&at) else {
            return AddedFolder::Missing;
        };
        if found.file_type().is_symlink() {
            return AddedFolder::Linked;
        }
        if !found.is_dir() {
            return AddedFolder::Missing;
        }
        if found.dev() != home_meta.dev() {
            return AddedFolder::OutsideHome;
        }
        if is_dataless(&found) {
            return AddedFolder::Cloud;
        }
        if name.starts_with('.')
            || is_node_modules(&at)
            || is_package(&at)
            || at.join(CONDA).exists()
        {
            return AddedFolder::Installed;
        }
    }
    let above = identities_up_to(home, folder);
    let walked = roots
        .iter()
        .filter_map(|root| fs::symlink_metadata(root).ok())
        .any(|root| above.contains(&(root.dev(), root.ino())));
    if walked {
        return AddedFolder::AlreadySearched;
    }
    if fs::read_dir(folder).is_err() {
        return AddedFolder::Missing;
    }
    AddedFolder::Searched
}

/// `folders`, each with what a scan of the whole home does with it. An
/// earlier folder of the list counts as walked for a later one.
pub fn judge_added_folders(folders: &[PathBuf]) -> Vec<AddedFolder> {
    let Some(home) = home() else {
        return vec![AddedFolder::OutsideHome; folders.len()];
    };
    add_to(&home, dev_search_roots(), folders).1
}

/// `roots` with the folders of `added` a scan may walk.
pub(crate) fn with_added(roots: Vec<PathBuf>, added: &[PathBuf]) -> Vec<PathBuf> {
    match home() {
        Some(home) if !added.is_empty() => add_to(&home, roots, added).0,
        _ => roots,
    }
}

/// No two roots overlap: a folder inside a root is not added, and one that
/// holds a root (`~/conductor`) takes its place.
fn add_to(
    home: &Path,
    mut roots: Vec<PathBuf>,
    added: &[PathBuf],
) -> (Vec<PathBuf>, Vec<AddedFolder>) {
    let mut found = Vec::with_capacity(added.len());
    for folder in added {
        let verdict = judge_added(home, folder, &roots);
        if verdict == AddedFolder::Searched {
            if let Ok(meta) = fs::symlink_metadata(folder) {
                let own = (meta.dev(), meta.ino());
                roots.retain(|root| !identities_up_to(home, root).contains(&own));
                roots.push(folder.clone());
            }
        }
        found.push(verdict);
    }
    (roots, found)
}

/// Whether `folder` is a project or holds one at most `PROJECT_DEPTH` below.
fn holds_project(folder: &Path) -> bool {
    let mut left = VecDeque::from([(folder.to_path_buf(), 0)]);
    for _ in 0..MOST_LISTED {
        let Some((dir, depth)) = left.pop_front() else {
            return false;
        };
        if is_project(&dir) {
            return true;
        }
        if depth == PROJECT_DEPTH {
            continue;
        }
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let hidden = entry.file_name().to_string_lossy().starts_with('.');
            if hidden || !entry.file_type().is_ok_and(|kind| kind.is_dir()) {
                continue;
            }
            let path = entry.path();
            let here = fs::symlink_metadata(&path).is_ok_and(|meta| !is_dataless(&meta));
            if here && !is_node_modules(&path) && !is_package(&path) {
                left.push_back((path, depth + 1));
            }
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    fn home_with(projects: &[&str]) -> tempfile::TempDir {
        let home = tempfile::tempdir().unwrap();
        for project in projects {
            let dir = home.path().join(project);
            fs::create_dir_all(&dir).unwrap();
            fs::write(dir.join("package.json"), "{}").unwrap();
        }
        home
    }

    fn roots(home: &Path) -> Vec<String> {
        dev_search_roots_in(home)
            .iter()
            .map(|root| root.strip_prefix(home).unwrap().display().to_string())
            .collect()
    }

    #[test]
    fn a_home_folder_holding_a_project_is_searched() {
        let home = home_with(&["site", "work/shop", "src/github.com/me/app"]);
        fs::create_dir_all(home.path().join("repos/tool/.git")).unwrap();
        fs::create_dir_all(home.path().join("notes/2026")).unwrap();
        assert_eq!(roots(home.path()), ["repos", "site", "src", "work"]);
    }

    #[test]
    fn a_project_deeper_than_people_keep_them_is_not_looked_for() {
        let home = home_with(&["backup/a/b/c/app"]);
        assert!(roots(home.path()).is_empty());
    }

    #[test]
    fn folders_of_macos_apps_tools_and_clouds_are_left_out() {
        let names = [
            "Library/x",
            "Desktop/x",
            "Downloads/x",
            "Movies/x",
            "Dropbox/x",
            "Dropbox (Personal)/x",
            "OneDrive - Contoso/x",
            "Google Drive/x",
            "node_modules/x",
            ".cache/x",
            "go/pkg/mod/x",
            "Flutter/packages/x",
        ];
        let home = home_with(&names);
        assert!(roots(home.path()).is_empty(), "{:?}", roots(home.path()));
        let conda = home_with(&["py/lib/x"]);
        fs::create_dir_all(conda.path().join("py/conda-meta")).unwrap();
        assert!(roots(conda.path()).is_empty());
    }

    #[test]
    fn a_name_that_only_starts_like_a_cloud_is_searched() {
        let home = home_with(&["boxing/x", "megaproject/x"]);
        assert_eq!(roots(home.path()), ["boxing", "megaproject"]);
    }

    #[test]
    fn a_folder_holding_a_root_is_not_searched_twice() {
        let home = home_with(&["conductor/workspaces/shop/oslo", "Code/x", "go/src/x"]);
        assert_eq!(
            roots(home.path()),
            ["Code", "go/src", "conductor/workspaces"]
        );
    }

    #[test]
    fn a_project_only_inside_node_modules_or_behind_a_link_does_not_count() {
        let home = home_with(&["old/node_modules/dep", "Code/x"]);
        fs::create_dir_all(home.path().join("links")).unwrap();
        let link = home.path().join("links/x");
        std::os::unix::fs::symlink(home.path().join("Code/x"), link).unwrap();
        std::os::unix::fs::symlink(home.path().join("Code"), home.path().join("alias")).unwrap();
        assert_eq!(roots(home.path()), ["Code"]);
    }

    fn added(home: &Path, folders: &[&str]) -> (Vec<String>, Vec<AddedFolder>) {
        let folders: Vec<PathBuf> = folders.iter().map(|folder| home.join(folder)).collect();
        let (roots, verdicts) = add_to(home, dev_search_roots_in(home), &folders);
        let roots = roots
            .iter()
            .map(|root| root.strip_prefix(home).unwrap().display().to_string())
            .collect();
        (roots, verdicts)
    }

    #[test]
    fn a_folder_the_person_adds_is_searched_beside_the_homes_own() {
        let home = home_with(&["Code/x", "Desktop/work/shop", "deep/a/b/c/d/app"]);
        let (roots, verdicts) = added(home.path(), &["Desktop/work", "deep"]);
        assert_eq!(roots, ["Code", "Desktop/work", "deep"]);
        assert_eq!(verdicts, [AddedFolder::Searched; 2]);
    }

    #[test]
    fn an_added_folder_never_overlaps_another_root() {
        let home = home_with(&["Code/x", "conductor/workspaces/shop/oslo", "Desktop/a/x"]);
        let (roots, verdicts) = added(
            home.path(),
            &[
                "Code",
                "Code/x",
                "conductor",
                "Desktop",
                "Desktop/a",
                "Desktop",
            ],
        );
        assert_eq!(roots, ["Code", "conductor", "Desktop"]);
        use AddedFolder::*;
        assert_eq!(
            verdicts,
            [
                AlreadySearched,
                AlreadySearched,
                Searched,
                Searched,
                AlreadySearched,
                AlreadySearched
            ]
        );
    }

    #[test]
    fn a_folder_clean_must_not_walk_is_never_added() {
        let home = home_with(&[
            "Library/x",
            "library2/x",
            ".cache/x",
            "Desktop/.hidden/x",
            "miniconda3/x",
            "go/pkg/mod/x",
            "Dropbox/x",
            "Desktop/OneDrive - Contoso/x",
            "Desktop/Yandex.Disk.localized/x",
            "Desktop/dropbox-sdk/x",
            "Desktop/Tool.app/x",
            "Desktop/x/node_modules/dep",
            "Desktop/py/x",
            "real/x",
        ]);
        fs::create_dir_all(home.path().join("Desktop/py/conda-meta")).unwrap();
        fs::write(home.path().join("Desktop/file"), "x").unwrap();
        let link = home.path().join("Desktop/link");
        std::os::unix::fs::symlink(home.path().join("real"), link).unwrap();
        use AddedFolder::*;
        let cases = [
            ("Library", Installed),
            ("Library/x", Installed),
            (".cache", Installed),
            ("Desktop/.hidden", Installed),
            ("miniconda3/x", Installed),
            ("go", Installed),
            ("go/pkg/mod", Installed),
            ("Dropbox/x", Cloud),
            ("Desktop/OneDrive - Contoso/x", Cloud),
            ("Desktop/Yandex.Disk.localized", Cloud),
            ("Desktop/dropbox-sdk", Searched),
            ("Desktop/Tool.app/x", Installed),
            ("Desktop/x/node_modules", Installed),
            ("Desktop/py", Installed),
            ("Desktop/link", Linked),
            ("Desktop/link/x", Linked),
            ("Desktop/file", Missing),
            ("Desktop/gone", Missing),
            ("", OutsideHome),
            ("../elsewhere", OutsideHome),
        ];
        for (folder, verdict) in cases {
            let path = home.path().join(folder);
            assert_eq!(judge_added(home.path(), &path, &[]), verdict, "{folder}");
        }
        let elsewhere = home_with(&["x"]);
        assert_eq!(judge_added(home.path(), elsewhere.path(), &[]), OutsideHome);
    }
}
