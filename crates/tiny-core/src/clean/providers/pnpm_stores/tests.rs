use super::*;
use crate::runner::test_support::MockRunner;
use crate::runner::{CommandError, CommandOutcome};
use std::os::unix::fs::{symlink, PermissionsExt};
use std::time::Duration;

fn program(path: &Path) -> String {
    std::fs::create_dir_all(path.parent().unwrap()).unwrap();
    std::fs::write(path, "").unwrap();
    std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o755)).unwrap();
    path.to_str().unwrap().to_string()
}

fn store(home: &Path, format: &str) -> PathBuf {
    let path = home.join(DEFAULT_STORES).join(format);
    std::fs::create_dir_all(path.join("files")).unwrap();
    path
}

fn corepack(home: &Path, version: &str, file: &str) -> String {
    let versions = home.join(".cache/node/corepack/v1/pnpm");
    program(&versions.join(version).join(file))
}

fn names(runner: MockRunner, pnpm: &str, store: &Path) -> MockRunner {
    runner.with_exit(pnpm, STORE_PATH, 0, &format!("{}\n", store.display()))
}

fn found(runner: &MockRunner, home: &Path) -> Vec<Store> {
    stores(runner, home, &|| false).stores
}

fn owned(path: &Path, pnpm: &str) -> Store {
    Store {
        path: path.to_path_buf(),
        pnpm: Some(pnpm.to_string()),
    }
}

#[test]
fn each_store_gets_the_newest_installed_pnpm_that_names_it() {
    let home = tempfile::tempdir().unwrap();
    let (v10, v11) = (store(home.path(), "v10"), store(home.path(), "v11"));
    let older = corepack(home.path(), "12.3.4", "pnpm-native");
    let newer = corepack(home.path(), "12.18.0", "pnpm-native");
    let runner = names(MockRunner::new().with_which("pnpm"), "pnpm", &v10);
    let runner = names(names(runner, &older, &v11), &newer, &v11);
    assert_eq!(
        found(&runner, home.path()),
        [owned(&v10, "pnpm"), owned(&v11, &newer)]
    );
    assert_eq!(pnpm_of(&runner, home.path(), &v11), Ok(newer));
    assert!(pnpm_of(&runner, home.path(), &home.path().join("v9")).is_err());
}

#[test]
fn one_store_with_its_pnpm_asks_no_other() {
    let home = tempfile::tempdir().unwrap();
    let v11 = store(home.path(), "v11");
    corepack(home.path(), "10.1.0", "bin/pnpm.cjs");
    let runner = names(MockRunner::new().with_which("pnpm"), "pnpm", &v11);
    assert_eq!(found(&runner, home.path()), [owned(&v11, "pnpm")]);
    assert_eq!(runner.output_calls.lock().unwrap().len(), 1);
}

#[test]
fn a_release_that_does_not_answer_gives_way_to_an_older_one_of_its_major() {
    let home = tempfile::tempdir().unwrap();
    let v11 = store(home.path(), "v11");
    let broken = corepack(home.path(), "12.18.0", "pnpm-native");
    let works = corepack(home.path(), "12.3.4", "pnpm-native");
    let runner = names(MockRunner::new(), &works, &v11).with_exit(&broken, STORE_PATH, 1, "");
    assert_eq!(found(&runner, home.path()), [owned(&v11, &works)]);
}

/// Answers as `inner` does: `alone` at once, any other once three are being
/// asked.
struct Meeting {
    inner: MockRunner,
    alone: String,
    here: std::sync::Mutex<usize>,
    more: std::sync::Condvar,
}

impl CommandRunner for Meeting {
    fn which(&self, bin: &str) -> bool {
        self.inner.which(bin)
    }
    fn run(&self, bin: &str, args: &[&str]) -> crate::runner::CommandOutput {
        self.inner.run(bin, args)
    }
    fn output(
        &self,
        bin: &str,
        args: &[&str],
        timeout: Duration,
    ) -> Result<CommandOutcome, CommandError> {
        if bin == self.alone {
            return self.inner.output(bin, args, timeout);
        }
        let mut here = self.here.lock().unwrap();
        *here += 1;
        self.more.notify_all();
        let wait = Duration::from_secs(10);
        let short = |here: &mut usize| *here < 3;
        let (here, late) = self.more.wait_timeout_while(here, wait, short).unwrap();
        drop(here);
        if late.timed_out() {
            return Err(CommandError::NotFound(format!("{bin} was asked alone")));
        }
        self.inner.output(bin, args, timeout)
    }
}

/// One after another, five installs took a scan over 2 s.
#[test]
fn the_newest_of_each_major_are_asked_at_the_same_time() {
    let home = tempfile::tempdir().unwrap();
    let mut inner = MockRunner::new();
    let mut expected = Vec::new();
    for (major, format) in [("9", "v3"), ("10", "v10"), ("11", "v11"), ("12", "v12")] {
        let store = store(home.path(), format);
        corepack(home.path(), &format!("{major}.0.1"), "pnpm-native");
        let newest = corepack(home.path(), &format!("{major}.2.0"), "pnpm-native");
        inner = names(inner, &newest, &store);
        expected.push(owned(&store, &newest));
    }
    expected.sort_by(|a, b| a.path.cmp(&b.path));
    let meeting = |inner, alone: &str| Meeting {
        inner,
        alone: alone.to_string(),
        here: std::sync::Mutex::new(0),
        more: std::sync::Condvar::new(),
    };
    let first = versioned(home.path()).remove(0).1;
    let runner = meeting(inner, &first);
    assert_eq!(stores(&runner, home.path(), &|| false).stores, expected);
    let asked = runner.inner.output_calls.lock().unwrap().len();
    assert_eq!(asked, 4, "no older release of an answered major");

    let pnpms = ["10.1", "11.2", "12.18"];
    let inner = pnpms.iter().fold(MockRunner::new(), |inner, pnpm| {
        inner.with_exit(pnpm, &["--version"], 0, &format!("{pnpm}.0"))
    });
    let runner = meeting(inner, "");
    assert_eq!(
        releases(&runner, &pnpms),
        pnpms.map(|pnpm| Some(pnpm.to_string()))
    );
}

#[test]
fn a_store_no_installed_pnpm_names_is_listed_without_one() {
    let home = tempfile::tempdir().unwrap();
    let (v3, v11) = (store(home.path(), "v3"), store(home.path(), "v11"));
    // Corepack's pnpm 12 before its first run: a script that would download.
    let script = home
        .path()
        .join(".cache/node/corepack/v1/pnpm/12.3.4/bin/pnpm.mjs");
    std::fs::create_dir_all(script.parent().unwrap()).unwrap();
    std::fs::write(&script, "").unwrap();
    let runner = names(MockRunner::new().with_which("pnpm"), "pnpm", &v11);
    let alone = Store {
        path: v3,
        pnpm: None,
    };
    assert_eq!(found(&runner, home.path()), [owned(&v11, "pnpm"), alone]);
    let calls = runner.output_calls.lock().unwrap();
    assert!(!calls.iter().any(|call| call.contains("pnpm.mjs")));
}

#[test]
fn every_place_an_install_can_be_is_searched() {
    let home = tempfile::tempdir().unwrap();
    let pnpm_home = home.path().join(PNPM_HOME);
    let mut expected = vec![
        program(&pnpm_home.join("package-manager-store/v11/links/@pnpm/exe/12.9.0/ab12/bin/pnpm")),
        program(&pnpm_home.join("package-manager-store/v11/links/@/pnpm/12.3.4/cd34/bin/pnpm")),
        corepack(home.path(), "11.2.0", "bin/pnpm.mjs"),
        program(&pnpm_home.join(".tools/pnpm/10.17.1/bin/pnpm")),
        program(&pnpm_home.join("store/v11/links/@/pnpm/10.4.0/ef56/bin/pnpm")),
        program(
            &home
                .path()
                .join(".local/share/mise/installs/pnpm/9.1.0/pnpm"),
        ),
    ];
    let listed: Vec<String> = versioned(home.path()).into_iter().map(|(_, p)| p).collect();
    assert_eq!(listed, expected, "newest first");
    expected.push(program(&pnpm_home.join("pnpm")));
    assert!(plain(home.path()).contains(&expected[6]));
}

/// The first pnpm owns the default store and names no other.
#[test]
fn a_store_in_the_caches_is_found_by_its_shape() {
    let home = tempfile::tempdir().unwrap();
    let v11 = store(home.path(), "v11");
    let caches = home.path().join("Library/Caches");
    let plain = caches.join("pnpm-store/v10");
    let nested = caches.join("pnpm/store/v3");
    // Below a folder whose name says nothing, and in the caches themselves.
    let hidden = caches.join("my-tool/pnpm-store/v10");
    let bare = caches.join("v10");
    for store in [&plain, &nested, &hidden, &bare] {
        std::fs::create_dir_all(store.join("files/0a")).unwrap();
    }
    // Another app's cache that only looks a little like one.
    std::fs::create_dir_all(caches.join("com.some.app/v1/files/images")).unwrap();
    let older = corepack(home.path(), "10.4.0", "bin/pnpm.cjs");
    let runner = names(MockRunner::new().with_which("pnpm"), "pnpm", &v11);
    let runner = names(runner, &older, &plain);
    let alone = |path: PathBuf| Store { path, pnpm: None };
    assert_eq!(
        found(&runner, home.path()),
        [
            alone(hidden),
            alone(nested),
            owned(&plain, &older),
            alone(bare),
            owned(&v11, "pnpm")
        ]
    );
}

#[test]
fn only_real_store_folders_count() {
    let home = tempfile::tempdir().unwrap();
    let v10 = store(home.path(), "v10");
    let folder = home.path().join(DEFAULT_STORES);
    symlink(&v10, folder.join("v11")).unwrap();
    std::fs::create_dir_all(folder.join("v9")).unwrap();
    std::fs::create_dir_all(folder.join("vendor/files")).unwrap();
    assert_eq!(stores_in(&folder), [v10]);
}

/// A pnpm that could not run may be the one a store waits for.
#[test]
fn a_pnpm_that_cannot_run_is_told_from_none_installed() {
    let home = tempfile::tempdir().unwrap();
    store(home.path(), "v11");
    let timeout = crate::runner::CommandError::Timeout {
        bin: "pnpm".into(),
        timeout_ms: 30_000,
    };
    let runner = MockRunner::new()
        .with_which("pnpm")
        .with_output("pnpm", STORE_PATH, Err(timeout));
    let all = stores(&runner, home.path(), &|| false);
    assert_eq!(all.stores[0].pnpm, None);
    assert!(all.unasked.failed.is_some());
    let none = stores(&MockRunner::new(), home.path(), &|| false);
    assert_eq!((none.stores.len(), none.unasked.why()), (1, None));
}

/// A home and a `Volumes` with one drive in, both by their real paths.
fn drives() -> (tempfile::TempDir, PathBuf, PathBuf) {
    let root = tempfile::tempdir().unwrap();
    let real = root.path().canonicalize().unwrap();
    std::fs::create_dir_all(real.join("Volumes/Here")).unwrap();
    // What a program left behind that wrote to a drive after it was gone.
    std::fs::create_dir_all(real.join("Volumes/Left/app")).unwrap();
    let store = store(&real, "v11");
    std::fs::create_dir_all(store.join("projects")).unwrap();
    (root, store, real.join("Volumes"))
}

fn lock(store: &Path, volumes: &Path) -> Option<LockReason> {
    unsafe_to_prune(store, volumes, &|drive| drive.ends_with("Here"))
}

fn missing(drive: &str) -> Option<LockReason> {
    let drive = drive.into();
    Some(LockReason::DriveDisconnected { drive })
}

/// pnpm 10, 11 up to 11.28 and some 12 releases write the link relative to the list,
/// later ones absolute.
#[test]
fn a_store_a_project_on_a_disconnected_drive_uses_is_locked() {
    let (_root, store, volumes) = drives();
    let real = volumes.parent().unwrap();
    let link = store.join("projects/a");
    let up = "../".repeat(store.join("projects").components().count() - 1);
    let relative = |path: PathBuf| format!("{up}{}", path.strip_prefix("/").unwrap().display());
    // A deleted project on a connected drive, and one that was on this Mac.
    for gone in [volumes.join("Here/gone"), real.join("gone")] {
        symlink(relative(gone), &link).unwrap();
        assert_eq!(lock(&store, &volumes), None);
        std::fs::remove_file(&link).unwrap();
    }
    symlink(volumes.join("Work Disk"), real.join("work")).unwrap();
    let away = volumes.join("Work Disk/app");
    for (project, drive) in [
        (away.clone(), "Work Disk"),
        (relative(away).into(), "Work Disk"),
        (real.join("work/app"), "Work Disk"),
        (volumes.join("Left/app"), "Left"),
    ] {
        symlink(&project, &link).unwrap();
        assert_eq!(lock(&store, &volumes), missing(drive), "{project:?}");
        std::fs::remove_file(&link).unwrap();
    }
}

#[test]
fn only_a_mounted_drive_or_the_link_to_the_startup_disk_counts() {
    let (_root, _store, volumes) = drives();
    assert!(!is_mounted(&volumes.join("Left")), "a plain folder");
    assert!(!is_mounted(&volumes.join("Nothing")));
    symlink("/", volumes.join("Macintosh HD")).unwrap();
    assert!(is_mounted(&volumes.join("Macintosh HD")));
}

#[test]
fn a_store_whose_users_cannot_be_told_is_locked() {
    let unknown = |store: &Path, volumes: &Path| {
        matches!(lock(store, volumes), Some(LockReason::Unknown { .. }))
    };
    let (_root, v11, volumes) = drives();
    let real = volumes.parent().unwrap();
    let modules = real.join("app/node_modules");
    std::fs::create_dir_all(&modules).unwrap();
    symlink(real.join("app"), v11.join("projects/a")).unwrap();
    assert_eq!(lock(&v11, &volumes), None);
    // Root reads any folder, so a loop of links stands in for a refused one.
    std::fs::remove_dir(&modules).unwrap();
    symlink("node_modules", &modules).unwrap();
    assert!(unknown(&v11, &volumes), "a project that cannot be read");

    let v10 = store(real, "v10");
    assert_eq!(lock(&v10, &volumes), None, "no list, nothing links into it");
    std::fs::create_dir_all(v10.join("links/is-odd")).unwrap();
    assert!(unknown(&v10, &volumes), "pnpm 10 records not every project");

    std::fs::remove_dir_all(v11.join("projects")).unwrap();
    assert_eq!(lock(&v11, &volumes), None, "no list");
    std::fs::write(v11.join("projects"), "").unwrap();
    assert!(unknown(&v11, &volumes), "a list that cannot be read");
}
