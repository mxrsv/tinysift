use super::*;
use crate::runner::test_support::MockRunner;
use std::os::unix::fs::{symlink, PermissionsExt};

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
    program(&versions.join(version).join("bin").join(file))
}

fn names(runner: MockRunner, pnpm: &str, store: &Path) -> MockRunner {
    runner.with_exit(pnpm, STORE_PATH, 0, &format!("{}\n", store.display()))
}

fn found(runner: &MockRunner, home: &Path) -> Vec<Store> {
    stores(runner, home, &|| false)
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
    assert_eq!(pnpm_of(&runner, home.path(), &v11), Some(newer));
    assert_eq!(pnpm_of(&runner, home.path(), &home.path().join("v9")), None);
}

#[test]
fn one_store_with_its_pnpm_asks_no_other() {
    let home = tempfile::tempdir().unwrap();
    let v11 = store(home.path(), "v11");
    corepack(home.path(), "10.1.0", "pnpm.cjs");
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
        corepack(home.path(), "11.2.0", "pnpm.mjs"),
        program(&pnpm_home.join(".tools/pnpm/10.17.1/bin/pnpm")),
        program(
            &home
                .path()
                .join(".local/share/mise/installs/pnpm/9.1.0/pnpm"),
        ),
    ];
    let listed: Vec<String> = versioned(home.path()).into_iter().map(|(_, p)| p).collect();
    assert_eq!(listed, expected, "newest first");
    expected.push(program(&pnpm_home.join("pnpm")));
    assert!(plain(home.path()).contains(&expected[4]));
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

#[test]
fn a_store_a_disconnected_drive_uses_is_named() {
    let root = tempfile::tempdir().unwrap();
    let volumes = root.path().join("Volumes");
    std::fs::create_dir_all(volumes.join("Here")).unwrap();
    let v11 = store(root.path(), "v11");
    assert_eq!(disconnected_drive(&v11, &volumes).unwrap(), None, "no list");
    let projects = v11.join("projects");
    std::fs::create_dir_all(&projects).unwrap();
    // A deleted project on a connected drive, and one that was on this Mac.
    symlink(volumes.join("Here/gone"), projects.join("a")).unwrap();
    symlink(root.path().join("gone"), projects.join("b")).unwrap();
    assert_eq!(disconnected_drive(&v11, &volumes).unwrap(), None);
    symlink(volumes.join("Work Disk/app"), projects.join("c")).unwrap();
    assert_eq!(
        disconnected_drive(&v11, &volumes).unwrap().as_deref(),
        Some("Work Disk")
    );
    std::fs::remove_file(projects.join("c")).unwrap();
    std::fs::remove_file(projects.join("a")).unwrap();
    std::fs::remove_file(projects.join("b")).unwrap();
    std::fs::remove_dir(&projects).unwrap();
    std::fs::write(&projects, "").unwrap();
    assert!(disconnected_drive(&v11, &volumes).is_err(), "unread");
}
