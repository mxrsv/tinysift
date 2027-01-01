//! Login Items exported to Swift. `login_items` is the first paint (a
//! read-only scan in its own slot); `login_item_signatures` is the slow
//! `codesign` step, read-only and outside the gate like process queries, so
//! a long check never blocks Refresh or a switch; the two writes take the
//! gate. A refusal is a result (`outcome: Refused`), not an error: nothing
//! ran, and Swift shows why. Moving a removed app's startup files is its own
//! pair of calls ([`startup_files`]).

mod startup_files;

use std::path::Path;
use std::sync::{Arc, MutexGuard, PoisonError};

use tiny_core::clean::trash_plan::trusted_account_home;
use tiny_core::login_items::{
    self, ChangeOutcome, ChangeReport, Control, Domain, Env, GuardedFolders, ItemCheck, ItemKind,
    Location, LoginItem, LoginItemError, LoginItemsReport, Owner, OwnerState, Refusal, SessionList,
    SignatureCache, StartKind,
};
use tiny_core::runner::RealRunner;

pub use startup_files::*;

use crate::session::ScanSlot;
use crate::{lossy, FfiError, TinySession};

/// The session's Login Items memory: the last first paint, for the
/// signature step, and the signature cache (path + modification time).
#[derive(Default)]
pub struct LoginItemsState {
    last: Option<LoginItemsReport>,
    signatures: Arc<SignatureCache>,
    /// The startup files last previewed for a move, until they are used.
    startup: Option<startup_files::StoredStartupFiles>,
    /// How many previews were made, so each has its own ID.
    previews: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLoginItemKind {
    OpenAtLogin,
    LaunchAgent,
    LaunchDaemon,
    LoginHelper,
    LaunchdOverride,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLoginItemLocation {
    UserLaunchAgents,
    LaunchAgents,
    LaunchDaemons,
    AppBundle,
    LoginItemsList,
    LaunchdOverride,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLoginItemDomain {
    Gui,
    System,
    Session,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLoginItemStart {
    AtLogin,
    AlwaysOn,
    Scheduled,
    OnDemand,
}

/// What the row's switch can do. Only `Switchable` reaches core's writes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLoginItemControl {
    Switchable,
    /// A daemon or non-Aqua agent: an administrator, in System Settings.
    Admin,
    /// Another app's SMAppService item: only System Settings.
    SystemSettings,
    /// The plist cannot be read; locked.
    Unreadable,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLoginItemOwnerState {
    Installed,
    /// An app was named and none with that name or bundle id is installed.
    Gone,
    Unknown,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLoginItemOwner {
    pub state: FfiLoginItemOwnerState,
    pub name: Option<String>,
    pub bundle_id: Option<String>,
    pub app_path: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLoginItem {
    /// Stable key (domain + plist path, `gui-override:<label>`,
    /// `login:<app path>`, `login-name:<name>`); pass it back to the writes.
    pub id: String,
    pub kind: FfiLoginItemKind,
    pub location: FfiLoginItemLocation,
    pub domain: FfiLoginItemDomain,
    pub name: String,
    pub label: Option<String>,
    pub plist_path: Option<String>,
    pub program: Option<String>,
    pub app_path: Option<String>,
    pub owner: FfiLoginItemOwner,
    pub start: FfiLoginItemStart,
    pub keep_alive: bool,
    pub enabled: bool,
    pub loaded: bool,
    pub pid: Option<u32>,
    pub control: FfiLoginItemControl,
    /// Why the plist could not be read (`Unreadable` rows).
    pub unreadable: Option<String>,
    /// A `com.apple.*` label not signed by Apple: the orange warning line.
    pub not_apple_signed: bool,
    /// `login_item_signatures` has checked it.
    pub signature_checked: bool,
    /// Turning it off leaves it running until its app quits (D14).
    pub runs_app_executable: bool,
    pub turned_off_by_tinysift: bool,
    /// TinySift turned it off and something turned it on again since.
    pub turned_back_on: bool,
    /// TinySift's own item; Swift switches it through `SMAppService`.
    pub is_tinysift: bool,
    /// A startup file its removed app left behind, which
    /// `login_items_startup_preview` takes.
    pub removable: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLoginItemsReport {
    pub items: Vec<FfiLoginItem>,
    /// False when the Open at Login list could not be read: that
    /// section's switches are locked.
    pub open_at_login_available: bool,
    pub warnings: Vec<String>,
    /// The items whose files lie in a folder macOS asks about and were not
    /// opened, by id: they stay unchecked until `login_item_signatures(false)`.
    pub deferred: Vec<String>,
}

/// The signature step's verdict on one row.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLoginItemCheck {
    pub id: String,
    /// False when macOS kept the signature from being judged: unchecked.
    pub checked: bool,
    /// Signed by Apple: drop the row.
    pub apple: bool,
    pub not_apple_signed: bool,
    pub team_id: Option<String>,
    /// A better owner, found through the team id or inside an app the first
    /// paint did not open.
    pub owner: Option<FfiLoginItemOwner>,
    /// The process of such an app, when it runs.
    pub pid: Option<u32>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLoginItemRefusal {
    NeedsAdmin,
    SystemSettingsOnly,
    Unreadable,
    Apple,
    AppGone,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLoginItemOutcome {
    /// `<name> is off and stopped.`
    OffAndStopped,
    /// `<name> is off.` (or `won't open at login.`)
    Off,
    /// `<name> won't start next time. It keeps running until you quit it.`
    OffKeepsRunning,
    /// Failure: disabled, but still running.
    OffButStillRunning,
    /// `<name> is on again.`
    On,
    /// Failure: enabled for next login, not loaded now.
    OnButNotLoaded,
    /// Failure: nothing changed.
    NotChanged,
    /// The change ran; its result could not be read back. Read again.
    Unconfirmed,
    /// Refused before anything ran; `refusal` says why.
    Refused,
}

/// What a switch press left, read back from macOS.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLoginItemChange {
    pub id: String,
    pub outcome: FfiLoginItemOutcome,
    pub succeeded: bool,
    pub enabled: bool,
    pub loaded: bool,
    pub pid: Option<u32>,
    pub refusal: Option<FfiLoginItemRefusal>,
    /// What the failed step said, for a failure or refusal.
    pub detail: Option<String>,
    /// The change worked but Undo after a relaunch may not (D16 record).
    pub record_error: Option<String>,
}

#[uniffi::export]
impl TinySession {
    /// The first paint: everything that starts on its own, without
    /// signature checks (a few tens of ms). Takes the Login Items scan slot.
    /// Opens no file in a folder macOS asks about, so it raises no question
    /// and never waits for one with the slot held. `startup_files` also marks
    /// the startup files removed apps left behind (`removable`), which asks
    /// Spotlight, for at most 5 seconds, when there may be one.
    pub fn login_items(&self, startup_files: bool) -> Result<FfiLoginItemsReport, FfiError> {
        let _gate = self.begin_scan(ScanSlot::LoginItems)?;
        let home = home()?;
        let runner = RealRunner;
        let list = SessionList;
        let mut env = Env::for_home(&home, &runner, &list);
        env.guarded = GuardedFolders::for_home(&home);
        let report = match startup_files {
            true => login_items::discover_startup_files(&env),
            false => login_items::discover(&env),
        };
        let out = report_record(&report);
        self.login_items_state().last = Some(report);
        Ok(out)
    }

    /// The slow step over the last `login_items` read: `codesign` in
    /// parallel, cached across calls. Read-only and outside the gate.
    /// Empty before any `login_items`. A `background` step, which nobody asked
    /// for, leaves the `deferred` items unchecked; otherwise it opens them, and
    /// macOS may ask the person for their folder.
    pub fn login_item_signatures(&self, background: bool) -> Vec<FfiLoginItemCheck> {
        let (report, cache) = {
            let state = self.login_items_state();
            (state.last.clone(), Arc::clone(&state.signatures))
        };
        let Some(mut report) = report else {
            return Vec::new();
        };
        if !background {
            login_items::open_deferred(&mut report);
        }
        let checks = login_items::check_signatures(&report, &RealRunner, &cache);
        checks.iter().map(check_record).collect()
    }

    /// Turns one `Switchable` item off: `launchctl disable`, then `bootout`
    /// when it should stop now, or removal from the Open at Login list.
    /// Takes the gate; run it off the main thread.
    pub fn login_item_turn_off(&self, id: String) -> Result<FfiLoginItemChange, FfiError> {
        let _gate = self.begin()?;
        self.change(&id, login_items::turn_off)
    }

    /// Turns one item TinySift can switch on again. Takes the gate.
    pub fn login_item_turn_on(&self, id: String) -> Result<FfiLoginItemChange, FfiError> {
        let _gate = self.begin()?;
        self.change(&id, login_items::turn_on)
    }
}

type Change = fn(&Env, &SignatureCache, &str) -> Result<ChangeReport, LoginItemError>;

impl TinySession {
    fn login_items_state(&self) -> MutexGuard<'_, LoginItemsState> {
        self.login_items
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
    }

    fn change(&self, id: &str, change: Change) -> Result<FfiLoginItemChange, FfiError> {
        let home = home()?;
        let runner = RealRunner;
        let list = SessionList;
        let env = Env::for_home(&home, &runner, &list);
        let cache = Arc::clone(&self.login_items_state().signatures);
        change_record(id, change(&env, &cache, id))
    }
}

fn home() -> Result<std::path::PathBuf, FfiError> {
    trusted_account_home().map_err(|detail| FfiError::UntrustedHome { detail })
}

pub(crate) fn change_record(
    id: &str,
    result: Result<ChangeReport, LoginItemError>,
) -> Result<FfiLoginItemChange, FfiError> {
    match result {
        Ok(report) => Ok(FfiLoginItemChange {
            succeeded: report.outcome.succeeded(),
            outcome: match report.outcome {
                ChangeOutcome::OffAndStopped => FfiLoginItemOutcome::OffAndStopped,
                ChangeOutcome::Off => FfiLoginItemOutcome::Off,
                ChangeOutcome::OffKeepsRunning => FfiLoginItemOutcome::OffKeepsRunning,
                ChangeOutcome::OffButStillRunning => FfiLoginItemOutcome::OffButStillRunning,
                ChangeOutcome::On => FfiLoginItemOutcome::On,
                ChangeOutcome::OnButNotLoaded => FfiLoginItemOutcome::OnButNotLoaded,
                ChangeOutcome::NotChanged => FfiLoginItemOutcome::NotChanged,
                ChangeOutcome::Unconfirmed => FfiLoginItemOutcome::Unconfirmed,
            },
            id: report.id,
            enabled: report.enabled,
            loaded: report.loaded,
            pid: report.pid,
            refusal: None,
            detail: report.detail,
            record_error: report.record_error,
        }),
        Err(LoginItemError::Refused { why, detail }) => Ok(FfiLoginItemChange {
            id: id.to_string(),
            outcome: FfiLoginItemOutcome::Refused,
            succeeded: false,
            enabled: false,
            loaded: false,
            pid: None,
            refusal: Some(match why {
                Refusal::NeedsAdmin => FfiLoginItemRefusal::NeedsAdmin,
                Refusal::SystemSettingsOnly => FfiLoginItemRefusal::SystemSettingsOnly,
                Refusal::Unreadable => FfiLoginItemRefusal::Unreadable,
                Refusal::Apple => FfiLoginItemRefusal::Apple,
                Refusal::AppGone => FfiLoginItemRefusal::AppGone,
            }),
            detail: Some(detail),
            record_error: None,
        }),
        Err(LoginItemError::NotFound(id)) => Err(FfiError::InvalidInput {
            detail: format!("no login item {id}"),
        }),
        Err(LoginItemError::Unavailable(detail)) => Err(FfiError::Operation { detail }),
    }
}

fn path(p: Option<&Path>) -> Option<String> {
    p.map(lossy)
}

fn owner_record(owner: &Owner) -> FfiLoginItemOwner {
    FfiLoginItemOwner {
        state: match owner.state {
            OwnerState::Installed => FfiLoginItemOwnerState::Installed,
            OwnerState::Gone => FfiLoginItemOwnerState::Gone,
            OwnerState::Unknown => FfiLoginItemOwnerState::Unknown,
        },
        name: owner.name.clone(),
        bundle_id: owner.bundle_id.clone(),
        app_path: path(owner.app_path.as_deref()),
    }
}

pub(crate) fn item_record(item: &LoginItem) -> FfiLoginItem {
    FfiLoginItem {
        id: item.id.clone(),
        kind: match item.kind {
            ItemKind::OpenAtLogin => FfiLoginItemKind::OpenAtLogin,
            ItemKind::LaunchAgent => FfiLoginItemKind::LaunchAgent,
            ItemKind::LaunchDaemon => FfiLoginItemKind::LaunchDaemon,
            ItemKind::LoginHelper => FfiLoginItemKind::LoginHelper,
            ItemKind::LaunchdOverride => FfiLoginItemKind::LaunchdOverride,
        },
        location: match item.location {
            Location::UserLaunchAgents => FfiLoginItemLocation::UserLaunchAgents,
            Location::LaunchAgents => FfiLoginItemLocation::LaunchAgents,
            Location::LaunchDaemons => FfiLoginItemLocation::LaunchDaemons,
            Location::AppBundle => FfiLoginItemLocation::AppBundle,
            Location::LoginItemsList => FfiLoginItemLocation::LoginItemsList,
            Location::LaunchdOverride => FfiLoginItemLocation::LaunchdOverride,
        },
        domain: match item.domain {
            Domain::Gui => FfiLoginItemDomain::Gui,
            Domain::System => FfiLoginItemDomain::System,
            Domain::Session => FfiLoginItemDomain::Session,
        },
        name: item.name.clone(),
        label: item.label.clone(),
        plist_path: path(item.plist_path.as_deref()),
        program: path(item.program.as_deref()),
        app_path: path(item.app_path.as_deref()),
        owner: owner_record(&item.owner),
        start: match item.start {
            StartKind::AtLogin => FfiLoginItemStart::AtLogin,
            StartKind::AlwaysOn => FfiLoginItemStart::AlwaysOn,
            StartKind::Scheduled => FfiLoginItemStart::Scheduled,
            StartKind::OnDemand => FfiLoginItemStart::OnDemand,
        },
        keep_alive: item.keep_alive,
        enabled: item.enabled,
        loaded: item.loaded,
        pid: item.pid,
        control: match item.control {
            Control::Switchable => FfiLoginItemControl::Switchable,
            Control::Admin => FfiLoginItemControl::Admin,
            Control::SystemSettings => FfiLoginItemControl::SystemSettings,
            Control::Unreadable => FfiLoginItemControl::Unreadable,
        },
        unreadable: item.unreadable.clone(),
        not_apple_signed: item.not_apple_signed,
        signature_checked: item.signature_checked,
        runs_app_executable: item.runs_app_executable,
        turned_off_by_tinysift: item.turned_off_by_tinysift,
        turned_back_on: item.turned_back_on,
        is_tinysift: item.is_tinysift,
        removable: item.removable,
    }
}

fn report_record(report: &LoginItemsReport) -> FfiLoginItemsReport {
    FfiLoginItemsReport {
        items: report.items.iter().map(item_record).collect(),
        open_at_login_available: report.open_at_login_available,
        warnings: report.warnings.clone(),
        deferred: report
            .items
            .iter()
            .filter(|item| item.deferred)
            .map(|item| item.id.clone())
            .collect(),
    }
}

fn check_record(check: &ItemCheck) -> FfiLoginItemCheck {
    FfiLoginItemCheck {
        id: check.id.clone(),
        checked: check.checked,
        apple: check.apple,
        not_apple_signed: check.not_apple_signed,
        team_id: check.team_id.clone(),
        owner: check.owner.as_ref().map(owner_record),
        pid: check.pid,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn writes_are_busy_while_a_scan_or_write_holds_the_gate() {
        let session = TinySession::new();
        let scan = session.begin_scan(ScanSlot::LoginItems).unwrap();
        assert!(matches!(
            session.login_item_turn_off("gui:/nowhere/x.plist".into()),
            Err(FfiError::Busy)
        ));
        assert!(matches!(session.login_items(true), Err(FfiError::Busy)));
        drop(scan);
        let write = session.begin().unwrap();
        assert!(matches!(
            session.login_item_turn_on("gui:/nowhere/x.plist".into()),
            Err(FfiError::Busy)
        ));
        drop(write);
    }

    #[test]
    fn a_refusal_is_a_result_and_not_found_is_invalid_input() {
        let refused = change_record(
            "system:/Library/LaunchDaemons/x.plist",
            Err(LoginItemError::Refused {
                why: Refusal::NeedsAdmin,
                detail: "root".into(),
            }),
        )
        .unwrap();
        assert_eq!(refused.outcome, FfiLoginItemOutcome::Refused);
        assert_eq!(refused.refusal, Some(FfiLoginItemRefusal::NeedsAdmin));
        assert!(!refused.succeeded);
        assert!(matches!(
            change_record("x", Err(LoginItemError::NotFound("x".into()))),
            Err(FfiError::InvalidInput { .. })
        ));
    }

    #[test]
    fn the_signature_step_is_empty_before_a_read() {
        assert!(TinySession::new().login_item_signatures(false).is_empty());
    }
}
