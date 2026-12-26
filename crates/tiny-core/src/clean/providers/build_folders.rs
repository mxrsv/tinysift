//! Build folders inside projects, beside the manifest that proves they are
//! generated, or with the files only its tool writes inside. The rules are
//! [`named_proof`]'s and [`RULES`]: `.next` (Next.js, `package.json`), `.turbo` (Turborepo, `turbo.json`
//! beside or above its `package.json`), `.nuxt` (Nuxt, `nuxt.config.*`),
//! `.svelte-kit` (SvelteKit, `svelte.config.*`), `.build` (SwiftPM,
//! `Package.swift`), `Pods` (CocoaPods,
//! `Podfile`), `build` (Gradle's `build.gradle[.kts]`, or a `package.json`
//! that names it as its output) and `dist` (a `package.json` or
//! `tsconfig.json` that names it as its output). A folder with the name but
//! no such proof is not offered: `build/` and `dist/` hold sources in many
//! projects. A folder whose return costs hours or a guess (a Unity `Library`,
//! PHP's `vendor`) is listed and never Safe. Activity and git are judged as for `node-modules` and
//! `rust-targets` ([`assess_build_output`]), and a folder holding a file git
//! tracks is never offered.

use std::path::{Path, PathBuf};
use std::sync::Arc;

use crate::error::Result;

use super::build_guards::{leave_to_user, refuse_if_database, size_and_guard};
use super::project_activity::{assess_build_output, refuse_needed, SafeRule};
use super::project_walk::{project_walk, Walker};
use super::rust_targets::is_cargo_written;
use super::{cache_tag, execute_per_item, is_idle, search_roots, CleanProvider, CACHE_TAG};
use crate::clean::large_files::discovery::is_dataless;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};
use crate::options::CleanOptions;
use crate::runner::CommandRunner;

pub(crate) const ID: &str = "build-folders";
const LABEL: &str = "Build folders (idle)";
/// The desktop lists every project, idle or not.
const ALL_PROJECTS_LABEL: &str = "Build folders";
const PACKAGE_JSON: &str = "package.json";
const TSCONFIG: &str = "tsconfig.json";
const GRADLE: &[&str] = &["build.gradle", "build.gradle.kts"];
const GRADLE_PROJECT: &[&str] = &[
    "build.gradle",
    "build.gradle.kts",
    "settings.gradle",
    "settings.gradle.kts",
];
const NUXT_CONFIG: &[&str] = &["nuxt.config.ts", "nuxt.config.js", "nuxt.config.mjs"];
const SVELTE_CONFIG: &[&str] = &["svelte.config.js", "svelte.config.ts", "svelte.config.mjs"];
/// `package.json` fields that name a package's built files.
const OUTPUT_FIELDS: &[&str] = &[
    "main", "module", "types", "typings", "browser", "bin", "exports", "files",
];

pub struct BuildFolders {
    pub idle_days: u64,
    /// List every project's build folders (the desktop), not only idle ones.
    pub all_projects: bool,
    /// With `all_projects`, when a project's folder is Safe.
    pub safe: SafeRule,
    pub search_roots: Vec<PathBuf>,
    runner: Arc<dyn CommandRunner>,
}

impl BuildFolders {
    /// The provider `opts` asks for: every project when `all_build_output`.
    pub fn with_options(opts: &CleanOptions, runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            idle_days: opts.idle_days,
            all_projects: opts.all_build_output,
            safe: SafeRule::of(opts),
            search_roots: search_roots(opts),
            runner,
        }
    }

    /// `None` lists every project.
    fn idle_filter(&self) -> Option<u64> {
        (!self.all_projects).then_some(self.idle_days)
    }
}

impl CleanProvider for BuildFolders {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        match self.all_projects {
            true => ALL_PROJECTS_LABEL,
            false => LABEL,
        }
    }
    fn inclusion_reason(&self) -> String {
        let folders =
            "Folders a build tool wrote, proven by their project's manifest or the tool's own files";
        if self.all_projects {
            return format!(
                "{folders}; building the project restores them. {}",
                self.safe.sentence()
            );
        }
        format!("{folders}, in projects with no edits, commits or uncommitted changes for {} days; building the project restores them", self.idle_days)
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        !self.search_roots.is_empty()
    }
    /// Still proven build output, and holding no file git tracks.
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        if manifest_of(path).is_none() {
            return Err("its project no longer names it as build output".into());
        }
        refuse_needed(&*self.runner, path)
    }
    fn recheck_idle(
        &self,
        item: &CleanItem,
        run: &ScanContext<'_>,
    ) -> std::result::Result<(), String> {
        if !item.offered_as_idle() {
            return Ok(());
        }
        let manifest =
            manifest_of(&item.path).ok_or("its project no longer names it as build output")?;
        self.safe
            .recheck(&*self.runner, &item.path, &manifest, run)?;
        // The person ticked it as hard to get back, a database included.
        if item.evidence.contains(&Evidence::HardToRestore) {
            return Ok(());
        }
        refuse_if_database(&item.path)
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let mut candidates = Vec::new();
        for root in &self.search_roots {
            for (found, proof) in find_proven(ctx, root, self.idle_filter()) {
                if ctx.is_cancelled() {
                    return Ok(Vec::new());
                }
                let Some((mut risk, mut evidence)) = assess_build_output(
                    &*self.runner,
                    &found,
                    &proof.manifest,
                    self.idle_filter(),
                    self.safe,
                    ctx,
                )?
                else {
                    continue;
                };
                if proof.hard_to_restore {
                    leave_to_user(&mut risk, &mut evidence, Evidence::HardToRestore);
                }
                candidates.push((found, risk, evidence));
            }
        }
        Ok(size_and_guard(candidates, ID, self.label(), ctx))
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, ID)
    }
}

/// Walks `root` symlink-safe for proven build folders and their manifests,
/// the manifest modified more than `idle_days` ago unless that is `None`.
/// Never descends into a found folder, `node_modules`, a Rust `target`
/// (`rust-targets` lists it), a virtualenv or a hidden folder that holds no
/// worktrees. The rule lives in [`project_walk`]'s `Walker::BuildFolders`.
pub fn find_build_folders(
    ctx: &ScanContext<'_>,
    root: &Path,
    idle_days: Option<u64>,
) -> Vec<(PathBuf, PathBuf)> {
    find_proven(ctx, root, idle_days)
        .into_iter()
        .map(|(path, proof)| (path, proof.manifest))
        .collect()
}

fn find_proven(
    ctx: &ScanContext<'_>,
    root: &Path,
    idle_days: Option<u64>,
) -> Vec<(PathBuf, Proof)> {
    project_walk(ctx, root, Walker::BuildFolders)
        .into_iter()
        .filter_map(|path| proof_of(&path).map(|proof| (path, proof)))
        .filter(|(path, proof)| {
            // A tool's own file does not say when its project was last used.
            let inside = proof.manifest.starts_with(path);
            idle_days.is_none_or(|days| !inside && is_idle(&proof.manifest, days))
        })
        .collect()
}

/// Why a folder counts as build output.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Proof {
    /// The file its project's activity is read from: the project's own, else
    /// the one the tool wrote.
    pub manifest: PathBuf,
    /// A build does not bring it back quickly or exactly: never Safe.
    pub hard_to_restore: bool,
}

/// A build tool's folder: its name and what proves it. The name alone never
/// does. An entry ending in `/` is a folder, one starting with `*` any file
/// with that ending.
struct Rule {
    names: &'static [&'static str],
    /// The project's files, one of which must be beside it. Empty asks nothing.
    beside: &'static [&'static str],
    /// The tool's files, one of which must be inside it. Empty asks nothing.
    inside: &'static [&'static str],
    hard_to_restore: bool,
}

const fn rule(
    names: &'static [&'static str],
    beside: &'static [&'static str],
    inside: &'static [&'static str],
) -> Rule {
    Rule {
        names,
        beside,
        inside,
        hard_to_restore: false,
    }
}

/// `rule` for a folder that takes hours, a download or a guess to restore.
const fn hard(
    names: &'static [&'static str],
    beside: &'static [&'static str],
    inside: &'static [&'static str],
) -> Rule {
    Rule {
        hard_to_restore: true,
        ..rule(names, beside, inside)
    }
}

/// `named_proof` holds the folders that ask for more than this table can say.
const RULES: &[Rule] = &[
    // JavaScript.
    rule(&[".next"], &[PACKAGE_JSON], &[]),
    rule(
        &[".angular", ".parcel-cache", ".astro"],
        &[PACKAGE_JSON],
        &[],
    ),
    rule(&[".output"], &[], &["nitro.json"]),
    rule(&[".vite"], &[], &["deps/"]),
    rule(&[".docusaurus"], &[], &["DONT-EDIT-THIS-FOLDER"]),
    rule(&["storybook-static"], &[".storybook/"], &["iframe.html"]),
    rule(
        &["coverage"],
        &[],
        &["coverage-final.json", "lcov.info", "clover.xml"],
    ),
    // Apple.
    rule(&["Pods"], &["Podfile"], &[]),
    rule(&["DerivedData"], &[], &["info.plist"]),
    // Python.
    rule(
        &[".pytest_cache", ".mypy_cache", ".ruff_cache"],
        &[],
        &[CACHE_TAG],
    ),
    rule(&[".tox"], &["tox.ini"], &[]),
    rule(&[".nox"], &["noxfile.py"], &[]),
    // JVM and Android.
    rule(&["build"], GRADLE, &[]),
    rule(&[".gradle", ".cxx"], GRADLE_PROJECT, &[]),
    rule(&["target"], &["pom.xml", "build.sbt"], &[]),
    // Dart and Flutter.
    rule(&[".dart_tool", "build"], &["pubspec.yaml"], &[]),
    // .NET.
    rule(&["obj"], &[], &["project.assets.json"]),
    rule(
        &["bin"],
        &["*.csproj", "*.fsproj", "*.vbproj"],
        &["Debug/", "Release/"],
    ),
    // C, C++ and Zig.
    rule(&["cmake-build-*"], &[], &["CMakeCache.txt"]),
    rule(&[".zig-cache", "zig-cache"], &["build.zig"], &[]),
    // `zig build` installs there, so people run their tools from it.
    hard(&["zig-out"], &["build.zig"], &[]),
    // Elixir, Haskell, Elm and Clojure.
    rule(&["_build"], &["mix.exs"], &[]),
    rule(&[".stack-work"], &["stack.yaml"], &[]),
    rule(&["dist-newstyle"], &[], &["cache/"]),
    rule(&["elm-stuff"], &["elm.json"], &[]),
    rule(&[".cpcache"], &["deps.edn"], &[]),
    // Game engines import every asset again.
    hard(&["Intermediate", "DerivedDataCache"], &["*.uproject"], &[]),
    hard(&[".godot", ".import"], &["project.godot"], &[]),
    // Packages to download again, in other versions when nothing locks them.
    hard(&["vendor"], &["composer.json"], &["autoload.php"]),
    hard(&["deps"], &["mix.exs"], &[]),
    hard(&[".terraform"], &[".terraform.lock.hcl"], &[]),
];

/// CLion names its folders after the build type (`cmake-build-debug`).
pub(crate) const CMAKE_PREFIX: &str = "cmake-build-";
const CARGO_TOML: &str = "Cargo.toml";
/// What SwiftPM keeps at the top of a build folder, whatever its name.
const SWIFTPM_STATE: [&str; 2] = ["workspace-state.json", "build.db"];
const SWIFTPM_TAG: &str = "Swift Package Manager";
/// The files that show a Unity project beside its `Library`.
const UNITY_VERSION: &str = "ProjectSettings/ProjectVersion.txt";

impl Rule {
    fn proves(&self, folder: &Path, name: &str) -> Option<Proof> {
        let named = |rule: &&str| match rule.strip_suffix('*') {
            Some(prefix) => name.starts_with(prefix),
            None => *rule == name,
        };
        if !self.names.iter().any(named) {
            return None;
        }
        let project = folder.parent()?;
        let beside = self
            .beside
            .iter()
            .find_map(|entry| found_in(project, entry));
        let inside = self.inside.iter().find_map(|entry| found_in(folder, entry));
        if (beside.is_none() && !self.beside.is_empty())
            || (inside.is_none() && !self.inside.is_empty())
        {
            return None;
        }
        // A project's own file says more about its use than its tool's does.
        let manifest = beside
            .filter(|beside| beside.is_file())
            .or_else(|| super::project_manifest_in(project))
            .or(inside)?;
        Some(Proof {
            manifest,
            hard_to_restore: self.hard_to_restore,
        })
    }
}

/// `entry` of a `Rule` in `dir`.
fn found_in(dir: &Path, entry: &str) -> Option<PathBuf> {
    if let Some(folder) = entry.strip_suffix('/') {
        return Some(dir.join(folder)).filter(|path| path.is_dir());
    }
    let Some(ending) = entry.strip_prefix('*') else {
        return Some(dir.join(entry)).filter(|path| path.is_file());
    };
    let mut files: Vec<PathBuf> = std::fs::read_dir(dir)
        .ok()?
        .flatten()
        .filter(|found| found.file_name().to_string_lossy().ends_with(ending))
        .map(|found| found.path())
        .filter(|path| path.is_file())
        .collect();
    files.sort();
    files.into_iter().next()
}

/// The manifest that proves `folder` is build output, or `None`.
pub(crate) fn manifest_of(folder: &Path) -> Option<PathBuf> {
    proof_of(folder).map(|proof| proof.manifest)
}

/// Why `folder` is build output, by its name or, for one of any name, by the
/// tag SwiftPM leaves in it (`--scratch-path`). `None` when nothing proves it.
pub(crate) fn proof_of(folder: &Path) -> Option<Proof> {
    named_proof(folder).or_else(|| is_swiftpm(folder).then(|| swiftpm_proof(folder)).flatten())
}

/// `proof_of` by the folder's name, which the walk asks of every folder: an
/// unknown name reads nothing from the disk.
pub(crate) fn named_proof(folder: &Path) -> Option<Proof> {
    let name = folder.file_name()?.to_str()?;
    let project = folder.parent()?;
    let file = |name: &str| Some(project.join(name)).filter(|p| p.is_file());
    let quick = |manifest| Proof {
        manifest,
        hard_to_restore: false,
    };
    let slow = |manifest| Proof {
        manifest,
        hard_to_restore: true,
    };
    let special = match name {
        // A tool's cache folder counts only beside the config that names the tool, so a
        // hidden folder of the same name made by something else is left alone.
        ".turbo" => file(PACKAGE_JSON)
            .filter(|_| {
                project
                    .ancestors()
                    .any(|dir| dir.join("turbo.json").is_file())
            })
            .map(quick),
        ".nuxt" => file(PACKAGE_JSON)
            .filter(|_| NUXT_CONFIG.iter().any(|c| project.join(c).is_file()))
            .map(quick),
        ".svelte-kit" => file(PACKAGE_JSON)
            .filter(|_| SVELTE_CONFIG.iter().any(|c| project.join(c).is_file()))
            .map(quick),
        ".build" => swiftpm_proof(folder),
        // `rust-targets` lists cargo's.
        "target" if project.join(CARGO_TOML).is_file() || is_cargo_written(folder) => return None,
        "build" => file(PACKAGE_JSON)
            .filter(|p| package_names(p, name))
            .map(quick),
        "dist" => file(PACKAGE_JSON)
            .filter(|p| package_names(p, name) || tsconfig_names(&project.join(TSCONFIG), name))
            .map(quick),
        // Xcode writes no `info.plist` into a folder only `-derivedDataPath` names.
        "DerivedData" if folder.join("Build").is_dir() => Some(folder.join("ModuleCache.noindex"))
            .filter(|cache| cache.is_dir())
            .map(|cache| quick(super::project_manifest_in(project).unwrap_or(cache))),
        "Library" => file(UNITY_VERSION)
            .filter(|_| project.join("Assets").is_dir())
            .map(slow),
        // Bundler's `vendor/bundle`, beside the project's Gemfile one level up.
        "bundle" if project.file_name() == Some("vendor".as_ref()) => project
            .parent()
            .map(|project| project.join("Gemfile"))
            .filter(|gemfile| gemfile.is_file() && folder.join("ruby").is_dir())
            .map(slow),
        _ => None,
    };
    special.or_else(|| RULES.iter().find_map(|rule| rule.proves(folder, name)))
}

/// Whether SwiftPM wrote `folder`: a scratch folder of any name with its tag,
/// or a `.build` with its state inside.
pub(crate) fn is_swiftpm(folder: &Path) -> bool {
    cache_tag(folder).is_some_and(|tag| tag.contains(SWIFTPM_TAG))
        || swiftpm_state(folder).is_some()
}

fn swiftpm_state(folder: &Path) -> Option<PathBuf> {
    (folder.file_name()? == ".build").then_some(())?;
    SWIFTPM_STATE
        .iter()
        .map(|name| folder.join(name))
        .find(|state| state.is_file())
}

/// A SwiftPM build folder, judged by the package beside it. One whose package
/// is gone (a removed worktree) is judged by what SwiftPM wrote.
fn swiftpm_proof(folder: &Path) -> Option<Proof> {
    let package = folder.parent()?.join("Package.swift");
    let tag = || is_swiftpm(folder).then(|| folder.join(CACHE_TAG));
    let manifest = Some(package)
        .filter(|package| package.is_file())
        .or_else(|| swiftpm_state(folder))
        .or_else(tag)?;
    Some(Proof {
        manifest,
        hard_to_restore: false,
    })
}

/// `package.json` names `folder` in one of its output fields.
fn package_names(package: &Path, folder: &str) -> bool {
    let Some(json) = read_json(package) else {
        return false;
    };
    OUTPUT_FIELDS
        .iter()
        .filter_map(|field| json.get(field))
        .any(|value| names_folder(value, folder))
}

/// `tsconfig.json` writes its output to `folder` (`compilerOptions.outDir`).
/// A tsconfig with comments is not JSON and proves nothing.
fn tsconfig_names(tsconfig: &Path, folder: &str) -> bool {
    read_json(tsconfig)
        .as_ref()
        .and_then(|json| {
            json.get("compilerOptions")?
                .get("outDir")?
                .as_str()
                .map(str::to_owned)
        })
        .is_some_and(|out| first_component(&out) == Some(folder))
}

/// Reading a file kept only in iCloud would download it, so it proves nothing.
pub(crate) fn read_local(path: &Path) -> Option<String> {
    let here = std::fs::metadata(path).is_ok_and(|meta| !is_dataless(&meta));
    here.then(|| std::fs::read_to_string(path).ok())?
}

pub(crate) fn read_json(path: &Path) -> Option<serde_json::Value> {
    serde_json::from_str(&read_local(path)?).ok()
}

/// A string inside `value` (nested arrays and objects too) is a path whose
/// first component is `folder`.
fn names_folder(value: &serde_json::Value, folder: &str) -> bool {
    match value {
        serde_json::Value::String(path) => first_component(path) == Some(folder),
        serde_json::Value::Array(values) => values.iter().any(|v| names_folder(v, folder)),
        serde_json::Value::Object(map) => map.values().any(|v| names_folder(v, folder)),
        _ => false,
    }
}

/// `./dist/index.js` and `dist` → `dist`; nothing for `../dist` or `/dist`.
fn first_component(path: &str) -> Option<&str> {
    let mut parts = path.split('/').filter(|p| !p.is_empty() && *p != ".");
    let first = parts.next()?;
    (!path.starts_with('/') && first != "..").then_some(first)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    fn project(root: &Path, name: &str, files: &[(&str, &str)], output: &[&str]) -> PathBuf {
        let dir = root.join(name);
        fs::create_dir_all(&dir).unwrap();
        for (file, text) in files {
            fs::write(dir.join(file), text).unwrap();
        }
        for folder in output {
            fs::create_dir_all(dir.join(folder)).unwrap();
            fs::write(dir.join(folder).join("out"), vec![1u8; 4096]).unwrap();
        }
        dir
    }

    fn found(root: &Path) -> Vec<String> {
        let mut names: Vec<String> = find_build_folders(&ScanContext::unchecked(), root, None)
            .into_iter()
            .map(|(path, _)| path.strip_prefix(root).unwrap().display().to_string())
            .collect();
        names.sort();
        names
    }

    #[test]
    fn only_folders_their_manifest_proves_generated_are_found() {
        let root = tempfile::tempdir().unwrap();
        let root = root.path();
        project(root, "next", &[(PACKAGE_JSON, "{}")], &[".next"]);
        project(root, "pods", &[("Podfile", "")], &["Pods"]);
        project(root, "gradle", &[("build.gradle.kts", "")], &["build"]);
        let lib = r#"{"main": "./dist/index.js", "files": ["dist"]}"#;
        project(root, "lib", &[(PACKAGE_JSON, lib)], &["dist"]);
        let ts = r#"{"compilerOptions": {"outDir": "./dist"}}"#;
        project(
            root,
            "ts",
            &[(PACKAGE_JSON, "{}"), (TSCONFIG, ts)],
            &["dist"],
        );
        let cra = r#"{"exports": {".": {"import": "./build/x.mjs"}}}"#;
        project(root, "cra", &[(PACKAGE_JSON, cra)], &["build"]);
        // The name alone proves nothing: these hold sources.
        project(
            root,
            "scripts",
            &[(PACKAGE_JSON, r#"{"main": "src/index.js"}"#)],
            &["build", "dist"],
        );
        project(root, "plain", &[], &["build", "dist", ".next", "Pods"]);
        project(
            root,
            "outside",
            &[(PACKAGE_JSON, r#"{"main": "../dist/x.js"}"#)],
            &["dist"],
        );
        project(
            root,
            "jsonc",
            &[(PACKAGE_JSON, "{}"), (TSCONFIG, "{ // c\n }")],
            &["dist"],
        );
        assert_eq!(
            found(root),
            [
                "cra/build",
                "gradle/build",
                "lib/dist",
                "next/.next",
                "pods/Pods",
                "ts/dist"
            ]
        );
    }

    #[test]
    fn tool_folders_are_found_only_beside_the_config_that_names_their_tool() {
        let root = tempfile::tempdir().unwrap();
        let root = root.path();
        project(
            root,
            "nuxt",
            &[(PACKAGE_JSON, "{}"), ("nuxt.config.ts", "")],
            &[".nuxt"],
        );
        project(
            root,
            "kit",
            &[(PACKAGE_JSON, "{}"), ("svelte.config.js", "")],
            &[".svelte-kit"],
        );
        project(root, "swift", &[("Package.swift", "")], &[".build"]);
        // A monorepo's package finds `turbo.json` above it.
        project(root, "mono", &[("turbo.json", "{}")], &[]);
        project(root, "mono/app", &[(PACKAGE_JSON, "{}")], &[".turbo"]);
        // The same folder names with no config that names their tool.
        project(root, "bare-nuxt", &[(PACKAGE_JSON, "{}")], &[".nuxt"]);
        project(root, "bare-kit", &[(PACKAGE_JSON, "{}")], &[".svelte-kit"]);
        project(root, "bare-turbo", &[(PACKAGE_JSON, "{}")], &[".turbo"]);
        project(root, "no-swift", &[], &[".build"]);
        assert_eq!(
            found(root),
            [
                "kit/.svelte-kit",
                "mono/app/.turbo",
                "nuxt/.nuxt",
                "swift/.build"
            ]
        );
    }

    #[test]
    fn the_walk_skips_node_modules_rust_targets_hidden_and_found_folders() {
        let root = tempfile::tempdir().unwrap();
        let root = root.path();
        let pkg = r#"{"main": "dist/i.js"}"#;
        let app = project(root, "app", &[(PACKAGE_JSON, "{}")], &[".next"]);
        project(
            &app.join(".next"),
            "inner",
            &[(PACKAGE_JSON, pkg)],
            &["dist"],
        );
        project(
            &app.join("node_modules"),
            "dep",
            &[(PACKAGE_JSON, pkg)],
            &["dist"],
        );
        let crate_dir = project(root, "crate", &[("Cargo.toml", "")], &["target"]);
        project(
            &crate_dir.join("target"),
            "debug",
            &[("build.gradle", "")],
            &["build"],
        );
        project(
            &root.join(".hidden"),
            "x",
            &[(PACKAGE_JSON, pkg)],
            &["dist"],
        );
        assert_eq!(found(root), ["app/.next"]);
    }

    #[test]
    fn the_cli_offers_only_idle_projects() {
        let root = tempfile::tempdir().unwrap();
        let dir = project(root.path(), "next", &[(PACKAGE_JSON, "{}")], &[".next"]);
        assert!(find_build_folders(&ScanContext::unchecked(), root.path(), Some(30)).is_empty());
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(31 * 86_400);
        fs::File::open(dir.join(PACKAGE_JSON))
            .unwrap()
            .set_modified(old)
            .unwrap();
        let idle = find_build_folders(&ScanContext::unchecked(), root.path(), Some(30));
        assert_eq!(idle, [(dir.join(".next"), dir.join(PACKAGE_JSON))]);
        let state = project(root.path(), "gone", &[], &[".build"]).join(".build/build.db");
        fs::write(&state, "").unwrap();
        fs::File::open(&state).unwrap().set_modified(old).unwrap();
        let find = |days| find_build_folders(&ScanContext::unchecked(), root.path(), days).len();
        assert_eq!(
            (find(Some(30)), find(None)),
            (1, 2),
            "no project says it is idle"
        );
    }

    #[test]
    fn the_guard_refuses_a_folder_its_project_no_longer_names() {
        let root = tempfile::tempdir().unwrap();
        let dir = project(
            root.path(),
            "lib",
            &[(PACKAGE_JSON, r#"{"main": "dist/i.js"}"#)],
            &["dist"],
        );
        let runner = Arc::new(crate::runner::test_support::MockRunner::new());
        let provider = BuildFolders {
            idle_days: 30,
            all_projects: true,
            safe: SafeRule::Untouched { days: 7 },
            search_roots: vec![root.path().to_path_buf()],
            runner,
        };
        assert_eq!(provider.check_item(&dir.join("dist")), Ok(()));
        fs::write(dir.join(PACKAGE_JSON), r#"{"main": "src/i.js"}"#).unwrap();
        assert!(provider.check_item(&dir.join("dist")).is_err());
    }

    /// `entries` made in a fresh project: a name ending in `/` is a folder.
    fn made(entries: &[&str]) -> tempfile::TempDir {
        let root = tempfile::tempdir().unwrap();
        for entry in entries {
            let path = root.path().join(entry);
            if entry.ends_with('/') {
                fs::create_dir_all(path).unwrap();
            } else {
                fs::create_dir_all(path.parent().unwrap()).unwrap();
                fs::write(path, "x").unwrap();
            }
        }
        root
    }

    /// Each folder with everything that proves it, the file its project is
    /// judged by, and whether it is hard to restore. Taking any one entry
    /// away must take the proof away.
    const PROVEN: &[(&str, &[&str], &str, bool)] = &[
        (".angular", &["package.json"], "package.json", false),
        (".parcel-cache", &["package.json"], "package.json", false),
        (".astro", &["package.json"], "package.json", false),
        (
            ".output",
            &[".output/nitro.json"],
            ".output/nitro.json",
            false,
        ),
        (".vite", &[".vite/deps/"], ".vite/deps", false),
        (
            ".docusaurus",
            &[".docusaurus/DONT-EDIT-THIS-FOLDER"],
            ".docusaurus/DONT-EDIT-THIS-FOLDER",
            false,
        ),
        (
            "storybook-static",
            &[".storybook/", "storybook-static/iframe.html"],
            "storybook-static/iframe.html",
            false,
        ),
        (
            "coverage",
            &["coverage/lcov.info"],
            "coverage/lcov.info",
            false,
        ),
        (
            "coverage",
            &["coverage/clover.xml"],
            "coverage/clover.xml",
            false,
        ),
        (
            "DerivedData",
            &["DerivedData/info.plist"],
            "DerivedData/info.plist",
            false,
        ),
        (
            "DerivedData",
            &["DerivedData/Build/", "DerivedData/ModuleCache.noindex/"],
            "DerivedData/ModuleCache.noindex",
            false,
        ),
        (
            ".pytest_cache",
            &[".pytest_cache/CACHEDIR.TAG"],
            ".pytest_cache/CACHEDIR.TAG",
            false,
        ),
        (
            ".mypy_cache",
            &[".mypy_cache/CACHEDIR.TAG"],
            ".mypy_cache/CACHEDIR.TAG",
            false,
        ),
        (
            ".ruff_cache",
            &[".ruff_cache/CACHEDIR.TAG"],
            ".ruff_cache/CACHEDIR.TAG",
            false,
        ),
        (".tox", &["tox.ini"], "tox.ini", false),
        (".nox", &["noxfile.py"], "noxfile.py", false),
        ("target", &["pom.xml"], "pom.xml", false),
        ("target", &["build.sbt"], "build.sbt", false),
        (
            ".gradle",
            &["settings.gradle.kts"],
            "settings.gradle.kts",
            false,
        ),
        (".cxx", &["build.gradle"], "build.gradle", false),
        (".dart_tool", &["pubspec.yaml"], "pubspec.yaml", false),
        ("build", &["pubspec.yaml"], "pubspec.yaml", false),
        (
            "obj",
            &["obj/project.assets.json"],
            "obj/project.assets.json",
            false,
        ),
        ("bin", &["App.csproj", "bin/Debug/"], "App.csproj", false),
        ("bin", &["App.fsproj", "bin/Release/"], "App.fsproj", false),
        (
            "cmake-build-debug",
            &["cmake-build-debug/CMakeCache.txt"],
            "cmake-build-debug/CMakeCache.txt",
            false,
        ),
        (".zig-cache", &["build.zig"], "build.zig", false),
        ("zig-out", &["build.zig"], "build.zig", true),
        ("_build", &["mix.exs"], "mix.exs", false),
        (".stack-work", &["stack.yaml"], "stack.yaml", false),
        (
            "dist-newstyle",
            &["dist-newstyle/cache/"],
            "dist-newstyle/cache",
            false,
        ),
        ("elm-stuff", &["elm.json"], "elm.json", false),
        (".cpcache", &["deps.edn"], "deps.edn", false),
        (
            ".build",
            &[".build/workspace-state.json"],
            ".build/workspace-state.json",
            false,
        ),
        (".build", &[".build/build.db"], ".build/build.db", false),
        ("Library", &["Assets/", UNITY_VERSION], UNITY_VERSION, true),
        ("Intermediate", &["Game.uproject"], "Game.uproject", true),
        (
            "DerivedDataCache",
            &["Game.uproject"],
            "Game.uproject",
            true,
        ),
        (".godot", &["project.godot"], "project.godot", true),
        (".import", &["project.godot"], "project.godot", true),
        (
            "vendor",
            &["composer.json", "vendor/autoload.php"],
            "composer.json",
            true,
        ),
        ("deps", &["mix.exs"], "mix.exs", true),
        (
            "vendor/bundle",
            &["Gemfile", "vendor/bundle/ruby/"],
            "Gemfile",
            true,
        ),
        (
            ".terraform",
            &[".terraform.lock.hcl"],
            ".terraform.lock.hcl",
            true,
        ),
    ];

    #[test]
    fn each_tools_folder_needs_everything_that_proves_it() {
        for &(folder, proof, manifest, hard_to_restore) in PROVEN {
            let own = format!("{folder}/");
            let mut entries = vec![own.as_str()];
            entries.extend(proof);
            let root = made(&entries);
            let expected = Proof {
                manifest: root.path().join(manifest),
                hard_to_restore,
            };
            assert_eq!(
                named_proof(&root.path().join(folder)),
                Some(expected),
                "{folder}"
            );
            assert_eq!(found(root.path()), [folder], "the walk lists {folder}");
            for missing in proof {
                let rest: Vec<_> = entries.iter().copied().filter(|e| e != missing).collect();
                let root = made(&rest);
                let proof = proof_of(&root.path().join(folder));
                assert_eq!(proof, None, "{folder} without {missing}");
            }
        }
    }

    #[test]
    fn every_rule_of_the_table_is_tested() {
        let tested = |name: &str| match name.strip_suffix('*') {
            Some(prefix) => PROVEN.iter().any(|case| case.0.starts_with(prefix)),
            None => PROVEN.iter().any(|case| case.0 == name),
        };
        // Tested above, or a second name for the same rule.
        let elsewhere = [".next", "Pods", "zig-cache"];
        for name in RULES.iter().flat_map(|rule| rule.names) {
            assert!(tested(name) || elsewhere.contains(name), "{name}");
        }
    }

    #[test]
    fn folders_that_may_hold_work_are_never_listed() {
        let root = made(&[
            "out/index.html",
            "Assets/",
            UNITY_VERSION,
            "Build/Game.app/",
            "Builds/Game.app/",
            "Game.uproject",
            "Saved/x",
            "Binaries/x",
            "go.mod",
            "Gemfile",
            "vendor/lib/x",
            "bin/setup",
            "package.json",
            ".gitignore",
        ]);
        assert_eq!(found(root.path()), Vec::<String>::new());
    }

    #[test]
    fn a_projects_own_file_is_judged_before_its_tools() {
        let root = made(&["package.json", ".vite/deps/", "coverage/lcov.info"]);
        for folder in [".vite", "coverage"] {
            let manifest = manifest_of(&root.path().join(folder));
            assert_eq!(manifest, Some(root.path().join(PACKAGE_JSON)));
        }
    }

    fn tag(folder: &Path, tool: &str) {
        fs::create_dir_all(folder).unwrap();
        let text = format!("Signature: 8a477f597d28d172789f06886806bc55\n# {tool}\n");
        fs::write(folder.join(CACHE_TAG), text).unwrap();
    }

    #[test]
    fn a_swiftpm_folder_of_any_name_is_known_by_its_tag() {
        let root = tempfile::tempdir().unwrap();
        let root = root.path();
        let by_swiftpm = "This file is a cache directory tag created by Swift Package Manager.";
        tag(&root.join("app/scratch"), by_swiftpm);
        tag(&root.join("app/other"), "created by some other tool");
        // `--scratch-path .` leaves the tag in the package itself.
        tag(&root.join("own"), by_swiftpm);
        fs::write(root.join("own/Package.swift"), "").unwrap();
        fs::write(root.join("app/fake"), "").unwrap();
        assert_eq!(found(root), ["app/scratch"]);
        assert_eq!(proof_of(&root.join("own")), None);
        fs::write(root.join("app/other").join(CACHE_TAG), by_swiftpm).unwrap();
        assert_eq!(found(root), ["app/scratch"], "no signature, no tag");
    }

    #[test]
    fn worktrees_in_a_hidden_folder_are_searched_and_nothing_beside_them() {
        let next = |dir: &str| [format!("{dir}/package.json"), format!("{dir}/.next/")];
        let entries: Vec<String> = [
            "app/.claude/worktrees/one",
            "app/.cursor/worktrees/two",
            "app/.worktrees/three/web",
            "app/.claude/skills/tool",
            "app/.vscode/extension",
        ]
        .into_iter()
        .flat_map(next)
        .collect();
        let root = made(&entries.iter().map(String::as_str).collect::<Vec<_>>());
        assert_eq!(
            found(root.path()),
            [
                "app/.claude/worktrees/one/.next",
                "app/.cursor/worktrees/two/.next",
                "app/.worktrees/three/web/.next",
            ]
        );
    }

    #[test]
    fn a_folder_hard_to_restore_is_never_safe_in_an_idle_project() {
        use crate::clean::providers::project_activity::test_support::{git_args, never_fetches};
        use crate::clean::providers::project_activity::{GIT, STATUS};
        let root = made(&[".git/", "mix.exs", "_build/x", "deps/x"]);
        let dir = root.path();
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(40 * 86_400);
        let manifest = fs::File::open(dir.join("mix.exs")).unwrap();
        manifest.set_modified(old).unwrap();
        let mut runner = crate::clean::providers::project_activity::test_support::no_filters(
            crate::runner::test_support::MockRunner::new(),
            dir,
        );
        let answers: [(&Path, &[&str]); 4] = [
            (dir, &["log", "-1", "--format=%ct", "--", "."]),
            (dir, &STATUS),
            (&dir.join("_build"), &["ls-files", "--", "."]),
            (&dir.join("deps"), &["ls-files", "--", "."]),
        ];
        for (index, (at, args)) in answers.into_iter().enumerate() {
            let args = git_args(at, args);
            let args: Vec<&str> = args.iter().map(String::as_str).collect();
            let out = if index == 0 { "1" } else { "" };
            runner = never_fetches(runner, at).with_exit(GIT, &args, 0, out);
        }
        let provider = BuildFolders {
            idle_days: 30,
            all_projects: true,
            safe: SafeRule::Untouched { days: 7 },
            search_roots: vec![dir.to_path_buf()],
            runner: Arc::new(runner),
        };
        let mut items = provider.discover(&ScanContext::unchecked()).unwrap();
        items.sort_by(|a, b| a.path.cmp(&b.path));
        let risks: Vec<_> = items.iter().map(|item| item.risk).collect();
        assert_eq!(risks, [RiskLevel::Safe, RiskLevel::Review]);
        let marks = [Evidence::IdleProject, Evidence::HardToRestore];
        assert!(items[1].evidence.ends_with(&marks));
    }
}
