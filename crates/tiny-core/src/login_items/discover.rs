//! The first paint ([`discover`]): plists, one `launchctl print` per
//! domain, one `print-disabled`, the Open at Login list and core's record of
//! what TinySift turned off. No signatures.

use std::cell::OnceCell;
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};

use super::{
    deny, launch_plist, launchd, owner, startup_files, AppIndex, Control, Domain, Env,
    GuardedFolders, InstalledApp, ItemKind, LaunchPlist, ListedApp, Location, LoginItem,
    LoginItemsReport, Override, Owner, OwnerState, Roots, StartKind, TurnedOff,
    TINYSIFT_BUNDLE_IDS,
};
use crate::runner::CommandRunner;
use crate::uninstall::PresentApps;

/// What one discovery read from launchd.
struct LaunchdView {
    gui: launchd::Services,
    system: launchd::Services,
    overrides: HashMap<String, Override>,
    system_overrides: HashMap<String, Override>,
    /// Running apps by bundle id, from `application.<id>.<n>.<n>` labels.
    running_apps: HashMap<String, u32>,
}

impl LaunchdView {
    fn read(env: &Env, warnings: &mut Vec<String>) -> Self {
        let launchctl = env.launchctl();
        let mut warn = |e: launchd::CallFailure| warnings.push(e.0);
        let gui = launchctl.gui_services().unwrap_or_else(|e| {
            warn(e);
            Default::default()
        });
        let system = launchctl.system_services().unwrap_or_else(|e| {
            warn(e);
            Default::default()
        });
        let overrides = launchctl.gui_overrides().unwrap_or_else(|e| {
            warn(e);
            Default::default()
        });
        let system_overrides = launchctl.system_overrides().unwrap_or_else(|e| {
            warn(e);
            Default::default()
        });
        let running_apps = gui
            .iter()
            .filter_map(|(label, service)| Some((running_app_id(label)?, service.pid?)))
            .collect();
        Self {
            gui,
            system,
            overrides,
            system_overrides,
            running_apps,
        }
    }

    fn services(&self, domain: Domain) -> &launchd::Services {
        match domain {
            Domain::System => &self.system,
            _ => &self.gui,
        }
    }

    fn overrides(&self, domain: Domain) -> Option<&HashMap<String, Override>> {
        match domain {
            Domain::Gui => Some(&self.overrides),
            Domain::System => Some(&self.system_overrides),
            Domain::Session => None,
        }
    }
}

/// `application.com.google.Chrome.145034544.450229627` → `com.google.Chrome`.
fn running_app_id(label: &str) -> Option<String> {
    let rest = label.strip_prefix("application.")?;
    let mut parts = rest.rsplitn(3, '.');
    let (b, a, id) = (parts.next()?, parts.next()?, parts.next()?);
    let digits = |s: &str| !s.is_empty() && s.bytes().all(|c| c.is_ascii_digit());
    (digits(a) && digits(b)).then(|| id.to_string())
}

/// How `plist` starts: `KeepAlive`, then a schedule, then `RunAtLoad`.
pub fn start_kind(plist: &LaunchPlist) -> StartKind {
    if plist.keep_alive {
        StartKind::AlwaysOn
    } else if plist.scheduled {
        StartKind::Scheduled
    } else if plist.run_at_load {
        StartKind::AtLogin
    } else {
        StartKind::OnDemand
    }
}

/// The control class of a readable launchd job by where it was read.
pub fn control_for(kind: ItemKind, location: Location, plist: &LaunchPlist) -> Control {
    match (kind, location) {
        (ItemKind::LaunchDaemon, _) => Control::Admin,
        (_, Location::AppBundle) => Control::SystemSettings,
        _ if !plist.loads_in_aqua() => Control::Admin,
        _ => Control::Switchable,
    }
}

/// Whether `program` is the main executable of the app it sits in.
pub(super) fn is_app_executable(program: Option<&Path>) -> bool {
    let Some(program) = program else {
        return false;
    };
    let Some(app) = owner::enclosing_app(program) else {
        return false;
    };
    crate::plist::read_string(&app.join("Contents/Info.plist"), "CFBundleExecutable")
        .is_some_and(|exe| program == app.join("Contents/MacOS").join(exe))
}

fn plist_files(dir: &Path) -> Vec<PathBuf> {
    let mut files: Vec<PathBuf> = std::fs::read_dir(dir)
        .map(|entries| {
            entries
                .flatten()
                .map(|e| e.path())
                .filter(|p| {
                    p.extension().is_some_and(|e| e == "plist")
                        && !p
                            .file_name()
                            .is_some_and(|n| n.to_string_lossy().starts_with('.'))
                })
                .collect()
        })
        .unwrap_or_default();
    files.sort();
    files
}

pub(super) fn file_stem(path: &Path) -> String {
    path.file_stem()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_default()
}

pub(super) fn is_tinysift(owner: &Owner) -> bool {
    owner
        .bundle_id
        .as_deref()
        .is_some_and(|id| TINYSIFT_BUNDLE_IDS.contains(&id))
}

struct Reader<'a> {
    roots: &'a Roots,
    launchd: LaunchdView,
    index: AppIndex,
    guarded: &'a GuardedFolders,
    /// Set when the startup files removed apps left behind are looked for.
    runner: Option<&'a dyn CommandRunner>,
    apps_anywhere: OnceCell<Option<PresentApps>>,
}

impl Reader<'_> {
    fn base(&self, id: String, kind: ItemKind, location: Location, domain: Domain) -> LoginItem {
        LoginItem {
            id,
            kind,
            location,
            domain,
            name: String::new(),
            label: None,
            plist_path: None,
            program: None,
            arguments: Vec::new(),
            app_path: None,
            owner: Owner::unknown(),
            start: StartKind::AtLogin,
            keep_alive: false,
            enabled: true,
            loaded: false,
            pid: None,
            control: Control::Switchable,
            unreadable: None,
            not_apple_signed: false,
            signature_checked: false,
            runs_app_executable: false,
            turned_off_by_tinysift: false,
            turned_back_on: false,
            is_tinysift: false,
            check_path: None,
            deferred: false,
            opened: false,
            removable: false,
        }
    }

    /// Asked once, and only when a file is left behind by all else.
    fn apps_anywhere(&self) -> Option<&PresentApps> {
        let read = || {
            let running = self.launchd.running_apps.keys();
            startup_files::apps_anywhere(self.runner?, &self.index, running)
        };
        self.apps_anywhere.get_or_init(read).as_ref()
    }

    fn set_launchd_state(&self, item: &mut LoginItem, label: &str, plist_disabled: bool) {
        let service = self.launchd.services(item.domain).get(label);
        item.loaded = service.is_some();
        item.pid = service.and_then(|s| s.pid);
        let override_value = self
            .launchd
            .overrides(item.domain)
            .and_then(|map| map.get(label).copied());
        item.enabled = match override_value {
            Some(Override::Disabled) => false,
            Some(Override::Enabled) => true,
            None => !plist_disabled,
        };
    }

    /// One plist from a Launch folder or an app bundle. `None` for an app's
    /// bundled plist launchd does not know (never registered).
    fn launch_item(
        &self,
        path: &Path,
        kind: ItemKind,
        location: Location,
        bundled_in: Option<&Path>,
    ) -> Option<LoginItem> {
        let domain = if kind == ItemKind::LaunchDaemon {
            Domain::System
        } else {
            Domain::Gui
        };
        let id = format!("{}:{}", domain.id_prefix(), path.display());
        let mut item = self.base(id, kind, location, domain);
        item.plist_path = Some(path.to_path_buf());
        match launch_plist::read(path) {
            Err(reason) => {
                let label = file_stem(path);
                item.name = path
                    .file_name()
                    .map(|n| n.to_string_lossy().into_owned())
                    .unwrap_or_default();
                item.control = Control::Unreadable;
                item.unreadable = Some(reason);
                item.start = StartKind::OnDemand;
                if let Some(app) = bundled_in {
                    item.owner = owner::resolve(&self.index, None, &[], Some(app));
                }
                self.set_launchd_state(&mut item, &label, false);
                if location == Location::AppBundle
                    && !item.loaded
                    && !self
                        .launchd
                        .overrides(domain)
                        .is_some_and(|map| map.contains_key(&label))
                {
                    return None;
                }
                item.label = Some(label);
                Some(item)
            }
            Ok(plist) => {
                let label = plist.label.clone().unwrap_or_else(|| file_stem(path));
                let program = launch_plist::program_path(&plist, bundled_in);
                let subject = deny::subject(program.as_deref(), &plist.arguments);
                item.check_path = match &subject {
                    deny::Subject::File(path) => Some(path.clone()),
                    _ => None,
                };
                item.deferred = [program.as_deref(), item.check_path.as_deref()]
                    .into_iter()
                    .flatten()
                    .any(|path| self.guarded.covers(path));
                let resolve = if item.deferred {
                    owner::resolve_unopened
                } else {
                    owner::resolve
                };
                item.owner = resolve(
                    &self.index,
                    program.as_deref(),
                    &plist.associated_bundle_ids,
                    bundled_in,
                );
                if item.owner.state == OwnerState::Unknown {
                    // Last cheap try: exact bundle id or a label that extends
                    // an installed app's bundle id (`<app id>.helper`).
                    if let Some(app) = self
                        .index
                        .by_bundle_id(&label)
                        .or_else(|| self.index.by_label_prefix(&label))
                    {
                        item.owner = Owner::installed(app);
                    }
                }
                self.set_launchd_state(&mut item, &label, plist.disabled);
                if location == Location::AppBundle
                    && !item.loaded
                    && !self
                        .launchd
                        .overrides(domain)
                        .is_some_and(|map| map.contains_key(&label))
                {
                    return None;
                }
                item.runs_app_executable = !item.deferred && is_app_executable(program.as_deref());
                item.not_apple_signed =
                    label.starts_with("com.apple.") && subject == deny::Subject::NotApple;
                item.name = label.clone();
                item.label = Some(label);
                item.program = program;
                item.arguments = plist.arguments.clone();
                item.start = start_kind(&plist);
                item.keep_alive = plist.keep_alive;
                let mut control = control_for(kind, location, &plist);
                // Keep discover aligned with actions::locate_gui so a row never
                // renders a switch that core would immediately refuse as unreadable.
                if control == Control::Switchable {
                    if plist.label.is_none() {
                        control = Control::Unreadable;
                        item.unreadable = Some("the plist has no Label".into());
                    } else if subject == deny::Subject::Unknown {
                        control = Control::Unreadable;
                        item.unreadable = Some("it names no program".into());
                    }
                }
                item.control = control;
                item.is_tinysift = is_tinysift(&item.owner);
                item.removable = self.runner.is_some()
                    && startup_files::left_behind(
                        &item,
                        &startup_files::Evidence {
                            roots: self.roots,
                            index: &self.index,
                            associated: &plist.associated_bundle_ids,
                            // A login session always holds jobs: an empty
                            // table was not read.
                            launchd_read: !self.launchd.gui.is_empty(),
                            apps: &|| self.apps_anywhere(),
                        },
                    );
                Some(item)
            }
        }
    }

    /// An app's `Contents/Library/LoginItems/*.app` helper, listed when
    /// launchd knows its bundle id (an override, or loaded).
    fn helper_item(&self, app: &InstalledApp, helper: &Path) -> Option<LoginItem> {
        let info = helper.join("Contents/Info.plist");
        let label = crate::plist::read_string(&info, "CFBundleIdentifier")?;
        let override_value = self.launchd.overrides.get(&label).copied();
        let service = self.launchd.gui.get(&label);
        if override_value.is_none() && service.is_none() {
            return None;
        }
        let id = format!("gui:{}", helper.display());
        let mut item = self.base(id, ItemKind::LoginHelper, Location::AppBundle, Domain::Gui);
        item.program = crate::plist::read_string(&info, "CFBundleExecutable")
            .map(|exe| helper.join("Contents/MacOS").join(exe));
        item.check_path = Some(helper.to_path_buf());
        item.name = label.clone();
        item.owner = Owner::installed(app);
        item.is_tinysift = is_tinysift(&item.owner);
        self.set_launchd_state(&mut item, &label, false);
        // An override is what SMLoginItemSetEnabled writes and what
        // enable/disable change; without one it is an SMAppService item.
        item.control = if override_value.is_some() {
            Control::Switchable
        } else {
            Control::SystemSettings
        };
        item.label = Some(label);
        Some(item)
    }

    /// The installed app an override with no plist belongs to, by its label.
    fn override_owner(&self, label: &str) -> Option<&InstalledApp> {
        self.index
            .by_bundle_id(label)
            .or_else(|| self.index.by_label_prefix(label))
    }

    /// Only root can clear an override, so a removed app leaves `enabled`
    /// behind for good. Such a trace has no installed app and launchd holds
    /// no job under its label, nor runs an app with that id: nothing opens.
    /// A login session always holds jobs, so an empty table is one that was
    /// not read and proves no label unused.
    fn has_something_to_start(&self, label: &str) -> bool {
        self.launchd.gui.is_empty()
            || self.launchd.gui.contains_key(label)
            || self.launchd.running_apps.contains_key(label)
            || self.override_owner(label).is_some()
    }

    fn override_item(&self, label: &str) -> LoginItem {
        let id = override_id(label);
        let mut item = self.base(
            id,
            ItemKind::LaunchdOverride,
            Location::LaunchdOverride,
            Domain::Gui,
        );
        item.name = label.to_string();
        item.label = Some(label.to_string());
        item.owner = self
            .override_owner(label)
            .map_or_else(Owner::unknown, Owner::installed);
        item.is_tinysift = is_tinysift(&item.owner);
        self.set_launchd_state(&mut item, label, false);
        item
    }

    fn open_at_login_item(&self, app: &ListedApp) -> LoginItem {
        let id = match (&app.path, &app.name) {
            (Some(path), _) => format!("login:{}", path.display()),
            (None, name) => format!("login-name:{}", name.as_deref().unwrap_or_default()),
        };
        let mut item = self.base(
            id,
            ItemKind::OpenAtLogin,
            Location::LoginItemsList,
            Domain::Session,
        );
        item.deferred = app
            .path
            .as_deref()
            .is_some_and(|path| self.guarded.covers(path));
        item.name = app
            .path
            .as_deref()
            .map(if item.deferred {
                owner::file_name
            } else {
                owner::app_name
            })
            .or_else(|| app.name.clone())
            .unwrap_or_default();
        item.app_path = app.path.clone();
        item.check_path = app.path.clone();
        item.owner = match &app.path {
            Some(path) => match self.index.by_path(path) {
                Some(found) => Owner::installed(found),
                None if std::fs::symlink_metadata(path).is_ok() => {
                    if item.deferred {
                        Owner::unopened(path)
                    } else {
                        Owner::opened(path)
                    }
                }
                None => Owner {
                    state: OwnerState::Gone,
                    name: Some(owner::file_name(path)),
                    bundle_id: None,
                    app_path: None,
                },
            },
            None => Owner {
                state: OwnerState::Gone,
                name: app.name.clone(),
                bundle_id: None,
                app_path: None,
            },
        };
        item.pid = item
            .owner
            .bundle_id
            .as_deref()
            .and_then(|id| self.launchd.running_apps.get(id).copied());
        item.is_tinysift = is_tinysift(&item.owner);
        item
    }
}

pub(super) fn override_id(label: &str) -> String {
    format!("gui-override:{label}")
}

/// Whether the path rule alone makes `item` Apple's.
fn denied_by_path(item: &LoginItem) -> bool {
    item.check_path
        .as_deref()
        .is_some_and(deny::under_system_dir)
}

/// The first paint: everything that starts on its own, without signature
/// checks. Never fails: what cannot be read becomes a warning or an
/// `unreadable` row.
pub fn discover(env: &Env) -> LoginItemsReport {
    discover_with(env, None)
}

/// [`discover`], which also marks the startup files removed apps left behind
/// ([`LoginItem::removable`]). It asks Spotlight when there may be one.
pub fn discover_startup_files(env: &Env) -> LoginItemsReport {
    discover_with(env, Some(env.runner))
}

fn discover_with(env: &Env, runner: Option<&dyn CommandRunner>) -> LoginItemsReport {
    let mut warnings = Vec::new();
    let launchd = LaunchdView::read(env, &mut warnings);
    let index = AppIndex::read(&env.roots.app_dirs);
    let reader = Reader {
        roots: &env.roots,
        launchd,
        index,
        guarded: &env.guarded,
        runner,
        apps_anywhere: OnceCell::new(),
    };
    let mut items = Vec::new();

    let folders = [
        (
            &env.roots.user_agents,
            ItemKind::LaunchAgent,
            Location::UserLaunchAgents,
        ),
        (
            &env.roots.global_agents,
            ItemKind::LaunchAgent,
            Location::LaunchAgents,
        ),
        (
            &env.roots.global_daemons,
            ItemKind::LaunchDaemon,
            Location::LaunchDaemons,
        ),
    ];
    for (dir, kind, location) in folders {
        for path in plist_files(dir) {
            items.extend(reader.launch_item(&path, kind, location, None));
        }
    }

    for app in &reader.index.apps {
        let library = app.path.join("Contents/Library");
        for (sub, kind) in [
            ("LaunchAgents", ItemKind::LaunchAgent),
            ("LaunchDaemons", ItemKind::LaunchDaemon),
        ] {
            for path in plist_files(&library.join(sub)) {
                items.extend(reader.launch_item(&path, kind, Location::AppBundle, Some(&app.path)));
            }
        }
        let helpers = std::fs::read_dir(library.join("LoginItems"))
            .map(|e| e.flatten().map(|e| e.path()).collect::<Vec<_>>())
            .unwrap_or_default();
        for helper in helpers {
            if crate::uninstall::has_app_extension(&helper) {
                items.extend(reader.helper_item(app, &helper));
            }
        }
    }

    // Overrides with no plist: listed only while enabled, and only while
    // something can start from them (`has_something_to_start`). A
    // `com.apple.*` one has no program to judge and is Apple's own toggle:
    // never listed.
    let known: HashSet<String> = items.iter().filter_map(|i| i.label.clone()).collect();
    let mut overrides: Vec<&String> = reader
        .launchd
        .overrides
        .iter()
        .filter(|(label, value)| {
            **value == Override::Enabled
                && !known.contains(*label)
                && !label.starts_with("com.apple.")
                && reader.has_something_to_start(label)
        })
        .map(|(label, _)| label)
        .collect();
    overrides.sort();
    for label in overrides {
        items.push(reader.override_item(label));
    }

    let open_at_login_available = match env.list.apps() {
        Ok(apps) => {
            items.extend(apps.iter().map(|app| reader.open_at_login_item(app)));
            true
        }
        Err(reason) => {
            warnings.push(format!(
                "the Open at Login list could not be read: {reason}"
            ));
            false
        }
    };

    match env.store.read() {
        Ok(records) => merge_records(&reader, &mut items, &records, open_at_login_available),
        Err(reason) => warnings.push(reason),
    }

    items.retain(|item| !denied_by_path(item));
    for item in &mut items {
        if item.kind == ItemKind::OpenAtLogin && !open_at_login_available {
            item.control = Control::SystemSettings;
        }
    }
    sort_items(&mut items);
    LoginItemsReport {
        items,
        open_at_login_available,
        warnings,
        running_apps: reader.launchd.running_apps,
    }
}

/// D16: what TinySift turned off shows Off with a working switch, also when
/// macOS no longer lists it (an Open at Login app, an override-only helper).
fn merge_records(
    reader: &Reader<'_>,
    items: &mut Vec<LoginItem>,
    records: &[TurnedOff],
    open_at_login_available: bool,
) {
    for record in records {
        if let Some(item) = items.iter_mut().find(|i| i.id == record.id) {
            item.turned_off_by_tinysift = !item.enabled;
            item.turned_back_on = item.enabled;
            continue;
        }
        let added = match record.kind {
            ItemKind::OpenAtLogin => {
                let mut item = reader.open_at_login_item(&ListedApp {
                    path: record.app_path.clone(),
                    name: record.name.clone(),
                });
                item.id = record.id.clone();
                item.enabled = false;
                item.control = if open_at_login_available && record.app_path.is_some() {
                    Control::Switchable
                } else {
                    Control::SystemSettings
                };
                Some(item)
            }
            ItemKind::LaunchdOverride => record
                .label
                .as_deref()
                .map(|label| reader.override_item(label)),
            // A plist that is gone has nothing left to turn on.
            _ => None,
        };
        if let Some(mut item) = added {
            item.turned_off_by_tinysift = !item.enabled;
            item.turned_back_on = item.enabled;
            items.push(item);
        }
    }
}

/// By name inside each section; known owners first, then gone, then unknown.
pub(super) fn sort_items(items: &mut [LoginItem]) {
    let owner_rank = |o: &Owner| match o.state {
        OwnerState::Installed => 0,
        OwnerState::Gone => 1,
        OwnerState::Unknown => 2,
    };
    items.sort_by(|a, b| {
        (a.kind != ItemKind::OpenAtLogin)
            .cmp(&(b.kind != ItemKind::OpenAtLogin))
            .then(owner_rank(&a.owner).cmp(&owner_rank(&b.owner)))
            .then_with(|| {
                let key = |i: &LoginItem| {
                    i.owner
                        .name
                        .clone()
                        .unwrap_or_else(|| i.name.clone())
                        .to_lowercase()
                };
                key(a).cmp(&key(b))
            })
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
            .then_with(|| a.id.cmp(&b.id))
    });
}
