//! Login Items: everything that starts on its own (Open at Login apps,
//! launch agents and daemons, apps' bundled helpers), who owns each,
//! whether it runs now, and turning the user's own ones off and on again.
//!
//! Reading is two steps. [`discover`] is the first paint: plists, one
//! `launchctl print gui/<uid>`, one `launchctl print system`, one
//! `launchctl print-disabled gui/<uid>` and the Open at Login list, no
//! signatures. [`check_signatures`] then runs `codesign` in parallel
//! (cached by path + modification time) and [`apply_checks`] drops Apple's
//! own items and fills `not_apple_signed` and team owners. `sfltool` is
//! never run: it can raise an administrator prompt.
//!
//! The app sets [`Env::guarded`]: an item whose files lie in a folder macOS
//! asks about is listed from its plist alone, marked `deferred` and left
//! unchecked by both steps, never judged. [`open_deferred`] ends that before
//! the signature step, once the person looks at the list.
//!
//! Writes ([`turn_off`], [`turn_on`]) act only on `switchable` items, in
//! the user's own `gui/<uid>` domain or the Open at Login list, and never
//! need an administrator. [`startup_files`] is the one write that touches a
//! file: it moves what a removed app left in `~/Library/LaunchAgents` to the
//! Trash.

mod actions;
#[cfg(target_os = "macos")]
mod cf;
mod check;
pub mod deny;
mod discover;
pub mod guarded;
pub mod launch_plist;
pub mod launchd;
pub mod open_at_login;
pub mod owner;
pub mod records;
pub mod startup_files;
#[cfg(all(test, target_os = "macos"))]
mod tests;

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::runner::CommandRunner;

pub use actions::{
    stops_now, turn_off, turn_on, ChangeOutcome, ChangeReport, LoginItemError, Refusal,
};
pub use check::{apply_checks, check_signatures, list, open_deferred, ItemCheck};
pub use deny::SignatureCache;
pub use discover::{control_for, discover, discover_startup_files, start_kind};
pub use guarded::GuardedFolders;
pub use launch_plist::LaunchPlist;
pub use launchd::{Launchctl, Override};
pub use open_at_login::{ListKey, ListedApp, LoginItemsList, MemoryList, SessionList};
pub use owner::{AppIndex, InstalledApp, Owner, OwnerState};
pub use records::{RecordStore, TurnedOff};

/// TinySift's own bundle ids (release and dev builds): their items carry
/// `is_tinysift`, which the app switches itself through `SMAppService`.
pub const TINYSIFT_BUNDLE_IDS: &[&str] = &["com.mxrsv.tinysift", "com.mxrsv.tiny.dev"];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ItemKind {
    /// An app in the session's Open at Login list.
    OpenAtLogin,
    LaunchAgent,
    LaunchDaemon,
    /// An app's `Contents/Library/LoginItems` helper app.
    LoginHelper,
    /// A label with an `enabled` override and no plist anywhere (an app's
    /// `*LaunchAtLoginHelper`).
    LaunchdOverride,
}

/// Where an item was read.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Location {
    /// `~/Library/LaunchAgents`.
    UserLaunchAgents,
    /// `/Library/LaunchAgents`.
    LaunchAgents,
    /// `/Library/LaunchDaemons`.
    LaunchDaemons,
    /// Inside an installed app's `Contents/Library`.
    AppBundle,
    /// The Open at Login list, or core's record of an app TinySift took off it.
    LoginItemsList,
    /// Only `launchctl print-disabled`.
    LaunchdOverride,
}

/// The launchd domain an item runs in.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Domain {
    /// `gui/<uid>`: the user's session.
    Gui,
    /// `system`: every user, as root.
    System,
    /// The login session's Open at Login list, not launchd.
    Session,
}

impl Domain {
    pub(crate) fn id_prefix(self) -> &'static str {
        match self {
            Domain::Gui => "gui",
            Domain::System => "system",
            Domain::Session => "login",
        }
    }
}

/// How an item starts.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum StartKind {
    AtLogin,
    /// `KeepAlive`: launchd restarts it whenever it stops.
    AlwaysOn,
    /// `StartInterval` or `StartCalendarInterval`.
    Scheduled,
    /// Only when something asks for it (`MachServices`, sockets, paths) or
    /// when started by hand.
    OnDemand,
}

/// What a switch on the item can do.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Control {
    /// TinySift turns it off and on without an administrator.
    Switchable,
    /// A LaunchDaemon or a non-`Aqua` agent: only an administrator, in
    /// System Settings.
    Admin,
    /// Another app's SMAppService item: only System Settings.
    SystemSettings,
    /// The plist could not be read; the switch is locked.
    Unreadable,
}

/// One item that starts on its own.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LoginItem {
    /// Stable key: domain plus plist (or app) path, `gui-override:<label>`
    /// for an override with no plist, `login-name:<name>` for an Open at
    /// Login entry macOS cannot resolve.
    pub id: String,
    pub kind: ItemKind,
    pub location: Location,
    pub domain: Domain,
    /// The launchd label, or the app's name for an Open at Login app, or
    /// the file name of an unreadable plist.
    pub name: String,
    pub label: Option<String>,
    pub plist_path: Option<PathBuf>,
    pub program: Option<PathBuf>,
    pub arguments: Vec<String>,
    /// The app itself, for an Open at Login app.
    pub app_path: Option<PathBuf>,
    pub owner: Owner,
    pub start: StartKind,
    pub keep_alive: bool,
    /// False when launchd has it disabled or it is off the Open at Login list.
    pub enabled: bool,
    /// launchd has it loaded (always false for Open at Login apps).
    pub loaded: bool,
    pub pid: Option<u32>,
    pub control: Control,
    /// Why the plist could not be read, for an `unreadable` row.
    pub unreadable: Option<String>,
    /// A `com.apple.*` label whose program is not signed by Apple.
    pub not_apple_signed: bool,
    /// The signature check has run for this item.
    pub signature_checked: bool,
    /// Its program is the main executable of the app that owns it: turning
    /// it off leaves it running until the user quits it (D14).
    pub runs_app_executable: bool,
    /// TinySift turned it off and it is still off.
    pub turned_off_by_tinysift: bool,
    /// TinySift turned it off and something turned it on again since.
    pub turned_back_on: bool,
    /// One of TinySift's own items.
    pub is_tinysift: bool,
    /// The file whose path and signature decide whether it is Apple's.
    #[serde(skip)]
    pub(crate) check_path: Option<PathBuf>,
    /// Its files lie in a guarded folder and were not opened: the owner is
    /// what the paths alone say and the signature check passes it by.
    #[serde(skip)]
    pub deferred: bool,
    /// [`open_deferred`] has opened it: its check carries what was read.
    #[serde(skip)]
    pub(crate) opened: bool,
    /// A startup file its removed app left behind, which TinySift may move to
    /// the Trash ([`startup_files`]); only [`discover_startup_files`] says so.
    #[serde(skip)]
    pub removable: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LoginItemsReport {
    pub items: Vec<LoginItem>,
    /// False when the Open at Login list could not be read: that section
    /// has no working switches.
    pub open_at_login_available: bool,
    /// What could not be read; the list is still drawn without it.
    pub warnings: Vec<String>,
    /// Running apps by bundle id, for the items [`open_deferred`] opens.
    #[serde(skip)]
    pub(crate) running_apps: std::collections::HashMap<String, u32>,
}

/// The folders read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Roots {
    pub user_agents: PathBuf,
    pub global_agents: PathBuf,
    pub global_daemons: PathBuf,
    /// Where installed apps are looked for (one folder deep too).
    pub app_dirs: Vec<PathBuf>,
}

impl Roots {
    pub fn for_home(home: &Path) -> Self {
        Self {
            user_agents: home.join("Library/LaunchAgents"),
            global_agents: "/Library/LaunchAgents".into(),
            global_daemons: "/Library/LaunchDaemons".into(),
            app_dirs: vec!["/Applications".into(), home.join("Applications")],
        }
    }
}

/// Everything discovery and actions touch, so tests swap each for a fake.
pub struct Env<'a> {
    pub uid: u32,
    pub roots: Roots,
    pub runner: &'a dyn CommandRunner,
    pub list: &'a dyn LoginItemsList,
    pub store: RecordStore,
    /// Folders this read must not open anything in.
    pub guarded: GuardedFolders,
}

impl<'a> Env<'a> {
    /// This user's real folders, record store and launchd domain, with
    /// nothing guarded: a read the person asked for.
    pub fn for_home(
        home: &Path,
        runner: &'a dyn CommandRunner,
        list: &'a dyn LoginItemsList,
    ) -> Self {
        // SAFETY: getuid has no preconditions.
        let uid = unsafe { libc::getuid() };
        Self {
            uid,
            roots: Roots::for_home(home),
            runner,
            list,
            store: RecordStore::for_home(home),
            guarded: GuardedFolders::none(),
        }
    }

    pub(crate) fn launchctl(&self) -> Launchctl<'_> {
        Launchctl {
            runner: self.runner,
            uid: self.uid,
        }
    }
}

impl LoginItem {
    /// The path the signature check looks at, if any.
    pub fn check_path(&self) -> Option<&Path> {
        self.check_path.as_deref()
    }
}
