//! Whether a folder named like build output is one (LW3): `build` in a
//! project is Smart Clean's, `~/Movies/build` is the user's. The name alone
//! decides only for the names nothing else uses; every other one needs a
//! project file beside it or a marker its tool writes inside. Where Smart
//! Clean looks for projects, what it proves to be build output is one too, so
//! no file is in both lists.

use std::ffi::OsStr;
use std::fs;
use std::path::Path;

use crate::clean::providers::build_folders::proof_of;
use crate::clean::providers::project_roots::may_hold_projects_at;
use crate::clean::providers::rust_targets::is_cargo_written;

/// Names no person gives a folder of their own.
const ALWAYS: &[&str] = &["node_modules", "__pycache__"];

/// The marker many tools leave in a folder they can build again.
const CACHE_TAG: &str = "CACHEDIR.TAG";

struct Rule {
    name: &'static str,
    /// Files beside the folder, any of which proves it.
    beside: &'static [&'static str],
    /// Extensions of entries beside the folder that prove it.
    beside_extensions: &'static [&'static str],
    /// Entries inside the folder that prove it.
    inside: &'static [&'static str],
}

/// The files that make their folder a project which builds into `build` or
/// `dist`.
const PROJECT_FILES: &[&str] = &[
    "package.json",
    "tsconfig.json",
    "Cargo.toml",
    "Package.swift",
    "Podfile",
    "build.gradle",
    "build.gradle.kts",
    "settings.gradle",
    "settings.gradle.kts",
    "pom.xml",
    "pyproject.toml",
    "setup.py",
    "setup.cfg",
    "CMakeLists.txt",
    "Makefile",
    "meson.build",
    "pubspec.yaml",
    "go.mod",
    "composer.json",
    "Gemfile",
];
const XCODE: &[&str] = &["xcodeproj", "xcworkspace"];

const RULES: &[Rule] = &[
    Rule {
        name: "build",
        beside: PROJECT_FILES,
        beside_extensions: XCODE,
        inside: &["CMakeCache.txt", CACHE_TAG],
    },
    Rule {
        name: "dist",
        beside: PROJECT_FILES,
        beside_extensions: &[],
        inside: &[CACHE_TAG],
    },
    Rule {
        name: "target",
        beside: &["Cargo.toml", "pom.xml", "build.sbt"],
        beside_extensions: &[],
        inside: &[CACHE_TAG, ".rustc_info.json"],
    },
    Rule {
        name: "vendor",
        beside: &[
            "go.mod",
            "composer.json",
            "Gemfile",
            "Cargo.toml",
            "package.json",
        ],
        beside_extensions: &[],
        inside: &[],
    },
    Rule {
        name: "venv",
        beside: &[],
        beside_extensions: &[],
        inside: &["pyvenv.cfg"],
    },
    Rule {
        name: "env",
        beside: &[],
        beside_extensions: &[],
        inside: &["pyvenv.cfg"],
    },
    Rule {
        name: "DerivedData",
        beside: &["Package.swift"],
        beside_extensions: XCODE,
        inside: &["ModuleCache.noindex", "CompilationCache.noindex"],
    },
    Rule {
        name: "Pods",
        beside: &["Podfile"],
        beside_extensions: &[],
        inside: &["Manifest.lock"],
    },
];

/// True when `folder`, called `name`, is output a tool can make again.
/// `beside` yields the names in the folder that holds it.
pub(super) fn is_build_output<'a>(
    folder: &Path,
    name: &str,
    home: &Path,
    mut beside: impl Iterator<Item = &'a OsStr>,
) -> bool {
    if ALWAYS.contains(&name) {
        return true;
    }
    let known = RULES.iter().find(|rule| rule.name == name);
    known.is_some_and(|rule| {
        beside.any(|entry| {
            entry.to_str().is_some_and(|e| rule.beside.contains(&e))
                || Path::new(entry)
                    .extension()
                    .and_then(OsStr::to_str)
                    .is_some_and(|e| rule.beside_extensions.contains(&e))
        }) || rule
            .inside
            .iter()
            .any(|entry| fs::symlink_metadata(folder.join(entry)).is_ok())
    }) || (may_hold_projects_at(folder, home)
        && (proof_of(folder).is_some() || is_cargo_written(folder)))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn judged(name: &str, beside: &[&str], inside: &[&str]) -> bool {
        let dir = tempfile::tempdir().unwrap();
        let folder = dir.path().join(name);
        fs::create_dir(&folder).unwrap();
        for entry in inside {
            fs::write(folder.join(entry), "x").unwrap();
        }
        is_build_output(&folder, name, dir.path(), beside.iter().map(OsStr::new))
    }

    #[test]
    fn a_name_alone_proves_only_what_no_person_uses() {
        assert!(judged("node_modules", &[], &[]));
        assert!(judged("__pycache__", &[], &[]));
        for name in [
            "build",
            "dist",
            "target",
            "vendor",
            "venv",
            "DerivedData",
            "Pods",
        ] {
            assert!(!judged(name, &["notes.txt"], &["movie.mov"]), "{name}");
        }
        assert!(!judged("renders", &["package.json"], &[]));
    }

    #[test]
    fn a_project_file_beside_it_or_a_marker_inside_proves_it() {
        assert!(judged("build", &["package.json"], &[]));
        assert!(judged("build", &["App.xcodeproj"], &[]));
        assert!(judged("build", &[], &["CMakeCache.txt"]));
        assert!(judged("dist", &["pyproject.toml"], &[]));
        assert!(judged("target", &["Cargo.toml"], &[]));
        assert!(judged("target", &[], &[CACHE_TAG]));
        assert!(judged("vendor", &["go.mod"], &[]));
        assert!(judged("venv", &[], &["pyvenv.cfg"]));
        assert!(judged("env", &[], &["pyvenv.cfg"]) && !judged("env", &["package.json"], &[]));
        assert!(judged("DerivedData", &["App.xcworkspace"], &[]));
        assert!(judged("Pods", &["Podfile"], &[]));
        // Another kind of project proves nothing about this name.
        assert!(!judged("target", &["package.json"], &[]));
    }
}
