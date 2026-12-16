use assert_cmd::Command;
use std::path::Path;

fn fixture() -> tempfile::TempDir {
    let root = std::fs::canonicalize(std::env::temp_dir()).unwrap();
    tempfile::tempdir_in(root).unwrap()
}

fn sift() -> Command {
    let mut command = Command::new(assert_cmd::cargo::cargo_bin!("tinysift"));
    command.arg("analyze");
    command
}

fn json(path: &Path, extra: &[&str]) -> serde_json::Value {
    let output = sift()
        .arg(path)
        .arg("--json")
        .args(extra)
        .assert()
        .success()
        .get_output()
        .stdout
        .clone();
    serde_json::from_slice(&output).unwrap()
}

#[test]
fn lists_the_largest_first_and_folds_the_rest() {
    let dir = fixture();
    std::fs::create_dir(dir.path().join("big")).unwrap();
    std::fs::write(dir.path().join("big/data"), vec![1u8; 512 * 1024]).unwrap();
    std::fs::write(dir.path().join("small.txt"), vec![1u8; 8 * 1024]).unwrap();

    let all = json(dir.path(), &[]);
    assert_eq!(all["files_scanned"], 2);
    assert_eq!(all["incomplete"], false);
    assert_eq!(all["items"][0]["name"], "big");
    assert_eq!(all["items"][0]["is_directory"], true);
    assert_eq!(all["items"][1]["name"], "small.txt");
    assert_eq!(all["omitted_count"], 0);

    let one = json(dir.path(), &["--limit", "1"]);
    assert_eq!(one["items"].as_array().unwrap().len(), 1);
    assert_eq!(one["omitted_count"], 1);
    assert_eq!(one["omitted_bytes"], all["items"][1]["bytes"]);
    assert_eq!(one["bytes"], all["bytes"]);
}

#[test]
fn a_symlink_is_not_followed() {
    let dir = fixture();
    let outside = fixture();
    std::fs::write(outside.path().join("secret"), vec![1u8; 512 * 1024]).unwrap();
    std::os::unix::fs::symlink(outside.path(), dir.path().join("linked")).unwrap();
    let report = json(dir.path(), &[]);
    assert_eq!(report["files_scanned"], 0);
    assert_eq!(report["items"], serde_json::json!([]));
}

#[test]
fn text_output_names_the_items() {
    let dir = fixture();
    std::fs::create_dir(dir.path().join("videos")).unwrap();
    std::fs::write(dir.path().join("videos/a"), vec![1u8; 64 * 1024]).unwrap();
    sift()
        .arg(dir.path())
        .assert()
        .success()
        .stdout(predicates::str::contains("videos/"))
        .stdout(predicates::str::contains("100%"))
        .stderr(predicates::str::is_empty());
}

#[test]
fn a_relative_path_starts_from_the_current_directory() {
    let dir = fixture();
    std::fs::create_dir(dir.path().join("inner")).unwrap();
    std::fs::write(dir.path().join("inner/a"), b"x").unwrap();
    sift()
        .current_dir(dir.path())
        .args(["./inner", "--json"])
        .assert()
        .success()
        .stdout(predicates::str::contains("\"files_scanned\": 1"));
}

#[test]
fn invalid_roots_fail_with_nothing_on_stdout() {
    let dir = fixture();
    let file = dir.path().join("file");
    std::fs::write(&file, b"x").unwrap();
    let link = dir.path().join("link");
    std::os::unix::fs::symlink(dir.path(), &link).unwrap();
    for path in [
        dir.path().join("missing"),
        file,
        link,
        dir.path().join("../"),
    ] {
        sift()
            .arg(path)
            .arg("--json")
            .assert()
            .failure()
            .stdout(predicates::str::is_empty());
    }
}

#[test]
fn a_limit_outside_1_to_100_is_refused() {
    for limit in ["0", "101"] {
        sift()
            .args(["--limit", limit])
            .assert()
            .code(2)
            .stdout(predicates::str::is_empty());
    }
}

#[test]
fn an_unreadable_subfolder_is_reported_as_incomplete() {
    use std::os::unix::fs::PermissionsExt;
    let dir = fixture();
    let locked = dir.path().join("locked");
    std::fs::create_dir(&locked).unwrap();
    std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o000)).unwrap();
    // Privileged runners cannot reproduce Unix permission denial.
    if std::fs::read_dir(&locked).is_ok() {
        std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o700)).unwrap();
        return;
    }
    let output = sift().arg(dir.path()).arg("--json").output();
    std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o700)).unwrap();
    let output = output.unwrap();
    assert!(output.status.success());
    let report: serde_json::Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(report["incomplete"], true);
    assert_eq!(report["items"][0]["unreadable"], true);
    assert_eq!(report["unreadable_count"], 1);
}
