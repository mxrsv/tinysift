use super::*;
use crate::clean::process::PGREP;
use crate::runner::test_support::MockRunner;
use std::time::{Duration, SystemTime};

fn runner(status: i32) -> MockRunner {
    MockRunner::new().with_exit(
        PGREP,
        &["-a", "-f", "--", HEADLESS_COMMAND_LINE],
        status,
        "",
    )
}

/// One finished run whose cache was last written `hours` ago.
fn leftovers(hours: u64) -> tempfile::TempDir {
    let folder = tempfile::tempdir().unwrap();
    let cache = folder.path().join("scoped_dir1/Default/Cache");
    std::fs::create_dir_all(&cache).unwrap();
    let file = std::fs::File::create(cache.join("data_0")).unwrap();
    std::io::Write::write_all(&mut &file, &[1u8; 8192]).unwrap();
    file.set_modified(SystemTime::now() - Duration::from_secs(hours * 3600))
        .unwrap();
    folder
}

fn locked(runner: &MockRunner, folder: &Path) -> Option<LockReason> {
    let ctx = ScanContext::unchecked();
    let listed = list(runner, &ctx, folder);
    let mut findings = ctx.take_findings();
    assert_eq!(listed.is_some(), findings.locked.is_empty());
    assert_eq!(listed.is_some(), findings.roots.contains(folder));
    let lock = findings.locked.pop()?;
    assert!(lock.size >= 8192);
    Some(lock.reason)
}

#[test]
fn old_leftovers_are_offered_when_no_headless_chrome_runs() {
    let folder = leftovers(25);
    assert_eq!(locked(&runner(1), folder.path()), None);
    assert_eq!(check(&runner(1), folder.path()), Ok(()));
}

#[test]
fn a_headless_chrome_an_unknown_answer_or_a_new_file_locks_them() {
    let old = leftovers(25);
    assert_eq!(
        locked(&runner(0), old.path()),
        Some(LockReason::HeadlessChromeRunning)
    );
    assert!(check(&runner(0), old.path()).is_err());
    assert!(matches!(
        locked(&runner(2), old.path()),
        Some(LockReason::Unknown { .. })
    ));
    assert!(check(&runner(2), old.path()).is_err());
    let new = leftovers(23);
    assert_eq!(
        locked(&runner(1), new.path()),
        Some(LockReason::UsedRecently)
    );
    assert!(check(&runner(1), new.path()).is_err());
}

#[test]
fn an_empty_folder_gets_no_line() {
    let folder = tempfile::tempdir().unwrap();
    let ctx = ScanContext::unchecked();
    assert_eq!(list(&runner(0), &ctx, folder.path()), None);
    assert!(ctx.take_findings().locked.is_empty());
}

/// `pgrep -f` reads extended regular expressions, as `grep -E` does.
#[test]
fn the_pattern_matches_a_chrome_with_no_window_only() {
    let matches = |line: &str| {
        let mut grep = std::process::Command::new("grep")
            .args(["-Eq", "--", HEADLESS_COMMAND_LINE])
            .stdin(std::process::Stdio::piped())
            .spawn()
            .unwrap();
        let mut stdin = grep.stdin.take().unwrap();
        std::io::Write::write_all(&mut stdin, line.as_bytes()).unwrap();
        drop(stdin);
        grep.wait().unwrap().success()
    };
    const CHROME: &str = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
    for headless in [
        format!("{CHROME} --headless"),
        format!("{CHROME} --headless=new --remote-debugging-port=0"),
        format!("{CHROME} --disable-gpu --headless about:blank"),
        format!("{CHROME} -headless"),
        "/a/chrome-headless-shell-mac-arm64/chrome-headless-shell --user-data-dir=/t".to_string(),
    ] {
        assert!(matches(&headless), "{headless}");
    }
    for other in [
        CHROME.to_string(),
        format!("{CHROME} --headless-mode-off"),
        "/usr/local/bin/copilot-runtime --headless".to_string(),
    ] {
        assert!(!matches(&other), "{other}");
    }
}

#[test]
fn a_cache_goes_back_only_when_no_headless_chrome_runs() {
    assert_eq!(running(&runner(1)), Running::Nobody);
    assert_eq!(running(&runner(0)), Running::By("headless Chrome".into()));
    assert!(matches!(running(&runner(2)), Running::CannotTell(_)));
}
