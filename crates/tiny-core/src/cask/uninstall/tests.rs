use std::os::unix::fs::symlink;

use serde_json::json;
use tempfile::TempDir;

use super::*;
use crate::cask::test_support::outcome;
use crate::runner::{CommandError, CommandOutcome, CommandOutput, CommandRunner};

/// A Homebrew prefix with a `brew` that is never run.
struct Prefix {
    dir: TempDir,
}

impl Prefix {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        fs::create_dir_all(dir.path().join("bin")).unwrap();
        fs::write(dir.path().join("bin/brew"), "").unwrap();
        Self { dir }
    }

    fn cask(&self, token: &str) -> PathBuf {
        self.dir.path().join("Caskroom").join(token)
    }

    fn receipt(&self, token: &str, receipt: Value) {
        let folder = self.cask(token).join(".metadata");
        fs::create_dir_all(&folder).unwrap();
        fs::write(folder.join("INSTALL_RECEIPT.json"), receipt.to_string()).unwrap();
    }

    fn artifacts(&self, token: &str, artifacts: Value) {
        let receipt = json!({"uninstall_flight_blocks": false, "uninstall_artifacts": artifacts});
        self.receipt(token, receipt);
    }

    fn link(&self, token: &str, at: &str, app: &str) {
        let link = self.cask(token).join(at);
        fs::create_dir_all(link.parent().unwrap()).unwrap();
        symlink(app, link).unwrap();
    }

    fn record(&self, app: &str) -> Option<CaskRecord> {
        Caskrooms::read(&[self.dir.path()]).record_of(Path::new(app))
    }

    fn refusal(&self, artifacts: Value) -> Option<RemovalRefusal> {
        self.link("tool", "1.0/Tool.app", "/Applications/Tool.app");
        self.artifacts("tool", artifacts);
        self.record("/Applications/Tool.app").unwrap().refusal
    }
}

#[test]
fn the_link_homebrew_left_names_the_cask_of_an_app() {
    let prefix = Prefix::new();
    let code = "/Applications/Visual Studio Code.app";
    prefix.link("visual-studio-code", "1.9/Visual Studio Code.app", code);
    prefix.link(
        "nested",
        "2/disk/Nested.app",
        "/Applications/Other Name.app",
    );
    let app = json!([{"app": ["Visual Studio Code.app"]}, {"binary": ["code"]},
        {"uninstall": [{"quit": "com.microsoft.VSCode"}]}, {"zap": [{"trash": "~/x"}]}]);
    prefix.artifacts("visual-studio-code", app);
    prefix.artifacts("nested", json!([{"app": ["disk/Nested.app"]}]));

    let record = prefix.record(code).unwrap();
    assert_eq!(record.token, "visual-studio-code");
    assert_eq!(record.brew, prefix.dir.path().join("bin/brew"));
    assert_eq!(record.refusal, None);
    assert_eq!(record.command(), "brew uninstall --cask visual-studio-code");
    let nested = prefix.record("/Applications/Other Name.app").unwrap();
    assert_eq!(nested.token, "nested");
    // The same app elsewhere is another copy.
    assert_eq!(prefix.record("/Users/a/Applications/Nested.app"), None);
}

#[test]
fn a_record_without_a_link_counts_only_when_its_receipt_names_the_app() {
    let prefix = Prefix::new();
    prefix.artifacts("alt-tab", json!([{"app": ["AltTab.app"]}]));
    prefix.artifacts("zed", json!([{"app": ["Zed.app"]}]));
    prefix.artifacts(
        "renamed",
        json!([{"app": ["a/b.app", {"target": "Renamed.app"}]}]),
    );
    assert_eq!(prefix.record("/Applications/Zed.app").unwrap().token, "zed");
    let renamed = prefix.record("/Applications/Renamed.app").unwrap();
    assert_eq!(renamed.token, "renamed");
    // `Alt Tab.app` is not what that cask installed.
    assert_eq!(prefix.record("/Applications/Alt Tab.app"), None);
    assert_eq!(prefix.record("/Applications/Other.app"), None);
    // A cask whose link names another path is another copy's.
    prefix.link("zed", "1/Zed.app", "/Users/a/Applications/Zed.app");
    assert_eq!(prefix.record("/Applications/Zed.app"), None);
}

#[test]
fn a_caskroom_without_its_brew_is_not_read() {
    let prefix = Prefix::new();
    prefix.link("zed", "1/Zed.app", "/Applications/Zed.app");
    assert!(prefix.record("/Applications/Zed.app").is_some());
    fs::remove_file(prefix.dir.path().join("bin/brew")).unwrap();
    assert_eq!(prefix.record("/Applications/Zed.app"), None);
}

#[test]
fn a_cask_that_needs_a_password_is_refused() {
    let app = json!({"app": ["Tool.app"]});
    for artifact in [
        json!({"uninstall": [{"pkgutil": "com.example.tool"}]}),
        json!({"uninstall": [{"quit": "x"}, {"delete": "/Library/Tool"}]}),
        json!({"uninstall": [{"launchctl": "com.example.tool"}]}),
        json!({"uninstall": [{"kext": "com.example.kext"}]}),
        json!({"uninstall": [{"script": {"executable": "x", "sudo": true}}]}),
        json!({"pkg": ["Tool.pkg"]}),
    ] {
        let refusal = Prefix::new().refusal(json!([app, {"font": ["a.ttf"]}, artifact]));
        assert_eq!(refusal, Some(RemovalRefusal::NeedsPassword), "{artifact}");
    }
}

#[test]
fn a_cask_that_is_more_than_one_app_is_refused() {
    let app = json!({"app": ["Tool.app"]});
    for artifact in [
        json!({"app": ["Second.app"]}),
        json!({"suite": ["Tools"]}),
        json!({"font": ["a.ttf"]}),
        json!({"artifact": ["x", {"target": "/Users/a/x"}]}),
        json!({"something_new": []}),
        json!({"uninstall": [{"trash": "~/Library/Tool"}]}),
        json!({"uninstall": [{"rmdir": "~/Library/Tool"}]}),
        json!({"uninstall": [{"login_item": "Tool"}]}),
        json!({"uninstall": [{"script": {"executable": "x"}}]}),
    ] {
        let refusal = Prefix::new().refusal(json!([app, artifact]));
        assert_eq!(refusal, Some(RemovalRefusal::MoreThanTheApp), "{artifact}");
    }
    let prefix = Prefix::new();
    prefix.link("tool", "1/Tool.app", "/Applications/Tool.app");
    let receipt = json!({"uninstall_flight_blocks": true, "uninstall_artifacts": [app]});
    prefix.receipt("tool", receipt);
    let record = prefix.record("/Applications/Tool.app").unwrap();
    assert_eq!(record.refusal, Some(RemovalRefusal::MoreThanTheApp));
}

#[test]
fn a_record_that_does_not_say_what_it_removes_is_refused() {
    for artifacts in [
        json!([]),
        json!(null),
        json!(["app"]),
        json!([{"app": "Tool.app"}]),
        json!([{"app": ["Tool.app"]}, {"uninstall": ["quit"]}]),
        json!([{"binary": ["tool"]}]),
    ] {
        let refusal = Prefix::new().refusal(artifacts.clone());
        assert_eq!(refusal, Some(RemovalRefusal::Unreadable), "{artifacts}");
    }
    let prefix = Prefix::new();
    prefix.link("tool", "1/Tool.app", "/Applications/Tool.app");
    let record = prefix.record("/Applications/Tool.app").unwrap();
    assert_eq!(record.refusal, Some(RemovalRefusal::Unreadable));
}

#[test]
fn an_app_two_casks_claim_is_refused() {
    let prefix = Prefix::new();
    for token in ["tool", "tool@beta"] {
        prefix.link(token, "1/Tool.app", "/Applications/Tool.app");
        prefix.artifacts(token, json!([{"app": ["Tool.app"]}]));
    }
    let record = prefix.record("/Applications/Tool.app").unwrap();
    assert_eq!(record.refusal, Some(RemovalRefusal::Unreadable));
}

/// Answers every call with `outcome`, after removing `clears` as `brew` does
/// with its own record.
struct FakeBrew {
    outcome: CommandOutcome,
    clears: Option<PathBuf>,
    calls: std::sync::Mutex<Vec<String>>,
}

impl CommandRunner for FakeBrew {
    fn which(&self, _bin: &str) -> bool {
        false
    }
    fn run(&self, _bin: &str, _args: &[&str]) -> CommandOutput {
        panic!("not used by the cask code");
    }
    fn output(
        &self,
        bin: &str,
        args: &[&str],
        _timeout: Duration,
    ) -> Result<CommandOutcome, CommandError> {
        let call = format!("{bin} {}", args.join(" "));
        self.calls.lock().unwrap().push(call);
        if let Some(folder) = &self.clears {
            fs::remove_dir_all(folder).unwrap();
        }
        Ok(self.outcome.clone())
    }
}

/// The `zed` cask, its app's path (absent) and a `brew` that exits `status`.
fn forget(
    prefix: &Prefix,
    app: &Path,
    status: i32,
    clears: bool,
) -> (Result<(), ForgetError>, Vec<String>) {
    prefix.link("zed", "1/Zed.app", app.to_str().unwrap());
    prefix.artifacts("zed", json!([{"app": ["Zed.app"]}]));
    let runner = FakeBrew {
        outcome: outcome(status, "", "Error: it broke"),
        clears: clears.then(|| prefix.cask("zed")),
        calls: Default::default(),
    };
    let record = prefix.record(app.to_str().unwrap()).unwrap();
    let result = forget_cask(&Brew::new(&record.brew, &runner), &record, app);
    let calls = runner.calls.lock().unwrap().clone();
    (result, calls)
}

#[test]
fn homebrew_forgets_an_app_that_is_gone() {
    let prefix = Prefix::new();
    let app = prefix.dir.path().join("Zed.app");
    let (result, calls) = forget(&prefix, &app, 0, true);
    assert_eq!(result, Ok(()));
    let brew = prefix.dir.path().join("bin/brew");
    let expected = format!("{} uninstall --cask --force zed", brew.display());
    assert_eq!(calls, [expected]);
}

#[test]
fn the_caskroom_and_not_the_exit_code_says_whether_it_worked() {
    let prefix = Prefix::new();
    let app = prefix.dir.path().join("Zed.app");
    let (result, _) = forget(&prefix, &app, 0, false);
    assert!(matches!(result, Err(ForgetError::Failed(_))), "{result:?}");
    let prefix = Prefix::new();
    let (result, _) = forget(&prefix, &app, 1, true);
    assert_eq!(result, Ok(()));
}

#[test]
fn brew_never_runs_while_something_is_at_the_app_path() {
    let prefix = Prefix::new();
    let app = prefix.dir.path().join("Zed.app");
    fs::create_dir(&app).unwrap();
    let (result, calls) = forget(&prefix, &app, 0, false);
    assert_eq!(result, Err(ForgetError::AppPresent));
    assert!(calls.is_empty());
    // A broken link is something too.
    let prefix = Prefix::new();
    let app = prefix.dir.path().join("Zed.app");
    symlink("/nowhere", &app).unwrap();
    assert_eq!(
        forget(&prefix, &app, 0, false).0,
        Err(ForgetError::AppPresent)
    );
}

#[test]
fn a_refused_record_never_reaches_brew() {
    let prefix = Prefix::new();
    let app = prefix.dir.path().join("Zed.app");
    prefix.link("zed", "1/Zed.app", app.to_str().unwrap());
    let record = prefix.record(app.to_str().unwrap()).unwrap();
    let runner = FakeBrew {
        outcome: outcome(0, "", ""),
        clears: None,
        calls: Default::default(),
    };
    let result = forget_cask(&Brew::new(&record.brew, &runner), &record, &app);
    assert!(matches!(result, Err(ForgetError::Failed(_))));
    assert!(runner.calls.lock().unwrap().is_empty());
}
