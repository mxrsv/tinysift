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
//!   before the app moves ([`RemovalRefusal`]). `zap` is never run.
//! - **What is read is what `brew` acts on.** `brew` reads the cask file it
//!   saved at install, and today's definition when there is none, so a cask
//!   without that file, or one that disagrees with the receipt, is refused. The
//!   app `brew` would delete (the receipt's target in the folder the cask was
//!   installed with) has to be the app under review, path for path.
//! - **No other cask is involved.** `brew` follows a renamed token to the cask
//!   that has the name now and uninstalls that one too. [`check_with_brew`]
//!   asks `brew` which cask it would act on, before the app moves and again
//!   right before [`forget_cask`] runs. A cask another one depends on is refused,
//!   because `brew` would refuse it.
//! - **Our environment holds.** A `brew.env` that turns our settings off is
//!   refused: `brew` would remove formulae as well, or ask for a password.
//! - **Never with an app in place.** [`forget_cask`] refuses while anything is
//!   at the app's path, because `brew` would delete it, and reads the record
//!   again first, also on a second try.
//! - `--force` is what makes `brew` accept that the app has gone
//!   (`artifact/moved.rb` raises without it).
//!
//! Checked against the Homebrew 7 source (`cask/installer/removal.rb`,
//! `cask/artifact/moved.rb`, `cask/artifact/abstract_uninstall/`,
//! `cask/cask_loader.rb`, `cask/caskroom.rb`, `cask/migrator.rb`).

use std::cell::OnceCell;
use std::collections::{HashMap, HashSet};
use std::ffi::OsStr;
use std::fs;
use std::io::{ErrorKind, Read};
use std::path::{Path, PathBuf};
use std::time::Duration;

use serde_json::{Map, Value};

use super::brew::Brew;
use super::brew_env::undoes_removal_settings;
use super::failure::{classify_exit, CaskFailure};
use super::info::valid_token;
use super::tracked::real_folders;

/// Where Homebrew keeps itself: Apple silicon, then Intel.
pub const HOMEBREW_PREFIXES: &[&str] = &["/opt/homebrew", "/usr/local"];

/// Clearing a record is local work; `quit` waits at most ten seconds an app.
const FORGET_TIMEOUT: Duration = Duration::from_secs(5 * 60);
/// A read of Homebrew's local index.
const INFO_TIMEOUT: Duration = Duration::from_secs(60);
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
/// `uninstall` directives that remove no file and ask for nothing. `quit` asks
/// the apps the cask names to quit, as Quit in their menu does; `signal` can
/// kill them, so it is not here.
const HARMLESS_DIRECTIVES: &[&str] = &["quit", "on_upgrade"];
/// Where Homebrew puts apps unless told otherwise.
const DEFAULT_APPDIR: &str = "/Applications";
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
    /// Another installed cask depends on it, so `brew` refuses to remove it.
    NeededByAnother,
    /// It is not certain what `brew` would remove.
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
        format!("{} uninstall --cask {}", self.program(), self.token)
    }

    /// What clears the record in Terminal once the app itself has gone.
    pub fn forget_command(&self) -> String {
        let program = self.program();
        format!("{program} uninstall --cask --force {}", self.token)
    }

    /// `brew`, or its path when a Terminal may find another one first.
    fn program(&self) -> String {
        if self.brew == Path::new("/opt/homebrew/bin/brew") {
            return "brew".into();
        }
        self.brew.display().to_string()
    }

    fn prefix(&self) -> Option<&Path> {
        self.brew.parent()?.parent()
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
    home: Option<PathBuf>,
    casks: Vec<Cask>,
    /// The casks whose link names an app, by the app's path.
    linked: HashMap<PathBuf, Vec<usize>>,
    /// Casks with such a link, whatever it names.
    has_link: Vec<bool>,
    /// The casks other casks depend on, read when first needed.
    needed: OnceCell<HashSet<String>>,
    /// The `brew`s whose `brew.env` files undo our settings.
    unsettled: HashSet<PathBuf>,
}

impl Caskrooms {
    /// Reads `<prefix>/Caskroom` of each prefix that has a `bin/brew`. A
    /// Caskroom without its `brew` (left by a move from an Intel Mac) has
    /// nothing to clear it with, so its apps are like any other.
    /// `home` is the account's: a cask can name a folder in it.
    pub fn read<P: AsRef<Path>>(prefixes: &[P], home: Option<&Path>) -> Self {
        let mut found = Self {
            home: home.map(Path::to_path_buf),
            ..Self::default()
        };
        for prefix in prefixes.iter().map(AsRef::as_ref) {
            let brew = prefix.join("bin/brew");
            if !brew.exists() {
                continue;
            }
            if undoes_removal_settings(&brew, home) {
                found.unsettled.insert(brew.clone());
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
            let refusal = match (owners.len(), self.removal_of(cask)) {
                (1, Ok(target)) if target == app => None,
                (1, Err(refusal)) => Some(refusal),
                // Two casks claim it, or `brew` would delete another app.
                _ => Some(RemovalRefusal::Unreadable),
            };
            return Some(record(cask, refusal));
        }
        let token = app.file_stem()?.to_str()?.to_lowercase().replace(' ', "-");
        let mut named = self.casks.iter().zip(&self.has_link);
        let (cask, _) = named.find(|(cask, has_link)| cask.token == token && !**has_link)?;
        match self.removal_of(cask) {
            Ok(target) => (target == app).then(|| record(cask, None)),
            Err(refusal) => Some(record(cask, Some(refusal))),
        }
    }

    /// The one app `brew uninstall` of this cask would delete, or why TinySift
    /// leaves the cask to Terminal.
    fn removal_of(&self, cask: &Cask) -> Result<PathBuf, RemovalRefusal> {
        use RemovalRefusal::{NeededByAnother, Unreadable};
        let metadata = cask.folder.join(".metadata");
        let receipt = read_json(&metadata.join("INSTALL_RECEIPT.json")).ok_or(Unreadable)?;
        let artifacts = receipt.get("uninstall_artifacts").ok_or(Unreadable)?;
        // A Ruby block of the cask runs as it is, and the receipt says only
        // that there is one.
        let blocks = match receipt.get("uninstall_flight_blocks") {
            None | Some(Value::Null | Value::Bool(false)) => false,
            Some(_) => true,
        };
        let app = removal_in(artifacts, blocks)?;
        let saved = saved_cask_file(&metadata, &cask.token).ok_or(Unreadable)?;
        // Its own list wins over the receipt's.
        if let Some(artifacts) = saved.get("artifacts") {
            if removal_in(artifacts, false)? != app {
                return Err(Unreadable);
            }
        }
        if self.unsettled.contains(&cask.brew) {
            return Err(Unreadable);
        }
        if self.needed().contains(&cask.token) {
            return Err(NeededByAnother);
        }
        let config = read_json(&metadata.join("config.json")).ok_or(Unreadable)?;
        let folder = self.full_path(app_folder(&config)).ok_or(Unreadable)?;
        let target = self.full_path(&app).ok_or(Unreadable)?;
        Ok(folder.join(target))
    }

    /// `~` and `~/x` in the account's home; anything else as it is.
    fn full_path(&self, path: &str) -> Option<PathBuf> {
        match path.strip_prefix('~') {
            None => Some(PathBuf::from(path)),
            Some(rest) if rest.is_empty() || rest.starts_with('/') => {
                Some(self.home.as_ref()?.join(rest.trim_start_matches('/')))
            }
            Some(_) => None,
        }
    }

    /// `brew` decides this from today's definition of each cask; the receipts
    /// say what it was at install.
    fn needed(&self) -> &HashSet<String> {
        self.needed.get_or_init(|| {
            let receipts = self.casks.iter().filter_map(|cask| {
                let receipt = read_json(&cask.folder.join(".metadata/INSTALL_RECEIPT.json"))?;
                let needs = receipt.get("runtime_dependencies")?.get("cask")?;
                Some(needs.as_array()?.clone())
            });
            let names = receipts.flatten().filter_map(|need| {
                let name = need.get("full_name")?.as_str()?;
                Some(name.rsplit('/').next()?.to_string())
            });
            names.collect()
        })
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

fn read_json(path: &Path) -> Option<Value> {
    if !fs::symlink_metadata(path).ok()?.is_file() {
        return None;
    }
    let mut text = String::new();
    let file = fs::File::open(path).ok()?;
    file.take(RECEIPT_LIMIT).read_to_string(&mut text).ok()?;
    serde_json::from_str(&text).ok()
}

/// The cask file `brew` saved when it installed the cask, which is what it
/// uninstalls by (`caskroom.rb`, `cask_installed_caskfile`): in the newest
/// folder of `.metadata/<version>/<timestamp>`. Only `<token>.json` is read:
/// `brew` would run a Ruby one as code, and `.internal.json` was a short-lived
/// format with its list elsewhere.
fn saved_cask_file(metadata: &Path, token: &str) -> Option<Value> {
    let newest = real_folders(metadata)?
        .into_iter()
        .flat_map(|(_, version)| real_folders(&version).unwrap_or_default())
        .max()?
        .1
        .join("Casks");
    read_json(&newest.join(format!("{token}.json")))
}

/// Where the cask was installed to: what the person asked for then, then what
/// their environment said, then Homebrew's default (`cask/config.rb`).
fn app_folder(config: &Value) -> &str {
    ["explicit", "env", "default"]
        .iter()
        .find_map(|layer| config.get(layer)?.get("appdir")?.as_str())
        .unwrap_or(DEFAULT_APPDIR)
}

/// Reads a list such as `[{"app": ["X.app", {"target": "Y.app"}]}]` and answers
/// the one app's target. A needed password is reported over anything else,
/// because it is what the person has to know. `more`: something else is known
/// to run.
fn removal_in(artifacts: &Value, mut more: bool) -> Result<String, RemovalRefusal> {
    use RemovalRefusal::{MoreThanTheApp, NeedsPassword, Unreadable};
    let artifacts = artifacts.as_array().ok_or(Unreadable)?;
    let mut binaries = Vec::new();
    let mut apps = Vec::new();
    for artifact in artifacts {
        for (key, value) in artifact.as_object().ok_or(Unreadable)? {
            match key.as_str() {
                "app" => apps.push(app_target(value).ok_or(Unreadable)?),
                "binary" => binaries.push(first_text(value).ok_or(Unreadable)?),
                // Run at install only; the ones for removal have other names.
                "zap" | "preflight" | "postflight" => {}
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
                // Where the entry before it landed; `brew` does not read it.
                "target" => {}
                key => more |= !LINK_ARTIFACTS.contains(&key),
            }
        }
    }
    let (app, bundle) = match (apps.pop(), apps.is_empty()) {
        (Some(app), true) => app,
        (Some(_), false) => return Err(MoreThanTheApp),
        (None, _) if more => return Err(MoreThanTheApp),
        (None, _) => return Err(Unreadable),
    };
    // A tool kept beside the app, not in it, goes with the Caskroom folder.
    let installed = Path::new(&app).file_name();
    let in_app = |source: &&str| {
        let mut parts = Path::new(source).components();
        parts.any(|part| part.as_os_str() == bundle || Some(part.as_os_str()) == installed)
    };
    if more || !binaries.iter().all(in_app) {
        return Err(MoreThanTheApp);
    }
    Ok(app)
}

fn needs_password(directives: &Map<String, Value>) -> bool {
    directives
        .keys()
        .any(|key| ROOT_DIRECTIVES.contains(&key.as_str()))
        || directives.values().any(super::elevation::says_sudo)
}

/// An `app` artifact's target as the cask names it (a name, or a path of its
/// own) and the bundle's name in the download.
fn app_target(value: &Value) -> Option<(String, std::ffi::OsString)> {
    let bundle = Path::new(first_text(value)?).file_name()?;
    let target = value.as_array()?.iter().find_map(|part| part.get("target"));
    let target = match target {
        Some(target) => target.as_str()?,
        None => bundle.to_str()?,
    };
    Some((target.to_string(), bundle.to_os_string()))
}

fn first_text(value: &Value) -> Option<&str> {
    value.as_array()?.first()?.as_str()
}

/// Why Homebrew still has a record of an app that went to the Trash.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ForgetError {
    /// Something is at the app's path (or it could not be checked), so `brew`
    /// was not run: it would delete it for good.
    AppPresent,
    /// `brew` would delete another app now, so it was not run.
    RecordChanged,
    /// It is not certain what `brew` would remove now, so it was not run: `brew
    /// info` failed, or a run that stopped halfway took the receipt with it.
    Unsure,
    Failed(CaskFailure),
}

/// `record`, refused unless `brew` itself says it would act on this cask and no
/// other. A renamed token leads `brew` to the cask with the new name, and a cask
/// that took over an old token makes it uninstall the old one as well. Refused
/// too when an installed cask needs it by today's definition, which is what
/// `brew` goes by; if `brew` cannot list those, the receipts have been read.
pub fn check_with_brew(brew: &Brew<'_>, mut record: CaskRecord) -> CaskRecord {
    if record.refusal.is_none() {
        record.refusal = match stands_alone(brew, &record) {
            None => Some(RemovalRefusal::Unreadable),
            Some(names) => needed_now(brew, &names).then_some(RemovalRefusal::NeededByAnother),
        };
    }
    record
}

/// The casks `brew info` answers with.
fn info(brew: &Brew<'_>, what: &str) -> Option<Vec<Value>> {
    let args = ["info", "--cask", "--json=v2", what];
    let outcome = brew.output(&args, INFO_TIMEOUT).ok()?;
    let answer: Value = serde_json::from_str(&outcome.stdout).ok()?;
    let casks = answer.get("casks")?.as_array()?.clone();
    outcome.success().then_some(casks)
}

/// Whether an installed cask depends on one with any of these names.
fn needed_now(brew: &Brew<'_>, names: &[String]) -> bool {
    let installed = info(brew, "--installed").unwrap_or_default();
    installed.iter().any(|cask| {
        let needs = cask.get("depends_on").and_then(|on| on.get("cask"));
        let needs = needs.and_then(Value::as_array).into_iter().flatten();
        needs.filter_map(Value::as_str).any(|need| {
            let token = need.rsplit('/').next().unwrap_or(need);
            names.iter().any(|name| name == token)
        })
    })
}

/// Every name of the cask, or `None` when `brew` would act on another one too or
/// could not say.
fn stands_alone(brew: &Brew<'_>, record: &CaskRecord) -> Option<Vec<String>> {
    let casks = info(brew, &record.token)?;
    let [cask] = casks.as_slice() else {
        return None;
    };
    if cask.get("token")?.as_str()? != record.token {
        return None;
    }
    let mut names = Vec::new();
    for old in cask
        .get("old_tokens")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
    {
        names.push(old.as_str()?.to_string());
    }
    let caskroom = record.prefix()?.join("Caskroom");
    // A migrated old token is a link to the new one's folder.
    let installed =
        |old: &String| fs::symlink_metadata(caskroom.join(old)).is_ok_and(|found| found.is_dir());
    if names.iter().any(installed) {
        return None;
    }
    names.push(record.token.clone());
    Some(names)
}

/// Runs `brew uninstall --cask --force <token>` for an app already in the
/// Trash, after every check of the review once more. Whether it worked is read
/// from the Caskroom, not from `brew`'s exit code: with `--force`, `brew` also
/// succeeds on a cask it does not find.
pub fn forget_cask(
    brew: &Brew<'_>,
    record: &CaskRecord,
    app: &Path,
    home: Option<&Path>,
) -> Result<(), ForgetError> {
    let failed = |failure| Err(ForgetError::Failed(failure));
    let prefix = record.prefix().ok_or(ForgetError::Unsure)?;
    if record.refusal.is_some() || !valid_token(&record.token) {
        return Err(ForgetError::Unsure);
    }
    if !is_gone(app) {
        return Err(ForgetError::AppPresent);
    }
    let folder = prefix.join("Caskroom").join(&record.token);
    if is_gone(&folder) {
        return Ok(());
    }
    // By token, not by link: a run that stopped halfway may have taken the link.
    let now = Caskrooms::read(&[prefix], home);
    let cask = now.casks.iter().find(|cask| cask.token == record.token);
    match cask.map(|cask| now.removal_of(cask)) {
        Some(Ok(target)) if target == app => {}
        Some(Ok(_)) => return Err(ForgetError::RecordChanged),
        _ => return Err(ForgetError::Unsure),
    }
    if stands_alone(brew, record).is_none() {
        return Err(ForgetError::Unsure);
    }
    if !is_gone(app) {
        return Err(ForgetError::AppPresent);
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
