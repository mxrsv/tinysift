use super::*;
use crate::clean::discover::select_providers_with;
use crate::clean::open_files::HeldPaths;
use crate::clean::process::PGREP;
use crate::runner::test_support::MockRunner;
use std::fs;
use std::time::Duration;

const HASH: &str = "0a1b2c3d4e5f6789";
const OTHER: &str = "ffffffffffffffff";

/// A home whose `~/.npm/_npx/<hash>` was installed `hours` ago.
fn home_with(hash: &str, hours: u64) -> (tempfile::TempDir, PathBuf) {
    let home = tempfile::tempdir().unwrap();
    let folder = home.path().join(DEFAULT_CACHE).join(NPX).join(hash);
    let bin = folder.join("node_modules/server");
    fs::create_dir_all(&bin).unwrap();
    let manifest = r#"{"dependencies": {"@acme/server": "^1.2.0", "zod": "3"}, "_npx": {"packages": ["@acme/server"]}}"#;
    for (path, content) in [
        (folder.join(MANIFEST), manifest.as_bytes()),
        (bin.join("index.js"), &[7u8; 8192][..]),
    ] {
        fs::write(&path, content).unwrap();
        fs::File::options()
            .write(true)
            .open(&path)
            .unwrap()
            .set_modified(SystemTime::now() - Duration::from_secs(hours * 3600))
            .unwrap();
    }
    (home, folder)
}

fn asked(runner: MockRunner, hash: &str, status: i32) -> MockRunner {
    let pattern = command_line(hash);
    runner.with_exit(PGREP, &["-a", "-f", "--", &pattern], status, "")
}

fn provider(home: &Path, runner: MockRunner, held: HeldPaths) -> NpxPackages {
    NpxPackages {
        home: Some(home.to_path_buf()),
        ..NpxPackages::new(Arc::new(runner), Arc::new(held))
    }
}

fn found(p: &NpxPackages) -> (Vec<CleanItem>, Vec<LockReason>) {
    let ctx = ScanContext::unchecked();
    let items = p.discover(&ctx).unwrap();
    let locked = ctx.take_findings().locked;
    (items, locked.into_iter().map(|lock| lock.reason).collect())
}

#[test]
fn an_idle_folder_is_offered_as_review_with_its_packages() {
    let (home, folder) = home_with(HASH, 25);
    let p = provider(
        home.path(),
        asked(MockRunner::new(), HASH, 1),
        HeldPaths::default(),
    );
    assert!(p.available(), "without npm on the search path");
    let (items, locked) = found(&p);
    assert!(locked.is_empty());
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].path, folder);
    assert_eq!(items[0].risk, RiskLevel::Review);
    assert!(items[0].size >= 8192);
    let names = vec!["@acme/server".to_string(), "zod".to_string()];
    assert_eq!(items[0].evidence, [Evidence::NpxPackages { names }]);
    assert_eq!(p.check_item(&folder), Ok(()));
}

#[test]
fn a_running_an_unknown_or_a_new_one_is_locked_and_refused() {
    let (home, folder) = home_with(HASH, 25);
    let case = |status, held| {
        let p = provider(home.path(), asked(MockRunner::new(), HASH, status), held);
        assert!(p.check_item(&folder).is_err());
        let (items, mut locked) = found(&p);
        assert!(items.is_empty());
        locked.pop().unwrap()
    };
    assert_eq!(case(0, HeldPaths::default()), LockReason::PackageRunning);
    let held = HeldPaths::new([(folder.join("node_modules/server"), "node".to_string())]);
    assert_eq!(case(1, held), LockReason::PackageRunning);
    assert!(matches!(
        case(2, HeldPaths::default()),
        LockReason::Unknown { .. }
    ));
    let (home, folder) = home_with(HASH, 1);
    let p = provider(
        home.path(),
        asked(MockRunner::new(), HASH, 1),
        HeldPaths::default(),
    );
    assert_eq!(found(&p).1, [LockReason::UsedRecently]);
    assert!(p.check_item(&folder).is_err());
}

#[test]
fn only_real_folders_npx_named_are_offered() {
    let (home, folder) = home_with(HASH, 25);
    let root = folder.parent().unwrap();
    // The upper-case name differs from `HASH` in more than case: a Mac's disk
    // takes names that differ only in case for one folder.
    for name in ["notes", "0A1B2C3D4E5F6780", "0a1b2c3d4e5f67890"] {
        fs::create_dir_all(root.join(name)).unwrap();
        fs::write(root.join(name).join("file"), [1u8; 64]).unwrap();
    }
    std::os::unix::fs::symlink(&folder, root.join(OTHER)).unwrap();
    let p = provider(
        home.path(),
        asked(asked(MockRunner::new(), HASH, 1), OTHER, 1),
        HeldPaths::default(),
    );
    let paths: Vec<_> = found(&p).0.into_iter().map(|item| item.path).collect();
    assert_eq!(paths, std::slice::from_ref(&folder));
    for other in [root.join("notes"), root.join(OTHER), root.to_path_buf()] {
        assert!(p.check_item(&other).is_err(), "{}", other.display());
    }
}

#[test]
fn the_folder_is_in_the_cache_npm_names() {
    let (moved, folder) = home_with(HASH, 25);
    let (home, default) = home_with(OTHER, 25);
    let cache = format!("{}\n", moved.path().join(DEFAULT_CACHE).display());
    let runner = asked(MockRunner::new(), HASH, 1)
        .with_which("npm")
        .with_exit("npm", &["config", "get", "cache"], 0, &cache);
    let p = provider(home.path(), runner, HeldPaths::default());
    let paths: Vec<_> = found(&p).0.into_iter().map(|item| item.path).collect();
    assert_eq!(paths, [folder]);
    assert!(p.check_item(&default).is_err(), "another cache's folder");
}

#[test]
fn a_manifest_that_cannot_be_read_only_costs_the_name() {
    let (home, folder) = home_with(HASH, 25);
    fs::write(folder.join(MANIFEST), "not json").unwrap();
    assert!(packages(&folder).is_empty());
    fs::remove_file(folder.join(MANIFEST)).unwrap();
    let p = provider(
        home.path(),
        asked(MockRunner::new(), HASH, 1),
        HeldPaths::default(),
    );
    let (items, _) = found(&p);
    assert!(items[0].evidence.is_empty());
}

#[test]
fn it_runs_only_when_asked_for() {
    let ids = |npx_packages| {
        let opts = CleanOptions {
            include_review: true,
            npx_packages,
            ..CleanOptions::default()
        };
        let runner = Arc::new(MockRunner::new().with_which("npm"));
        select_providers_with(&opts, runner)
            .iter()
            .filter(|p| p.id() == ID)
            .count()
    };
    assert_eq!((ids(false), ids(true)), (0, 1));
}
