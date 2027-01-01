//! `sandbox-caches` and `group-caches`: what apps keep in
//! `~/Library/Containers/<id>/Data/Library/Caches` and
//! `~/Library/Group Containers/<id>/Library/Caches`, entry by entry. Apple
//! says an app must be able to make its `Library/Caches` again; the folder
//! itself stays, since the app may expect it.
//!
//! macOS asks the person when a program without Full Disk Access reads
//! another app's container, so nothing here runs unless the caller set
//! `CleanOptions::app_containers`. Only one fixed path in each container is
//! looked at: its documents and virtual machines are never walked.
//!
//! - A container is offered only when its app is known, by the container's
//!   name or the longest identifier it extends (an extension's). One whose
//!   app is gone belongs to the Leftovers list.
//! - A group belongs to every app of its vendor, so any of them running holds
//!   it, and it is never ticked ahead.
//! - An app that runs, one of its extensions included, or that has a file
//!   open in its container, holds its entries.
//!
//! The rules follow Mole (GPL-3.0, d9e6407), whose skip lists `KEPT_APPS`
//! starts from, and PureMac (MIT, aab76cf).

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use super::app_orphans::spotlight_bundle_ids;
use super::electron_app_caches::{listed_elsewhere, real_below};
use super::never_cache::holds_user_data;
use super::user_caches::{is_apple_cache, is_bundle_id};
use super::{home, CleanProvider};
use crate::browsers::privacy::LiveBundles;
use crate::clean::fs_safe::{is_dir_safe, list_children, size_all_newest_checked};
use crate::clean::open_files::{OpenFiles, Running};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, RiskLevel};
use crate::error::Result;
use crate::options::CleanOptions;
use crate::runner::CommandRunner;

pub(crate) const SANDBOX_ID: &str = "sandbox-caches";
pub(crate) const GROUP_ID: &str = "group-caches";
const SANDBOX_LABEL: &str = "Sandboxed app caches";
const GROUP_LABEL: &str = "Shared app caches";

/// Identifiers whose folders are left alone, compared without case: a name
/// that starts with one ending in `.`, or holds one that does not. A cache of
/// theirs may be the only copy (a file not uploaded yet), or removing it may
/// lock the person out, cut the network or look like tampering.
const KEPT_APPS: &[&str] = &[
    // Password managers and second factors.
    "1password",
    "com.agilebits.",
    "lastpass",
    "dashlane",
    "bitwarden",
    "keepass",
    "com.authy.",
    "com.yubico.",
    "enpass",
    "nordpass",
    "protonpass",
    "strongbox",
    "callpod",
    "keepersecurity",
    "com.siber.",
    "roboform",
    "com.outercorner.",
    "password",
    "authenticator",
    "wallet",
    // Folders in Application Support carry the product's name instead.
    "authy",
    "buttercup",
    "padloc",
    "keeweb",
    "enteauth",
    "io.ente.",
    "exodus",
    "ledger",
    "trezor",
    "metamask",
    "proton.pass",
    // Cloud drives.
    "dropbox",
    "onedrive",
    "syncreporter",
    "googledrive",
    "google.drive",
    "com.box.",
    "nextcloud",
    "owncloud",
    "backblaze",
    "synology",
    "megasync",
    "mega.mac",
    "pcloud",
    "proton.drive",
    "protondrive",
    "protonmail.drive",
    "syncthing",
    "mountainduck",
    "cyberduck",
    "tresorit",
    "expandrive",
    "seafile",
    "filen",
    "internxt",
    // VPN and proxy tools.
    "vpn",
    "tailscale",
    "zerotier",
    "wireguard",
    "cloudflare",
    "surfshark",
    "windscribe",
    "mullvad",
    "privateinternetaccess",
    "amnezia",
    "nssurge",
    "v2ray",
    "v2box",
    "clash",
    "shadowrocket",
    "quantumult",
    "sing-box",
    "hiddify",
    // Input methods.
    "inputmethod",
    "im.rime.",
    "rimeime",
    // Security agents, which report a changed folder as tampering.
    "com.crowdstrike.",
    "com.sentinelone.",
    "com.sentinel-labs.",
    "com.eset.",
    "com.jamf.",
    "com.jamfsoftware.",
    "com.paloaltonetworks.",
    "cisco",
    "com.alibaba.security.",
    // Container engines, whose folders hold images; `docker` is a category.
    "docker",
    "orbstack",
];

/// The applications on this Mac, from one question to Spotlight the first
/// time one of the two categories needs them.
#[derive(Clone)]
pub struct InstalledApps {
    runner: Arc<dyn CommandRunner>,
    found: Arc<OnceLock<Vec<(PathBuf, String)>>>,
    running: Arc<Mutex<Option<(Instant, RunningApps)>>>,
}

/// The identifier and process name of each app that runs, or why they are
/// not known.
type RunningApps = std::result::Result<Vec<(String, String)>, String>;

/// How long one reading of the running apps answers for, as `open_files`'.
const RUNNING_MAX_AGE: Duration = Duration::from_secs(2);

impl InstalledApps {
    pub fn new(runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            runner,
            found: Arc::default(),
            running: Arc::default(),
        }
    }

    /// The apps that run now, wherever they run from: Spotlight does not
    /// list one on an unindexed disk, or one macOS runs from a copy.
    fn running(&self) -> RunningApps {
        let mut last = self.running.lock().unwrap_or_else(|p| p.into_inner());
        if let Some((_, apps)) = last
            .as_ref()
            .filter(|(at, _)| at.elapsed() < RUNNING_MAX_AGE)
        {
            return apps.clone();
        }
        let runner = self.runner.as_ref();
        let apps = LiveBundles { runner }.apps().map(|apps| {
            apps.into_iter()
                .map(|(id, bundle)| (id, process_name(&bundle)))
                .collect()
        });
        last.insert((Instant::now(), apps)).1.clone()
    }

    /// Each application's bundle and identifier. Empty when Spotlight is
    /// off or failed: no container's app is known then.
    fn all(&self) -> &[(PathBuf, String)] {
        self.found.get_or_init(|| {
            spotlight_bundle_ids(self.runner.as_ref())
                .map(|apps| apps.found)
                .unwrap_or_default()
        })
    }

    /// The app `id` belongs to: `id` itself, or the longest identifier it
    /// extends by whole parts.
    fn owner(&self, id: &str) -> Option<Owner<'_>> {
        let owner = self
            .all()
            .iter()
            .map(|(_, app)| app.as_str())
            .filter(|app| is_bundle_id(app) && extends(id, app))
            .max_by_key(|app| app.len())?;
        Some(Owner {
            id: owner.to_string(),
            bundles: self.bundles(|app| app.eq_ignore_ascii_case(owner)),
        })
    }

    /// Every app whose identifier starts with `vendor`.
    fn of_vendor(&self, vendor: &str) -> Option<Owner<'_>> {
        let bundles = self.bundles(|app| extends(app, vendor));
        (!bundles.is_empty()).then(|| Owner {
            id: vendor.to_string(),
            bundles,
        })
    }

    fn bundles(&self, wanted: impl Fn(&str) -> bool) -> Vec<&Path> {
        self.all()
            .iter()
            .filter(|(_, id)| wanted(id))
            .map(|(path, _)| path.as_path())
            .collect()
    }
}

/// The name of the process an app runs as, by which a client finds it to
/// quit it: its executable, else the bundle's own name.
fn process_name(bundle: &Path) -> String {
    crate::plist::read_string(&bundle.join("Contents/Info.plist"), "CFBundleExecutable")
        .or_else(|| {
            bundle
                .file_stem()
                .map(|name| name.to_string_lossy().into_owned())
        })
        .unwrap_or_default()
}

/// Who owns a container: an app, or a vendor for a group.
struct Owner<'a> {
    /// The app's identifier, or the vendor's first two labels.
    id: String,
    /// Never empty.
    bundles: Vec<&'a Path>,
}

/// Whether `id` is `base` or `base` followed by more parts, without case.
fn extends(id: &str, base: &str) -> bool {
    id.get(..base.len())
        .is_some_and(|start| start.eq_ignore_ascii_case(base))
        && matches!(id.as_bytes().get(base.len()), None | Some(b'.'))
}

/// macOS's own, wherever a group or team prefix puts the name.
fn is_apple(id: &str) -> bool {
    let id = id.to_ascii_lowercase();
    id == "com.apple" || id.starts_with("com.apple.") || id.contains(".com.apple.")
}

pub(super) fn is_kept_app(id: &str) -> bool {
    let id = id.to_ascii_lowercase();
    KEPT_APPS.iter().any(|kept| match kept.ends_with('.') {
        // A group's prefix may come before the identifier.
        true => id.starts_with(kept) || id.contains(&format!(".{kept}")),
        false => id.contains(kept),
    })
}

/// A group's name without `group.` and the ten characters of a team:
/// `net.whatsapp.WhatsApp.shared`. What is left of `UBF8T346G9.Office` is no
/// identifier, so its vendor cannot be read.
fn without_group_prefix(name: &str) -> &str {
    let team = |name: &str| {
        name.split_once('.').is_some_and(|(team, _)| {
            team.len() == 10
                && team
                    .bytes()
                    .all(|b| b.is_ascii_uppercase() || b.is_ascii_digit())
        })
    };
    let mut rest = name;
    loop {
        rest = match rest.strip_prefix("group.") {
            Some(more) => more,
            None if team(rest) => &rest[11..],
            None => return rest,
        };
    }
}

/// `net.whatsapp` of `net.whatsapp.WhatsApp.shared`.
fn vendor(id: &str) -> Option<&str> {
    let second = id.match_indices('.').nth(1)?.0;
    is_bundle_id(id).then(|| &id[..second])
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Place {
    Sandbox,
    Group,
}

impl Place {
    fn root(self) -> &'static str {
        match self {
            Self::Sandbox => "Library/Containers",
            Self::Group => "Library/Group Containers",
        }
    }

    /// The caches in one container.
    fn caches(self) -> &'static str {
        match self {
            Self::Sandbox => "Data/Library/Caches",
            Self::Group => "Library/Caches",
        }
    }
}

/// The rules of both categories.
struct Containers {
    place: Place,
    installed: InstalledApps,
    open_files: Arc<dyn OpenFiles + Send + Sync>,
}

/// Whether an app may be using a container.
enum Use {
    Free,
    By(String),
    CannotTell(String),
}

impl Containers {
    /// The app or vendor that owns the container `name`; `None` when it must
    /// be left alone or no installed app is known to own it.
    fn owner(&self, name: &str) -> Option<Owner<'_>> {
        if is_apple(name) || is_kept_app(name) {
            return None;
        }
        match self.place {
            Place::Sandbox if is_bundle_id(name) => self.installed.owner(name),
            Place::Sandbox => None,
            Place::Group => self
                .installed
                .of_vendor(vendor(without_group_prefix(name))?),
        }
    }

    /// The app itself is named before a helper, so a client can quit it.
    fn in_use(&self, container: &Path, owner: &Owner<'_>) -> Use {
        let mut unknown = None;
        for bundle in &owner.bundles {
            let main = bundle.join("Contents/MacOS");
            for folder in [main.as_path(), bundle] {
                match self.open_files.started_from(folder) {
                    Running::By(process) => return Use::By(process),
                    Running::CannotTell(why) => unknown = Some(why),
                    Running::Nobody => {}
                }
            }
        }
        if let Some(process) = self.open_files.holder_inside(container) {
            return Use::By(process);
        }
        let running = match self.installed.running() {
            Ok(apps) => apps.into_iter().find(|(id, _)| extends(id, &owner.id)),
            Err(why) => {
                unknown = Some(why);
                None
            }
        };
        match (running, unknown) {
            (Some((_, process)), _) => Use::By(process),
            (None, Some(why)) => Use::CannotTell(why),
            (None, None) => Use::Free,
        }
    }

    /// Whether `entry`, a child of a container's caches, may be offered.
    fn is_offered(&self, home: &Path, entry: &Path) -> bool {
        let real = std::fs::symlink_metadata(entry).is_ok_and(|m| !m.file_type().is_symlink());
        real && entry
            .file_name()
            .and_then(|name| name.to_str())
            .is_some_and(|name| !is_apple_cache(name))
            && holds_user_data(entry).is_none()
            && !listed_elsewhere(home).iter().any(|l| entry.starts_with(l))
    }

    fn discover_in(
        &self,
        ctx: &ScanContext<'_>,
        home: &Path,
        id: &str,
        label: &str,
    ) -> Vec<CleanItem> {
        let root = home.join(self.place.root());
        if self.installed.all().is_empty() {
            if is_dir_safe(&root) {
                // Not read, so no client calls it empty.
                let why = std::io::Error::other("Spotlight did not list the installed apps");
                ctx.note_unreadable(&root, &why);
            }
            return Vec::new();
        }
        let mut found: Vec<(PathBuf, String)> = Vec::new();
        for container in list_children(&root, ctx) {
            if ctx.is_cancelled() {
                return Vec::new();
            }
            let Some(name) = container.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            let owner = is_dir_safe(&container).then(|| self.owner(name)).flatten();
            let Some(owner) = owner else { continue };
            let app = match self.place {
                Place::Sandbox => owner.bundles[0]
                    .file_stem()
                    .map(|s| s.to_string_lossy().into_owned()),
                Place::Group => None,
            }
            .unwrap_or_else(|| name.to_string());
            let Some(caches) = real_below(&container, self.place.caches()) else {
                continue;
            };
            let entries: Vec<PathBuf> = match std::fs::read_dir(&caches) {
                Ok(entries) => entries.flatten().map(|e| e.path()).collect(),
                Err(e) => {
                    ctx.note_refused(&caches, format!("it could not be read ({e})"));
                    continue;
                }
            };
            let mut entries: Vec<PathBuf> = entries
                .into_iter()
                .filter(|entry| self.is_offered(home, entry))
                .collect();
            entries.sort();
            if entries.is_empty() {
                continue;
            }
            match self.in_use(&container, &owner) {
                Use::Free => {}
                Use::By(process) => {
                    for entry in &entries {
                        ctx.note_held(entry, &process);
                    }
                    continue;
                }
                // The removal would refuse them, so they are not offered.
                Use::CannotTell(why) => {
                    ctx.note_refused(&caches, why);
                    continue;
                }
            }
            found.extend(entries.into_iter().map(|entry| (entry, app.clone())));
        }
        sized(ctx, found, id, label)
    }

    fn check_in(&self, home: &Path, path: &Path) -> std::result::Result<(), String> {
        const NOT_OURS: &str = "not an app container's cache";
        let (container, name) = self.container_of(home, path).ok_or(NOT_OURS)?;
        let caches = is_dir_safe(&container)
            .then(|| real_below(&container, self.place.caches()))
            .flatten()
            .ok_or(NOT_OURS)?;
        if path.parent() != Some(caches.as_path()) || !self.is_offered(home, path) {
            return Err(NOT_OURS.into());
        }
        let owner = self
            .owner(name)
            .ok_or("the app it belongs to is not known")?;
        match self.in_use(&container, &owner) {
            Use::Free => Ok(()),
            Use::By(process) => Err(format!("a running process uses it ({process})")),
            Use::CannotTell(why) => Err(why),
        }
    }

    /// An identifier that extends the other, either way, counts: an extension's
    /// container is named after the extension, not after the app.
    fn unknown_app_runs(&self, container: &Path, name: &str) -> Running {
        let id = match self.place {
            Place::Sandbox => Some(name),
            Place::Group => vendor(without_group_prefix(name)),
        };
        let Some(id) = id else {
            return Running::CannotTell("the app it belongs to is not known".into());
        };
        if let Some(process) = self.open_files.holder_inside(container) {
            return Running::By(process);
        }
        match self.installed.running() {
            Ok(apps) => apps
                .into_iter()
                .find(|(app, _)| extends(app, id) || extends(id, app))
                // A process whose file is gone (the app was just deleted) is in
                // no list of apps; asked this way it leaves the answer open.
                .map_or_else(
                    || self.open_files.running_from(container),
                    |(_, process)| Running::By(process),
                ),
            Err(why) => Running::CannotTell(why),
        }
    }

    /// The container `path` lies in, and its name.
    fn container_of<'p>(&self, home: &Path, path: &'p Path) -> Option<(PathBuf, &'p str)> {
        let root = home.join(self.place.root());
        let name = path.strip_prefix(&root).ok()?.components().next()?;
        let name = name.as_os_str().to_str()?;
        Some((root.join(name), name))
    }

    /// Whether the app of the container `path` goes back to runs. One that was
    /// uninstalled since is looked for among what runs, by its identifier.
    fn blocks_put_back(&self, home: Option<PathBuf>, path: &Path) -> Running {
        let Some((container, name)) = home.and_then(|home| self.container_of(&home, path)) else {
            return Running::CannotTell("not an app container's cache".into());
        };
        let Some(owner) = self.owner(name) else {
            return self.unknown_app_runs(&container, name);
        };
        match self.in_use(&container, &owner) {
            Use::Free => Running::Nobody,
            Use::By(process) => Running::By(process),
            Use::CannotTell(why) => Running::CannotTell(why),
        }
    }
}

/// `found` (each with its app) as items. One that could not be read whole is
/// refused, and an empty one is not worth a row.
fn sized(
    ctx: &ScanContext<'_>,
    found: Vec<(PathBuf, String)>,
    id: &str,
    label: &str,
) -> Vec<CleanItem> {
    let local = ScanContext::worker(ctx.cancel_flag());
    let paths: Vec<&Path> = found.iter().map(|(path, _)| path.as_path()).collect();
    let sizes = size_all_newest_checked(&paths, &local);
    let mut findings = local.take_findings();
    let unreadable = std::mem::take(&mut findings.unreadable);
    ctx.absorb(findings);
    for (path, why) in &unreadable {
        ctx.note_refused(path, format!("it could not be read ({})", why.first_error));
    }
    found
        .into_iter()
        .zip(sizes)
        .filter(|((path, _), (size, _))| *size > 0 && !unreadable.contains_key(path))
        .map(|((path, app), (size, newest))| CleanItem {
            category_id: id.to_string(),
            category_label: label.to_string(),
            path,
            size,
            risk: RiskLevel::Review,
            evidence: std::iter::once(Evidence::OwningApp { name: app })
                .chain(newest.map(|at| Evidence::Modified { at }))
                .collect(),
        })
        .collect()
}

pub struct SandboxCaches(Containers);

impl SandboxCaches {
    pub fn new(installed: InstalledApps, open_files: Arc<dyn OpenFiles + Send + Sync>) -> Self {
        Self(Containers {
            place: Place::Sandbox,
            installed,
            open_files,
        })
    }
}

impl CleanProvider for SandboxCaches {
    fn id(&self) -> &'static str {
        SANDBOX_ID
    }
    fn label(&self) -> &'static str {
        SANDBOX_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Caches sandboxed apps keep in their own containers, which the app rebuilds; never while it runs".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn allowed_by(&self, opts: &CleanOptions) -> bool {
        opts.app_containers
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home()
            .map(|h| self.0.discover_in(ctx, &h, SANDBOX_ID, SANDBOX_LABEL))
            .unwrap_or_default())
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        self.0.check_in(&home().ok_or("HOME is not set")?, path)
    }
    fn blocks_put_back(&self, path: &Path) -> Running {
        self.0.blocks_put_back(home(), path)
    }
}

pub struct GroupCaches(Containers);

impl GroupCaches {
    pub fn new(installed: InstalledApps, open_files: Arc<dyn OpenFiles + Send + Sync>) -> Self {
        Self(Containers {
            place: Place::Group,
            installed,
            open_files,
        })
    }
}

impl CleanProvider for GroupCaches {
    fn id(&self) -> &'static str {
        GROUP_ID
    }
    fn label(&self) -> &'static str {
        GROUP_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Caches several apps of one developer share; never while one of them runs".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn allowed_by(&self, opts: &CleanOptions) -> bool {
        opts.app_containers
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home()
            .map(|h| self.0.discover_in(ctx, &h, GROUP_ID, GROUP_LABEL))
            .unwrap_or_default())
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        self.0.check_in(&home().ok_or("HOME is not set")?, path)
    }
    fn blocks_put_back(&self, path: &Path) -> Running {
        self.0.blocks_put_back(home(), path)
    }
}

#[cfg(test)]
mod tests;
