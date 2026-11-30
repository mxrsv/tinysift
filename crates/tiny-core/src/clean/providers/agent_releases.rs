//! Superseded releases of coding agents that keep every version they
//! download beside the one their launcher runs: Claude Code
//! (`~/.local/share/claude/versions`, one executable per version), Cursor
//! Agent (`~/.local/share/cursor-agent/versions`, one folder per version) and
//! GitHub Copilot CLI (`~/.copilot/pkg/universal`).
//!
//! Kept, per agent: the release its launcher link (`~/.local/bin/<agent>`)
//! resolves to, the one before it, every newer one (an updater downloads the
//! next release before it moves the link), and any release a process runs
//! from or that cannot be told (`OpenFiles::running_from`). A launcher that is
//! missing, not a link, broken or pointing outside the versions folder keeps
//! every release. Claude Code's `<version>.backup.<stamp>` files are offered
//! once they are `BACKUP_IDLE_DAYS` old. Nothing else in those folders, and
//! nothing else under `~/.claude`, `~/.cursor` or `~/.copilot`, is offered.
//!
//! Claude Desktop keeps its own Claude Code in `Application Support/Claude`:
//! `claude-code/<version>` and, for its VM, `claude-code-vm/<version>`. Its
//! current version is the one `claude-code-vm/.sdk-version` names, as Mole
//! reads it; when that version is missing from either folder every release
//! stays, and so do all of them while Claude Desktop runs. Its VM image,
//! `vm_bundles`, is never offered here: Large Files lists it as Claude's.

use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use super::{execute_per_item, home, root_as_item, CleanProvider};
use crate::clean::fs_safe::list_children;
use crate::clean::open_files::{OpenFiles, ProcessOpenFiles, Running};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};
use crate::error::Result;

pub(crate) const ID: &str = "agent-releases";
const LABEL: &str = "Old coding agent releases";
/// A backup Claude Code's installer leaves is offered once it is this old.
pub(crate) const BACKUP_IDLE_DAYS: u64 = 30;
const BACKUP_MARK: &str = ".backup.";

/// One agent's install: where its versions live and what names the one it
/// runs, relative to the home folder.
pub(crate) struct Agent {
    pub name: &'static str,
    pub versions: &'static str,
    pub current: Current,
    /// Its installer leaves `<version>.backup.<stamp>` beside the versions.
    pub backups: bool,
    /// An app whose running keeps every release (`pgrep -x` name).
    pub app: Option<&'static str>,
}

/// How an agent names its current release.
pub(crate) enum Current {
    /// A symlink that resolves into the versions folder.
    Launcher(&'static str),
    /// A file whose first line is the version, which must be an entry of
    /// every one of `folders` that exists.
    Marker {
        file: &'static str,
        folders: &'static [&'static str],
    },
}

const CLAUDE_DESKTOP_CODE: &str = "Library/Application Support/Claude/claude-code";
const CLAUDE_DESKTOP_VM_CODE: &str = "Library/Application Support/Claude/claude-code-vm";
const CLAUDE_DESKTOP_MARKER: Current = Current::Marker {
    file: "Library/Application Support/Claude/claude-code-vm/.sdk-version",
    folders: &[CLAUDE_DESKTOP_CODE, CLAUDE_DESKTOP_VM_CODE],
};

pub(crate) const AGENTS: &[Agent] = &[
    Agent {
        name: "Claude Code",
        versions: ".local/share/claude/versions",
        current: Current::Launcher(".local/bin/claude"),
        backups: true,
        app: None,
    },
    Agent {
        name: "Cursor Agent",
        versions: ".local/share/cursor-agent/versions",
        current: Current::Launcher(".local/bin/cursor-agent"),
        backups: false,
        app: None,
    },
    Agent {
        name: "GitHub Copilot CLI",
        versions: ".copilot/pkg/universal",
        current: Current::Launcher(".local/bin/copilot"),
        backups: false,
        app: None,
    },
    Agent {
        name: "Claude Desktop's Claude Code",
        versions: CLAUDE_DESKTOP_CODE,
        current: CLAUDE_DESKTOP_MARKER,
        backups: false,
        app: Some(CLAUDE_DESKTOP),
    },
    Agent {
        name: "Claude Desktop's Claude Code for its VM",
        versions: CLAUDE_DESKTOP_VM_CODE,
        current: CLAUDE_DESKTOP_MARKER,
        backups: false,
        app: Some(CLAUDE_DESKTOP),
    },
];

/// Claude Desktop's process name.
const CLAUDE_DESKTOP: &str = "Claude";

pub struct AgentReleases {
    open_files: Arc<dyn OpenFiles + Send + Sync>,
}

impl AgentReleases {
    /// Asks the real process list which release is running.
    pub fn new() -> Self {
        Self::with_open_files(Arc::new(ProcessOpenFiles::new()))
    }

    pub fn with_open_files(open_files: Arc<dyn OpenFiles + Send + Sync>) -> Self {
        Self { open_files }
    }

    /// The releases of `agent` under `home` that may go, ignoring whether a
    /// process runs one: see the module comment.
    fn superseded(&self, ctx: &ScanContext<'_>, home: &Path, agent: &Agent) -> Vec<Superseded> {
        let versions = home.join(agent.versions);
        let entries = list_children(&versions, ctx);
        let Some(current) = current_release(home, agent) else {
            return Vec::new();
        };
        // A symlink is never a release: removal never follows one.
        let real = |path: &&PathBuf| {
            std::fs::symlink_metadata(path).is_ok_and(|m| !m.file_type().is_symlink())
        };
        let releases: Vec<(&PathBuf, Vec<u64>)> = entries
            .iter()
            .filter(real)
            .filter_map(|path| Some((path, version_key(file_name(path)?)?)))
            .collect();
        let Some((_, current_key)) = releases.iter().find(|(path, _)| **path == current) else {
            return Vec::new();
        };
        // The release before the current one, by version; names that tie
        // with it (or with the current one) all stay.
        let previous = releases
            .iter()
            .map(|(_, key)| key)
            .filter(|key| *key < current_key)
            .max();
        let mut out: Vec<Superseded> = releases
            .iter()
            .filter(|(_, key)| previous.is_some_and(|p| key < p))
            .map(|(path, _)| Superseded::Release((*path).clone()))
            .collect();
        if agent.backups {
            out.extend(
                entries
                    .iter()
                    .filter(|path| file_name(path).is_some_and(is_backup))
                    .filter_map(|path| {
                        idle_since(path).map(|at| Superseded::Backup(path.clone(), at))
                    }),
            );
        }
        out
    }

    /// `Err` with why `path` must stay because a process may run it.
    fn not_running(&self, path: &Path) -> std::result::Result<(), String> {
        match super::running_from_either(self.open_files.as_ref(), path) {
            Running::Nobody => Ok(()),
            Running::By(process) => Err(format!("a running process uses it ({process})")),
            Running::CannotTell(why) => Err(format!("cannot tell whether it runs ({why})")),
        }
    }
}

impl Default for AgentReleases {
    fn default() -> Self {
        Self::new()
    }
}

/// What `superseded` found: a release, or a backup idle since a Unix time.
enum Superseded {
    Release(PathBuf),
    Backup(PathBuf, i64),
}

impl Superseded {
    fn path(&self) -> &Path {
        match self {
            Superseded::Release(path) | Superseded::Backup(path, _) => path,
        }
    }
}

impl CleanProvider for AgentReleases {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Older Claude Code, Cursor Agent and Copilot CLI releases, and Claude Desktop's own Claude Code; the one each runs, the one before it and any release in use are never listed".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        home().is_some_and(|h| {
            AGENTS
                .iter()
                .any(|a| std::fs::symlink_metadata(h.join(a.versions)).is_ok())
        })
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let Some(home) = home() else {
            return Ok(Vec::new());
        };
        Ok(self.discover_in(ctx, &home))
    }
    /// A backup only ever goes to the Trash, from the CLI too.
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        let (backups, releases): (Vec<CleanItem>, Vec<CleanItem>) = items
            .iter()
            .cloned()
            .partition(|item| action == ExecAction::HardDelete && is_backup_item(item));
        let mut report = execute_per_item(&releases, action, ID)?;
        report.merge(super::refuse_every_item(
            &backups,
            action,
            ID,
            BACKUP_TRASH_ONLY,
        )?);
        Ok(report)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        self.check_in(&home, path)
    }
    fn item_apps(&self, path: &Path) -> Vec<String> {
        let Some(home) = home() else {
            return Vec::new();
        };
        agent_of(&home, path)
            .and_then(|agent| agent.app)
            .map(|app| vec![app.to_string()])
            .unwrap_or_default()
    }
}

/// The agent whose versions folder holds `path` directly.
fn agent_of<'a>(home: &Path, path: &Path) -> Option<&'a Agent> {
    AGENTS
        .iter()
        .find(|a| path.parent() == Some(home.join(a.versions).as_path()))
}

impl AgentReleases {
    fn discover_in(&self, ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
        let mut items = Vec::new();
        for agent in AGENTS {
            if agent.app.is_some_and(|app| ctx.known_running(app)) {
                continue;
            }
            for found in self.superseded(ctx, home, agent) {
                if let Err(reason) = self.not_running(found.path()) {
                    ctx.note_refused(found.path(), reason);
                    continue;
                }
                // A superseded release downloads again and the keep rules
                // guard it: Safe. A backup is the installer's copy of a
                // replaced release: Review, and only to the Trash.
                let risk = match found {
                    Superseded::Release(_) => RiskLevel::Safe,
                    Superseded::Backup(..) => RiskLevel::Review,
                };
                let mut listed = root_as_item(ctx, found.path(), ID, LABEL, risk);
                if let Superseded::Backup(_, at) = found {
                    for item in &mut listed {
                        item.evidence.push(Evidence::Modified { at });
                    }
                }
                items.extend(listed);
            }
        }
        items
    }

    /// Right before acting: `path` is still superseded by the same rule, and
    /// no process runs from it.
    fn check_in(&self, home: &Path, path: &Path) -> std::result::Result<(), String> {
        let agent = agent_of(home, path).ok_or("not an agent release")?;
        let ctx = ScanContext::unchecked();
        if !self
            .superseded(&ctx, home, agent)
            .iter()
            .any(|found| found.path() == path)
        {
            return Err(format!(
                "it is {}'s current or previous release, or its launcher cannot be read",
                agent.name
            ));
        }
        self.not_running(path)
    }
}

fn file_name(path: &Path) -> Option<&str> {
    path.file_name()?.to_str()
}

/// The entry of `agent`'s versions folder it runs; `None` when that cannot
/// be told, and then nothing of that agent is offered.
fn current_release(home: &Path, agent: &Agent) -> Option<PathBuf> {
    match agent.current {
        Current::Launcher(launcher) => launched_release(home, agent, launcher),
        Current::Marker { file, folders } => marked_release(home, agent, file, folders),
    }
}

/// The release a version marker names: its first line, a plain version
/// name, present (not as a symlink) in every one of `folders` that exists.
fn marked_release(home: &Path, agent: &Agent, file: &str, folders: &[&str]) -> Option<PathBuf> {
    let text = std::fs::read_to_string(home.join(file)).ok()?;
    let version = text.lines().next()?.trim();
    let plain = version
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || b == b'.' || b == b'-' || b == b'+');
    if !plain || version_key(version).is_none() {
        return None;
    }
    let present = |folder: &str| {
        let root = home.join(folder);
        std::fs::symlink_metadata(&root).is_err()
            || std::fs::symlink_metadata(root.join(version))
                .is_ok_and(|m| !m.file_type().is_symlink())
    };
    folders
        .iter()
        .all(|folder| present(folder))
        .then(|| home.join(agent.versions).join(version))
}

/// The entry of `agent`'s versions folder its launcher link resolves into.
/// `None` when the launcher is no symlink, does not resolve, or resolves
/// outside the versions folder.
fn launched_release(home: &Path, agent: &Agent, launcher: &str) -> Option<PathBuf> {
    let launcher = home.join(launcher);
    if !std::fs::symlink_metadata(&launcher)
        .ok()?
        .file_type()
        .is_symlink()
    {
        return None;
    }
    let target = std::fs::canonicalize(&launcher).ok()?;
    let versions = home.join(agent.versions);
    let real_versions = std::fs::canonicalize(&versions).ok()?;
    let entry = target
        .strip_prefix(&real_versions)
        .ok()?
        .components()
        .next()?;
    let current = versions.join(entry.as_os_str());
    std::fs::symlink_metadata(&current).ok().map(|_| current)
}

/// Orders release names by their digit runs (`2.1.330` before `2.1.331`,
/// `2026.06.20-…` before `2026.07.01-…`). `None` for a name that is not a
/// release: one that does not start with a digit, or a backup.
fn version_key(name: &str) -> Option<Vec<u64>> {
    if !name.starts_with(|c: char| c.is_ascii_digit()) || is_backup(name) {
        return None;
    }
    // Only the leading digits and dots: a build's hash suffix
    // (`2026.07.01-41b2de7`) is no version number.
    let version: String = name
        .chars()
        .take_while(|c| c.is_ascii_digit() || *c == '.')
        .collect();
    let key = version
        .split('.')
        .filter(|run| !run.is_empty())
        .map(|run| run.parse::<u64>().unwrap_or(u64::MAX))
        .collect();
    Some(key)
}

/// `2.0.75.backup.1766426061077`: what Claude Code's installer keeps of a
/// replaced release.
fn is_backup(name: &str) -> bool {
    name.starts_with(|c: char| c.is_ascii_digit()) && name.contains(BACKUP_MARK)
}

/// An item of this category that is an installer's backup: it goes to the
/// Trash in every delete mode (`item_trash_only`).
pub(crate) fn is_backup_item(item: &CleanItem) -> bool {
    item.category_id == ID && file_name(&item.path).is_some_and(is_backup)
}

/// Why the CLI never deletes a backup for good.
const BACKUP_TRASH_ONLY: &str = "a release backup only goes to the Trash: choose Move to Trash";

/// The modification time of a regular file not changed for
/// `BACKUP_IDLE_DAYS`; `None` for anything else or when it cannot be read.
fn idle_since(path: &Path) -> Option<i64> {
    let meta = std::fs::symlink_metadata(path).ok()?;
    if !meta.file_type().is_file() {
        return None;
    }
    let modified = meta.modified().ok()?;
    let idle = SystemTime::now().duration_since(modified).ok()?;
    if idle <= Duration::from_secs(BACKUP_IDLE_DAYS * 86_400) {
        return None;
    }
    let at = modified.duration_since(UNIX_EPOCH).ok()?.as_secs();
    i64::try_from(at).ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::open_files::HeldPaths;
    use std::cmp::Ordering;
    use std::fs;
    use std::os::unix::fs::symlink;

    /// No app runs: these tests never ask the real process list.
    struct Idle;
    impl crate::clean::process::AppProbe for Idle {
        fn probe(&self, _name: &str) -> std::result::Result<bool, String> {
            Ok(false)
        }
    }
    static IDLE: Idle = Idle;

    fn compare(a: &str, b: &str) -> Ordering {
        version_key(a).cmp(&version_key(b))
    }

    fn provider(held: HeldPaths) -> AgentReleases {
        AgentReleases::with_open_files(Arc::new(held))
    }

    fn nobody() -> AgentReleases {
        provider(HeldPaths::default())
    }

    /// Claude Code's layout: one executable per version, the launcher a
    /// link to the current one.
    fn claude(home: &Path, versions: &[&str], current: &str) -> PathBuf {
        let dir = home.join(AGENTS[0].versions);
        fs::create_dir_all(&dir).unwrap();
        for v in versions {
            fs::write(dir.join(v), vec![7u8; 4096]).unwrap();
        }
        let bin = home.join(".local/bin");
        fs::create_dir_all(&bin).unwrap();
        symlink(dir.join(current), bin.join("claude")).unwrap();
        dir
    }

    fn backdate(path: &Path, days: u64) {
        let when = SystemTime::now() - Duration::from_secs(days * 86_400);
        fs::File::open(path).unwrap().set_modified(when).unwrap();
    }

    fn names(items: &[CleanItem]) -> Vec<String> {
        let mut names: Vec<String> = items
            .iter()
            .map(|i| file_name(&i.path).unwrap().to_string())
            .collect();
        names.sort();
        names
    }

    const RELEASES: &[&str] = &["2.1.329", "2.1.330", "2.1.331", "2.1.332"];

    #[test]
    fn keeps_the_current_release_and_the_one_before_it() {
        let home = tempfile::tempdir().unwrap();
        let dir = claude(home.path(), RELEASES, "2.1.332");
        let ctx = ScanContext::new(None, &IDLE);
        let items = nobody().discover_in(&ctx, home.path());
        assert_eq!(names(&items), ["2.1.329", "2.1.330"]);
        assert!(items
            .iter()
            .all(|i| i.risk == RiskLevel::Safe && i.size > 0));
        assert!(items.iter().all(|i| i.category_id == ID));
        let p = nobody();
        assert_eq!(p.check_in(home.path(), &dir.join("2.1.329")), Ok(()));
        assert!(p.check_in(home.path(), &dir.join("2.1.331")).is_err());
        assert!(p.check_in(home.path(), &dir.join("2.1.332")).is_err());
        assert!(p
            .check_in(home.path(), &home.path().join("x/2.1.329"))
            .is_err());
    }

    /// An updater downloads the next release before it moves the link.
    #[test]
    fn a_release_newer_than_the_current_one_is_kept() {
        let home = tempfile::tempdir().unwrap();
        claude(home.path(), RELEASES, "2.1.331");
        let items = nobody().discover_in(&ScanContext::new(None, &IDLE), home.path());
        assert_eq!(names(&items), ["2.1.329"]);
    }

    #[test]
    fn a_release_a_process_runs_from_is_kept_and_so_is_one_that_cannot_be_told() {
        let home = tempfile::tempdir().unwrap();
        let dir = claude(home.path(), RELEASES, "2.1.332");
        let running =
            HeldPaths::default().with_executables([(dir.join("2.1.329"), "claude".to_string())]);
        let ctx = ScanContext::new(None, &IDLE);
        let items = provider(running.clone()).discover_in(&ctx, home.path());
        assert_eq!(names(&items), ["2.1.330"]);
        let refused = ctx.take_findings().refused;
        assert!(refused[&dir.join("2.1.329")].contains("a running process uses it (claude)"));
        assert!(provider(running)
            .check_in(home.path(), &dir.join("2.1.329"))
            .is_err());
        let unknown = HeldPaths::default().with_executables_unread("pid 9 refused");
        let items =
            provider(unknown.clone()).discover_in(&ScanContext::new(None, &IDLE), home.path());
        assert!(items.is_empty(), "cannot tell keeps every release");
        assert!(provider(unknown)
            .check_in(home.path(), &dir.join("2.1.330"))
            .is_err());
    }

    #[test]
    fn a_broken_missing_or_foreign_launcher_keeps_every_release() {
        let home = tempfile::tempdir().unwrap();
        let dir = claude(home.path(), RELEASES, "2.1.332");
        let link = home.path().join(".local/bin/claude");
        let offered = |home: &Path| {
            nobody()
                .discover_in(&ScanContext::new(None, &IDLE), home)
                .len()
        };
        assert_eq!(offered(home.path()), 2);
        // Broken: it points at a release that is gone.
        fs::remove_file(&link).unwrap();
        symlink(dir.join("2.1.333"), &link).unwrap();
        assert_eq!(offered(home.path()), 0, "broken");
        // Foreign: it points outside the versions folder.
        fs::remove_file(&link).unwrap();
        let elsewhere = home.path().join("opt/claude");
        fs::create_dir_all(elsewhere.parent().unwrap()).unwrap();
        fs::write(&elsewhere, b"bin").unwrap();
        symlink(&elsewhere, &link).unwrap();
        assert_eq!(offered(home.path()), 0, "foreign");
        // Not a link: a copied launcher names no release.
        fs::remove_file(&link).unwrap();
        fs::write(&link, b"#!/bin/sh").unwrap();
        assert_eq!(offered(home.path()), 0, "a file");
        // Missing.
        fs::remove_file(&link).unwrap();
        assert_eq!(offered(home.path()), 0, "missing");
        assert!(nobody()
            .check_in(home.path(), &dir.join("2.1.329"))
            .is_err());
    }

    /// I5: a backup the installer left is offered once 30 days old, with its
    /// date; a fresh one stays. A name that is no version is never offered.
    #[test]
    fn an_old_backup_is_offered_and_a_fresh_one_or_a_stranger_is_not() {
        let home = tempfile::tempdir().unwrap();
        let dir = claude(home.path(), &["2.1.331", "2.1.332"], "2.1.332");
        let old = dir.join("2.0.75.backup.1766426061077");
        let fresh = dir.join("2.1.330.backup.1798000000000");
        for backup in [&old, &fresh] {
            fs::write(backup, vec![1u8; 4096]).unwrap();
        }
        backdate(&old, 40);
        backdate(&fresh, 3);
        fs::write(dir.join("notes.txt"), b"x").unwrap();
        fs::create_dir_all(dir.join(".tmp")).unwrap();
        let items = nobody().discover_in(&ScanContext::new(None, &IDLE), home.path());
        assert_eq!(names(&items), ["2.0.75.backup.1766426061077"]);
        assert!(matches!(items[0].evidence[..], [Evidence::Modified { .. }]));
        let p = nobody();
        assert_eq!(p.check_in(home.path(), &old), Ok(()));
        assert!(p.check_in(home.path(), &fresh).is_err());
        assert!(p.check_in(home.path(), &dir.join("notes.txt")).is_err());
    }

    /// Cursor Agent: one folder per version, the launcher a link to the
    /// executable inside the current one. Copilot CLI's link names its own.
    #[test]
    fn a_launcher_inside_a_release_folder_names_that_release() {
        let home = tempfile::tempdir().unwrap();
        let versions = home.path().join(AGENTS[1].versions);
        for v in [
            "2026.05.01-aaa1111",
            "2026.06.20-bbb2222",
            "2026.07.01-41b2de7",
        ] {
            fs::create_dir_all(versions.join(v)).unwrap();
            fs::write(versions.join(v).join("cursor-agent"), vec![1u8; 4096]).unwrap();
        }
        let bin = home.path().join(".local/bin");
        fs::create_dir_all(&bin).unwrap();
        symlink(
            versions.join("2026.07.01-41b2de7/cursor-agent"),
            bin.join("cursor-agent"),
        )
        .unwrap();
        let items = nobody().discover_in(&ScanContext::new(None, &IDLE), home.path());
        assert_eq!(names(&items), ["2026.05.01-aaa1111"]);
        // A process inside the folder keeps it.
        let held = HeldPaths::default().with_executables([(
            versions.join("2026.05.01-aaa1111/cursor-agent"),
            "cursor-agent".to_string(),
        )]);
        assert!(provider(held)
            .discover_in(&ScanContext::new(None, &IDLE), home.path())
            .is_empty());
    }

    /// Claude Desktop's own Claude Code, laid out as it keeps it.
    fn claude_desktop(home: &Path, versions: &[&str], marker: &str) -> (PathBuf, PathBuf) {
        let code = home.join(CLAUDE_DESKTOP_CODE);
        let vm = home.join(CLAUDE_DESKTOP_VM_CODE);
        for v in versions {
            fs::create_dir_all(code.join(v)).unwrap();
            fs::write(code.join(v).join("claude"), vec![1u8; 4096]).unwrap();
            fs::create_dir_all(vm.join(v)).unwrap();
            fs::write(vm.join(v).join("claude"), vec![2u8; 4096]).unwrap();
        }
        fs::write(vm.join(".sdk-version"), format!("{marker}\n")).unwrap();
        (code, vm)
    }

    #[test]
    fn claude_desktop_keeps_the_version_its_marker_names_and_the_one_before() {
        use crate::clean::process::test_support::MockChecker;
        let home = tempfile::tempdir().unwrap();
        let (code, vm) = claude_desktop(
            home.path(),
            &["2.1.300", "2.1.309", "2.1.320", "2.1.330"],
            "2.1.330",
        );
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        let items = nobody().discover_in(&ctx, home.path());
        let mut paths: Vec<_> = items.iter().map(|i| i.path.clone()).collect();
        paths.sort();
        let mut expected = vec![
            code.join("2.1.300"),
            code.join("2.1.309"),
            vm.join("2.1.300"),
            vm.join("2.1.309"),
        ];
        expected.sort();
        assert_eq!(paths, expected);
        assert!(!paths.iter().any(|p| p.ends_with(".sdk-version")));
        let p = nobody();
        assert_eq!(
            p.item_apps(&code.join("2.1.300")),
            Vec::<String>::new(),
            "HOME is not the fixture"
        );
        assert_eq!(p.check_in(home.path(), &vm.join("2.1.300")), Ok(()));
        assert!(p.check_in(home.path(), &vm.join("2.1.320")).is_err());
        // While Claude Desktop runs, nothing of it is offered.
        let running = MockChecker::with_running([CLAUDE_DESKTOP]);
        let ctx = ScanContext::new(None, &running);
        assert!(nobody().discover_in(&ctx, home.path()).is_empty());
    }

    /// As on the owner's Mac on 2026-11-29: the marker names a version that
    /// is no longer there, so the version in use cannot be told.
    #[test]
    fn a_stale_or_odd_marker_keeps_every_claude_desktop_release() {
        use crate::clean::process::test_support::MockChecker;
        let home = tempfile::tempdir().unwrap();
        let versions = ["2.1.300", "2.1.320", "2.1.330"];
        let idle = MockChecker::none();
        let offered = |marker: &str| {
            let home = tempfile::tempdir().unwrap();
            claude_desktop(home.path(), &versions, marker);
            nobody()
                .discover_in(&ScanContext::new(None, &idle), home.path())
                .len()
        };
        assert_eq!(offered("2.1.330"), 2);
        assert_eq!(offered("2.1.309"), 0, "stale");
        assert_eq!(offered("../2.1.330"), 0, "a path");
        assert_eq!(offered(""), 0, "empty");
        // Present in one folder only.
        let (_, vm) = claude_desktop(home.path(), &versions, "2.1.330");
        fs::remove_dir_all(vm.join("2.1.330")).unwrap();
        assert!(nobody()
            .discover_in(&ScanContext::new(None, &idle), home.path())
            .is_empty());
    }

    /// The process list names the real path; a symlinked `~/.local` still
    /// keeps the release a process runs.
    #[test]
    fn a_runner_named_by_its_real_path_keeps_its_release() {
        let real_home = tempfile::tempdir().unwrap();
        let dir = claude(real_home.path(), RELEASES, "2.1.332");
        let real = std::fs::canonicalize(dir.join("2.1.329")).unwrap();
        let held = HeldPaths::default().with_executables([(real, "claude".to_string())]);
        let ctx = ScanContext::new(None, &IDLE);
        // `tempdir` sits under `/var`, a link to `/private/var`.
        let items = provider(held).discover_in(&ctx, real_home.path());
        assert_eq!(names(&items), ["2.1.330"]);
    }

    /// `2.1.330` and `2.1.330-rc` tie by number: both stay as the release
    /// before the current one. A symlink named like a release is never one.
    #[test]
    fn names_that_tie_with_the_previous_release_stay_and_links_are_no_releases() {
        let home = tempfile::tempdir().unwrap();
        let dir = claude(
            home.path(),
            &["2.1.329", "2.1.330", "2.1.330-rc", "2.1.331"],
            "2.1.331",
        );
        symlink(dir.join("2.1.329"), dir.join("2.1.100")).unwrap();
        let items = nobody().discover_in(&ScanContext::new(None, &IDLE), home.path());
        assert_eq!(names(&items), ["2.1.329"]);
    }

    /// Owner, 2026-11-30: a superseded release is Safe (ticked ahead, deleted
    /// in Permanent mode); a backup is Review and goes to the Trash in every
    /// mode, the CLI's `--hard` included.
    #[test]
    fn releases_are_safe_and_backups_only_go_to_the_trash() {
        use crate::clean::trash_plan::{removal_for, DeleteMode, Removal};
        let home = tempfile::tempdir().unwrap();
        let dir = claude(home.path(), RELEASES, "2.1.332");
        let backup = dir.join("2.0.75.backup.1766426061077");
        fs::write(&backup, vec![1u8; 4096]).unwrap();
        backdate(&backup, 40);
        let items = nobody().discover_in(&ScanContext::new(None, &IDLE), home.path());
        let of = |name: &str| items.iter().find(|i| i.path.ends_with(name)).unwrap();
        let release = of("2.1.329");
        let kept = of("2.0.75.backup.1766426061077");
        assert_eq!(release.risk, RiskLevel::Safe);
        assert_eq!(kept.risk, RiskLevel::Review);
        assert_eq!(
            removal_for(release, &[], DeleteMode::Permanent, None),
            Removal::Delete
        );
        for mode in [DeleteMode::Trash, DeleteMode::Permanent] {
            assert_eq!(
                removal_for(kept, &[], mode, None),
                Removal::MoveToTrash,
                "{mode:?}"
            );
        }
        let report = nobody()
            .execute(std::slice::from_ref(kept), ExecAction::HardDelete)
            .unwrap();
        assert!(report.removed_paths.is_empty());
        assert_eq!(report.failed[0].1, BACKUP_TRASH_ONLY);
        assert!(backup.exists());
    }

    #[test]
    fn versions_sort_by_their_numbers_not_their_text() {
        assert_eq!(compare("2.1.99", "2.1.100"), Ordering::Less);
        assert_eq!(compare("0.0.9", "0.0.10"), Ordering::Less);
        assert_eq!(version_key("latest"), None);
        assert_eq!(
            compare("2025.09.18-1abcdef", "2025.09.18-7ae6800"),
            Ordering::Equal,
            "builds of one day tie, so both stay beside each other"
        );
        assert_eq!(version_key("2.0.75.backup.1"), None);
    }
}
