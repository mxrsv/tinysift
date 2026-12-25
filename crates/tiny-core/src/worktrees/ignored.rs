//! What git ignores in a worktree and a build does not bring back, such as
//! `.env`: it is in no commit, so once the Trash is emptied it is gone.
//! The person is told before a worktree moves and before the Trash empties.

use std::path::Path;

use serde::{Deserialize, Serialize};

use super::status::{ask, gitlinks, is_populated, SUBMODULE_DEPTH};
use crate::clean::providers::project_activity::fetch_refusal;
use crate::runner::CommandRunner;

/// Names kept per worktree; `more` counts the rest.
const MOST_NAMES: usize = 20;

/// Folders a build, an install or a tool makes again.
const MADE_AGAIN: &[&str] = &[
    "node_modules",
    "bower_components",
    "target",
    ".build",
    "build",
    "dist",
    "out",
    "coverage",
    "Pods",
    "DerivedData",
    "__pycache__",
    ".venv",
    "venv",
    ".tox",
    ".next",
    ".nuxt",
    ".output",
    ".svelte-kit",
    ".turbo",
    ".parcel-cache",
    ".cache",
    ".gradle",
    ".swiftpm",
    ".pytest_cache",
    ".mypy_cache",
    ".ruff_cache",
];
/// Names of [`MADE_AGAIN`] people also give folders git tracks, so a single
/// ignored file in one can be theirs.
const ALSO_KEPT_BY_HAND: &[&str] = &["target", "build", "dist", "out", "coverage"];
const ENV_FILE: &str = ".env";
/// Files a tool writes again.
const REWRITTEN: &[&str] = &[".DS_Store", ".eslintcache"];
const REWRITTEN_ENDINGS: &[&str] = &[".pyc", ".tsbuildinfo"];

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Ignored {
    /// Paths in the worktree, a folder with a trailing `/`: `.env` files
    /// first, then other files, then folders.
    pub names: Vec<String>,
    /// How many more there are than `names` holds.
    pub more: u64,
    /// Why git could not say; `names` may then lack some.
    pub unread: Option<String>,
}

/// Reads only; git lists names and runs nothing of the repository's.
pub fn of(runner: &dyn CommandRunner, worktree: &Path) -> Ignored {
    let mut found = Vec::new();
    let unread = collect(runner, worktree, "", 0, &mut found).err();
    found.sort_by_key(|name| (rank(name), name.clone()));
    let more = found.len().saturating_sub(MOST_NAMES) as u64;
    found.truncate(MOST_NAMES);
    Ignored {
        names: found,
        more,
        unread,
    }
}

fn collect(
    runner: &dyn CommandRunner,
    folder: &Path,
    prefix: &str,
    depth: usize,
    found: &mut Vec<String>,
) -> Result<(), String> {
    let dir = folder
        .to_str()
        .ok_or_else(|| "its path is not valid UTF-8".to_string())?;
    if let Some(why) = fetch_refusal(runner, dir).map_err(|e| e.to_string())? {
        return Err(why);
    }
    let listed = ask(
        runner,
        dir,
        &[
            "ls-files",
            "--others",
            "--ignored",
            "--exclude-standard",
            "--directory",
            "-z",
        ],
    )?;
    let mut names: Vec<&str> = listed.split('\0').filter(|n| !n.is_empty()).collect();
    names.sort_unstable();
    // Git also lists a folder that holds nothing but ignored entries, beside
    // those entries: they speak for it. Sorted, they come right after it.
    let spoken_for = |at: usize| {
        let next = names.get(at + 1);
        names[at].ends_with('/') && next.is_some_and(|next| next.starts_with(names[at]))
    };
    found.extend(
        (0..names.len())
            .filter(|at| !spoken_for(*at) && !is_made_again(names[*at]))
            .map(|at| format!("{prefix}{}", names[at])),
    );
    let staged = ask(runner, dir, &["ls-files", "--stage", "-z"])?;
    for (_, sub) in gitlinks(&staged) {
        let path = folder.join(sub);
        if is_populated(&path)? {
            if depth >= SUBMODULE_DEPTH {
                return Err("its submodules nest too deep to check".into());
            }
            collect(runner, &path, &format!("{prefix}{sub}/"), depth + 1, found)?;
        }
    }
    Ok(())
}

fn last_name(name: &str) -> &str {
    let name = name.trim_end_matches('/');
    name.rsplit('/').next().unwrap_or(name)
}

fn is_made_again(name: &str) -> bool {
    let last = last_name(name);
    if name.ends_with('/') {
        return MADE_AGAIN.contains(&last);
    }
    if last.starts_with(ENV_FILE) {
        return false;
    }
    // One file of such a folder is listed by itself when git tracks another.
    let mut inside = name.split('/').rev().skip(1);
    inside.any(|folder| MADE_AGAIN.contains(&folder) && !ALSO_KEPT_BY_HAND.contains(&folder))
        || REWRITTEN.contains(&last)
        || REWRITTEN_ENDINGS
            .iter()
            .any(|ending| last.ends_with(ending))
}

/// The order names are shown in. What git lists one by one in a build folder
/// (`dist/*` with one file kept) come last, so they never crowd out others.
fn rank(name: &str) -> u8 {
    let mut inside = name.split('/').rev().skip(1);
    if last_name(name).starts_with(ENV_FILE) {
        0
    } else if inside.any(|f| ALSO_KEPT_BY_HAND.contains(&f)) {
        3
    } else if name.ends_with('/') {
        2
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use std::fs;

    use super::super::tests::{commit, git, Fixture};
    use super::*;
    use crate::runner::RealRunner;

    #[test]
    fn what_no_build_brings_back_is_named_env_files_first() {
        let f = Fixture::new("main");
        let wt = f.branch("wt", "feat");
        fs::write(
            wt.join(".gitignore"),
            "node_modules/\n.env*\nnotes.txt\ndata/\n*.pyc\n",
        )
        .unwrap();
        git(&wt, &["add", ".gitignore"]);
        git(&wt, &["commit", "-qm", "ignore"]);
        assert_eq!(of(&RealRunner, &wt), Ignored::default());
        for folder in ["node_modules/x", "data", "apps/web", "lib/node_modules"] {
            fs::create_dir_all(wt.join(folder)).unwrap();
        }
        for file in [
            "node_modules/x/.env",
            "lib/node_modules/a.js",
            "data/rows.csv",
            "notes.txt",
            "a.pyc",
            ".env.local",
            "apps/web/.env",
        ] {
            fs::write(wt.join(file), "x").unwrap();
        }
        let ignored = of(&RealRunner, &wt);
        assert_eq!(
            ignored.names,
            [".env.local", "apps/web/.env", "notes.txt", "data/"]
        );
        assert_eq!((ignored.more, ignored.unread), (0, None));
    }

    #[test]
    fn a_file_in_a_build_folder_git_tracks_is_named() {
        let f = Fixture::new("main");
        let wt = f.branch("wt", "feat");
        fs::write(wt.join(".gitignore"), ".env\nsigning.key\nout/\n").unwrap();
        fs::create_dir(wt.join("build")).unwrap();
        fs::write(wt.join("build/make.sh"), "x").unwrap();
        git(&wt, &["add", ".gitignore", "build/make.sh"]);
        git(&wt, &["commit", "-qm", "scripts"]);
        fs::create_dir(wt.join("out")).unwrap();
        for file in ["build/.env", "build/signing.key", "out/a.o"] {
            fs::write(wt.join(file), "x").unwrap();
        }
        let names = of(&RealRunner, &wt).names;
        assert_eq!(names, ["build/.env", "build/signing.key"]);
    }

    #[test]
    fn a_submodules_ignored_files_count_and_a_failure_is_told() {
        let f = Fixture::new("main");
        let wt = f.branch("wt", "feat");
        let sub = wt.join("vendor");
        fs::create_dir(&sub).unwrap();
        git(&sub, &["init", "-q", "-b", "main"]);
        fs::write(sub.join(".gitignore"), ".env\n").unwrap();
        commit(&sub, "lib");
        fs::write(sub.join(".env"), "x").unwrap();
        // Taken in with no `.gitmodules`.
        git(&wt, &["add", "--", "vendor"]);
        assert!(of(&RealRunner, &wt)
            .names
            .contains(&"vendor/.env".to_string()));
        assert!(of(&RealRunner, &f.root.join("missing")).unread.is_some());
    }

    #[test]
    fn a_long_list_is_cut_and_counted() {
        let f = Fixture::new("main");
        let wt = f.branch("wt", "feat");
        fs::write(wt.join(".gitignore"), "*.key\n").unwrap();
        fs::create_dir(wt.join("dist")).unwrap();
        fs::write(wt.join("dist/keep"), "x").unwrap();
        git(&wt, &["add", "dist/keep"]);
        for n in 0..MOST_NAMES + 3 {
            fs::write(wt.join(format!("dist/{n}.key")), "x").unwrap();
        }
        fs::create_dir_all(wt.join("dist/lib.key")).unwrap();
        fs::write(wt.join("dist/lib.key/a"), "x").unwrap();
        fs::create_dir(wt.join("secrets.key")).unwrap();
        fs::write(wt.join("secrets.key/a"), "x").unwrap();
        fs::write(wt.join("server.key"), "x").unwrap();
        let ignored = of(&RealRunner, &wt);
        assert_eq!((ignored.names.len(), ignored.more), (MOST_NAMES, 6));
        let first = &ignored.names[..2];
        assert_eq!(first, ["server.key", "secrets.key/"], "before the build's");
    }
}
