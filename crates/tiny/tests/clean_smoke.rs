//! End-to-end smoke tests for `sift clean`. We only assert on outputs that
//! must hold regardless of what's actually on disk, so the suite stays
//! green on any developer machine and in CI.

use assert_cmd::Command;
use predicates::prelude::*;

#[test]
fn dry_run_with_includes_preserves_an_isolated_fixture() {
    let home = tempfile::tempdir().unwrap();
    let log = home.path().join("Library/Logs/fixture.log");
    std::fs::create_dir_all(log.parent().unwrap()).unwrap();
    std::fs::write(&log, b"kept").unwrap();
    Command::cargo_bin("tinysift")
        .unwrap()
        .env("HOME", home.path())
        .args([
            "clean",
            "--dry-run",
            "--category",
            "user-logs",
            "--include-review",
            "--include-destructive",
        ])
        .assert()
        .success()
        .stdout(predicate::str::contains("Cleanup candidates"));
    assert_eq!(std::fs::read(log).unwrap(), b"kept");
}

#[test]
fn unknown_category_fails_with_clear_message() {
    Command::cargo_bin("tinysift")
        .unwrap()
        .args(["clean", "--category", "definitely-not-a-category"])
        .assert()
        .failure()
        .stderr(predicate::str::contains("unknown --category"));
}

#[test]
fn idle_days_zero_is_rejected() {
    Command::cargo_bin("tinysift")
        .unwrap()
        .args(["clean", "--dry-run", "--idle-days", "0"])
        .assert()
        .failure()
        .stderr(predicate::str::contains("--idle-days"));
}

/// `<home>/Documents/<name>/<manifest>`, `days` old, with `<output>/file`.
fn project(home: &std::path::Path, name: &str, manifest: &str, output: &str, days: u64) {
    let dir = home.join("Documents").join(name);
    std::fs::create_dir_all(dir.join(output)).unwrap();
    std::fs::write(dir.join(output).join("file"), b"x").unwrap();
    let manifest = dir.join(manifest);
    std::fs::write(&manifest, b"{}").unwrap();
    let when = std::time::SystemTime::now() - std::time::Duration::from_secs(days * 86_400);
    std::fs::File::open(&manifest)
        .unwrap()
        .set_modified(when)
        .unwrap();
}

#[test]
fn build_output_lists_only_idle_projects_by_default() {
    // Outside any git work tree, so no git runs; HOME scopes the search roots.
    let home = tempfile::tempdir().unwrap();
    project(home.path(), "idle-web", "package.json", "node_modules", 40);
    project(home.path(), "active-web", "package.json", "node_modules", 2);
    project(home.path(), "idle-crate", "Cargo.toml", "target", 40);
    project(home.path(), "active-crate", "Cargo.toml", "target", 2);
    let output = Command::cargo_bin("tinysift")
        .unwrap()
        .env("HOME", home.path())
        .args([
            "clean",
            "--dry-run",
            "--include-review",
            "--category",
            "rust-targets",
            "--category",
            "node-modules",
        ])
        .assert()
        .success()
        .get_output()
        .stdout
        .clone();
    let stdout = String::from_utf8(output).unwrap();
    for expected in [
        "node_modules (idle)",
        "Rust target/ (idle)",
        "idle-web/node_modules",
        "idle-crate/target",
    ] {
        assert!(stdout.contains(expected), "{expected} missing:\n{stdout}");
    }
    assert!(
        !stdout.contains("active-"),
        "active project listed:\n{stdout}"
    );
}

/// `simctl` speed depends on the machine: on a cold CI runner
/// CoreSimulatorService can take longer than the 30 s tool timeout. That
/// honest "discovery incomplete" outcome is accepted, but only when every
/// failed scan is that timeout and nothing was cleaned.
#[test]
fn simulator_categories_list_read_only() {
    let output = Command::cargo_bin("tinysift")
        .unwrap()
        .args([
            "clean",
            "--dry-run",
            "--category",
            "system-simulator-caches",
            "--category",
            "simulator-runtimes",
            "--category",
            "simulator-runtime-images",
        ])
        .output()
        .unwrap();
    let stdout = String::from_utf8(output.stdout).unwrap();
    let stderr = String::from_utf8(output.stderr).unwrap();
    if output.status.success() {
        assert!(
            stdout.contains("dry-run") || stdout.contains("no cleanup candidates"),
            "stdout:\n{stdout}\nstderr:\n{stderr}"
        );
        return;
    }
    let failed_scans: Vec<&str> = stderr
        .lines()
        .filter(|line| line.contains("scan failed"))
        .collect();
    assert!(
        !failed_scans.is_empty()
            && failed_scans
                .iter()
                .all(|line| line.contains("/usr/bin/xcrun did not finish within")),
        "failed for a reason other than a slow simctl:\n{stderr}"
    );
    assert!(
        stderr.contains("cleanup discovery incomplete; no cleanup was started"),
        "stderr:\n{stderr}"
    );
    assert!(
        stdout.is_empty() || stdout.starts_with("Cleanup candidates (incomplete)"),
        "stdout:\n{stdout}"
    );
}

/// One folder nobody may read used to hide every category: nothing was
/// printed but the reason, so a scan of 50 categories showed none of them.
#[test]
fn an_unreadable_folder_still_lists_what_was_read_and_cleans_nothing() {
    use std::os::unix::fs::PermissionsExt;
    let home = tempfile::tempdir().unwrap();
    project(home.path(), "idle-web", "package.json", "node_modules", 40);
    project(home.path(), "idle-crate", "Cargo.toml", "target", 40);
    let locked = home.path().join("Documents/idle-web/node_modules/locked");
    std::fs::create_dir(&locked).unwrap();
    let mode = |bits| {
        std::fs::set_permissions(&locked, std::fs::Permissions::from_mode(bits)).unwrap();
    };
    mode(0o000);
    // Privileged runners cannot reproduce Unix permission denial.
    if std::fs::read_dir(&locked).is_ok() {
        mode(0o700);
        return;
    }
    let sift = |args: &[&str]| {
        let output = Command::cargo_bin("tinysift")
            .unwrap()
            .env("HOME", home.path())
            .arg("clean")
            .args(args)
            .args(["--category", "rust-targets", "--category", "node-modules"])
            .output()
            .unwrap();
        (
            output.status.success(),
            String::from_utf8(output.stdout).unwrap(),
            String::from_utf8(output.stderr).unwrap(),
        )
    };
    let (dry_ok, dry, dry_errors) = sift(&["--dry-run"]);
    // Without `-y`: should the refusal ever break, the picker stops here.
    let (ok, listed, errors) = sift(&[]);
    mode(0o700);

    for (ok, stdout, stderr) in [(dry_ok, &dry, &dry_errors), (ok, &listed, &errors)] {
        assert!(!ok, "an incomplete scan is a failure:\n{stdout}");
        assert!(
            stdout.starts_with("Cleanup candidates (incomplete)")
                && stdout.contains("Rust target/ (idle)")
                && stdout.contains("node_modules (idle)")
                && stdout.contains("Total: ≥ "),
            "what was read is listed:\n{stdout}"
        );
        assert!(
            stderr.contains("cleanup discovery incomplete; no cleanup was started")
                && stderr.contains("--category rust-targets"),
            "why nothing was cleaned, and what can be:\n{stderr}"
        );
    }
    assert!(
        dry.contains("idle-web/node_modules") && dry.contains("idle-crate/target"),
        "--dry-run lists the paths:\n{dry}"
    );
    for file in ["idle-web/node_modules/file", "idle-crate/target/file"] {
        assert!(
            home.path().join("Documents").join(file).exists(),
            "{file} is kept"
        );
    }
}

#[test]
fn explicitly_requested_missing_tool_is_not_reported_as_an_empty_success() {
    Command::cargo_bin("tinysift")
        .unwrap()
        .env("PATH", "/nonexistent-tiny-test-path")
        .args(["clean", "--dry-run", "--category", "docker"])
        .assert()
        .failure()
        .stderr(predicate::str::contains("docker: unavailable"))
        .stdout(predicate::str::is_empty());
}
