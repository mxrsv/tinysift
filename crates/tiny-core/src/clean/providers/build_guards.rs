//! What sizing a project's build output shows about it besides its size: a
//! git repository inside it, which may hold code no build brings back, and
//! files of a `node_modules` changed after the install that wrote it. The
//! sizing walk reads every file anyway, so neither costs a walk of its own.

use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path, PathBuf};

use super::is_node_modules;
use crate::clean::freed_size::FreedBytes;
use crate::clean::fs_safe::{finish_freed, fold_files, size_all_with};
use crate::clean::list_folder::SeenFile;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, RiskLevel};

/// What each package manager writes into `node_modules` once an install is
/// done: npm, pnpm, Yarn 1 and Yarn's newer versions.
const INSTALL_RECORDS: [&str; 4] = [
    ".package-lock.json",
    ".modules.yaml",
    ".yarn-integrity",
    ".yarn-state.yml",
];
/// Folders in `node_modules` that hold the packages themselves although
/// their name starts with a dot: pnpm's, Yarn's and Bun's.
const PACKAGE_STORES: [&str; 3] = [".pnpm", ".store", ".bun"];
/// The install's last scripts and links may still write after the record.
const SETTLING_SECS: i64 = 60;

/// Build folders whose programs run from there, and so may write a database
/// beside themselves: .NET's and Dart's.
const RUN_IN_PLACE: [&str; 2] = ["bin", ".dart_tool"];
const DATABASES: [&str; 4] = ["db", "sqlite", "sqlite3", "db3"];

/// Where a tool clones the packages it builds, so a repository there is its own.
const SWIFTPM_CLONES: &str = "checkouts";
const CMAKE_CLONES: &str = "_deps";

/// Why files changed in a `node_modules` keep it at run time.
pub(crate) const EDITED: &str = "files in it were changed after the install";

/// A project's build output with what its project's activity made of it.
pub(crate) type Judged = (PathBuf, RiskLevel, Vec<Evidence>);

/// Sizes `judged` in parallel as items of the category `id`. Output holding a
/// git repository is left out, noted as refused; a `node_modules` changed by
/// hand is left for the user to pick (`Evidence::EditedInside`).
pub(crate) fn size_and_guard(
    judged: Vec<Judged>,
    id: &str,
    label: &str,
    ctx: &ScanContext<'_>,
) -> Vec<CleanItem> {
    let paths: Vec<&Path> = judged.iter().map(|(path, ..)| path.as_path()).collect();
    let sized = size_all_with(&paths, ctx, size_and_look);
    if ctx.is_cancelled() {
        return Vec::new();
    }
    let mut items = Vec::with_capacity(judged.len());
    for ((path, mut risk, mut evidence), (size, seen)) in judged.into_iter().zip(sized) {
        if let Some(repository) = seen.repository {
            ctx.note_refused(&path, holds_repository(&path, &repository));
            continue;
        }
        if seen.edited {
            leave_to_user(&mut risk, &mut evidence, Evidence::EditedInside);
        }
        if seen.database {
            leave_to_user(&mut risk, &mut evidence, Evidence::HardToRestore);
        }
        items.push(CleanItem {
            category_id: id.to_string(),
            category_label: label.to_string(),
            path,
            size,
            risk,
            evidence,
        });
    }
    items
}

/// Keeps a folder from Safe because no build gives it back as it was: `mark`
/// says why, and `Evidence::IdleProject` that nothing else does.
pub(crate) fn leave_to_user(risk: &mut RiskLevel, evidence: &mut Vec<Evidence>, mark: Evidence) {
    if *risk == RiskLevel::Safe {
        evidence.push(Evidence::IdleProject);
    }
    *risk = RiskLevel::Review;
    evidence.push(mark);
}

/// What a walk of build output saw.
#[derive(Debug, Default)]
struct Seen {
    repository: Option<PathBuf>,
    edited: bool,
    /// A program run from here kept its data beside itself.
    database: bool,
}

impl Seen {
    /// Several threads look at once, so of two repositories the first by path
    /// is named: every scan then gives the same reason.
    fn merge(&mut self, other: Seen) {
        self.repository = match (self.repository.take(), other.repository) {
            (Some(one), Some(two)) => Some(one.min(two)),
            (one, two) => one.or(two),
        };
        self.edited |= other.edited;
        self.database |= other.database;
    }
}

fn size_and_look(folder: &Path, ctx: &ScanContext<'_>) -> (u64, Seen) {
    let installed = installed_at(folder);
    let run_in_place = runs_in_place(folder);
    let (freed, seen) = fold_files(
        folder,
        ctx,
        || (FreedBytes::default(), Seen::default()),
        |(freed, seen), path, file| {
            freed.add_file(path, file);
            seen.merge(Seen {
                repository: repository_of(path).filter(|repo| !cloned_by_tool(folder, repo)),
                edited: installed.is_some_and(|at| changed_since(at, folder, path, file.mtime)),
                database: run_in_place && is_database(path),
            });
        },
        |(freed, seen), (more, theirs)| {
            freed.merge(more);
            seen.merge(theirs);
        },
    );
    (finish_freed(folder, ctx, freed), seen)
}

fn runs_in_place(folder: &Path) -> bool {
    RUN_IN_PLACE.iter().any(|name| folder.ends_with(name))
}

fn is_database(path: &Path) -> bool {
    path.extension()
        .and_then(|ending| ending.to_str())
        .is_some_and(|ending| DATABASES.contains(&ending))
}

/// The repository whose git data the file `path` proves: a `.git` file, or
/// the `HEAD` of a `.git` folder.
fn repository_of(path: &Path) -> Option<PathBuf> {
    let git = match path.file_name()?.to_str()? {
        ".git" => path,
        "HEAD" => path.parent().filter(|dir| dir.ends_with(".git"))?,
        _ => return None,
    };
    git.parent().map(Path::to_path_buf)
}

/// Whether the build tool that wrote `folder` cloned `repository` into it.
fn cloned_by_tool(folder: &Path, repository: &Path) -> bool {
    let name = folder.file_name().and_then(|n| n.to_str()).unwrap_or("");
    let clones = if name.starts_with(super::build_folders::CMAKE_PREFIX) {
        CMAKE_CLONES
    } else if name == "DerivedData" || super::build_folders::is_swiftpm(folder) {
        SWIFTPM_CLONES
    } else {
        return false;
    };
    let inside = repository.strip_prefix(folder).ok().and_then(Path::parent);
    inside.is_some_and(|above| {
        above
            .components()
            .any(|part| part == Component::Normal(clones.as_ref()))
    })
}

fn holds_repository(folder: &Path, repository: &Path) -> String {
    match repository.strip_prefix(folder) {
        Ok(inside) if !inside.as_os_str().is_empty() => {
            format!("it holds a git repository ({})", inside.display())
        }
        _ => "it is a git repository".into(),
    }
}

/// `check_item`'s half of the repository guard: why `folder` must stay. Reads
/// folder listings only, and stops at the first repository. A folder that
/// cannot be listed is passed over, as a removal cannot take what it holds.
pub(crate) fn repository_refusal(folder: &Path) -> Option<String> {
    let mut left = vec![folder.to_path_buf()];
    while let Some(dir) = left.pop() {
        // Never through a symlink, not even at `folder` itself.
        if !crate::clean::fs_safe::is_dir_safe(&dir) {
            continue;
        }
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let Ok(kind) = entry.file_type() else {
                continue;
            };
            let path = entry.path();
            let git = entry.file_name() == ".git"
                && (kind.is_file() || (kind.is_dir() && path.join("HEAD").is_file()));
            if git && !cloned_by_tool(folder, &dir) {
                return Some(holds_repository(folder, &dir));
            }
            if kind.is_dir() {
                left.push(path);
            }
        }
    }
    None
}

/// When the last install into the `node_modules` at `folder` ended: npm
/// records a workspace package's in the `node_modules` of the workspace,
/// above it. `None` for any other folder and where the package manager keeps
/// no record (Bun, npm before 7): its edits cannot be told.
fn installed_at(folder: &Path) -> Option<i64> {
    if !is_node_modules(folder) {
        return None;
    }
    let project = folder.parent()?;
    let top = super::repository_root_of(project).unwrap_or(project);
    project
        .ancestors()
        .take_while(|dir| dir.starts_with(top))
        .find_map(|dir| {
            INSTALL_RECORDS
                .iter()
                .filter_map(|name| fs::symlink_metadata(dir.join("node_modules").join(name)).ok())
                .map(|meta| meta.mtime())
                .max()
        })
}

/// Whether the file `path` in `folder` was written after the install at
/// `installed`. Tools keep caches and generated clients in dot folders
/// (`.cache`, `.vite`, `.prisma`), so only what a package ships counts.
fn changed_since(installed: i64, folder: &Path, path: &Path, mtime: i64) -> bool {
    if mtime <= installed.saturating_add(SETTLING_SECS) {
        return false;
    }
    let Ok(inside) = path.strip_prefix(folder) else {
        return false;
    };
    let mut parts = inside
        .components()
        .map(|part| part.as_os_str().to_string_lossy());
    parts
        .next()
        .is_some_and(|top| !top.starts_with('.') || PACKAGE_STORES.contains(&&*top))
        && !parts.any(|part| part.starts_with('.'))
}

/// Whether `is` holds for a file under `folder`.
fn any_file(folder: &Path, is: impl Fn(&Path, &SeenFile) -> bool + Sync) -> bool {
    fold_files(
        folder,
        &ScanContext::unchecked(),
        || false,
        |any, path, file| *any |= is(path, file),
        |any, theirs| *any |= theirs,
    )
}

/// `recheck_idle`'s half of the edit guard, for a `node_modules` that had none at the scan.
pub(crate) fn refuse_if_edited(folder: &Path) -> std::result::Result<(), String> {
    let Some(installed) = installed_at(folder) else {
        return Ok(());
    };
    let edited = any_file(folder, |path, file| {
        changed_since(installed, folder, path, file.mtime)
    });
    match edited {
        true => Err(EDITED.into()),
        false => Ok(()),
    }
}

/// `recheck_idle`'s half of the database guard, for a build folder offered as
/// Safe: its program may have run since the scan.
pub(crate) fn refuse_if_database(folder: &Path) -> std::result::Result<(), String> {
    match runs_in_place(folder) && any_file(folder, |path, _| is_database(path)) {
        true => Err("a program run from it keeps a database there".into()),
        false => Ok(()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, SystemTime};

    const HOUR: u64 = 3_600;

    fn write(path: &Path, age_secs: u64) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, "x").unwrap();
        let at = SystemTime::now() - Duration::from_secs(age_secs);
        fs::File::open(path).unwrap().set_modified(at).unwrap();
    }

    /// The one item of `folder` and why it was refused, sized as Safe.
    fn guard(folder: &Path) -> (Option<CleanItem>, Option<String>) {
        let ctx = ScanContext::unchecked();
        let judged = vec![(folder.to_path_buf(), RiskLevel::Safe, Vec::new())];
        let item = size_and_guard(judged, "node-modules", "node_modules", &ctx).pop();
        (item, ctx.take_findings().refused.remove(folder))
    }

    fn risk_of_edit(record: &str, file: &str) -> RiskLevel {
        let dir = tempfile::tempdir().unwrap();
        let modules = dir.path().join("node_modules");
        write(&modules.join("dep/index.js"), 11 * HOUR);
        write(&modules.join(record), 10 * HOUR);
        write(&modules.join(file), HOUR);
        let item = guard(&modules).0.unwrap();
        let edited = item.evidence.contains(&Evidence::EditedInside);
        assert_eq!(edited, item.risk == RiskLevel::Review);
        assert_eq!(refuse_if_edited(&modules).is_err(), edited);
        item.risk
    }

    #[test]
    fn a_package_changed_after_the_install_is_not_safe() {
        for record in INSTALL_RECORDS {
            assert_eq!(
                risk_of_edit(record, "dep/index.js"),
                RiskLevel::Review,
                "{record}"
            );
        }
        let in_store = ".pnpm/dep@1.0.0/node_modules/dep/index.js";
        assert_eq!(risk_of_edit(".modules.yaml", in_store), RiskLevel::Review);
    }

    #[test]
    fn a_mark_says_whether_only_it_keeps_the_folder_from_safe() {
        for (before, first) in [
            (RiskLevel::Safe, Some(Evidence::IdleProject)),
            (RiskLevel::Review, None),
        ] {
            let (mut risk, mut evidence) = (before, vec![Evidence::WorkTreeClean]);
            for mark in [Evidence::HardToRestore, Evidence::EditedInside] {
                leave_to_user(&mut risk, &mut evidence, mark);
            }
            let marks = [Evidence::HardToRestore, Evidence::EditedInside];
            let expected: Vec<_> = [Evidence::WorkTreeClean]
                .into_iter()
                .chain(first)
                .chain(marks)
                .collect();
            assert_eq!((risk, evidence), (RiskLevel::Review, expected));
        }
    }

    #[test]
    fn what_tools_write_later_is_not_an_edit() {
        for file in [
            ".cache/babel/x.json",
            ".vite/deps/x.js",
            ".prisma/client/index.js",
            ".pnpm/client@1/node_modules/.prisma/client/index.js",
            ".pnpm-workspace-state.json",
            "dep/.DS_Store",
        ] {
            assert_eq!(
                risk_of_edit(".modules.yaml", file),
                RiskLevel::Safe,
                "{file}"
            );
        }
    }

    #[test]
    fn an_install_without_a_record_or_still_settling_is_not_judged() {
        let dir = tempfile::tempdir().unwrap();
        let modules = dir.path().join("node_modules");
        write(&modules.join("dep/index.js"), HOUR);
        assert_eq!(guard(&modules).0.unwrap().risk, RiskLevel::Safe);
        write(&modules.join(".package-lock.json"), HOUR + 30);
        assert_eq!(guard(&modules).0.unwrap().risk, RiskLevel::Safe);
        assert_eq!(refuse_if_edited(&modules), Ok(()));
    }

    #[test]
    fn output_holding_a_repository_is_refused_by_the_scan_and_before_removal() {
        for (git, inside) in [
            ("dist/app/.git/HEAD", "app"),
            ("dist/a/b/c/.git", "a/b/c"),
            ("dist/.git/HEAD", ""),
        ] {
            let dir = tempfile::tempdir().unwrap();
            let dist = dir.path().join("dist");
            write(&dir.path().join(git), 0);
            let (item, refused) = guard(&dist);
            assert!(item.is_none(), "{git}");
            assert_eq!(refused, repository_refusal(&dist), "{git}");
            assert!(refused.unwrap().contains(inside), "{git}");
        }
    }

    #[test]
    fn of_several_repositories_the_first_by_path_is_named() {
        let dir = tempfile::tempdir().unwrap();
        let dist = dir.path().join("dist");
        for i in 10..60 {
            write(&dist.join(format!("app-{i}/.git/HEAD")), 0);
        }
        for _ in 0..10 {
            assert!(guard(&dist).1.unwrap().contains("(app-10)"));
        }
    }

    #[test]
    fn what_a_build_tool_cloned_is_its_own() {
        for (clone, own) in [
            (".build/checkouts/dep/.git/HEAD", true),
            (".build/index-build/checkouts/dep/.git/HEAD", true),
            (".build/checkouts/dep/Vendor/sub/.git", true),
            (".build/mine/.git/HEAD", false),
            ("DerivedData/SourcePackages/checkouts/dep/.git/HEAD", true),
            ("cmake-build-debug/_deps/fmt-src/.git/HEAD", true),
            ("cmake-build-debug/fmt/.git/HEAD", false),
            ("dist/checkouts/dep/.git/HEAD", false),
        ] {
            let dir = tempfile::tempdir().unwrap();
            write(&dir.path().join(clone), 0);
            write(&dir.path().join(".build/workspace-state.json"), 0);
            let folder = dir.path().join(clone.split('/').next().unwrap());
            assert_eq!(guard(&folder).0.is_some(), own, "{clone}");
            assert_eq!(repository_refusal(&folder).is_none(), own, "{clone}");
        }
    }

    #[test]
    fn a_folder_or_a_file_named_like_git_is_no_repository() {
        let dir = tempfile::tempdir().unwrap();
        let dist = dir.path().join("dist");
        write(&dist.join("HEAD"), 0);
        write(&dist.join("x/.git/description"), 0);
        write(&dist.join("y/.gitignore"), 0);
        assert!(guard(&dist).0.is_some());
        assert_eq!(repository_refusal(&dist), None);
    }

    #[test]
    fn a_linked_folder_is_never_looked_into() {
        let dir = tempfile::tempdir().unwrap();
        write(&dir.path().join("code/.git/HEAD"), 0);
        let dist = dir.path().join("dist");
        fs::create_dir_all(&dist).unwrap();
        std::os::unix::fs::symlink(dir.path().join("code"), dist.join("link")).unwrap();
        assert_eq!(repository_refusal(&dist), None);
        assert_eq!(repository_refusal(&dist.join("link")), None);
    }

    #[test]
    fn a_workspace_package_is_judged_by_the_workspaces_record() {
        let dir = tempfile::tempdir().unwrap();
        fs::create_dir_all(dir.path().join(".git")).unwrap();
        write(
            &dir.path().join("node_modules/.package-lock.json"),
            10 * HOUR,
        );
        let modules = dir.path().join("packages/a/node_modules");
        write(&modules.join("dep/index.js"), 11 * HOUR);
        assert_eq!(guard(&modules).0.unwrap().risk, RiskLevel::Safe);
        write(&modules.join("dep/index.js"), HOUR);
        assert_eq!(guard(&modules).0.unwrap().risk, RiskLevel::Review);
    }

    #[test]
    fn a_database_a_program_wrote_beside_itself_is_left_to_the_user() {
        for (file, risk) in [
            ("bin/Debug/net8.0/app.db", RiskLevel::Review),
            ("bin/Debug/net8.0/app.dll", RiskLevel::Safe),
            ("dist/fixture.db", RiskLevel::Safe),
        ] {
            let dir = tempfile::tempdir().unwrap();
            write(&dir.path().join(file), 0);
            let folder = dir.path().join(file.split('/').next().unwrap());
            assert_eq!(guard(&folder).0.unwrap().risk, risk, "{file}");
            let refused = refuse_if_database(&folder).is_err();
            assert_eq!(refused, risk == RiskLevel::Review, "{file}");
        }
    }
}
