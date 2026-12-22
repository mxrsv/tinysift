//! Apps outside the top level of `/Applications`, for two questions: "is this
//! catalogue app already on the Mac", and Uninstall's "does another copy share
//! this app's bundle id" (O5).
//!
//! The Uninstall listing reads only the top level of `/Applications`, and
//! the listing must stay that way. A cask installs into `/Applications`, but
//! the same app can be in `~/Applications` (Homebrew's `--appdir`, or dragged
//! there), and `brew install` would put a second copy beside it. A copy can
//! also sit in a folder inside `/Applications` (`Utilities`, a vendor's
//! suite), and an uninstall must not take the data it shares. These read the
//! top level of one more folder (`list_apps_in`), or the folders inside one
//! (`list_apps_one_level_in`), with the same `AppEntry` shape, without
//! touching what Uninstall lists.

use std::fs;
use std::io::ErrorKind;
use std::path::Path;
use std::time::Duration;

use crate::runner::CommandRunner;
use crate::uninstall::AppEntry;

/// Absolute so a Finder-launched app does not depend on its minimal `PATH`.
const DEFAULTS: &str = "/usr/bin/defaults";
const READ_TIMEOUT: Duration = Duration::from_secs(5);

/// The `.app` bundles directly inside `dir`, with the identifier each declares
/// (`None` when it cannot be read, which matches nothing). A folder that
/// cannot be read has none. Types are read without following a link, and a
/// link to a bundle counts as one: `brew` would still find the app there.
pub fn list_apps_in(dir: &Path, runner: &dyn CommandRunner) -> Vec<AppEntry> {
    let Ok(entries) = fs::read_dir(dir) else {
        return Vec::new();
    };
    let mut apps: Vec<AppEntry> = entries
        .flatten()
        .filter(|entry| entry.path().extension().is_some_and(|e| e == "app"))
        .filter(|entry| {
            entry
                .file_type()
                .is_ok_and(|kind| kind.is_dir() || kind.is_symlink())
        })
        .map(|entry| {
            let path = entry.path();
            AppEntry {
                name: path
                    .file_stem()
                    .map_or_else(String::new, |stem| stem.to_string_lossy().into_owned()),
                bundle_id: bundle_id(&path, runner),
                path,
                size: 0,
                last_used_days: None,
            }
        })
        .collect();
    apps.sort_by(|a, b| a.path.cmp(&b.path));
    apps
}

/// The `.app` bundles directly inside each folder of `dir` that is not a
/// bundle itself (`/Applications/Utilities/Foo.app`), as `list_apps_in` lists
/// them. Only real folders are entered, never a link to one; deeper levels
/// are not searched, and a folder that cannot be read has none.
pub fn list_apps_one_level_in(dir: &Path, runner: &dyn CommandRunner) -> Vec<AppEntry> {
    let Ok(entries) = fs::read_dir(dir) else {
        return Vec::new();
    };
    let mut apps: Vec<AppEntry> = entries
        .flatten()
        .filter(|entry| !entry.path().extension().is_some_and(|e| e == "app"))
        .filter(|entry| entry.file_type().is_ok_and(|kind| kind.is_dir()))
        .flat_map(|entry| list_apps_in(&entry.path(), runner))
        .collect();
    apps.sort_by(|a, b| a.path.cmp(&b.path));
    apps
}

/// Whether every folder the two listings read could be read: `applications`
/// with the folders inside it, and each of `others`. One that is not there
/// holds no app; one that cannot be read may hold any.
pub fn app_folders_readable(applications: &Path, others: &[&Path]) -> bool {
    let entries = |dir: &Path| match fs::read_dir(dir) {
        Ok(entries) => entries.collect::<Result<Vec<_>, _>>().ok(),
        Err(error) => (error.kind() == ErrorKind::NotFound).then(Vec::new),
    };
    let nested_readable = || {
        entries(applications).is_some_and(|found| {
            found
                .iter()
                .filter(|entry| !entry.path().extension().is_some_and(|e| e == "app"))
                .all(|entry| match entry.file_type() {
                    Ok(kind) => !kind.is_dir() || entries(&entry.path()).is_some(),
                    Err(_) => false,
                })
        })
    };
    others.iter().all(|dir| entries(dir).is_some()) && nested_readable()
}

fn bundle_id(app: &Path, runner: &dyn CommandRunner) -> Option<String> {
    let info = app.join("Contents/Info");
    let outcome = runner
        .output(
            DEFAULTS,
            &["read", info.to_str()?, "CFBundleIdentifier"],
            READ_TIMEOUT,
        )
        .ok()?;
    let id = outcome.stdout.trim();
    (outcome.success() && !id.is_empty()).then(|| id.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runner::test_support::MockRunner;

    fn defaults_reply(runner: MockRunner, app: &Path, status: i32, stdout: &str) -> MockRunner {
        let info = app.join("Contents/Info");
        runner.with_exit(
            DEFAULTS,
            &["read", info.to_str().unwrap(), "CFBundleIdentifier"],
            status,
            stdout,
        )
    }

    #[test]
    fn the_top_level_bundles_are_listed_with_their_identifiers() {
        let dir = tempfile::tempdir().unwrap();
        for name in ["Ghostty.app", "Broken.app", "Nested"] {
            fs::create_dir(dir.path().join(name)).unwrap();
        }
        fs::create_dir(dir.path().join("Nested/Inner.app")).unwrap();
        fs::write(dir.path().join("Notes.app"), "a file, not a bundle").unwrap();
        fs::write(dir.path().join("readme.txt"), "x").unwrap();
        let runner = defaults_reply(
            defaults_reply(
                MockRunner::new(),
                &dir.path().join("Ghostty.app"),
                0,
                "com.mitchellh.ghostty\n",
            ),
            &dir.path().join("Broken.app"),
            1,
            "",
        );
        let apps = list_apps_in(dir.path(), &runner);
        let seen: Vec<_> = apps
            .iter()
            .map(|a| (a.name.as_str(), a.bundle_id.as_deref()))
            .collect();
        assert_eq!(
            seen,
            [("Broken", None), ("Ghostty", Some("com.mitchellh.ghostty"))],
            "no files, no subfolders' bundles"
        );
        assert_eq!(apps[1].path, dir.path().join("Ghostty.app"));
    }

    /// O5 reads one level into `/Applications`: bundles inside folders that
    /// are not bundles, never a bundle's own contents, a linked folder or a
    /// deeper level.
    #[test]
    fn bundles_one_level_inside_plain_folders_are_listed() {
        let dir = tempfile::tempdir().unwrap();
        let apps_dir = dir.path().join("Applications");
        for rel in [
            "Top.app/Contents/Helper.app",
            "Utilities/Tool.app",
            "Suite/Editor.app",
            "Suite/Deeper/Hidden.app",
            "Linked/Far.app",
        ] {
            fs::create_dir_all(apps_dir.join(rel)).unwrap();
        }
        fs::rename(apps_dir.join("Linked"), dir.path().join("Linked")).unwrap();
        std::os::unix::fs::symlink(dir.path().join("Linked"), apps_dir.join("Linked")).unwrap();
        let runner = defaults_reply(
            MockRunner::new(),
            &apps_dir.join("Utilities/Tool.app"),
            0,
            "com.example.tool\n",
        );
        let apps = list_apps_one_level_in(&apps_dir, &runner);
        let seen: Vec<_> = apps
            .iter()
            .map(|a| {
                (
                    a.path.strip_prefix(&apps_dir).unwrap(),
                    a.bundle_id.as_deref(),
                )
            })
            .collect();
        assert_eq!(
            seen,
            [
                (Path::new("Suite/Editor.app"), None),
                (Path::new("Utilities/Tool.app"), Some("com.example.tool")),
            ]
        );
        assert!(list_apps_one_level_in(&dir.path().join("missing"), &MockRunner::new()).is_empty());
    }

    #[test]
    fn a_link_to_a_bundle_counts_and_a_missing_folder_has_no_apps() {
        let dir = tempfile::tempdir().unwrap();
        let real = dir.path().join("real/Rectangle.app");
        fs::create_dir_all(&real).unwrap();
        let apps_dir = dir.path().join("Applications");
        fs::create_dir(&apps_dir).unwrap();
        std::os::unix::fs::symlink(&real, apps_dir.join("Rectangle.app")).unwrap();
        let runner = defaults_reply(
            MockRunner::new(),
            &apps_dir.join("Rectangle.app"),
            0,
            "com.knollsoft.Rectangle",
        );
        let apps = list_apps_in(&apps_dir, &runner);
        assert_eq!(apps.len(), 1);
        assert_eq!(
            apps[0].bundle_id.as_deref(),
            Some("com.knollsoft.Rectangle")
        );
        assert!(list_apps_in(&dir.path().join("missing"), &MockRunner::new()).is_empty());
    }

    #[test]
    fn a_folder_of_apps_that_cannot_be_read_is_told_from_a_missing_one() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir().unwrap();
        let (apps, user) = (dir.path().join("Applications"), dir.path().join("user"));
        let suite = apps.join("Suite");
        fs::create_dir_all(&suite).unwrap();
        // A bundle's own folders are not searched, so one that is closed says nothing.
        let bundle = apps.join("Closed.app");
        fs::create_dir(&bundle).unwrap();
        let mode = |path: &Path, bits| {
            fs::set_permissions(path, fs::Permissions::from_mode(bits)).unwrap();
        };
        mode(&bundle, 0o000);
        assert!(
            app_folders_readable(&apps, &[&user]),
            "no user folder is fine"
        );
        mode(&suite, 0o000);
        assert!(!app_folders_readable(&apps, &[&user]));
        mode(&suite, 0o755);
        fs::create_dir(&user).unwrap();
        mode(&user, 0o000);
        assert!(!app_folders_readable(&apps, &[&user]));
        mode(&user, 0o755);
        mode(&bundle, 0o755);
        assert!(app_folders_readable(&apps, &[&user]));
    }
}
