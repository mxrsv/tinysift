use std::os::unix::fs::symlink;

use serde_json::json;
use tempfile::TempDir;

use super::*;
use crate::cask::test_support::outcome;
use crate::runner::{CommandError, CommandOutcome, CommandOutput, CommandRunner};

const HOME: &str = "/Users/a";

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
        self.config(token, json!({"default": {"appdir": "/Applications"}}));
        self.saved(token, "1.0/20260101.000", json!({}));
    }

    fn config(&self, token: &str, config: Value) {
        let file = self.cask(token).join(".metadata/config.json");
        fs::write(file, config.to_string()).unwrap();
    }

    /// The cask file `brew` saved at `at` (`<version>/<timestamp>`).
    fn saved(&self, token: &str, at: &str, cask: Value) {
        let folder = self.cask(token).join(".metadata").join(at).join("Casks");
        fs::create_dir_all(&folder).unwrap();
        fs::write(folder.join(format!("{token}.json")), cask.to_string()).unwrap();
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
        Caskrooms::read(&[self.dir.path()], Some(Path::new(HOME))).record_of(Path::new(app))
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
    let code_tool = "$APPDIR/Visual Studio Code.app/Contents/Resources/app/bin/code";
    let app = json!([{"app": ["Visual Studio Code.app"]}, {"binary": [code_tool]},
        {"uninstall": [{"quit": "com.microsoft.VSCode"}]}, {"zap": [{"trash": "~/x"}]}]);
    prefix.artifacts("visual-studio-code", app);
    prefix.artifacts(
        "nested",
        json!([{"app": ["disk/Nested.app", {"target": "Other Name.app"}]}]),
    );

    let record = prefix.record(code).unwrap();
    assert_eq!(record.token, "visual-studio-code");
    assert_eq!(record.brew, prefix.dir.path().join("bin/brew"));
    assert_eq!(record.refusal, None);
    let brew = record.brew.display();
    let command = format!("{brew} uninstall --cask visual-studio-code");
    assert_eq!(record.command(), command);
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
        json!({"binary": ["tool"]}),
        json!({"uninstall": [{"signal": ["KILL", "com.example.tool"]}]}),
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

#[test]
fn only_the_app_homebrew_would_delete_is_the_casks() {
    let prefix = Prefix::new();
    let own = "/Applications/Zed.app";
    let elsewhere = "/Users/a/Applications/Zed.app";
    let app = json!([{"app": ["Zed.app"]}]);
    prefix.artifacts("zed", app);
    prefix.config(
        "zed",
        json!({"default": {"appdir": "/Applications"}, "env": {"appdir": "/Env"},
            "explicit": {"appdir": "~/Applications"}}),
    );
    // Without a link, a copy the person downloaded is not the cask's.
    assert_eq!(prefix.record(own), None);
    assert_eq!(prefix.record(elsewhere).unwrap().refusal, None);
    // A link to another place than the one brew would act on.
    prefix.link("zed", "1/Zed.app", own);
    let refusal = prefix.record(own).unwrap().refusal;
    assert_eq!(refusal, Some(RemovalRefusal::Unreadable));

    let prefix = Prefix::new();
    let target = json!([{"app": ["Zed.app", {"target": "~/Applications/Zed.app"}]}]);
    prefix.artifacts("zed", target);
    assert_eq!(prefix.record(own), None);
    assert_eq!(prefix.record(elsewhere).unwrap().refusal, None);
}

#[test]
fn the_cask_file_brew_uninstalls_by_has_to_agree() {
    let prefix = Prefix::new();
    let app = "/Applications/Zed.app";
    let refusal = || prefix.record(app).unwrap().refusal;
    prefix.link("zed", "1/Zed.app", app);
    prefix.artifacts("zed", json!([{"app": ["Zed.app"]}]));
    assert_eq!(refusal(), None);
    let more = json!({"artifacts": [{"app": ["Zed.app"]}, {"pkg": ["Zed.pkg"]}]});
    // The newest by its time, whatever the version.
    prefix.saved("zed", "0.9/20260301.000", more);
    assert_eq!(refusal(), Some(RemovalRefusal::NeedsPassword));
    prefix.saved("zed", "0.8/20260401.000", json!({"artifacts": []}));
    assert_eq!(refusal(), Some(RemovalRefusal::Unreadable));
    let other = json!({"artifacts": [{"app": ["Zed Two.app"]}]});
    prefix.saved("zed", "0.8/20260501.000", other);
    assert_eq!(refusal(), Some(RemovalRefusal::Unreadable));
    let same = json!({"artifacts": [{"app": ["Zed.app"], "target": "/x"}, {"postflight": null}]});
    prefix.saved("zed", "0.8/20260601.000", same);
    assert_eq!(refusal(), None);
    // Other formats, and none at all.
    let casks = prefix.cask("zed").join(".metadata/0.8/20260601.000/Casks");
    fs::rename(casks.join("zed.json"), casks.join("zed.rb")).unwrap();
    assert_eq!(refusal(), Some(RemovalRefusal::Unreadable));
    fs::rename(casks.join("zed.rb"), casks.join("zed.internal.json")).unwrap();
    assert_eq!(refusal(), Some(RemovalRefusal::Unreadable));
    fs::remove_file(casks.join("zed.internal.json")).unwrap();
    assert_eq!(refusal(), Some(RemovalRefusal::Unreadable));
}

#[test]
fn a_cask_another_one_needs_is_refused() {
    let prefix = Prefix::new();
    prefix.link("zed", "1/Zed.app", "/Applications/Zed.app");
    prefix.artifacts("zed", json!([{"app": ["Zed.app"]}]));
    let needs = json!({"cask": [{"full_name": "homebrew/cask/zed", "declared_directly": true}]});
    prefix.receipt("plugin", json!({"runtime_dependencies": needs}));
    let refusal = prefix.record("/Applications/Zed.app").unwrap().refusal;
    assert_eq!(refusal, Some(RemovalRefusal::NeededByAnother));
}

#[test]
fn a_brew_env_that_turns_our_settings_off_is_refused() {
    let prefix = Prefix::new();
    prefix.link("zed", "1/Zed.app", "/Applications/Zed.app");
    prefix.artifacts("zed", json!([{"app": ["Zed.app"]}]));
    let env = prefix.dir.path().join("etc/homebrew");
    fs::create_dir_all(&env).unwrap();
    for (line, refused) in [
        ("HOMEBREW_NO_AUTOREMOVE=1", false),
        ("HOMEBREW_CASK_OPTS=--appdir=/x", false),
        ("HOMEBREW_NO_AUTOREMOVE=0", true),
        ("HOMEBREW_NO_SUDO=", true),
        ("HOMEBREW_NO_AUTO_UPDATE=Off", true),
        ("HOMEBREW_XDG_CONFIG_HOME=/x", true),
    ] {
        fs::write(env.join("brew.env"), line).unwrap();
        let refusal = prefix.record("/Applications/Zed.app").unwrap().refusal;
        assert_eq!(refusal.is_some(), refused, "{line}");
    }
    // Text in another encoding, and a file too large to read whole.
    let latin = b"# caf\xe9\nHOMEBREW_NO_AUTOREMOVE=0\n".to_vec();
    for text in [latin, vec![b'#'; 70_000]] {
        fs::write(env.join("brew.env"), text).unwrap();
        let refusal = prefix.record("/Applications/Zed.app").unwrap().refusal;
        assert_eq!(refusal, Some(RemovalRefusal::Unreadable));
    }
}

/// Answers `brew info` of a cask, and of every installed one, with `info` and every other call with `outcome`, after removing `clears` as `brew` does
/// with its own record.
struct FakeBrew {
    info: Value,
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
        if args[0] == "info" {
            return Ok(outcome(0, &self.info.to_string(), ""));
        }
        let call = format!("{bin} {}", args.join(" "));
        self.calls.lock().unwrap().push(call);
        if let Some(folder) = &self.clears {
            fs::remove_dir_all(folder).unwrap();
        }
        Ok(self.outcome.clone())
    }
}

/// Answers `brew info` of one cask, and of every installed one.
struct Installed(Value, Value);

impl CommandRunner for Installed {
    fn which(&self, _bin: &str) -> bool {
        false
    }
    fn run(&self, _bin: &str, _args: &[&str]) -> CommandOutput {
        panic!("not used by the cask code");
    }
    fn output(
        &self,
        _bin: &str,
        args: &[&str],
        _timeout: Duration,
    ) -> Result<CommandOutcome, CommandError> {
        let all = args.last() == Some(&"--installed");
        let answer = if all { &self.1 } else { &self.0 };
        Ok(outcome(0, &answer.to_string(), ""))
    }
}

/// What `brew info` answers for `zed`.
fn zed_info() -> Value {
    json!({"casks": [{"token": "zed", "old_tokens": ["zed-old"]}]})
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
    let folder = app.parent().unwrap();
    prefix.config("zed", json!({"default": {"appdir": folder}}));
    let runner = FakeBrew {
        info: zed_info(),
        outcome: outcome(status, "", "Error: it broke"),
        clears: clears.then(|| prefix.cask("zed")),
        calls: Default::default(),
    };
    let record = prefix.record(app.to_str().unwrap()).unwrap();
    let result = forget_cask(&Brew::new(&record.brew, &runner), &record, app, None);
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
        info: zed_info(),
        outcome: outcome(0, "", ""),
        clears: None,
        calls: Default::default(),
    };
    let result = forget_cask(&Brew::new(&record.brew, &runner), &record, &app, None);
    assert_eq!(result, Err(ForgetError::Unsure));
    assert!(runner.calls.lock().unwrap().is_empty());
}

#[test]
fn a_cask_brew_takes_for_another_is_refused() {
    let prefix = Prefix::new();
    prefix.artifacts("zed", json!([{"app": ["Zed.app"]}]));
    let refusal = |info: Value| {
        let runner = FakeBrew {
            info,
            outcome: outcome(0, "", ""),
            clears: None,
            calls: Default::default(),
        };
        let record = prefix.record("/Applications/Zed.app").unwrap();
        let brew = record.brew.clone();
        check_with_brew(&Brew::new(&brew, &runner), record).refusal
    };
    let unsure = Some(RemovalRefusal::Unreadable);
    assert_eq!(refusal(zed_info()), None);
    let renamed = json!({"casks": [{"token": "zed-new", "old_tokens": ["zed"]}]});
    assert_eq!(refusal(renamed), unsure);
    assert_eq!(refusal(json!({"casks": []})), unsure);
    assert_eq!(refusal(json!("?")), unsure);
    let plugin = |need: &str| {
        let zed = zed_info()["casks"][0].clone();
        json!({"casks": [zed, {"token": "plugin", "depends_on": {"cask": [need]}}]})
    };
    let needed = |need: &str| {
        let runner = Installed(zed_info(), plugin(need));
        let record = prefix.record("/Applications/Zed.app").unwrap();
        let brew = record.brew.clone();
        check_with_brew(&Brew::new(&brew, &runner), record).refusal
    };
    for name in ["zed", "homebrew/cask/zed", "zed-old"] {
        assert_eq!(needed(name), Some(RemovalRefusal::NeededByAnother));
    }
    assert_eq!(needed("other"), None);
    // Its old name is still installed as a cask of its own; a link is not.
    symlink(prefix.cask("zed"), prefix.cask("zed-old")).unwrap();
    assert_eq!(refusal(zed_info()), None);
    fs::remove_file(prefix.cask("zed-old")).unwrap();
    fs::create_dir(prefix.cask("zed-old")).unwrap();
    assert_eq!(refusal(zed_info()), unsure);
}

#[test]
fn a_record_that_changed_since_the_review_never_reaches_brew() {
    let prefix = Prefix::new();
    let app = prefix.dir.path().join("Zed.app");
    let (result, calls) = forget(&prefix, &app, 1, false);
    assert!(matches!(result, Err(ForgetError::Failed(_))));
    assert_eq!(calls.len(), 1);
    let record = prefix.record(app.to_str().unwrap()).unwrap();
    // Reinstalled somewhere else before Try Again.
    prefix.config(
        "zed",
        json!({"explicit": {"appdir": "/Users/a/Applications"}}),
    );
    let runner = FakeBrew {
        info: zed_info(),
        outcome: outcome(0, "", ""),
        clears: None,
        calls: Default::default(),
    };
    let result = forget_cask(&Brew::new(&record.brew, &runner), &record, &app, None);
    assert_eq!(result, Err(ForgetError::RecordChanged));
    assert!(runner.calls.lock().unwrap().is_empty());
}

#[test]
fn a_run_that_stopped_halfway_is_not_a_changed_record() {
    let prefix = Prefix::new();
    let app = prefix.dir.path().join("Zed.app");
    forget(&prefix, &app, 1, false).0.unwrap_err();
    let record = prefix.record(app.to_str().unwrap()).unwrap();
    // `brew` removes these before the Caskroom folder.
    let metadata = prefix.cask("zed").join(".metadata");
    fs::remove_file(metadata.join("INSTALL_RECEIPT.json")).unwrap();
    fs::remove_file(metadata.join("config.json")).unwrap();
    let runner = Installed(zed_info(), json!({}));
    let result = forget_cask(&Brew::new(&record.brew, &runner), &record, &app, None);
    assert_eq!(result, Err(ForgetError::Unsure));
}
