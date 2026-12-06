//! Turning an item off and on again (D14, D16). Only `switchable` items,
//! only in the user's own `gui/<uid>` domain or the Open at Login list; a
//! refusal runs no `launchctl` at all. launchd's exit codes are ambiguous,
//! so every change reads the state before and after and reports what is
//! true afterwards, half states included.

use std::path::{Path, PathBuf};
use std::time::Duration;

use serde::{Deserialize, Serialize};

use super::launchd::{CallFailure, LabelState, Launchctl, Override};
use super::open_at_login::{ListKey, LoginItemsList};
use super::{deny, launch_plist, Control, Env, ItemKind, SignatureCache, TurnedOff};

/// Bounded wait after a successful `launchctl bootout`, because launchd
/// delivers `SIGTERM` and returns before the process finishes exiting.
const STOP_POLL_ATTEMPTS: usize = 6;
const STOP_POLL_INTERVAL: Duration = Duration::from_millis(100);

/// Bounded wait after a successful `LSSharedFileList` write, because
/// `sharedfilelistd` commits changes asynchronously across XPC.
const LIST_POLL_ATTEMPTS: usize = 5;
const LIST_POLL_INTERVAL: Duration = Duration::from_millis(50);

/// Why an item cannot be switched from TinySift.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Refusal {
    /// A daemon or non-`Aqua` agent: an administrator, in System Settings.
    NeedsAdmin,
    /// Another app's SMAppService item: System Settings only.
    SystemSettingsOnly,
    /// Its plist cannot be read.
    Unreadable,
    /// Apple's own item (D3, D15).
    Apple,
    /// The app is gone, so it cannot be added back.
    AppGone,
}

impl Refusal {
    /// The control class a refused item is drawn with.
    pub fn control(self) -> Control {
        match self {
            Refusal::NeedsAdmin => Control::Admin,
            Refusal::Unreadable => Control::Unreadable,
            _ => Control::SystemSettings,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum LoginItemError {
    #[error("no login item {0}")]
    NotFound(String),
    #[error("refused: {why:?}: {detail}")]
    Refused { why: Refusal, detail: String },
    /// Nothing changed: the state could not be read before the change, or
    /// the Open at Login list is not available.
    #[error("{0}")]
    Unavailable(String),
}

/// What a change left, read back from macOS.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ChangeOutcome {
    /// Off, and the running copy was stopped.
    OffAndStopped,
    /// Off; it was not running.
    Off,
    /// Off for next time; still running until the user quits it (D14: a
    /// running app's own executable without `KeepAlive`, or a helper that is
    /// switched by its override alone).
    OffKeepsRunning,
    /// Disabled, but stopping it failed: it is still running (a failure).
    OffButStillRunning,
    /// On again, and launchd has it loaded (or it is back in the list).
    On,
    /// Enabled for next login, but loading it now failed (a failure).
    OnButNotLoaded,
    /// The first step failed; the item is as it was (a failure).
    NotChanged,
    /// The change ran but its result could not be read back.
    Unconfirmed,
}

impl ChangeOutcome {
    pub fn succeeded(self) -> bool {
        matches!(
            self,
            ChangeOutcome::OffAndStopped
                | ChangeOutcome::Off
                | ChangeOutcome::OffKeepsRunning
                | ChangeOutcome::On
        )
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChangeReport {
    pub id: String,
    pub outcome: ChangeOutcome,
    /// What macOS says now.
    pub enabled: bool,
    pub loaded: bool,
    pub pid: Option<u32>,
    /// What the failed step said, for a failure.
    pub detail: Option<String>,
    /// The change worked but its D16 record could not be written or removed.
    pub record_error: Option<String>,
}

/// Tentative rule (open question 1, deferred 2026-12-05): turning off a
/// loaded agent also stops it now, `KeepAlive` agents included (disabled
/// alone, they relaunch when quit); the one exception is a running app's
/// own main executable without `KeepAlive`, which keeps running until the
/// user quits it.
pub fn stops_now(keep_alive: bool, runs_app_executable: bool) -> bool {
    keep_alive || !runs_app_executable
}

/// What an id names, found without asking launchd anything.
enum Target {
    /// A plist in `~/Library/LaunchAgents` or `/Library/LaunchAgents`.
    Agent {
        label: String,
        plist: PathBuf,
        keep_alive: bool,
        runs_app_executable: bool,
        plist_disabled: bool,
    },
    /// A label switched by its override alone: a `LoginItems` helper app or
    /// an override with no plist.
    Override { label: String, kind: ItemKind },
    OpenAtLogin {
        key: ListKey,
        app_path: Option<PathBuf>,
        name: Option<String>,
    },
}

fn refuse(why: Refusal, detail: impl Into<String>) -> LoginItemError {
    LoginItemError::Refused {
        why,
        detail: detail.into(),
    }
}

/// Refuses anything Apple's: under a system folder, or signed by Apple.
fn refuse_apple(env: &Env, cache: &SignatureCache, path: &Path) -> Result<(), LoginItemError> {
    if deny::under_system_dir(path) || deny::check(path, env.runner, cache).apple {
        return Err(refuse(Refusal::Apple, path.display().to_string()));
    }
    Ok(())
}

fn locate(env: &Env, cache: &SignatureCache, id: &str) -> Result<Target, LoginItemError> {
    let not_found = || LoginItemError::NotFound(id.to_string());
    let (prefix, rest) = id.split_once(':').ok_or_else(not_found)?;
    match prefix {
        "system" => Err(refuse(
            Refusal::NeedsAdmin,
            "launch daemons run as root; only an administrator can change them",
        )),
        "gui-override" => {
            if rest.starts_with("com.apple.") || rest.is_empty() {
                return Err(refuse(Refusal::Apple, rest));
            }
            Ok(Target::Override {
                label: rest.to_string(),
                kind: ItemKind::LaunchdOverride,
            })
        }
        "gui" => locate_gui(env, cache, Path::new(rest), not_found),
        "login" => {
            let path = PathBuf::from(rest);
            if !path.is_absolute() {
                return Err(not_found());
            }
            refuse_apple_if_present(env, cache, &path)?;
            Ok(Target::OpenAtLogin {
                key: ListKey::Path(path.clone()),
                app_path: Some(path),
                name: None,
            })
        }
        "login-name" => Ok(Target::OpenAtLogin {
            key: ListKey::Name(rest.to_string()),
            app_path: None,
            name: Some(rest.to_string()),
        }),
        _ => Err(not_found()),
    }
}

fn refuse_apple_if_present(
    env: &Env,
    cache: &SignatureCache,
    path: &Path,
) -> Result<(), LoginItemError> {
    if std::fs::symlink_metadata(path).is_ok() {
        refuse_apple(env, cache, path)
    } else if deny::under_system_dir(path) {
        Err(refuse(Refusal::Apple, path.display().to_string()))
    } else {
        Ok(())
    }
}

fn locate_gui(
    env: &Env,
    cache: &SignatureCache,
    path: &Path,
    not_found: impl Fn() -> LoginItemError,
) -> Result<Target, LoginItemError> {
    let text = path.to_string_lossy();
    if text.contains(".app/Contents/Library/LaunchAgents/") {
        return Err(refuse(
            Refusal::SystemSettingsOnly,
            "another app's background item; only System Settings can change it",
        ));
    }
    if text.contains(".app/Contents/Library/LoginItems/") {
        if path.extension().is_none_or(|e| e != "app") {
            return Err(not_found());
        }
        refuse_apple(env, cache, path)?;
        let label =
            crate::plist::read_string(&path.join("Contents/Info.plist"), "CFBundleIdentifier")
                .ok_or_else(|| refuse(Refusal::Unreadable, "the helper has no bundle id"))?;
        return Ok(Target::Override {
            label,
            kind: ItemKind::LoginHelper,
        });
    }
    let parent = path.parent().ok_or_else(&not_found)?;
    if parent != env.roots.user_agents && parent != env.roots.global_agents {
        return Err(not_found());
    }
    let plist = launch_plist::read(path).map_err(|reason| refuse(Refusal::Unreadable, reason))?;
    let label = plist
        .label
        .clone()
        .ok_or_else(|| refuse(Refusal::Unreadable, "the plist has no Label"))?;
    if !plist.loads_in_aqua() {
        return Err(refuse(
            Refusal::NeedsAdmin,
            "it does not run in the user's session",
        ));
    }
    let program = launch_plist::program_path(&plist, None);
    match deny::subject(program.as_deref(), &plist.arguments) {
        deny::Subject::File(subject) => refuse_apple(env, cache, &subject)?,
        deny::Subject::NotApple => {}
        deny::Subject::Unknown => return Err(refuse(Refusal::Unreadable, "it names no program")),
    }
    let runs_app_executable = super::discover::is_app_executable(program.as_deref());
    Ok(Target::Agent {
        label,
        plist: path.to_path_buf(),
        keep_alive: plist.keep_alive,
        runs_app_executable,
        plist_disabled: plist.disabled,
    })
}

fn report(
    id: &str,
    outcome: ChangeOutcome,
    state: Option<LabelState>,
    plist_disabled: bool,
    detail: Option<String>,
) -> ChangeReport {
    let enabled = state.is_some_and(|s| match s.override_value {
        Some(Override::Disabled) => false,
        Some(Override::Enabled) => true,
        None => !plist_disabled,
    });
    ChangeReport {
        id: id.to_string(),
        outcome,
        enabled,
        loaded: state.is_some_and(|s| s.loaded()),
        pid: state.and_then(|s| s.pid()),
        detail,
        record_error: None,
    }
}

fn read_after_bootout(
    launchctl: &Launchctl<'_>,
    label: &str,
    wait_for_exit: bool,
) -> Option<LabelState> {
    let mut state = launchctl.label_state(label).ok()?;
    if !wait_for_exit || state.pid().is_none() {
        return Some(state);
    }
    for _ in 0..STOP_POLL_ATTEMPTS {
        std::thread::sleep(STOP_POLL_INTERVAL);
        state = launchctl.label_state(label).ok()?;
        if state.pid().is_none() {
            return Some(state);
        }
    }
    Some(state)
}

fn read_list_presence(
    list: &dyn LoginItemsList,
    key: &ListKey,
    expected_listed: bool,
    wait_for_commit: bool,
) -> Result<bool, String> {
    let mut listed = list.apps()?.iter().any(|app| key.matches(app));
    if !wait_for_commit || listed == expected_listed {
        return Ok(listed);
    }
    for _ in 0..LIST_POLL_ATTEMPTS {
        std::thread::sleep(LIST_POLL_INTERVAL);
        listed = list.apps()?.iter().any(|app| key.matches(app));
        if listed == expected_listed {
            return Ok(listed);
        }
    }
    Ok(listed)
}

fn now_unix() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| i64::try_from(d.as_secs()).unwrap_or(i64::MAX))
}

fn read_before(env: &Env, label: &str) -> Result<LabelState, LoginItemError> {
    env.launchctl()
        .label_state(label)
        .map_err(|CallFailure(why)| LoginItemError::Unavailable(why))
}

/// Turns `id` off: `disable` first, then `bootout` when [`stops_now`] says
/// so, then a record so the switch can turn it on again after a relaunch.
pub fn turn_off(
    env: &Env,
    cache: &SignatureCache,
    id: &str,
) -> Result<ChangeReport, LoginItemError> {
    match locate(env, cache, id)? {
        Target::Agent {
            label,
            keep_alive,
            runs_app_executable,
            plist_disabled,
            ..
        } => {
            let before = read_before(env, &label)?;
            let launchctl = env.launchctl();
            let disabled = launchctl.disable(&label);
            let mid = launchctl.label_state(&label).ok();
            let Some(mid) = mid else {
                return Ok(report(
                    id,
                    ChangeOutcome::Unconfirmed,
                    None,
                    plist_disabled,
                    disabled.err().map(|e| e.0),
                ));
            };
            if !mid.disabled() {
                let detail = disabled
                    .err()
                    .map(|e| e.0)
                    .or(Some("launchd still has it enabled".into()));
                return Ok(report(
                    id,
                    ChangeOutcome::NotChanged,
                    Some(mid),
                    plist_disabled,
                    detail,
                ));
            }
            let mut detail = None;
            let stop = mid.loaded() && stops_now(keep_alive, runs_app_executable);
            let mut bootout_ok = false;
            if stop {
                match launchctl.bootout(&label) {
                    Ok(()) => bootout_ok = true,
                    Err(error) => detail = Some(error.0),
                }
            }
            let after = read_after_bootout(&launchctl, &label, stop && bootout_ok);
            let outcome = match after {
                None => ChangeOutcome::Unconfirmed,
                Some(state) if stop && state.pid().is_some() => ChangeOutcome::OffButStillRunning,
                Some(state) if state.pid().is_some() => ChangeOutcome::OffKeepsRunning,
                Some(_) if before.pid().is_some() => ChangeOutcome::OffAndStopped,
                Some(_) => ChangeOutcome::Off,
            };
            if outcome != ChangeOutcome::OffButStillRunning {
                detail = None;
            }
            let mut done = report(id, outcome, after, plist_disabled, detail);
            if outcome != ChangeOutcome::Unconfirmed {
                done.record_error =
                    record_off(env, id, ItemKind::LaunchAgent, Some(&label), None, None);
            }
            Ok(done)
        }
        Target::Override { label, kind } => {
            let before = read_before(env, &label)?;
            if before.override_value.is_none() {
                return Err(refuse(
                    Refusal::SystemSettingsOnly,
                    "launchd has no switch for it; only System Settings can change it",
                ));
            }
            let disabled = env.launchctl().disable(&label);
            let after = env.launchctl().label_state(&label).ok();
            let outcome = match after {
                None => ChangeOutcome::Unconfirmed,
                Some(state) if !state.disabled() => ChangeOutcome::NotChanged,
                Some(state) if state.pid().is_some() => ChangeOutcome::OffKeepsRunning,
                Some(_) => ChangeOutcome::Off,
            };
            let detail = (outcome == ChangeOutcome::NotChanged).then(|| {
                disabled
                    .err()
                    .map(|e| e.0)
                    .unwrap_or("launchd still has it enabled".into())
            });
            let mut done = report(id, outcome, after.or(Some(before)), false, detail);
            if !matches!(
                outcome,
                ChangeOutcome::NotChanged | ChangeOutcome::Unconfirmed
            ) {
                done.record_error = record_off(env, id, kind, Some(&label), None, None);
            }
            Ok(done)
        }
        Target::OpenAtLogin {
            key,
            app_path,
            name,
        } => {
            env.list.apps().map_err(LoginItemError::Unavailable)?;
            let removed = env.list.remove(&key);
            let listed = read_list_presence(env.list, &key, false, removed.is_ok());
            let (outcome, enabled, detail) = match (&removed, listed) {
                (_, Ok(false)) => (ChangeOutcome::Off, false, None),
                (Err(why), Ok(true)) => (ChangeOutcome::NotChanged, true, Some(why.clone())),
                (Ok(_), Ok(true)) => (
                    ChangeOutcome::NotChanged,
                    true,
                    Some("it is still in the Open at Login list".into()),
                ),
                (_, Err(why)) => (ChangeOutcome::Unconfirmed, false, Some(why)),
            };
            let mut done = ChangeReport {
                id: id.to_string(),
                outcome,
                enabled,
                loaded: false,
                pid: None,
                detail,
                record_error: None,
            };
            if outcome == ChangeOutcome::Off {
                done.record_error = record_off(
                    env,
                    id,
                    ItemKind::OpenAtLogin,
                    None,
                    app_path.as_deref(),
                    name.as_deref(),
                );
            }
            Ok(done)
        }
    }
}

/// Turns `id` on again: `enable`, then `bootstrap` when it is not loaded
/// and has a plist; the record of D16 goes once it is on.
pub fn turn_on(
    env: &Env,
    cache: &SignatureCache,
    id: &str,
) -> Result<ChangeReport, LoginItemError> {
    match locate(env, cache, id)? {
        Target::Agent {
            label,
            plist,
            plist_disabled,
            ..
        } => {
            let _before = read_before(env, &label)?;
            let launchctl = env.launchctl();
            let enabled = launchctl.enable(&label);
            let mid = launchctl.label_state(&label).ok();
            let Some(mid) = mid else {
                return Ok(report(
                    id,
                    ChangeOutcome::Unconfirmed,
                    None,
                    plist_disabled,
                    enabled.err().map(|e| e.0),
                ));
            };
            let mid_enabled = match mid.override_value {
                Some(Override::Disabled) => false,
                Some(Override::Enabled) => true,
                None => !plist_disabled,
            };
            if !mid_enabled {
                let detail = enabled
                    .err()
                    .map(|e| e.0)
                    .or(Some("launchd still has it disabled".into()));
                return Ok(report(
                    id,
                    ChangeOutcome::NotChanged,
                    Some(mid),
                    plist_disabled,
                    detail,
                ));
            }
            let mut detail = None;
            if !mid.loaded() {
                detail = launchctl.bootstrap(&plist).err().map(|e| e.0);
            }
            let after = launchctl.label_state(&label).ok();
            let outcome = match after {
                None => ChangeOutcome::Unconfirmed,
                Some(state) if state.loaded() => ChangeOutcome::On,
                Some(_) => ChangeOutcome::OnButNotLoaded,
            };
            if outcome == ChangeOutcome::On {
                detail = None;
            }
            let mut done = report(id, outcome, after, plist_disabled, detail);
            if outcome != ChangeOutcome::Unconfirmed {
                done.record_error = env.store.remove(id).err();
            }
            Ok(done)
        }
        Target::Override { label, .. } => {
            let before = read_before(env, &label)?;
            if before.override_value.is_none() {
                return Err(refuse(
                    Refusal::SystemSettingsOnly,
                    "launchd has no switch for it; only System Settings can change it",
                ));
            }
            let enabled = env.launchctl().enable(&label);
            let after = env.launchctl().label_state(&label).ok();
            let outcome = match after {
                None => ChangeOutcome::Unconfirmed,
                Some(state) if state.override_value == Some(Override::Enabled) => ChangeOutcome::On,
                Some(_) => ChangeOutcome::NotChanged,
            };
            let detail = (outcome == ChangeOutcome::NotChanged).then(|| {
                enabled
                    .err()
                    .map(|e| e.0)
                    .unwrap_or("launchd still has it disabled".into())
            });
            let mut done = report(id, outcome, after.or(Some(before)), false, detail);
            if outcome == ChangeOutcome::On {
                done.record_error = env.store.remove(id).err();
            }
            Ok(done)
        }
        Target::OpenAtLogin { key, app_path, .. } => {
            let Some(app) = app_path.filter(|p| std::fs::symlink_metadata(p).is_ok()) else {
                return Err(refuse(Refusal::AppGone, "the app is no longer on this Mac"));
            };
            let apps = env.list.apps().map_err(LoginItemError::Unavailable)?;
            let added = if apps.iter().any(|a| key.matches(a)) {
                Ok(())
            } else {
                env.list.add(&app)
            };
            let listed = read_list_presence(env.list, &key, true, added.is_ok());
            let (outcome, enabled, detail) = match (added, listed) {
                (_, Ok(true)) => (ChangeOutcome::On, true, None),
                (Err(why), Ok(false)) => (ChangeOutcome::NotChanged, false, Some(why)),
                (Ok(()), Ok(false)) => (
                    ChangeOutcome::NotChanged,
                    false,
                    Some("it is not in the Open at Login list".into()),
                ),
                (_, Err(why)) => (ChangeOutcome::Unconfirmed, false, Some(why)),
            };
            let mut done = ChangeReport {
                id: id.to_string(),
                outcome,
                enabled,
                loaded: false,
                pid: None,
                detail,
                record_error: None,
            };
            if outcome == ChangeOutcome::On {
                done.record_error = env.store.remove(id).err();
            }
            Ok(done)
        }
    }
}

fn record_off(
    env: &Env,
    id: &str,
    kind: ItemKind,
    label: Option<&str>,
    app_path: Option<&Path>,
    name: Option<&str>,
) -> Option<String> {
    env.store
        .put(TurnedOff {
            id: id.to_string(),
            kind,
            label: label.map(str::to_string),
            app_path: app_path.map(Path::to_path_buf),
            name: name.map(str::to_string),
            turned_off_at: now_unix(),
        })
        .err()
}
