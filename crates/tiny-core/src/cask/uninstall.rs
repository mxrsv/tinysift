//! Taking an app Homebrew installed off Homebrew's list.
//!
//! `brew uninstall --cask` deletes an app for good. TinySift moves the app to
//! the Trash itself and only then runs `brew`, which finds no app to delete
//! and clears its own record: the Caskroom folder and the links it made in its
//! prefix. The rules:
//!
//! - **Homebrew's own record says which app is whose.** Homebrew leaves a link
//!   at `Caskroom/<token>/<version>/…/X.app` to where it put the app. Older
//!   records have no link: there the cask named like the app is taken, and only
//!   if its receipt names this app ([`Caskrooms::record_of`]).
//! - **Only a cask that is one app and its links.** `brew` would also delete,
//!   with no Trash and nothing shown in the review, whatever else a cask placed
//!   or its `uninstall` stanza names. The receipt Homebrew wrote at install
//!   lists that. Anything outside a short list of harmless entries is refused
//!   before the app moves ([`RemovalRefusal`]), and so is a cask with no
//!   readable receipt. `zap` is never run.
//! - **Never with an app in place.** [`forget_cask`] refuses while anything is
//!   at the app's path, because `brew` would delete it.
//! - `--force` is what makes `brew` accept that the app has gone
//!   (`artifact/moved.rb` raises without it).
//!
//! Checked against the Homebrew 7 source (`cask/installer/removal.rb`,
//! `cask/artifact/moved.rb`, `cask/artifact/abstract_uninstall/`).

use std::collections::HashMap;
use std::ffi::OsStr;
use std::fs;
use std::io::{ErrorKind, Read};
use std::path::{Path, PathBuf};
use std::time::Duration;

use serde_json::{Map, Value};

use super::brew::Brew;
use super::failure::{classify_exit, CaskFailure};
use super::info::valid_token;
use super::tracked::real_folders;

/// Where Homebrew keeps itself: Apple silicon, then Intel.
pub const HOMEBREW_PREFIXES: &[&str] = &["/opt/homebrew", "/usr/local"];

/// Clearing a record is local work; `quit` waits at most ten seconds an app.
const FORGET_TIMEOUT: Duration = Duration::from_secs(5 * 60);
/// A real receipt is a few kilobytes.
const RECEIPT_LIMIT: u64 = 4 * 1024 * 1024;
/// How deep under a version folder Homebrew's link to the app is looked for.
const LINK_DEPTH: usize = 3;
/// Entries read per cask while looking for that link: a cask can keep a whole
/// toolchain in the Caskroom.
const LINK_ENTRIES: usize = 2_000;

/// Artifacts `brew uninstall` handles by removing a link it made itself.
const LINK_ARTIFACTS: &[&str] = &[
    "binary",
    "manpage",
    "bash_completion",
    "fish_completion",
    "zsh_completion",
    "pwsh_completion",
    "generate_completions_from_executable",
];
/// `uninstall` directives that remove no file and ask for nothing.
const HARMLESS_DIRECTIVES: &[&str] = &["quit", "signal", "on_upgrade"];
/// `uninstall` directives that run `sudo`. `launchctl` tries without it first,
/// and leaves the system-wide services behind when it cannot use it.
const ROOT_DIRECTIVES: &[&str] = &["pkgutil", "delete", "kext", "launchctl"];

/// Why TinySift does not take a cask off Homebrew's list itself.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RemovalRefusal {
    /// `brew` needs an administrator password, which it can ask for only in
    /// Terminal.
    NeedsPassword,
    /// `brew` would remove more than the app, or run the cask's own script.
    MoreThanTheApp,
    /// The record does not say what `brew` would remove.
    Unreadable,
}

/// The cask an installed app belongs to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CaskRecord {
    pub token: String,
    /// The `brew` that keeps the record.
    pub brew: PathBuf,
    /// `None` when TinySift can clear the record once the app is in the Trash.
    pub refusal: Option<RemovalRefusal>,
}

impl CaskRecord {
    /// What removes the cask in Terminal.
    pub fn command(&self) -> String {
        format!("brew uninstall --cask {}", self.token)
    }

    fn folder(&self) -> Option<PathBuf> {
        let prefix = self.brew.parent()?.parent()?;
        Some(prefix.join("Caskroom").join(&self.token))
    }
}

/// One cask's folder.
struct Cask {
    token: String,
    brew: PathBuf,
    folder: PathBuf,
}

/// Every Homebrew's record of casks, read once for a list of apps.
#[derive(Default)]
pub struct Caskrooms {
    casks: Vec<Cask>,
    /// The casks whose link names an app, by the app's path.
    linked: HashMap<PathBuf, Vec<usize>>,
    /// Casks with such a link, whatever it names.
    has_link: Vec<bool>,
}

impl Caskrooms {
    /// Reads `<prefix>/Caskroom` of each prefix that has a `bin/brew`. A
    /// Caskroom without its `brew` (left by a move from an Intel Mac) has
    /// nothing to clear it with, so its apps are like any other.
    pub fn read<P: AsRef<Path>>(prefixes: &[P]) -> Self {
        let mut found = Self::default();
        for prefix in prefixes.iter().map(AsRef::as_ref) {
            let brew = prefix.join("bin/brew");
            if !brew.exists() {
                continue;
            }
            let folders = real_folders(&prefix.join("Caskroom")).unwrap_or_default();
            for (token, folder) in folders {
                if !valid_token(&token) {
                    continue;
                }
                let index = found.casks.len();
                let links = app_links(&folder);
                found.has_link.push(!links.is_empty());
                for app in links {
                    let owners = found.linked.entry(app).or_default();
                    if owners.last() != Some(&index) {
                        owners.push(index);
                    }
                }
                found.casks.push(Cask {
                    token,
                    brew: brew.clone(),
                    folder,
                });
            }
        }
        found
    }

    /// The cask that installed the app at `app`, or `None` for an app Homebrew
    /// does not have.
    pub fn record_of(&self, app: &Path) -> Option<CaskRecord> {
        if let Some(owners) = self.linked.get(app) {
            let cask = &self.casks[*owners.first()?];
            let refusal = match owners.len() {
                1 => match removal_of(cask) {
                    Removal::App(_) => None,
                    Removal::Refused(refusal) => Some(refusal),
                },
                // Two casks claim it, so clearing one leaves the other.
                _ => Some(RemovalRefusal::Unreadable),
            };
            return Some(record(cask, refusal));
        }
        let token = app.file_stem()?.to_str()?.to_lowercase().replace(' ', "-");
        let named = self.casks.iter().zip(&self.has_link);
        let cask = named
            .filter(|(cask, has_link)| cask.token == token && !**has_link)
            .map(|(cask, _)| cask)
            .next()?;
        match removal_of(cask) {
            Removal::App(name) => (app.file_name() == Some(&name)).then(|| record(cask, None)),
            Removal::Refused(refusal) => Some(record(cask, Some(refusal))),
        }
    }
}

fn record(cask: &Cask, refusal: Option<RemovalRefusal>) -> CaskRecord {
    CaskRecord {
        token: cask.token.clone(),
        brew: cask.brew.clone(),
        refusal,
    }
}

/// What the `.app` links in a cask's version folders point at. Nothing is
/// followed, and a real `.app` folder is not entered.
fn app_links(cask: &Path) -> Vec<PathBuf> {
    let mut links = Vec::new();
    let mut left = LINK_ENTRIES;
    let versions = real_folders(cask).unwrap_or_default().into_iter();
    let mut folders: Vec<(PathBuf, usize)> = versions
        .filter(|(name, _)| !name.starts_with('.'))
        .map(|(_, path)| (path, 1))
        .collect();
    while let Some((folder, depth)) = folders.pop() {
        for entry in fs::read_dir(&folder).into_iter().flatten().flatten() {
            if left == 0 {
                return links;
            }
            left -= 1;
            let path = entry.path();
            let is_app = path.extension() == Some(OsStr::new("app"));
            match entry.file_type() {
                Ok(kind) if kind.is_symlink() && is_app => links.extend(fs::read_link(&path)),
                Ok(kind) if kind.is_dir() && !is_app && depth < LINK_DEPTH => {
                    folders.push((path, depth + 1))
                }
                _ => {}
            }
        }
    }
    links.sort();
    links
}

/// What `brew uninstall` would remove besides its own record.
enum Removal {
    /// This one app (its file name) and links in Homebrew's prefix.
    App(std::ffi::OsString),
    Refused(RemovalRefusal),
}

fn removal_of(cask: &Cask) -> Removal {
    let Some(receipt) = read_receipt(&cask.folder.join(".metadata/INSTALL_RECEIPT.json")) else {
        return Removal::Refused(RemovalRefusal::Unreadable);
    };
    match removal_in(&receipt) {
        Ok(app) => Removal::App(app),
        Err(refusal) => Removal::Refused(refusal),
    }
}

fn read_receipt(path: &Path) -> Option<Value> {
    if !fs::symlink_metadata(path).ok()?.is_file() {
        return None;
    }
    let mut text = String::new();
    let file = fs::File::open(path).ok()?;
    file.take(RECEIPT_LIMIT).read_to_string(&mut text).ok()?;
    serde_json::from_str(&text).ok()
}

/// Reads a receipt's `uninstall_artifacts`: a list of one-entry objects, such
/// as `{"app": ["X.app", {"target": "Y.app"}]}`. A needed password is reported
/// over anything else, because it is what the person has to know.
fn removal_in(receipt: &Value) -> Result<std::ffi::OsString, RemovalRefusal> {
    use RemovalRefusal::{MoreThanTheApp, NeedsPassword, Unreadable};
    let artifacts = receipt
        .get("uninstall_artifacts")
        .and_then(Value::as_array)
        .ok_or(Unreadable)?;
    // A Ruby block of the cask runs as it is, and the receipt says only that
    // there is one.
    let mut more = match receipt.get("uninstall_flight_blocks") {
        None | Some(Value::Null | Value::Bool(false)) => false,
        Some(_) => true,
    };
    let mut apps = Vec::new();
    for artifact in artifacts {
        for (key, value) in artifact.as_object().ok_or(Unreadable)? {
            match key.as_str() {
                "app" => apps.push(app_name(artifact, value).ok_or(Unreadable)?),
                "zap" => {}
                "uninstall" => {
                    for directives in value.as_array().ok_or(Unreadable)? {
                        let directives = directives.as_object().ok_or(Unreadable)?;
                        if needs_password(directives) {
                            return Err(NeedsPassword);
                        }
                        more |= directives
                            .keys()
                            .any(|key| !HARMLESS_DIRECTIVES.contains(&key.as_str()));
                    }
                }
                "pkg" | "installer" | "keyboard_layout" => return Err(NeedsPassword),
                // `brew info` puts the app's target beside it.
                "target" => {}
                key => more |= !LINK_ARTIFACTS.contains(&key),
            }
        }
    }
    match (apps.pop(), apps.is_empty(), more) {
        (Some(app), true, false) => Ok(app),
        (None, ..) if !more => Err(Unreadable),
        _ => Err(MoreThanTheApp),
    }
}

fn needs_password(directives: &Map<String, Value>) -> bool {
    directives
        .keys()
        .any(|key| ROOT_DIRECTIVES.contains(&key.as_str()))
        || directives.values().any(super::elevation::says_sudo)
}

/// The file name an `app` artifact has once installed.
fn app_name(artifact: &Value, value: &Value) -> Option<std::ffi::OsString> {
    let parts = value.as_array()?;
    let target = parts
        .iter()
        .find_map(|part| part.get("target"))
        .or_else(|| artifact.get("target"));
    let name = match target {
        Some(target) => target.as_str()?,
        None => parts.first()?.as_str()?,
    };
    Path::new(name).file_name().map(OsStr::to_os_string)
}

/// Why Homebrew still has a record of an app that went to the Trash.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ForgetError {
    /// Something is at the app's path (or it could not be checked), so `brew`
    /// was not run: it would delete it for good.
    AppPresent,
    Failed(CaskFailure),
}

/// Runs `brew uninstall --cask --force <token>` for an app already in the
/// Trash. Whether it worked is read from the Caskroom, not from `brew`'s exit
/// code: with `--force`, `brew` also succeeds on a cask it does not find.
pub fn forget_cask(brew: &Brew<'_>, record: &CaskRecord, app: &Path) -> Result<(), ForgetError> {
    let failed = |failure| Err(ForgetError::Failed(failure));
    if !is_gone(app) {
        return Err(ForgetError::AppPresent);
    }
    let folder = match record.folder() {
        Some(folder) if record.refusal.is_none() && valid_token(&record.token) => folder,
        _ => {
            return failed(CaskFailure::CaskNotFound {
                token: record.token.clone(),
            })
        }
    };
    if is_gone(&folder) {
        return Ok(());
    }
    let args = ["uninstall", "--cask", "--force", &record.token];
    let outcome = match brew.output(&args, FORGET_TIMEOUT) {
        Ok(outcome) => outcome,
        Err(failure) => return failed(failure),
    };
    if is_gone(&folder) {
        return Ok(());
    }
    failed(classify_exit(&record.token, &outcome))
}

/// Nothing is at `path`, not even a broken link. An error is not an answer.
fn is_gone(path: &Path) -> bool {
    matches!(fs::symlink_metadata(path), Err(e) if e.kind() == ErrorKind::NotFound)
}

#[cfg(test)]
mod tests;
