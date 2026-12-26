//! Superseded toolchains (I3), Review. The app ticks the Rust ones ahead, never
//! the Node versions.
//!
//! `nvm-versions`: Node versions in `~/.nvm/versions/node` that neither the
//! `default` alias, `~/.nvm/current`, a `.nvmrc` or `.node-version` under the
//! dev roots names, nor a running process uses. A version takes the global
//! npm packages installed into it along. A name nvm would resolve that this
//! cannot (an LTS codename without its alias file) keeps every version.
//!
//! `rustup-toolchains`: toolchains pinned to a version
//! (`1.91.0-aarch64-apple-darwin`, `nightly-2025-01-01-…`) that neither
//! rustup's default or an override, a `rust-toolchain(.toml)` under the dev
//! roots, nor a running process (rust-analyzer, cargo) uses. Channel
//! toolchains (`stable`, `beta`, `nightly`) are never offered. Removed with
//! `rustup toolchain uninstall`, so rustup's own records stay consistent.
//!
//! The pin files are looked for in one walk of the dev roots that both
//! providers of a scan share ([`PinWalk`]), only when there is something to
//! judge. It starts beside the scan's first category
//! (`CleanProvider::head_start`), since it can take seconds. The check before
//! a removal walks again.

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use super::tool_command::{run_tool_command, DesktopTool};
use super::{home, root_as_item, CleanProvider, HeadStart};
use crate::clean::fs_safe::{is_dir_safe, list_children};
use crate::clean::open_files::{OpenFiles, ProcessOpenFiles, Running};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};
use crate::engine_error;
use crate::error::Result;
use crate::runner::CommandRunner;

pub(crate) const NVM_ID: &str = "nvm-versions";
const NVM_LABEL: &str = "Unused Node versions (nvm)";
pub(crate) const RUSTUP_ID: &str = "rustup-toolchains";
const RUSTUP_LABEL: &str = "Unused Rust toolchains";

const NVM_VERSIONS: &str = ".nvm/versions/node";
const NVM_ALIAS: &str = ".nvm/alias";
const NVM_CURRENT: &str = ".nvm/current";
const RUSTUP_TOOLCHAINS: &str = ".rustup/toolchains";
const RUSTUP_SETTINGS: &str = ".rustup/settings.toml";
const NODE_PINS: &[&str] = &[".nvmrc", ".node-version"];
const RUST_PINS: &[&str] = &["rust-toolchain", "rust-toolchain.toml"];
/// A crate's manifest, whose `rust-version` (its minimum Rust) also keeps
/// the toolchain of that version (owner, 2026-11-29).
const CARGO_MANIFEST: &str = "Cargo.toml";
/// Folders the pin walk never enters: dependencies, build output, git.
const SKIP: &[&str] = &[
    "node_modules",
    ".git",
    "target",
    "DerivedData",
    "Pods",
    ".build",
    ".venv",
    "venv",
    "__pycache__",
    ".next",
    ".turbo",
    "dist",
];
const MAX_DEPTH: usize = 10;

/// The pin files of the dev roots, walked once for both providers of one
/// scan.
pub struct PinWalk {
    roots: Vec<PathBuf>,
    found: Mutex<Option<Walked>>,
    /// The walk the checks before removals share, for `FRESH_FOR`.
    fresh: Mutex<Option<(Instant, Walked)>>,
}

/// A walk's pin files, or why it could not be told which there are.
type Walked = std::result::Result<Vec<PathBuf>, String>;

/// How long one walk answers for the checks right before removals, so a
/// run of several items walks the dev roots once.
const FRESH_FOR: Duration = Duration::from_secs(30);

impl PinWalk {
    pub fn new(roots: Vec<PathBuf>) -> Arc<Self> {
        Arc::new(Self {
            roots,
            found: Mutex::new(None),
            fresh: Mutex::new(None),
        })
    }

    /// Walks now for the providers of this scan, on a thread of its own. One
    /// that asks meanwhile waits for this walk instead of making another.
    fn head_start(self: &Arc<Self>) -> HeadStart {
        let walk = self.clone();
        Box::new(move |cancel| {
            // An error stays in the walk, for the provider that asks.
            let _ = walk.pins(&ScanContext::worker(cancel), &[], false);
        })
    }

    /// The pin files named one of `names`: from this scan's walk, or, when
    /// `fresh` (right before a removal), from a walk at most `FRESH_FOR`
    /// old. `Err` when a folder or pin file could not be read: a pin there
    /// cannot be ruled out.
    fn pins(&self, ctx: &ScanContext<'_>, names: &[&str], fresh: bool) -> Walked {
        let all: Vec<&str> = NODE_PINS
            .iter()
            .chain(RUST_PINS)
            .chain(&[CARGO_MANIFEST])
            .copied()
            .collect();
        let found = if fresh {
            let mut cached = self.fresh.lock().unwrap_or_else(|e| e.into_inner());
            match cached.as_ref() {
                Some((at, walked)) if at.elapsed() < FRESH_FOR => walked.clone(),
                _ => {
                    let walked = find_pins(ctx, &self.roots, &all);
                    *cached = Some((Instant::now(), walked.clone()));
                    walked
                }
            }
        } else {
            let mut cached = self.found.lock().unwrap_or_else(|e| e.into_inner());
            cached
                .get_or_insert_with(|| find_pins(ctx, &self.roots, &all))
                .clone()
        }?;
        Ok(found
            .into_iter()
            .filter(|p| {
                p.file_name()
                    .and_then(|n| n.to_str())
                    .is_some_and(|n| names.contains(&n))
            })
            .collect())
    }
}

/// One walk of `roots` for files named one of `names` (a link of that name
/// too: it is read, never removed), never entering a linked folder. A
/// folder that cannot be listed, other than a root that is gone, is an
/// `Err`.
fn find_pins(ctx: &ScanContext<'_>, roots: &[PathBuf], names: &[&str]) -> Walked {
    let mut found = Vec::new();
    let mut pending: Vec<(PathBuf, usize)> = roots.iter().map(|r| (r.clone(), 0)).collect();
    while let Some((dir, depth)) = pending.pop() {
        if ctx.is_cancelled() {
            return Err("the scan was cancelled".into());
        }
        let entries = match std::fs::read_dir(&dir) {
            Ok(entries) => entries,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => continue,
            Err(e) => {
                return Err(format!(
                    "{} could not be read for pin files ({e})",
                    dir.display()
                ))
            }
        };
        for entry in entries {
            let entry = entry
                .map_err(|e| format!("{} could not be read for pin files ({e})", dir.display()))?;
            let kind = entry.file_type().map_err(|e| {
                format!(
                    "{} could not be read for pin files ({e})",
                    entry.path().display()
                )
            })?;
            let name = entry.file_name();
            let name = name.to_string_lossy();
            if (kind.is_file() || kind.is_symlink()) && names.contains(&name.as_ref()) {
                found.push(entry.path());
            } else if kind.is_dir() && depth < MAX_DEPTH && !SKIP.contains(&name.as_ref()) {
                pending.push((entry.path(), depth + 1));
            }
        }
    }
    Ok(found)
}

/// What each pin file names. One that exists but cannot be read is an
/// `Err`; a link to nothing names nothing.
fn read_pins(
    paths: &[PathBuf],
    parse: fn(&str) -> Option<String>,
) -> std::result::Result<Vec<String>, String> {
    let mut out = Vec::new();
    for path in paths {
        match std::fs::read_to_string(path) {
            Ok(text) => out.extend(parse(&text)),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
            Err(e) => return Err(format!("{} could not be read ({e})", path.display())),
        }
    }
    Ok(out)
}

/// The first quoted string (`"…"` or `'…'`) in `text`.
fn first_quoted(text: &str) -> Option<&str> {
    let start = text.find(['"', '\''])?;
    let quote = text[start..].chars().next()?;
    let rest = &text[start + 1..];
    rest.find(quote).map(|end| &rest[..end])
}

/// The last quoted string in `text`.
fn last_quoted(text: &str) -> Option<&str> {
    let end = text.rfind(['"', '\''])?;
    let quote = text[end..].chars().next()?;
    let start = text[..end].rfind(quote)?;
    Some(&text[start + 1..end])
}

fn first_line(text: &str) -> Option<String> {
    text.lines()
        .map(|l| l.split('#').next().unwrap_or("").trim())
        .find(|l| !l.is_empty())
        .map(str::to_string)
}

/// A `rust-toolchain` is the channel alone or TOML with `channel = "…"`,
/// a comment after it allowed.
fn rust_channel(text: &str) -> Option<String> {
    if !text.contains('[') && !text.contains('=') {
        return first_line(text);
    }
    text.lines().find_map(|line| {
        let (key, value) = line.split_once('=')?;
        (key.trim() == "channel")
            .then(|| first_quoted(value).map(str::to_string))
            .flatten()
    })
}

/// `v22.16.0` as `[22, 16, 0]`.
fn node_version(name: &str) -> Option<Vec<u64>> {
    let digits = name.strip_prefix('v').unwrap_or(name);
    digits
        .split('.')
        .map(|n| n.parse().ok())
        .collect::<Option<Vec<u64>>>()
        .filter(|v| !v.is_empty())
}

/// How nvm resolves `spec` among `installed`: the newest version that
/// starts with the numbers given (`22` → the newest 22.x), `node`/`stable`
/// the newest of all, an alias by its file under `~/.nvm/alias`. `Ok(None)`
/// when it names nothing installed or no version (`system`); `Err` when it
/// cannot be told.
fn resolve_node(
    home: &Path,
    spec: &str,
    installed: &[(PathBuf, Vec<u64>)],
) -> std::result::Result<Option<PathBuf>, String> {
    let mut spec = spec.trim().to_string();
    for _ in 0..8 {
        if matches!(spec.as_str(), "system" | "iojs" | "none") {
            return Ok(None);
        }
        if matches!(spec.as_str(), "node" | "stable") {
            return Ok(newest(installed, &[]));
        }
        if let Some(want) = node_version(&spec) {
            return Ok(newest(installed, &want));
        }
        // An alias, which nvm keeps as a file naming another spec.
        let plain = spec.split('/').all(|part| {
            !part.is_empty()
                && part != ".."
                && part != "."
                && part
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'*' || b == b'_')
        });
        let file = home.join(NVM_ALIAS).join(&spec);
        match (plain, std::fs::read_to_string(&file)) {
            (true, Ok(text)) => {
                spec = first_line(&text).ok_or_else(|| format!("nvm alias {spec} is empty"))?
            }
            _ => return Err(format!("nvm version {spec} could not be resolved")),
        }
    }
    Err(format!("nvm alias {spec} loops"))
}

/// The newest of `installed` whose version starts with `prefix`.
fn newest(installed: &[(PathBuf, Vec<u64>)], prefix: &[u64]) -> Option<PathBuf> {
    installed
        .iter()
        .filter(|(_, v)| v.starts_with(prefix))
        .max_by(|a, b| a.1.cmp(&b.1))
        .map(|(p, _)| p.clone())
}

/// `Err` with why `path` must stay because a process may run from it.
/// Also when a process only holds a file in it (D4): a tool's removal is
/// not asked by the executor's own open-file check.
fn not_running(open_files: &dyn OpenFiles, path: &Path) -> std::result::Result<(), String> {
    match super::running_from_either(open_files, path) {
        Running::Nobody => {}
        Running::By(process) => return Err(format!("a running process uses it ({process})")),
        Running::CannotTell(why) => return Err(format!("cannot tell whether it runs ({why})")),
    }
    let real = std::fs::canonicalize(path).ok();
    let holder = open_files
        .holder_inside(path)
        .or_else(|| real.and_then(|r| open_files.holder_inside(&r)));
    match holder {
        Some(process) => Err(format!("a running process holds a file in it ({process})")),
        None => Ok(()),
    }
}

/// Pin files in the home folder itself, which nvm and rustup also read
/// from every folder below it.
fn home_pins(home: &Path, names: &[&str]) -> Vec<PathBuf> {
    names.iter().map(|name| home.join(name)).collect()
}

/// Config files that may run a Node version by its full path: MCP servers
/// of Claude Desktop, Cursor and Codex, and the user's launch agents.
const NODE_PATH_CONFIGS: &[&str] = &[
    "Library/Application Support/Claude/claude_desktop_config.json",
    ".cursor/mcp.json",
    ".codex/config.toml",
];
const LAUNCH_AGENTS: &str = "Library/LaunchAgents";

/// The installed versions a config names by path (`.nvm/versions/node/v22.16.0/bin/npx`).
/// A config that exists but cannot be read is an `Err`.
fn named_by_configs(
    home: &Path,
    installed: &[(PathBuf, Vec<u64>)],
) -> std::result::Result<Vec<PathBuf>, String> {
    let mut files: Vec<PathBuf> = NODE_PATH_CONFIGS.iter().map(|rel| home.join(rel)).collect();
    match std::fs::read_dir(home.join(LAUNCH_AGENTS)) {
        Ok(entries) => files.extend(entries.flatten().map(|e| e.path())),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
        Err(e) => return Err(format!("launch agents could not be read ({e})")),
    }
    let mut named = Vec::new();
    for file in files {
        if !std::fs::symlink_metadata(&file).is_ok_and(|m| m.is_file()) {
            continue;
        }
        let bytes = std::fs::read(&file)
            .map_err(|e| format!("{} could not be read ({e})", file.display()))?;
        let text = String::from_utf8_lossy(&bytes);
        named.extend(
            installed
                .iter()
                .filter(|(path, _)| {
                    let name = path
                        .file_name()
                        .and_then(|n| n.to_str())
                        .unwrap_or_default();
                    text.contains(&format!("{NVM_VERSIONS}/{name}/"))
                })
                .map(|(path, _)| path.clone()),
        );
    }
    Ok(named)
}

// ---------- nvm ----------

/// The installed versions with their numbers, and the kept ones.
type NvmBeforePins = std::result::Result<Option<(Vec<(PathBuf, Vec<u64>)>, Vec<PathBuf>)>, String>;

pub struct NvmVersions {
    open_files: Arc<dyn OpenFiles + Send + Sync>,
    pins: Arc<PinWalk>,
}

impl NvmVersions {
    pub fn new(pins: Arc<PinWalk>) -> Self {
        Self::with(Arc::new(ProcessOpenFiles::new()), pins)
    }

    pub fn with(open_files: Arc<dyn OpenFiles + Send + Sync>, pins: Arc<PinWalk>) -> Self {
        Self { open_files, pins }
    }

    /// Every installed version and the ones to keep whatever the projects pin;
    /// `None` when there are too few to judge, `Err` when what is in use
    /// cannot be told.
    fn before_pins(&self, ctx: &ScanContext<'_>, home: &Path) -> NvmBeforePins {
        let installed: Vec<(PathBuf, Vec<u64>)> = list_children(&home.join(NVM_VERSIONS), ctx)
            .into_iter()
            .filter(|p| is_dir_safe(p))
            .filter_map(|p| {
                let v = node_version(p.file_name()?.to_str()?)?;
                Some((p, v))
            })
            .collect();
        if installed.len() < 2 {
            return Ok(None);
        }
        let default = std::fs::read_to_string(home.join(NVM_ALIAS).join("default"))
            .map_err(|e| format!("nvm's default alias could not be read ({e})"))?;
        let default = first_line(&default).ok_or("nvm's default alias is empty")?;
        let mut kept: Vec<PathBuf> = resolve_node(home, &default, &installed)?
            .into_iter()
            .collect();
        if let Ok(current) = std::fs::canonicalize(home.join(NVM_CURRENT)) {
            kept.extend(
                installed
                    .iter()
                    .filter(|(p, _)| {
                        current.starts_with(p)
                            || std::fs::canonicalize(p).is_ok_and(|real| current.starts_with(real))
                    })
                    .map(|(p, _)| p.clone()),
            );
        }
        kept.extend(named_by_configs(home, &installed)?);
        Ok(Some((installed, kept)))
    }

    /// The versions that may go, a running one included; `Err` when what
    /// is in use cannot be told.
    fn unused(
        &self,
        ctx: &ScanContext<'_>,
        home: &Path,
        fresh: bool,
    ) -> std::result::Result<Vec<PathBuf>, String> {
        let Some((installed, mut kept)) = self.before_pins(ctx, home)? else {
            return Ok(Vec::new());
        };
        let mut files = self.pins.pins(ctx, NODE_PINS, fresh)?;
        files.extend(home_pins(home, NODE_PINS));
        let pins = read_pins(&files, first_line)?;
        for pin in pins {
            kept.extend(resolve_node(home, &pin, &installed)?);
        }
        Ok(installed
            .into_iter()
            .map(|(p, _)| p)
            .filter(|p| !kept.contains(p))
            .collect())
    }
}

impl CleanProvider for NvmVersions {
    fn id(&self) -> &'static str {
        NVM_ID
    }
    fn label(&self) -> &'static str {
        NVM_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Node versions nvm keeps that no default, .nvmrc or .node-version in your projects names, with the npm packages installed in them; nvm install brings one back".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        home().is_some_and(|h| is_dir_safe(&h.join(NVM_VERSIONS)))
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let Some(home) = home() else {
            return Ok(Vec::new());
        };
        Ok(self.discover_in(ctx, &home))
    }
    fn head_start(&self, _ctx: &ScanContext<'_>) -> Option<HeadStart> {
        self.head_start_in(&home()?)
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        super::execute_per_item(items, action, NVM_ID)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        self.check_in(&home, path)
    }
}

impl NvmVersions {
    /// The pin walk, when there are versions to judge by it.
    fn head_start_in(&self, home: &Path) -> Option<HeadStart> {
        let judged = self.before_pins(&ScanContext::worker(None), home);
        matches!(judged, Ok(Some(_))).then(|| self.pins.head_start())
    }

    fn discover_in(&self, ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
        let unused = match self.unused(ctx, home, false) {
            Ok(unused) => unused,
            Err(why) => {
                ctx.note_refused(&home.join(NVM_VERSIONS), why);
                return Vec::new();
            }
        };
        let mut items = Vec::new();
        for version in unused {
            if let Err(why) = not_running(self.open_files.as_ref(), &version) {
                ctx.note_refused(&version, why);
                continue;
            }
            items.extend(root_as_item(
                ctx,
                &version,
                NVM_ID,
                NVM_LABEL,
                RiskLevel::Review,
            ));
        }
        items
    }

    fn check_in(&self, home: &Path, path: &Path) -> std::result::Result<(), String> {
        let unused = self.unused(&ScanContext::unchecked(), home, true)?;
        if !unused.iter().any(|p| p == path) {
            return Err("a default, a pin or nvm itself names this version now".into());
        }
        not_running(self.open_files.as_ref(), path)
    }
}

// ---------- rustup ----------

/// The toolchains pinned to a version, and the channels to keep.
type RustupBeforePins = std::result::Result<Option<(Vec<PathBuf>, Vec<String>)>, String>;

const RUSTUP_UNINSTALL: &[&str] = &["toolchain", "uninstall"];

pub struct RustupToolchains {
    runner: Arc<dyn CommandRunner>,
    open_files: Arc<dyn OpenFiles + Send + Sync>,
    pins: Arc<PinWalk>,
    /// `RUSTUP_HOME` as this process found it.
    rustup_home: Option<PathBuf>,
}

impl RustupToolchains {
    pub fn with_runner(runner: Arc<dyn CommandRunner>, pins: Arc<PinWalk>) -> Self {
        Self {
            rustup_home: std::env::var_os("RUSTUP_HOME").map(PathBuf::from),
            ..Self::with(runner, Arc::new(ProcessOpenFiles::new()), pins)
        }
    }

    pub fn with(
        runner: Arc<dyn CommandRunner>,
        open_files: Arc<dyn OpenFiles + Send + Sync>,
        pins: Arc<PinWalk>,
    ) -> Self {
        Self {
            runner,
            open_files,
            pins,
            rustup_home: None,
        }
    }

    /// rustup by absolute path (`~/.cargo/bin`, where rustup installs
    /// itself), else on `PATH`.
    fn rustup(&self) -> Option<String> {
        let own = home().map(|h| h.join(".cargo/bin/rustup").to_string_lossy().into_owned());
        own.into_iter()
            .chain(["rustup".to_string()])
            .find(|bin| self.runner.which(bin))
    }

    /// The toolchains pinned to a version and the channels rustup's settings
    /// name; `None` when none is pinned, `Err` when the settings cannot be read.
    fn before_pins(&self, ctx: &ScanContext<'_>, home: &Path) -> RustupBeforePins {
        rustup_home_in(home, self.rustup_home.as_deref())?;
        let pinned: Vec<PathBuf> = list_children(&home.join(RUSTUP_TOOLCHAINS), ctx)
            .into_iter()
            .filter(|p| {
                is_dir_safe(p)
                    && p.file_name()
                        .and_then(|n| n.to_str())
                        .is_some_and(is_version_toolchain)
            })
            .collect();
        if pinned.is_empty() {
            return Ok(None);
        }
        let named = match std::fs::read_to_string(home.join(RUSTUP_SETTINGS)) {
            Ok(text) => settings_toolchains(&text),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Vec::new(),
            Err(e) => return Err(format!("rustup's settings could not be read ({e})")),
        };
        Ok(Some((pinned, named)))
    }

    /// Toolchains pinned to a version that nothing names, a running one
    /// included; `Err` when rustup's settings cannot be read.
    fn unused(
        &self,
        ctx: &ScanContext<'_>,
        home: &Path,
        fresh: bool,
    ) -> std::result::Result<Vec<PathBuf>, String> {
        let Some((pinned, mut named)) = self.before_pins(ctx, home)? else {
            return Ok(Vec::new());
        };
        let mut files = self.pins.pins(ctx, RUST_PINS, fresh)?;
        files.extend(home_pins(home, RUST_PINS));
        named.extend(read_pins(&files, rust_channel)?);
        let manifests = self.pins.pins(ctx, &[CARGO_MANIFEST], fresh)?;
        let minimums = read_pins(&manifests, rust_version)?;
        Ok(pinned
            .into_iter()
            .filter(|p| {
                let name = p.file_name().and_then(|n| n.to_str()).unwrap_or_default();
                !named.iter().any(|channel| names_toolchain(channel, name))
                    && !minimums.iter().any(|min| same_version(min, name))
            })
            .collect())
    }

    fn discover_in(&self, ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
        let unused = match self.unused(ctx, home, false) {
            Ok(unused) => unused,
            Err(why) => {
                ctx.note_refused(&home.join(RUSTUP_TOOLCHAINS), why);
                return Vec::new();
            }
        };
        let mut items = Vec::new();
        for toolchain in unused {
            if let Err(why) = not_running(self.open_files.as_ref(), &toolchain) {
                ctx.note_refused(&toolchain, why);
                continue;
            }
            items.extend(root_as_item(
                ctx,
                &toolchain,
                RUSTUP_ID,
                RUSTUP_LABEL,
                RiskLevel::Review,
            ));
        }
        items
    }

    /// The pin walk, when there are toolchains to judge by it.
    fn head_start_in(&self, home: &Path) -> Option<HeadStart> {
        let judged = self.before_pins(&ScanContext::worker(None), home);
        matches!(judged, Ok(Some(_))).then(|| self.pins.head_start())
    }

    fn check_in(&self, home: &Path, path: &Path) -> std::result::Result<(), String> {
        let unused = self.unused(&ScanContext::unchecked(), home, true)?;
        if !unused.iter().any(|p| p == path) {
            return Err("rustup or a project names this toolchain now".into());
        }
        not_running(self.open_files.as_ref(), path)
    }

    fn uninstall(&self, item: &CleanItem) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        rustup_home_in(&home, self.rustup_home.as_deref())?;
        let bin = self.rustup().ok_or("rustup was not found")?;
        let name = toolchain_name(&item.path)?;
        let mut args = RUSTUP_UNINSTALL.to_vec();
        args.push(name);
        run_tool_command(self.runner.as_ref(), &bin, &args)
    }
}

/// `Err` when `RUSTUP_HOME` names another rustup than `~/.rustup`: rustup
/// would uninstall that one's toolchain, not the folder this measured.
fn rustup_home_in(home: &Path, env: Option<&Path>) -> std::result::Result<(), String> {
    let own = home.join(".rustup");
    match env {
        Some(set) if set != own => Err(format!(
            "RUSTUP_HOME is {}, not {}",
            set.display(),
            own.display()
        )),
        _ => Ok(()),
    }
}

/// The toolchain name of a folder of `~/.rustup/toolchains`.
fn toolchain_name(path: &Path) -> std::result::Result<&str, String> {
    path.file_name()
        .and_then(|n| n.to_str())
        .filter(|n| is_version_toolchain(n))
        .ok_or_else(|| "not a rustup toolchain".to_string())
}

/// `1.91.0-…`, `1.91-…` or a dated `nightly-2025-01-01-…` / `beta-…`.
fn is_version_toolchain(name: &str) -> bool {
    let numbered = name.split_once('-').is_some_and(|(v, _)| {
        v.split('.').count() >= 2
            && v.split('.')
                .all(|n| !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit()))
    });
    let dated = ["nightly-", "beta-"].iter().any(|channel| {
        name.strip_prefix(channel).is_some_and(|rest| {
            let date: Vec<&str> = rest.splitn(4, '-').take(3).collect();
            date.len() == 3
                && [4, 2, 2].iter().zip(&date).all(|(len, part)| {
                    part.len() == *len && part.bytes().all(|b| b.is_ascii_digit())
                })
        })
    });
    numbered || dated
}

/// The `rust-version` of a manifest's `[package]` or `[workspace.package]`
/// (`1.91`); `None` for one that inherits it (`rust-version.workspace`)
/// or has none.
fn rust_version(text: &str) -> Option<String> {
    let mut section = "";
    for line in text.lines().map(str::trim) {
        if line.starts_with('[') {
            section = line;
            continue;
        }
        if !matches!(section, "[package]" | "[workspace.package]") {
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        if key.trim() == "rust-version" {
            return first_quoted(value).map(str::to_string);
        }
    }
    None
}

/// Whether a minimum Rust version (`1.91`) and toolchain `name`
/// (`1.91.0-aarch64-apple-darwin`) are one version: either's numbers
/// start the other's.
fn same_version(minimum: &str, name: &str) -> bool {
    let numbers = |text: &str| -> Vec<u64> {
        text.chars()
            .take_while(|c| c.is_ascii_digit() || *c == '.')
            .collect::<String>()
            .split('.')
            .filter_map(|n| n.parse().ok())
            .collect()
    };
    let (min, have) = (numbers(minimum), numbers(name));
    !min.is_empty() && !have.is_empty() && (have.starts_with(&min) || min.starts_with(&have))
}

/// Whether a channel a pin or rustup names is toolchain `name`.
fn names_toolchain(channel: &str, name: &str) -> bool {
    !channel.is_empty()
        && (name == channel
            || name
                .strip_prefix(channel)
                .is_some_and(|rest| rest.starts_with('-')))
}

/// `default_toolchain` and every override value of rustup's settings.
fn settings_toolchains(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut in_overrides = false;
    for line in text.lines().map(str::trim) {
        if line.starts_with('[') {
            in_overrides = line == "[overrides]";
            continue;
        }
        // An override's key is a quoted path, which may hold `=`; its
        // value is the line's last quoted string.
        let value = if in_overrides {
            last_quoted(line)
        } else {
            line.split_once('=')
                .filter(|(key, _)| key.trim() == "default_toolchain")
                .and_then(|(_, value)| first_quoted(value))
        };
        out.extend(value.map(str::to_string));
    }
    out
}

impl CleanProvider for RustupToolchains {
    fn id(&self) -> &'static str {
        RUSTUP_ID
    }
    fn label(&self) -> &'static str {
        RUSTUP_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Rust toolchains pinned to a version that neither rustup's default nor a rust-toolchain file in your projects names; rustup installs one again when a project asks for it".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn available(&self) -> bool {
        home().is_some_and(|h| is_dir_safe(&h.join(RUSTUP_TOOLCHAINS)))
    }
    fn required_tool(&self) -> Option<&'static str> {
        Some("rustup")
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let Some(home) = home() else {
            return Ok(Vec::new());
        };
        Ok(self.discover_in(ctx, &home))
    }
    fn head_start(&self, _ctx: &ScanContext<'_>) -> Option<HeadStart> {
        self.head_start_in(&home()?)
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        if matches!(action, ExecAction::EmptyTrash) {
            return Err(engine_error!(
                "{RUSTUP_ID} provider does not accept EmptyTrash"
            ));
        }
        let mut report = ExecReport::default();
        for item in items {
            match self.uninstall(item) {
                Ok(()) => report.removed_paths.push(item.path.clone()),
                Err(e) => report.failed.push((item.path.clone(), e)),
            }
        }
        Ok(report)
    }
    /// Never without rustup: the toolchains stay report only.
    fn desktop_tool(&self) -> Option<DesktopTool> {
        self.rustup().map(|_| DesktopTool::Remove { sure: true })
    }
    fn run_desktop_tool(&self, item: &CleanItem) -> std::result::Result<(), String> {
        self.uninstall(item)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        self.check_in(&home, path)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::open_files::HeldPaths;
    use crate::runner::test_support::MockRunner;
    use std::fs;

    fn write(path: &Path, text: &str) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, text).unwrap();
    }

    fn node(home: &Path, versions: &[&str], default: &str) {
        for v in versions {
            write(&home.join(NVM_VERSIONS).join(v).join("bin/node"), "bin");
        }
        write(
            &home.join(NVM_ALIAS).join("default"),
            &format!("{default}\n"),
        );
    }

    fn names(items: &[CleanItem]) -> Vec<String> {
        let mut n: Vec<String> = items
            .iter()
            .map(|i| i.path.file_name().unwrap().to_string_lossy().into_owned())
            .collect();
        n.sort();
        n
    }

    fn nvm(home: &Path, held: HeldPaths) -> NvmVersions {
        NvmVersions::with(Arc::new(held), PinWalk::new(vec![home.join("Code")]))
    }

    /// The walk made ahead answers `discover`: a pin written after it is not
    /// seen by this scan, and the check before a removal still sees it.
    #[test]
    fn a_head_start_walks_once_for_the_scan_and_never_for_a_removal() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        node(h, &["v20.20.2", "v22.16.0", "v24.22.3"], "24.22.3");
        write(&h.join("Code/world/.nvmrc"), "22\n");
        let p = nvm(h, HeldPaths::default());
        p.head_start_in(h).expect("versions to judge")(None);
        write(&h.join("Code/late/.nvmrc"), "20\n");
        assert_eq!(
            names(&p.discover_in(&ScanContext::unchecked(), h)),
            ["v20.20.2"]
        );
        let late = h.join(NVM_VERSIONS).join("v20.20.2");
        assert!(p.check_in(h, &late).is_err(), "a removal walks again");
    }

    #[test]
    fn nothing_to_judge_or_no_default_starts_no_walk() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        node(h, &["v22.16.0"], "22.16.0");
        assert!(nvm(h, HeldPaths::default()).head_start_in(h).is_none());
        node(h, &["v24.22.3"], "24.22.3");
        assert!(nvm(h, HeldPaths::default()).head_start_in(h).is_some());
        std::fs::remove_file(h.join(NVM_ALIAS).join("default")).unwrap();
        assert!(nvm(h, HeldPaths::default()).head_start_in(h).is_none());
    }

    const NODES: &[&str] = &["v20.20.2", "v22.16.0", "v24.16.0", "v24.22.3"];

    /// As on the owner's Mac on 2026-11-29.
    #[test]
    fn the_default_and_every_pinned_version_stay() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        node(h, NODES, "24.22.3");
        write(&h.join("Code/world/.nvmrc"), "22\n");
        write(&h.join("Code/pool/.node-version"), "24.19.0\n");
        write(&h.join("Code/app/node_modules/x/.nvmrc"), "20\n");
        let ctx = ScanContext::unchecked();
        let items = nvm(h, HeldPaths::default()).discover_in(&ctx, h);
        assert_eq!(
            names(&items),
            ["v20.20.2", "v24.16.0"],
            "node_modules is not a project"
        );
        let p = nvm(h, HeldPaths::default());
        assert_eq!(
            p.check_in(h, &h.join(NVM_VERSIONS).join("v20.20.2")),
            Ok(())
        );
        assert!(p
            .check_in(h, &h.join(NVM_VERSIONS).join("v22.16.0"))
            .is_err());
        // A version a process runs is kept.
        let held = HeldPaths::default().with_executables([(
            h.join(NVM_VERSIONS).join("v20.20.2/bin/node"),
            "node".into(),
        )]);
        assert_eq!(
            names(&nvm(h, held).discover_in(&ScanContext::unchecked(), h)),
            ["v24.16.0"]
        );
    }

    #[test]
    fn aliases_resolve_through_nvms_files_and_an_unknown_one_keeps_all() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        node(h, NODES, "lts/*");
        write(&h.join(NVM_ALIAS).join("lts/*"), "lts/jod\n");
        write(&h.join(NVM_ALIAS).join("lts/jod"), "v22.16.0\n");
        let items = nvm(h, HeldPaths::default()).discover_in(&ScanContext::unchecked(), h);
        assert_eq!(names(&items), ["v20.20.2", "v24.16.0", "v24.22.3"]);
        write(&h.join("Code/old/.nvmrc"), "lts/hydrogen\n");
        let ctx = ScanContext::unchecked();
        assert!(nvm(h, HeldPaths::default()).discover_in(&ctx, h).is_empty());
        assert!(ctx.take_findings().refused[&h.join(NVM_VERSIONS)].contains("lts/hydrogen"));
        assert_eq!(
            resolve_node(h, "../../etc/passwd", &[]),
            Err("nvm version ../../etc/passwd could not be resolved".into())
        );
        assert_eq!(resolve_node(h, "system", &[]), Ok(None));
    }

    #[test]
    fn one_version_or_no_default_offers_nothing() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        node(h, &["v24.22.3"], "24");
        assert!(nvm(h, HeldPaths::default())
            .discover_in(&ScanContext::unchecked(), h)
            .is_empty());
        node(h, NODES, "24");
        fs::remove_file(h.join(NVM_ALIAS).join("default")).unwrap();
        assert!(nvm(h, HeldPaths::default())
            .discover_in(&ScanContext::unchecked(), h)
            .is_empty());
    }

    fn rustup(h: &Path, toolchains: &[&str], settings: &str, held: HeldPaths) -> RustupToolchains {
        for t in toolchains {
            write(&h.join(RUSTUP_TOOLCHAINS).join(t).join("bin/rustc"), "bin");
        }
        write(&h.join(RUSTUP_SETTINGS), settings);
        RustupToolchains::with(
            Arc::new(MockRunner::new()),
            Arc::new(held),
            PinWalk::new(vec![h.join("Code")]),
        )
    }

    const SETTINGS: &str = "version = \"12\"\ndefault_toolchain = \"stable-aarch64-apple-darwin\"\nprofile = \"default\"\n\n[overrides]\n\"/Users/me/Code/legacy\" = \"1.70.0-aarch64-apple-darwin\"\n";
    const TOOLCHAINS: &[&str] = &[
        "1.91.0-aarch64-apple-darwin",
        "1.99.0-aarch64-apple-darwin",
        "1.70.0-aarch64-apple-darwin",
        "1.85-aarch64-apple-darwin",
        "nightly-2025-01-01-aarch64-apple-darwin",
        "stable-aarch64-apple-darwin",
        "nightly-aarch64-apple-darwin",
    ];

    #[test]
    fn only_version_pinned_toolchains_nothing_names_are_offered() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        write(&h.join("Code/a/rust-toolchain"), "1.99.0\n");
        write(
            &h.join("Code/b/rust-toolchain.toml"),
            "[toolchain]\nchannel = \"nightly-2025-01-01\"\ncomponents = [\"rustfmt\"]\n",
        );
        write(&h.join("Code/c/rust-toolchain"), "1.100.0\n");
        let p = rustup(h, TOOLCHAINS, SETTINGS, HeldPaths::default());
        let items = p.discover_in(&ScanContext::unchecked(), h);
        assert_eq!(
            names(&items),
            ["1.85-aarch64-apple-darwin", "1.91.0-aarch64-apple-darwin"]
        );
        let one = h
            .join(RUSTUP_TOOLCHAINS)
            .join("1.91.0-aarch64-apple-darwin");
        assert_eq!(p.check_in(h, &one), Ok(()));
        assert!(p
            .check_in(
                h,
                &h.join(RUSTUP_TOOLCHAINS)
                    .join("stable-aarch64-apple-darwin")
            )
            .is_err());
        // rust-analyzer running from a toolchain keeps it.
        let held = HeldPaths::default()
            .with_executables([(one.join("bin/rust-analyzer"), "rust-analyzer".into())]);
        let p = rustup(h, &[], SETTINGS, held);
        assert_eq!(
            names(&p.discover_in(&ScanContext::unchecked(), h)),
            ["1.85-aarch64-apple-darwin"]
        );
    }

    #[test]
    fn rustup_uninstalls_by_name_and_is_report_only_without_rustup() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let none = rustup(h, TOOLCHAINS, SETTINGS, HeldPaths::default());
        assert_eq!(none.desktop_tool(), None);
        let runner = MockRunner::new().with_which("rustup").with_exit(
            "rustup",
            &["toolchain", "uninstall", "1.91.0-aarch64-apple-darwin"],
            0,
            "",
        );
        let p = RustupToolchains::with(
            Arc::new(runner),
            Arc::new(HeldPaths::default()),
            PinWalk::new(vec![]),
        );
        assert_eq!(p.desktop_tool(), Some(DesktopTool::Remove { sure: true }));
        let item = CleanItem {
            category_id: RUSTUP_ID.into(),
            category_label: RUSTUP_LABEL.into(),
            path: h
                .join(RUSTUP_TOOLCHAINS)
                .join("1.91.0-aarch64-apple-darwin"),
            size: 1,
            risk: RiskLevel::Review,
            evidence: Vec::new(),
        };
        assert_eq!(p.run_desktop_tool(&item), Ok(()));
        let stable = CleanItem {
            path: h
                .join(RUSTUP_TOOLCHAINS)
                .join("stable-aarch64-apple-darwin"),
            ..item
        };
        assert!(
            p.run_desktop_tool(&stable).is_err(),
            "a channel toolchain is never uninstalled"
        );
    }

    #[test]
    fn a_folder_or_pin_that_cannot_be_read_keeps_everything() {
        use std::os::unix::fs::PermissionsExt;
        if unsafe { libc::geteuid() } == 0 {
            return;
        }
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        node(h, NODES, "24.22.3");
        let locked = h.join("Code/secret");
        write(&locked.join(".nvmrc"), "20\n");
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o000)).unwrap();
        let ctx = ScanContext::unchecked();
        let items = nvm(h, HeldPaths::default()).discover_in(&ctx, h);
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o755)).unwrap();
        assert!(items.is_empty(), "{items:?}");
        assert!(ctx.take_findings().refused[&h.join(NVM_VERSIONS)].contains("could not be read"));
    }

    #[test]
    fn home_pins_mcp_configs_and_launch_agents_keep_their_versions() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        node(h, NODES, "24.22.3");
        write(&h.join(".nvmrc"), "20\n");
        write(
            &h.join("Library/Application Support/Claude/claude_desktop_config.json"),
            &format!(
                r#"{{"mcpServers":{{"x":{{"command":"{}/.nvm/versions/node/v22.16.0/bin/npx"}}}}}}"#,
                h.display()
            ),
        );
        write(
            &h.join("Library/LaunchAgents/com.me.job.plist"),
            "<string>/Users/me/.nvm/versions/node/v24.16.0/bin/node</string>",
        );
        let items = nvm(h, HeldPaths::default()).discover_in(&ScanContext::unchecked(), h);
        assert!(items.is_empty(), "{items:?}");
    }

    #[test]
    fn a_held_file_keeps_a_toolchain_and_rustup_home_must_be_ours() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let one = h
            .join(RUSTUP_TOOLCHAINS)
            .join("1.91.0-aarch64-apple-darwin");
        let held = HeldPaths::new([(
            one.join("lib/librustc_driver.dylib"),
            "rust-analyzer".to_string(),
        )]);
        let p = rustup(h, &["1.91.0-aarch64-apple-darwin"], SETTINGS, held);
        let ctx = ScanContext::unchecked();
        assert!(p.discover_in(&ctx, h).is_empty());
        assert!(ctx.take_findings().refused[&one].contains("holds a file"));
        assert_eq!(rustup_home_in(h, None), Ok(()));
        assert_eq!(rustup_home_in(h, Some(&h.join(".rustup"))), Ok(()));
        assert!(rustup_home_in(h, Some(Path::new("/opt/rustup"))).is_err());
    }

    /// Owner, 2026-11-29: a crate's minimum Rust keeps its toolchain, as
    /// on the owner's Mac (tinysift-core's `rust-version = "1.91"`).
    #[test]
    fn a_manifests_rust_version_keeps_its_toolchain() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        write(
            &h.join("Code/core/Cargo.toml"),
            "[workspace]\nmembers = [\"crates/*\"]\n\n[workspace.package]\nrust-version = \"1.91\" # MSRV\n",
        );
        write(
            &h.join("Code/core/crates/a/Cargo.toml"),
            "[package]\nname = \"a\"\nrust-version.workspace = true\n",
        );
        write(&h.join("Code/lib/Cargo.toml"), "[package]\nname = \"lib\"\nrust-version = \"1.70.0\"\n[dependencies]\nx = { version = \"1\" }\n");
        write(
            &h.join("Code/other/Cargo.toml"),
            "[dependencies.y]\nrust-version = \"1.85\"\n",
        );
        let toolchains = [
            "1.91.0-aarch64-apple-darwin",
            "1.99.0-aarch64-apple-darwin",
            "1.70.0-aarch64-apple-darwin",
            "1.85-aarch64-apple-darwin",
        ];
        let settings = "default_toolchain = \"stable-aarch64-apple-darwin\"\n";
        let p = rustup(h, &toolchains, settings, HeldPaths::default());
        let items = p.discover_in(&ScanContext::unchecked(), h);
        assert_eq!(
            names(&items),
            ["1.85-aarch64-apple-darwin", "1.99.0-aarch64-apple-darwin"]
        );
        assert!(same_version("1.91", "1.91.0-aarch64-apple-darwin"));
        assert!(!same_version("1.9", "1.91.0-aarch64-apple-darwin"));
    }

    #[test]
    fn a_manifest_that_cannot_be_read_keeps_every_toolchain() {
        use std::os::unix::fs::PermissionsExt;
        if unsafe { libc::geteuid() } == 0 {
            return;
        }
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let manifest = h.join("Code/locked/Cargo.toml");
        write(&manifest, "[package]\nrust-version = \"1.91\"\n");
        fs::set_permissions(&manifest, fs::Permissions::from_mode(0o000)).unwrap();
        let p = rustup(
            h,
            &["1.99.0-aarch64-apple-darwin"],
            "",
            HeldPaths::default(),
        );
        let ctx = ScanContext::unchecked();
        let items = p.discover_in(&ctx, h);
        fs::set_permissions(&manifest, fs::Permissions::from_mode(0o644)).unwrap();
        assert!(items.is_empty(), "{items:?}");
        assert!(
            ctx.take_findings().refused[&h.join(RUSTUP_TOOLCHAINS)].contains("could not be read")
        );
    }

    #[test]
    fn toolchain_names_and_channels() {
        assert_eq!(
            rust_channel("[toolchain]\nchannel = \"1.79.0\" # solana\n"),
            Some("1.79.0".into())
        );
        assert_eq!(
            settings_toolchains(
                "default_toolchain = \"stable-x\" # main\n[overrides]\n\"/a=b\" = \"1.70.0-x\"\n"
            ),
            ["stable-x", "1.70.0-x"]
        );
        assert!(is_version_toolchain("1.91.0-aarch64-apple-darwin"));
        assert!(is_version_toolchain(
            "nightly-2025-01-01-x86_64-apple-darwin"
        ));
        assert!(!is_version_toolchain("stable-aarch64-apple-darwin"));
        assert!(!is_version_toolchain("nightly-aarch64-apple-darwin"));
        assert!(!is_version_toolchain("my-custom"));
        assert!(names_toolchain("1.91.0", "1.91.0-aarch64-apple-darwin"));
        assert!(!names_toolchain("1.91", "1.91.0-aarch64-apple-darwin"));
        assert_eq!(rust_channel("1.91.0\n"), Some("1.91.0".into()));
        assert_eq!(
            rust_channel("[toolchain]\nchannel = '1.80'\n"),
            Some("1.80".into())
        );
    }
}
