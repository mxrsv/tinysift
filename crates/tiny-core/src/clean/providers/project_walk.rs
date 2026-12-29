//! One walk of a dev search root for every project provider: `node_modules`
//! (`node-modules`), Rust `target/` (`rust-targets`), `__pycache__` and
//! virtualenvs (`python-caches`) and build folders (`build-folders`). Each
//! used to walk the roots itself, five walks of the same tree per scan.
//! A folder a tool marked as its own is known by a file in its listing
//! ([`marked_for`]), so a name nobody foresaw costs no read of its own.
//!
//! Every walker keeps its own rule ([`Walker::visit`]): what it records and
//! where it stops. The walk descends into a folder while at least one walker
//! still wants it, and tracks which ones do, so each walker sees exactly the
//! folders, in exactly the order, its own walk saw. No walker enters a
//! `.git` folder, which holds no build output. What a read could not
//! reach is recorded per walker the same way, and handed to each provider's
//! context when it takes its share ([`project_walk`]). The walk is kept in
//! the scan's [`ScanContext`] and runs once per root per scan.

use std::ffi::OsStr;
use std::fs::FileType;
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};

use rayon::prelude::*;

use super::build_folders::{is_swiftpm, named_proof};
use super::is_node_modules;
use super::project_roots::is_named_like_a_cloud;
use super::python_caches::{is_named_venv, is_offered_venv, is_virtualenv, VENV_CONFIG};
use super::rust_targets::is_cargo_written;
use super::CACHE_TAG;
use crate::clean::fs_safe::read_kinds;
use crate::clean::large_files::package_dir::is_package;
use crate::clean::left_out::LeftOutFolders;
use crate::clean::scan_context::{ScanContext, ScanFindings};

/// The project walkers, one bit each in a folder's set of active walkers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Walker {
    NodeModules,
    RustTargets,
    Pycache,
    Venvs,
    BuildFolders,
}

const WALKERS: [Walker; 5] = [
    Walker::NodeModules,
    Walker::RustTargets,
    Walker::Pycache,
    Walker::Venvs,
    Walker::BuildFolders,
];
const ALL: u8 = (1 << WALKERS.len()) - 1;
/// No walker goes into a repository's git folder.
const GIT_DIR: &str = ".git";
/// Coding agents and people keep linked worktrees in a hidden folder of the
/// repository: `.claude/worktrees`, `.cursor/worktrees`, `.worktrees`.
const WORKTREES: &str = "worktrees";
const SITE_PACKAGES: &str = "site-packages";
const HIDDEN_WORKTREES: &str = ".worktrees";

impl Walker {
    fn bit(self) -> u8 {
        1 << self as u8
    }

    /// Whether this walker records the folder `path` and whether it goes on
    /// into it, as its own walk did. Unidle candidates are recorded too:
    /// each provider applies its idle rule to what it takes.
    fn visit(self, path: &Path, root: &Path) -> (bool, bool) {
        let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");
        let file_beside = |file: &str| path.with_file_name(file).is_file();
        match self {
            // Git's own data, never a project's build output; on an active
            // repository it holds more entries than its work tree.
            _ if name == GIT_DIR && path != root => (false, false),
            // Python packages ship built files their code reads.
            Walker::BuildFolders | Walker::NodeModules | Walker::RustTargets
                if name == SITE_PACKAGES =>
            {
                (false, false)
            }
            Walker::NodeModules if name == "node_modules" => (file_beside("package.json"), false),
            Walker::NodeModules => (false, true),
            _ if is_node_modules(path) => (false, false),
            Walker::RustTargets if name == "target" => {
                (file_beside("Cargo.toml") || is_cargo_written(path), false)
            }
            Walker::RustTargets => (false, true),
            Walker::Pycache if is_named_venv(path) => (false, false),
            Walker::Pycache if name == "__pycache__" => (true, false),
            Walker::Pycache => (false, true),
            Walker::Venvs if is_named_venv(path) => (is_offered_venv(path), false),
            Walker::Venvs => (false, true),
            Walker::BuildFolders if is_named_venv(path) => (false, false),
            Walker::BuildFolders if named_proof(path).is_some() => (true, false),
            Walker::BuildFolders => {
                let rust_target =
                    name == "target" && (file_beside("Cargo.toml") || is_cargo_written(path));
                let open = path == root || leads_to_projects(path, name, root);
                (false, open && !rust_target)
            }
        }
    }
}

/// Whether the build folder walk goes into `path`, named `name`: any folder
/// but a hidden one, which holds tools' own files, unless worktrees are kept
/// in it. Of such a folder only `worktrees` is entered.
fn leads_to_projects(path: &Path, name: &str, root: &Path) -> bool {
    if name.starts_with('.') {
        return name == HIDDEN_WORKTREES || path.join(WORKTREES).is_dir();
    }
    let above = path.parent().filter(|dir| *dir != root);
    let above = above.and_then(|dir| dir.file_name()?.to_str());
    !above.is_some_and(|dir| dir.starts_with('.') && dir != HIDDEN_WORKTREES) || name == WORKTREES
}

/// Whether `dir` is an SDK or a package manager's environment, by what its
/// listing holds: Conda, Emscripten or Flutter. Their folders look like build
/// output (`.dart_tool`, `node_modules`) and no build of a project restores them.
fn is_installed_tool(dir: &Path, entries: &[(PathBuf, FileType)]) -> bool {
    entries.iter().any(|(path, _)| {
        path.ends_with("conda-meta")
            || path.ends_with("emsdk_env.sh")
            || (path.ends_with("packages") && dir.join("packages/flutter_tools").is_dir())
    })
}

/// The walker that lists `dir` whole because the file `name` in it marks it
/// as one tool's: cargo's or SwiftPM's tag, or a virtualenv's config.
fn marked_for(dir: &Path, name: &OsStr) -> Option<Walker> {
    if name == VENV_CONFIG {
        return is_virtualenv(dir).then_some(Walker::Venvs);
    }
    if name != CACHE_TAG {
        return None;
    }
    if is_cargo_written(dir) {
        return Some(Walker::RustTargets);
    }
    is_swiftpm(dir).then_some(Walker::BuildFolders)
}

/// What a walk of a root is told about the scan it is made for.
#[derive(Clone, Copy)]
struct Rules<'a> {
    cancel: Option<&'a std::sync::atomic::AtomicBool>,
    skips_packages: bool,
    /// The root is a folder the person added, which can hold a cloud app's.
    skips_clouds: bool,
    left_out: &'a LeftOutFolders,
}

/// What one walk of a root found, per walker.
#[derive(Debug, Default)]
pub(crate) struct ProjectWalk {
    found: [Vec<PathBuf>; WALKERS.len()],
    findings: [ScanFindings; WALKERS.len()],
}

/// Dedicated 4-thread pool for project walks, separate from Rayon's global pool.
fn walk_pool() -> Option<&'static rayon::ThreadPool> {
    static POOL: OnceLock<Option<rayon::ThreadPool>> = OnceLock::new();
    POOL.get_or_init(|| {
        rayon::ThreadPoolBuilder::new()
            .num_threads(4)
            .stack_size(8 * 1024 * 1024)
            .thread_name(|i| format!("tiny-project-walk-{i}"))
            .build()
            .ok()
    })
    .as_ref()
}

impl ProjectWalk {
    fn walk(root: &Path, ctx: &ScanContext<'_>) -> Self {
        let mut walk = Self::default();
        let local = ScanContext::worker(ctx.cancel_flag());
        let meta = match std::fs::symlink_metadata(root) {
            Ok(meta) => meta,
            Err(e) => {
                local.note_unreadable(root, &e);
                walk.attribute(ALL, local.take_findings());
                return walk;
            }
        };
        if meta.file_type().is_symlink()
            || !meta.file_type().is_dir()
            || ctx.left_out().covers(root)
        {
            return walk;
        }
        local.add_root(root);
        walk.attribute(ALL, local.take_findings());
        let active = walk.visit(ALL, root, root);
        if active != 0 {
            let rules = Rules {
                cancel: ctx.cancel_flag(),
                skips_packages: ctx.skips_packages(root),
                skips_clouds: ctx.is_added(root),
                left_out: ctx.left_out(),
            };
            if let Some(pool) = walk_pool() {
                pool.install(|| walk.descend(root, root, active, rules, true));
            } else {
                walk.descend(root, root, active, rules, false);
            }
        }
        walk
    }

    fn merge(&mut self, other: ProjectWalk) {
        for (dst, src) in self.found.iter_mut().zip(other.found) {
            dst.extend(src);
        }
        for (dst, src) in self.findings.iter_mut().zip(other.findings) {
            dst.absorb(src);
        }
    }

    /// Records `path` for the walkers of `active` that take it and returns
    /// the walkers that go on into it.
    fn visit(&mut self, active: u8, path: &Path, root: &Path) -> u8 {
        let mut descend = 0;
        let mut whole = false;
        let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");
        // Ask about cargo at most once when both RustTargets and BuildFolders inspect `target`.
        let cargo = (name == "target"
            && (active & (Walker::RustTargets.bit() | Walker::BuildFolders.bit()) != 0))
            .then(|| path.with_file_name("Cargo.toml").is_file() || is_cargo_written(path));
        for walker in WALKERS.into_iter().filter(|w| active & w.bit() != 0) {
            let (record, go_on) = match (walker, cargo) {
                (Walker::RustTargets, Some(is_rust_target)) => (is_rust_target, false),
                (Walker::BuildFolders, Some(true)) => (false, path == root),
                _ => walker.visit(path, root),
            };
            if record {
                whole |= walker == Walker::BuildFolders;
                self.found[walker as usize].push(path.to_path_buf());
            }
            if go_on {
                descend |= walker.bit();
            }
        }
        // A build folder is listed whole: what it holds (tox's virtualenvs
        // and their caches) is no item of its own.
        if whole {
            return 0;
        }
        descend
    }

    /// Only folders matter here, so the files a folder lists keep the kind
    /// their directory entry records ([`read_kinds`]): the walk reads no
    /// inode of the files it passes, only of folders and of the manifests
    /// a walker checks beside a candidate.
    fn descend(&mut self, root: &Path, dir: &Path, active: u8, rules: Rules<'_>, parallel: bool) {
        let cancel = rules.cancel;
        let local = ScanContext::worker(cancel);
        let entries = read_kinds(root, dir, &local);
        self.attribute(active, local.take_findings());
        // Not even the folder the walk starts at: `~/emsdk-main` is no project.
        if is_installed_tool(dir, &entries) {
            return;
        }
        // The folder the walk starts at is the user's, whatever it holds.
        let marked = entries
            .iter()
            .filter(|(_, kind)| dir != root && kind.is_file())
            .find_map(|(path, _)| marked_for(dir, path.file_name()?));
        if let Some(walker) = marked {
            // Listed whole or not at all: nothing in it is a project's.
            if active & walker.bit() != 0 {
                self.found[walker as usize].push(dir.to_path_buf());
            }
            return;
        }
        let mut children: Vec<(PathBuf, u8)> = Vec::new();
        for (path, kind) in entries {
            if cancel.is_some_and(|flag| flag.load(std::sync::atomic::Ordering::Acquire)) {
                return;
            }
            if kind.is_symlink() || !kind.is_dir() {
                continue;
            }
            // A folder scan steps over an app or another package (FS15).
            if rules.skips_packages && is_package(&path) {
                continue;
            }
            if rules.skips_clouds && path.file_name().is_some_and(is_named_like_a_cloud) {
                continue;
            }
            if rules.left_out.stops_at(&path) {
                continue;
            }
            let next = self.visit(active, &path, root);
            if next != 0 {
                children.push((path, next));
            }
        }
        if cancel.is_some_and(|flag| flag.load(std::sync::atomic::Ordering::Acquire)) {
            return;
        }
        if !parallel || children.len() <= 1 {
            for (path, next) in children {
                self.descend(root, &path, next, rules, parallel);
            }
            return;
        }
        // Indexed collect preserves listing order across parallel subtrees.
        let sub_walks: Vec<ProjectWalk> = children
            .par_iter()
            .map(|(path, next)| {
                let mut sub = ProjectWalk::default();
                sub.descend(root, path, *next, rules, true);
                sub
            })
            .collect();
        for sub in sub_walks {
            self.merge(sub);
        }
    }

    /// What a read recorded, for every walker that made it.
    fn attribute(&mut self, active: u8, findings: ScanFindings) {
        for walker in WALKERS.into_iter().filter(|w| active & w.bit() != 0) {
            self.findings[walker as usize].absorb(findings.clone());
        }
    }
}

/// `walker`'s share of the walk of `root`, shared by every provider in the
/// scan of `ctx`: what it found, in its own walk's order, with what its walk
/// recorded (roots, unreadable entries) handed to `ctx`.
pub(crate) fn project_walk(ctx: &ScanContext<'_>, root: &Path, walker: Walker) -> Vec<PathBuf> {
    let walk = ctx.project_walk(root, |ctx| Arc::new(ProjectWalk::walk(root, ctx)));
    ctx.absorb(walk.findings[walker as usize].clone());
    walk.found[walker as usize].clone()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    fn tree(root: &Path) {
        for dir in [
            "web/node_modules/dep/node_modules",
            "web/.next",
            "web/src/__pycache__",
            "crate/target/debug/build",
            "py/.venv/lib/__pycache__",
            "py/pkg/__pycache__",
            ".hidden/app/node_modules",
            ".hidden/lib/dist",
        ] {
            fs::create_dir_all(root.join(dir)).unwrap();
        }
        for (file, text) in [
            ("web/package.json", "{}"),
            ("crate/Cargo.toml", ""),
            ("crate/target/debug/build.gradle", ""),
            ("py/pyproject.toml", ""),
            ("py/.venv/pyvenv.cfg", ""),
            (".hidden/app/package.json", "{}"),
            (".hidden/lib/package.json", r#"{"main": "dist/i.js"}"#),
        ] {
            fs::write(root.join(file), text).unwrap();
        }
    }

    fn names(root: &Path, found: Vec<PathBuf>) -> Vec<String> {
        found
            .iter()
            .map(|p| p.strip_prefix(root).unwrap().display().to_string())
            .collect()
    }

    #[test]
    fn one_walk_gives_each_walker_what_its_own_rule_finds() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        tree(root);
        let ctx = ScanContext::unchecked();
        let mut node = names(root, project_walk(&ctx, root, Walker::NodeModules));
        node.sort();
        assert_eq!(
            node,
            [".hidden/app/node_modules", "web/node_modules"],
            "never inside one"
        );
        assert_eq!(
            names(root, project_walk(&ctx, root, Walker::RustTargets)),
            ["crate/target"]
        );
        let mut pycache = names(root, project_walk(&ctx, root, Walker::Pycache));
        pycache.sort();
        assert_eq!(
            pycache,
            ["py/pkg/__pycache__", "web/src/__pycache__"],
            "never inside a venv"
        );
        assert_eq!(
            names(root, project_walk(&ctx, root, Walker::Venvs)),
            ["py/.venv"]
        );
        assert_eq!(
            names(root, project_walk(&ctx, root, Walker::BuildFolders)),
            ["web/.next"],
            "never in a hidden folder or a Rust target"
        );
        assert!(
            ctx.take_findings().roots.contains(root),
            "each share adds the root"
        );
    }

    #[test]
    fn the_root_is_walked_once_per_scan() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        tree(root);
        let ctx = ScanContext::unchecked();
        assert_eq!(project_walk(&ctx, root, Walker::RustTargets).len(), 1);
        fs::create_dir_all(root.join("later/target")).unwrap();
        fs::write(root.join("later/Cargo.toml"), "").unwrap();
        assert_eq!(
            project_walk(&ctx, root, Walker::RustTargets).len(),
            1,
            "the scan's walk"
        );
        let next_scan = ScanContext::unchecked();
        assert_eq!(project_walk(&next_scan, root, Walker::RustTargets).len(), 2);
    }

    #[test]
    fn an_unreadable_folder_counts_only_for_the_walkers_that_read_it() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let hidden = root.join(".locked");
        fs::create_dir_all(&hidden).unwrap();
        fs::set_permissions(&hidden, fs::Permissions::from_mode(0o000)).unwrap();
        let ctx = ScanContext::unchecked();
        project_walk(&ctx, root, Walker::BuildFolders);
        let build = ctx.take_findings();
        project_walk(&ctx, root, Walker::RustTargets);
        let rust = ctx.take_findings();
        fs::set_permissions(&hidden, fs::Permissions::from_mode(0o700)).unwrap();
        assert!(
            build.unreadable.is_empty(),
            "build folders never enter a hidden folder"
        );
        assert_eq!(rust.unreadable[root].entries, 1, "Rust targets do");
    }

    #[test]
    fn no_walker_enters_a_git_folder() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        for dir in [
            "repo/.git/x/node_modules",
            "repo/.git/x/__pycache__",
            "repo/.git/x/.venv",
            "repo/.git/x/target",
            "repo/.git/x/dist",
            "repo/src/__pycache__",
        ] {
            fs::create_dir_all(root.join(dir)).unwrap();
        }
        for file in [
            "repo/.git/x/package.json",
            "repo/.git/x/Cargo.toml",
            "repo/.git/x/pyproject.toml",
            "repo/.git/x/.venv/pyvenv.cfg",
        ] {
            fs::write(root.join(file), "{}").unwrap();
        }
        fs::write(
            root.join("repo/.git/x/package.json"),
            r#"{"main": "dist/i.js"}"#,
        )
        .unwrap();
        let ctx = ScanContext::unchecked();
        for walker in WALKERS {
            let found = names(root, project_walk(&ctx, root, walker));
            let expected: &[&str] = match walker {
                Walker::Pycache => &["repo/src/__pycache__"],
                _ => &[],
            };
            assert_eq!(found, expected, "{walker:?}");
        }
    }

    #[test]
    fn a_symlinked_folder_is_never_entered() {
        let dir = tempfile::tempdir().unwrap();
        let (root, elsewhere) = (dir.path().join("root"), dir.path().join("elsewhere"));
        fs::create_dir_all(elsewhere.join("web/node_modules")).unwrap();
        fs::write(elsewhere.join("web/package.json"), "{}").unwrap();
        fs::create_dir_all(&root).unwrap();
        std::os::unix::fs::symlink(&elsewhere, root.join("link")).unwrap();
        let ctx = ScanContext::unchecked();
        assert!(project_walk(&ctx, &root, Walker::NodeModules).is_empty());
        let ctx = ScanContext::unchecked();
        assert_eq!(
            project_walk(&ctx, &elsewhere, Walker::NodeModules),
            [elsewhere.join("web/node_modules")],
            "the same tree walked directly"
        );
    }

    #[test]
    fn a_folder_that_lists_but_cannot_be_entered_offers_nothing() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let project = root.join("proj");
        fs::create_dir_all(project.join("__pycache__")).unwrap();
        fs::write(project.join("app.py"), "").unwrap();
        // Readable, not searchable: the listing names `__pycache__` as a
        // folder, but nothing inside the project can be reached.
        fs::set_permissions(&project, fs::Permissions::from_mode(0o644)).unwrap();
        let ctx = ScanContext::unchecked();
        let found = project_walk(&ctx, root, Walker::Pycache);
        let findings = ctx.take_findings();
        fs::set_permissions(&project, fs::Permissions::from_mode(0o755)).unwrap();
        assert!(found.is_empty(), "{found:?}");
        assert_eq!(
            findings.unreadable[root].entries, 1,
            "the folder it could not reach"
        );
    }

    #[test]
    fn an_installed_tool_is_never_entered() {
        for sign in [
            "packages/flutter_tools",
            "conda-meta",
            "emsdk_env.sh",
            "other",
        ] {
            let dir = tempfile::tempdir().unwrap();
            let tool = dir.path().join("tool");
            let package = tool.join("packages/x");
            fs::create_dir_all(package.join(".dart_tool")).unwrap();
            fs::write(package.join("pubspec.yaml"), "").unwrap();
            fs::create_dir_all(package.join("x/__pycache__")).unwrap();
            fs::create_dir_all(tool.join(sign)).unwrap();
            let ctx = ScanContext::unchecked();
            for root in [dir.path(), &tool] {
                let found = WALKERS.map(|walker| project_walk(&ctx, root, walker));
                let expected = if sign == "other" { 2 } else { 0 };
                assert_eq!(found.concat().len(), expected, "{sign} {root:?}: {found:?}");
            }
        }
    }

    #[test]
    fn a_python_package_keeps_the_built_files_it_ships() {
        let dir = tempfile::tempdir().unwrap();
        let package = dir.path().join("app/lib/site-packages/widget");
        fs::create_dir_all(package.join("node_modules")).unwrap();
        fs::create_dir_all(package.join("target")).unwrap();
        fs::create_dir_all(package.join(".next")).unwrap();
        fs::write(package.join("package.json"), "").unwrap();
        fs::write(package.join("Cargo.toml"), "").unwrap();
        let ctx = ScanContext::unchecked();
        let found = WALKERS.map(|walker| project_walk(&ctx, dir.path(), walker));
        assert_eq!(found.concat(), Vec::<PathBuf>::new());
    }

    #[test]
    fn a_build_folder_is_listed_whole() {
        let dir = tempfile::tempdir().unwrap();
        let app = dir.path().join("app");
        let site = app.join(".tox/py312/lib/python3.12/site-packages/x");
        fs::create_dir_all(site.join("__pycache__")).unwrap();
        fs::write(app.join(".tox/py312/pyvenv.cfg"), "").unwrap();
        fs::write(app.join("tox.ini"), "").unwrap();
        let ctx = ScanContext::unchecked();
        let found = WALKERS.map(|walker| project_walk(&ctx, dir.path(), walker));
        assert_eq!(found.concat(), [app.join(".tox")]);
    }

    /// An added folder can be the Desktop or Downloads, which hold apps.
    #[test]
    fn an_added_folder_is_walked_around_its_apps() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        for at in ["Tool.app/Contents/Resources/app", "web"] {
            fs::create_dir_all(root.join(at).join("node_modules")).unwrap();
            fs::write(root.join(at).join("package.json"), "{}").unwrap();
        }
        let whole_home = ScanContext::unchecked();
        assert_eq!(
            project_walk(&whole_home, root, Walker::NodeModules).len(),
            2
        );
        let ctx = ScanContext::unchecked().with_added_roots(&[root.to_path_buf()]);
        assert_eq!(
            project_walk(&ctx, root, Walker::NodeModules),
            [root.join("web/node_modules")]
        );
    }

    #[test]
    fn an_added_folder_is_walked_around_a_cloud_apps_folder() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        for at in ["Dropbox (Personal)/shop", "dropbox-sdk"] {
            fs::create_dir_all(root.join(at).join("node_modules")).unwrap();
            fs::write(root.join(at).join("package.json"), "{}").unwrap();
        }
        let ctx = ScanContext::unchecked().with_added_roots(&[root.to_path_buf()]);
        assert_eq!(
            project_walk(&ctx, root, Walker::NodeModules),
            [root.join("dropbox-sdk/node_modules")]
        );
    }
}
