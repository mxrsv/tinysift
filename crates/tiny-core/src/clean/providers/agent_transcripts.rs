//! Coding agents' old session transcripts, and their disposable side files.
//!
//! `agent-transcripts` (I1): Claude Code's sessions in
//! `~/.claude/projects/<project>/` (`<session>.jsonl` and the `<session>/`
//! folder beside it, both named by the session's UUID) and Codex's day folders
//! in `~/.codex/sessions/<year>/<month>/<day>`, once nothing in them changed
//! for `TRANSCRIPT_IDLE_DAYS`. Review, Your files: a transcript is the only
//! copy of a conversation, so it always goes to the Trash. A Claude Code
//! project an agent runs in (a live `~/.claude/sessions/<pid>.json` naming
//! its folder) is skipped, and every project when those records cannot be
//! read. Nothing else is ever offered: not `memory/`, not the project's other
//! files, and nothing outside `projects/` (settings, `CLAUDE.md`, skills,
//! plugins, hooks).
//!
//! `agent-logs`: entries of `~/.claude/debug` and `~/.claude/shell-snapshots`
//! not changed for `LOG_IDLE_DAYS`, which Claude Code writes again.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use super::{execute_per_item, home, pid_alive, root_as_item, CleanProvider};
use crate::clean::fs_safe::{is_dir_safe, list_children};
use crate::clean::open_files::{OpenFiles, ProcessOpenFiles, Running};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};
use crate::error::Result;

pub(crate) const TRANSCRIPTS_ID: &str = "agent-transcripts";
const TRANSCRIPTS_LABEL: &str = "Old coding agent transcripts";
pub(crate) const LOGS_ID: &str = "agent-logs";
const LOGS_LABEL: &str = "Coding agent logs";

/// Why a transcript is never deleted for good.
const TRASH_ONLY: &str = "a transcript only goes to the Trash: choose Move to Trash";
/// A transcript is offered once nothing in it changed for this long (I1,
/// owner 2026-11-29: 14 days, since Claude Code deletes its own after 30).
pub(crate) const TRANSCRIPT_IDLE_DAYS: u64 = 14;
/// A debug log or shell snapshot is offered once this old.
pub(crate) const LOG_IDLE_DAYS: u64 = 7;

const CLAUDE_PROJECTS: &str = ".claude/projects";
const CLAUDE_SESSIONS: &str = ".claude/sessions";
const CODEX_SESSIONS: &str = ".codex/sessions";
const CLAUDE_LOGS: &[&str] = &[".claude/debug", ".claude/shell-snapshots"];
const TRANSCRIPT: &str = "jsonl";

/// Codex's processes: the CLI and app server (`codex`), the desktop app and
/// its code-mode host. One holding a file in a day folder has a session open
/// there.
const CODEX_PROCESSES: &[&str] = &["codex", "Codex", "codex-code-mode-host"];

pub struct AgentTranscripts {
    open_files: Arc<dyn OpenFiles + Send + Sync>,
}

impl AgentTranscripts {
    /// Asks the real process list which day folder Codex has open.
    pub fn new() -> Self {
        Self::with_open_files(Arc::new(ProcessOpenFiles::new()))
    }

    pub fn with_open_files(open_files: Arc<dyn OpenFiles + Send + Sync>) -> Self {
        Self { open_files }
    }
}

impl Default for AgentTranscripts {
    fn default() -> Self {
        Self::new()
    }
}

impl CleanProvider for AgentTranscripts {
    fn id(&self) -> &'static str {
        TRANSCRIPTS_ID
    }
    fn label(&self) -> &'static str {
        TRANSCRIPTS_LABEL
    }
    fn inclusion_reason(&self) -> String {
        format!("Claude Code and Codex conversations nothing touched for {TRANSCRIPT_IDLE_DAYS} days; resuming one needs it, so they go to the Trash")
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        home().is_some_and(|h| {
            is_dir_safe(&h.join(CLAUDE_PROJECTS)) || is_dir_safe(&h.join(CODEX_SESSIONS))
        })
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home()
            .map(|h| transcripts(ctx, &h, self.open_files.as_ref()))
            .unwrap_or_default())
    }
    /// A conversation only ever goes to the Trash (I1), from the CLI too.
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        if action == ExecAction::HardDelete {
            return super::refuse_every_item(items, action, TRANSCRIPTS_ID, TRASH_ONLY);
        }
        execute_per_item(items, action, TRANSCRIPTS_ID)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        check_transcript(&home, path, self.open_files.as_ref())
    }
}

pub struct AgentLogs;

impl CleanProvider for AgentLogs {
    fn id(&self) -> &'static str {
        LOGS_ID
    }
    fn label(&self) -> &'static str {
        LOGS_LABEL
    }
    fn inclusion_reason(&self) -> String {
        format!("Claude Code debug logs and shell snapshots older than {LOG_IDLE_DAYS} days; Claude Code writes new ones")
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Safe
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        home().is_some_and(|h| CLAUDE_LOGS.iter().any(|d| is_dir_safe(&h.join(d))))
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home().map(|h| logs(ctx, &h)).unwrap_or_default())
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, LOGS_ID)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        let in_logs = CLAUDE_LOGS
            .iter()
            .any(|d| path.parent() == Some(home.join(d).as_path()));
        if !in_logs || !is_file_or_real_dir(path) {
            return Err("not a Claude Code log".into());
        }
        let at = idle_for(path, LOG_IDLE_DAYS).ok_or("it changed since the scan")?;
        match oldest_live_start(&home)? {
            Some(start) if at >= start => {
                Err("a running Claude Code session may still use it".into())
            }
            _ => Ok(()),
        }
    }
}

/// Every transcript of `home` that may go, as items.
fn transcripts(ctx: &ScanContext<'_>, home: &Path, open_files: &dyn OpenFiles) -> Vec<CleanItem> {
    let mut out = Vec::new();
    let mut listings = Listings::default();
    let projects = home.join(CLAUDE_PROJECTS);
    if is_dir_safe(&projects) {
        match running_projects(home) {
            Ok(running) => {
                for project in list_children(&projects, ctx) {
                    if !is_dir_safe(&project) || ctx.is_cancelled() {
                        continue;
                    }
                    let name = file_name(&project).unwrap_or_default();
                    if running.contains(name) {
                        ctx.note_refused(&project, "Claude Code runs in this project".into());
                        continue;
                    }
                    let sessions = idle_sessions(ctx, &project);
                    let project_name = (!sessions.is_empty())
                        .then(|| project_of(name, &mut listings))
                        .flatten();
                    for (path, at) in sessions {
                        let mut items = item(
                            ctx,
                            &path,
                            at,
                            TRANSCRIPTS_ID,
                            TRANSCRIPTS_LABEL,
                            RiskLevel::Review,
                        );
                        if let Some(name) = &project_name {
                            for item in &mut items {
                                item.evidence
                                    .push(Evidence::AgentProject { name: name.clone() });
                            }
                        }
                        out.extend(items);
                    }
                }
            }
            Err(why) => ctx.note_refused(&projects, why),
        }
    }
    for day in codex_days(ctx, &home.join(CODEX_SESSIONS)) {
        let Some(at) = idle_for(&day, TRANSCRIPT_IDLE_DAYS) else {
            continue;
        };
        if let Err(why) = codex_not_in(open_files, &day) {
            ctx.note_refused(&day, why);
            continue;
        }
        out.extend(item(
            ctx,
            &day,
            at,
            TRANSCRIPTS_ID,
            TRANSCRIPTS_LABEL,
            RiskLevel::Review,
        ));
    }
    out
}

/// Folder listings shared by every project of one scan, each name with its
/// encoding.
#[derive(Default)]
struct Listings(HashMap<PathBuf, Option<Vec<(String, String)>>>);

impl Listings {
    /// The real folders in `dir`, by name and `project_folder_name`; `None`
    /// when it cannot be read.
    fn of(&mut self, dir: &Path) -> Option<&Vec<(String, String)>> {
        self.0
            .entry(dir.to_path_buf())
            .or_insert_with(|| {
                let entries = std::fs::read_dir(dir).ok()?;
                Some(
                    entries
                        .flatten()
                        .filter(|e| e.file_type().is_ok_and(|t| t.is_dir()))
                        .filter_map(|e| {
                            let name = e.file_name().to_str()?.to_string();
                            let encoded = project_folder_name(&name);
                            Some((name, encoded))
                        })
                        .collect(),
                )
            })
            .as_ref()
    }
}

/// Folders read at most per project folder name traced back.
const TRACE_BUDGET: usize = 64;

/// The last component of the folder a Claude Code project folder `encoded`
/// was named after (`-Users-me-Code-tiny-cli` gives `tiny-cli`), found by
/// walking down from `/` through real folders whose names encode to the
/// next part of it. `None` when no folder, or more than one, matches: the
/// encoding turns `/`, `.` and `-` alike into `-`, so only the disk can
/// tell them apart.
fn project_of(encoded: &str, listings: &mut Listings) -> Option<String> {
    let rest = encoded.strip_prefix('-')?;
    let mut found = Vec::new();
    let mut budget = TRACE_BUDGET;
    trace(Path::new("/"), rest, listings, &mut budget, &mut found);
    match found.as_slice() {
        [only] => only.file_name()?.to_str().map(str::to_string),
        _ => None,
    }
}

fn trace(
    dir: &Path,
    rest: &str,
    listings: &mut Listings,
    budget: &mut usize,
    found: &mut Vec<PathBuf>,
) {
    if found.len() > 1 || *budget == 0 {
        return;
    }
    *budget -= 1;
    let Some(entries) = listings.of(dir).cloned() else {
        return;
    };
    for (name, encoded) in entries {
        if encoded.is_empty() {
            continue;
        }
        if rest == encoded {
            found.push(dir.join(&name));
        } else if let Some(deeper) = rest
            .strip_prefix(encoded.as_str())
            .and_then(|r| r.strip_prefix('-'))
        {
            trace(&dir.join(&name), deeper, listings, budget, found);
        }
        if found.len() > 1 {
            return;
        }
    }
}

/// `Err` while a Codex process holds a file in `day` (a session it resumed
/// there is open), or when that cannot be told: a Codex process would not
/// list its open files. Asked for the folder as spelled and at its real
/// location, as the process list names real paths.
fn codex_not_in(open_files: &dyn OpenFiles, day: &Path) -> std::result::Result<(), String> {
    let real = std::fs::canonicalize(day).ok().filter(|r| r != day);
    let answers = std::iter::once(open_files.held_by(day, CODEX_PROCESSES))
        .chain(real.map(|r| open_files.held_by(&r, CODEX_PROCESSES)));
    for answer in answers {
        match answer {
            Running::Nobody => {}
            Running::By(process) => {
                return Err(format!("Codex has a session open in it ({process})"))
            }
            Running::CannotTell(why) => {
                return Err(format!("cannot tell whether Codex uses it ({why})"))
            }
        }
    }
    Ok(())
}

/// `path` as one item of a category, with when it last changed.
fn item(
    ctx: &ScanContext<'_>,
    path: &Path,
    at: i64,
    id: &str,
    label: &str,
    risk: RiskLevel,
) -> Vec<CleanItem> {
    let mut items = root_as_item(ctx, path, id, label, risk);
    for item in &mut items {
        item.evidence.push(Evidence::Modified { at });
    }
    // An empty folder is not worth a row.
    items.retain(|item| item.size > 0);
    items
}

/// The sessions of one Claude Code project folder nothing touched for
/// `TRANSCRIPT_IDLE_DAYS`: `<uuid>.jsonl` and the `<uuid>/` folder beside
/// it, each judged by the newest file of both.
fn idle_sessions(ctx: &ScanContext<'_>, project: &Path) -> Vec<(PathBuf, i64)> {
    let mut sessions: Vec<String> = list_children(project, ctx)
        .iter()
        .filter_map(|path| session_of(path).map(str::to_string))
        .collect();
    sessions.sort();
    sessions.dedup();
    let mut out = Vec::new();
    for session in sessions {
        let parts = session_parts(project, &session);
        let Some(at) = session_idle(&parts) else {
            continue;
        };
        out.extend(parts.into_iter().map(|part| (part, at)));
    }
    out
}

/// The session a project entry belongs to: a regular `<uuid>.jsonl` or a
/// real `<uuid>/` folder. `None` for anything else (`memory/`, aliases).
fn session_of(path: &Path) -> Option<&str> {
    let meta = std::fs::symlink_metadata(path).ok()?;
    let name = file_name(path)?;
    if meta.file_type().is_dir() {
        return is_uuid(name).then_some(name);
    }
    let stem = name.strip_suffix(TRANSCRIPT)?.strip_suffix('.')?;
    (meta.file_type().is_file() && is_uuid(stem)).then_some(stem)
}

/// The parts of `session` that exist in `project`.
fn session_parts(project: &Path, session: &str) -> Vec<PathBuf> {
    [
        project.join(format!("{session}.{TRANSCRIPT}")),
        project.join(session),
    ]
    .into_iter()
    .filter(|part| session_of(part) == Some(session))
    .collect()
}

/// The newest change time across `parts` when it is older than
/// `TRANSCRIPT_IDLE_DAYS`; `None` when one changed since or cannot be read.
fn session_idle(parts: &[PathBuf]) -> Option<i64> {
    let mut newest = None;
    for part in parts {
        let at = idle_for(part, TRANSCRIPT_IDLE_DAYS)?;
        newest = newest.max(Some(at));
    }
    newest
}

/// `~/.codex/sessions/<yyyy>/<mm>/<dd>` folders.
fn codex_days(ctx: &ScanContext<'_>, root: &Path) -> Vec<PathBuf> {
    let digits = |path: &Path, len: usize| {
        file_name(path).is_some_and(|n| n.len() == len && n.bytes().all(|b| b.is_ascii_digit()))
            && is_dir_safe(path)
    };
    if !is_dir_safe(root) {
        return Vec::new();
    }
    let mut days = Vec::new();
    for year in list_children(root, ctx)
        .into_iter()
        .filter(|p| digits(p, 4))
    {
        for month in list_children(&year, ctx)
            .into_iter()
            .filter(|p| digits(p, 2))
        {
            days.extend(
                list_children(&month, ctx)
                    .into_iter()
                    .filter(|p| digits(p, 2)),
            );
        }
    }
    days
}

/// Project folder names Claude Code runs in now: the `cwd` of every
/// `~/.claude/sessions/<pid>.json` whose process is alive, spelled as Claude
/// Code names its project folders. `Err` when the records cannot be read,
/// since any of them could be a running session. No folder means no record.
fn running_projects(home: &Path) -> std::result::Result<HashSet<String>, String> {
    live_sessions(home)?
        .iter()
        .map(|record| {
            record
                .get("cwd")
                .and_then(|c| c.as_str())
                .map(project_folder_name)
                .ok_or_else(|| "a Claude Code session record has no cwd".to_string())
        })
        .collect()
}

/// The records of `~/.claude/sessions/<pid>.json` whose process is alive.
/// `Err` when the folder or a live record cannot be read: any of them could
/// be a running session. No folder means no record.
fn live_sessions(home: &Path) -> std::result::Result<Vec<serde_json::Value>, String> {
    let dir = home.join(CLAUDE_SESSIONS);
    let entries = match std::fs::read_dir(&dir) {
        Ok(entries) => entries,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(Vec::new()),
        Err(e) => {
            return Err(format!(
                "Claude Code's running sessions could not be read ({e})"
            ))
        }
    };
    let unreadable =
        |e: &dyn std::fmt::Display| format!("a Claude Code session record could not be read ({e})");
    let mut live = Vec::new();
    for entry in entries {
        let path = entry.map_err(|e| unreadable(&e))?.path();
        let Some(pid) = path
            .file_name()
            .and_then(|n| n.to_str())
            .and_then(|n| n.strip_suffix(".json"))
            .and_then(|n| n.parse::<i32>().ok())
        else {
            continue;
        };
        if !pid_alive(pid) {
            continue;
        }
        let text = std::fs::read_to_string(&path).map_err(|e| unreadable(&e))?;
        let record: serde_json::Value = serde_json::from_str(&text).map_err(|e| unreadable(&e))?;
        live.push(record);
    }
    Ok(live)
}

/// How Claude Code names a project's folder: its path with every UTF-16
/// unit other than an ASCII letter or digit turned into `-` (JavaScript's
/// `replace(/[^a-zA-Z0-9]/g, "-")`, so an emoji becomes `--`).
pub(crate) fn project_folder_name(cwd: &str) -> String {
    cwd.encode_utf16()
        .map(|unit| match char::from_u32(u32::from(unit)) {
            Some(c) if c.is_ascii_alphanumeric() => c,
            _ => '-',
        })
        .collect()
}

/// Right before acting: `path` is still an idle session of a project no
/// agent runs in, or an idle Codex day folder.
fn check_transcript(
    home: &Path,
    path: &Path,
    open_files: &dyn OpenFiles,
) -> std::result::Result<(), String> {
    let projects = home.join(CLAUDE_PROJECTS);
    let project = path
        .parent()
        .filter(|p| p.parent() == Some(projects.as_path()));
    if let Some(project) = project {
        let session = session_of(path).ok_or("not a Claude Code session")?;
        let name = file_name(project).unwrap_or_default();
        if running_projects(home)?.contains(name) {
            return Err("Claude Code runs in this project".into());
        }
        return session_idle(&session_parts(project, session))
            .map(|_| ())
            .ok_or_else(|| "the session changed since the scan".into());
    }
    let codex = home.join(CODEX_SESSIONS);
    let day = path
        .ancestors()
        .nth(3)
        .is_some_and(|root| root == codex)
        .then_some(path);
    let ctx = ScanContext::unchecked();
    match day {
        Some(day) if codex_days(&ctx, &codex).iter().any(|d| d == day) => {
            idle_for(day, TRANSCRIPT_IDLE_DAYS).ok_or("a session in it changed since the scan")?;
            codex_not_in(open_files, day)
        }
        _ => Err("not an agent transcript".into()),
    }
}

/// Every entry of the log folders of `home` not changed for `LOG_IDLE_DAYS`.
/// A shell snapshot is written once when a session starts and read for
/// every command after, so anything from since the oldest live session
/// started (less `START_SLACK`) stays, and every log when that cannot be
/// told.
fn logs(ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
    let live_since = match oldest_live_start(home) {
        Ok(since) => since,
        Err(why) => {
            for dir in CLAUDE_LOGS {
                ctx.note_refused(&home.join(dir), why.clone());
            }
            return Vec::new();
        }
    };
    let mut out = Vec::new();
    for dir in CLAUDE_LOGS {
        for path in list_children(&home.join(dir), ctx) {
            // Claude Code's `latest` link to its newest log is never followed.
            if !is_file_or_real_dir(&path) {
                continue;
            }
            let Some(at) = idle_for(&path, LOG_IDLE_DAYS) else {
                continue;
            };
            if live_since.is_some_and(|start| at >= start) {
                ctx.note_refused(
                    &path,
                    "a running Claude Code session may still use it".into(),
                );
                continue;
            }
            out.extend(item(ctx, &path, at, LOGS_ID, LOGS_LABEL, RiskLevel::Safe));
        }
    }
    out
}

/// How far before a session's recorded start its snapshot may be written.
const START_SLACK: i64 = 3_600;

/// The Unix time (less `START_SLACK`) the oldest live Claude Code session
/// started at, from `~/.claude/sessions/<pid>.json`'s `startedAt` (ms).
/// `None` when no session runs; `Err` when a live one's start cannot be
/// read.
fn oldest_live_start(home: &Path) -> std::result::Result<Option<i64>, String> {
    let mut oldest: Option<i64> = None;
    for record in live_sessions(home)? {
        let started = record
            .get("startedAt")
            .and_then(serde_json::Value::as_i64)
            .ok_or("a running Claude Code session has no start time")?;
        let at = started / 1000 - START_SLACK;
        oldest = Some(oldest.map_or(at, |o| o.min(at)));
    }
    Ok(oldest)
}

fn is_file_or_real_dir(path: &Path) -> bool {
    std::fs::symlink_metadata(path).is_ok_and(|m| m.file_type().is_file() || m.file_type().is_dir())
}

fn file_name(path: &Path) -> Option<&str> {
    path.file_name()?.to_str()
}

/// `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx` in hex.
fn is_uuid(name: &str) -> bool {
    let groups: Vec<&str> = name.split('-').collect();
    groups.len() == 5
        && groups
            .iter()
            .zip([8, 4, 4, 4, 12])
            .all(|(g, len)| g.len() == len && g.bytes().all(|b| b.is_ascii_hexdigit()))
}

/// The newest modification time of `path` and, for a real folder, of
/// everything inside it, when that is more than `days` old; `None` when
/// something changed since, or a part cannot be read (fail closed). Symlinks
/// count as themselves and are never followed.
pub(crate) fn idle_for(path: &Path, days: u64) -> Option<i64> {
    let newest = newest_change(path)?;
    let idle = SystemTime::now().duration_since(newest).ok()?;
    if idle <= Duration::from_secs(days * 86_400) {
        return None;
    }
    i64::try_from(newest.duration_since(UNIX_EPOCH).ok()?.as_secs()).ok()
}

fn newest_change(path: &Path) -> Option<SystemTime> {
    let meta = std::fs::symlink_metadata(path).ok()?;
    let mut newest = meta.modified().ok()?;
    if meta.file_type().is_dir() {
        for entry in std::fs::read_dir(path).ok()? {
            let child = newest_change(&entry.ok()?.path())?;
            newest = newest.max(child);
        }
    }
    Some(newest)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::open_files::HeldPaths;
    use std::fs;

    /// Nothing holds anything: the tests not about the Codex gate.
    static NOBODY: crate::clean::open_files::NoOpenFiles = crate::clean::open_files::NoOpenFiles;

    const S1: &str = "1a1e181d-c53d-4b26-8e28-3c7478cbd80a";
    const S2: &str = "96d6530a-69c7-4a65-977a-e211aa616634";
    const S3: &str = "dd3ddcb4-ce00-46b0-a922-5f01769a1b3d";

    fn age(path: &Path, days: u64) {
        let when = SystemTime::now() - Duration::from_secs(days * 86_400);
        let file = fs::File::open(path).unwrap();
        file.set_modified(when).unwrap();
    }

    /// Writes `rel` under `root`, `days` old.
    fn file(root: &Path, rel: &str, days: u64) -> PathBuf {
        let path = root.join(rel);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, vec![1u8; 2048]).unwrap();
        age(&path, days);
        path
    }

    /// Ages every folder from `path` up to `root` too, as time passing would.
    fn age_dirs(root: &Path, path: &Path, days: u64) {
        for dir in path
            .ancestors()
            .skip(1)
            .take_while(|d| d.starts_with(root) && *d != root)
        {
            age(dir, days);
        }
    }

    fn names(items: &[CleanItem]) -> Vec<String> {
        let mut names: Vec<String> = items
            .iter()
            .map(|i| file_name(&i.path).unwrap().to_string())
            .collect();
        names.sort();
        names
    }

    const PROJECT: &str = ".claude/projects/-Users-me-Code-app";

    #[test]
    fn an_idle_claude_session_is_offered_with_its_folder_and_nothing_else() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let old = file(h, &format!("{PROJECT}/{S1}.jsonl"), 40);
        let side = file(h, &format!("{PROJECT}/{S1}/subagents/agent-a.jsonl"), 45);
        age_dirs(h, &side, 45);
        // A session resumed yesterday: its transcript changed, so neither part goes.
        file(h, &format!("{PROJECT}/{S2}.jsonl"), 1);
        let resumed = file(h, &format!("{PROJECT}/{S2}/tool-results/r.txt"), 50);
        age_dirs(h, &resumed, 50);
        // A fresh session, the project's memory and its other files stay.
        file(h, &format!("{PROJECT}/{S3}.jsonl"), 3);
        let memory = file(h, &format!("{PROJECT}/memory/MEMORY.md"), 90);
        age_dirs(h, &memory, 90);
        file(h, &format!("{PROJECT}/.session-aliases"), 90);
        file(h, &format!("{PROJECT}/sessions-index.json"), 90);
        file(h, &format!("{PROJECT}/{S3}.desktop-released.json"), 90);
        // Never anything outside projects/.
        for rel in [
            "CLAUDE.md",
            "settings.json",
            "skills/a/SKILL.md",
            "plugins/p.json",
            "hooks/h.sh",
            "history.jsonl",
        ] {
            file(h, &format!(".claude/{rel}"), 90);
        }
        let items = transcripts(&ScanContext::unchecked(), h, &NOBODY);
        assert_eq!(names(&items), [S1.to_string(), format!("{S1}.jsonl")]);
        assert!(items.iter().all(|i| i.risk == RiskLevel::Review));
        assert!(items
            .iter()
            .all(|i| matches!(i.evidence[..], [Evidence::Modified { .. }])));
        assert_eq!(check_transcript(h, &old, &NOBODY), Ok(()));
        assert_eq!(
            check_transcript(h, &old.with_extension(""), &NOBODY),
            Ok(()),
            "its folder"
        );
        assert!(check_transcript(h, &h.join(format!("{PROJECT}/{S2}.jsonl")), &NOBODY).is_err());
        assert!(check_transcript(h, &h.join(format!("{PROJECT}/memory")), &NOBODY).is_err());
        // A session that changes before the run is refused.
        age(&old, 0);
        assert!(check_transcript(h, &old, &NOBODY).is_err());
    }

    #[test]
    fn a_project_claude_code_runs_in_is_skipped_and_unreadable_records_skip_all() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let old = file(h, &format!("{PROJECT}/{S1}.jsonl"), 40);
        let other = ".claude/projects/-Users-me-Code-other";
        file(h, &format!("{other}/{S2}.jsonl"), 40);
        let sessions = h.join(CLAUDE_SESSIONS);
        fs::create_dir_all(&sessions).unwrap();
        let me = std::process::id();
        fs::write(
            sessions.join(format!("{me}.json")),
            format!(r#"{{"pid":{me},"cwd":"/Users/me/Code/app","sessionId":"{S3}"}}"#),
        )
        .unwrap();
        // A record of a process that ended counts for nothing.
        fs::write(
            sessions.join("999999.json"),
            r#"{"pid":999999,"cwd":"/Users/me/Code/other"}"#,
        )
        .unwrap();
        fs::write(sessions.join(format!("{me}.abc.key")), "{}").unwrap();
        let ctx = ScanContext::unchecked();
        let items = transcripts(&ctx, h, &NOBODY);
        assert_eq!(names(&items), [format!("{S2}.jsonl")]);
        let project = old.parent().unwrap().to_path_buf();
        assert!(ctx.take_findings().refused[&project].contains("runs in this project"));
        assert!(check_transcript(h, &old, &NOBODY).is_err());
        // A record that cannot be read could be a running session.
        fs::write(sessions.join(format!("{}.json", 1)), "not json").unwrap();
        let ctx = ScanContext::unchecked();
        assert!(transcripts(&ctx, h, &NOBODY).is_empty());
        assert!(ctx.take_findings().refused[&h.join(CLAUDE_PROJECTS)].contains("could not be read"));
    }

    /// A snapshot is written once at a session's start: a session running
    /// for a week keeps it, and so does every log while a live record has
    /// no start time.
    #[test]
    fn a_running_sessions_snapshot_stays() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let old = file(h, ".claude/shell-snapshots/snapshot-zsh-1.sh", 20);
        let running = file(h, ".claude/shell-snapshots/snapshot-zsh-2.sh", 9);
        let sessions = h.join(CLAUDE_SESSIONS);
        fs::create_dir_all(&sessions).unwrap();
        let me = std::process::id();
        let started = (SystemTime::now() - Duration::from_secs(9 * 86_400))
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_millis();
        fs::write(
            sessions.join(format!("{me}.json")),
            format!(r#"{{"pid":{me},"cwd":"/x","startedAt":{started}}}"#),
        )
        .unwrap();
        let ctx = ScanContext::unchecked();
        assert_eq!(names(&logs(&ctx, h)), ["snapshot-zsh-1.sh"]);
        assert!(ctx.take_findings().refused[&running].contains("running Claude Code session"));
        assert!(old.exists());
        fs::write(
            sessions.join(format!("{me}.json")),
            format!(r#"{{"pid":{me},"cwd":"/x"}}"#),
        )
        .unwrap();
        assert!(logs(&ScanContext::unchecked(), h).is_empty());
    }

    #[test]
    fn the_cli_never_deletes_a_transcript_for_good() {
        let home = tempfile::tempdir().unwrap();
        let path = file(home.path(), &format!("{PROJECT}/{S1}.jsonl"), 40);
        let item = CleanItem {
            category_id: TRANSCRIPTS_ID.into(),
            category_label: TRANSCRIPTS_LABEL.into(),
            path: path.clone(),
            size: 1,
            risk: RiskLevel::Review,
            evidence: Vec::new(),
        };
        let report = AgentTranscripts::with_open_files(Arc::new(HeldPaths::default()))
            .execute(&[item], ExecAction::HardDelete)
            .unwrap();
        assert!(report.removed_paths.is_empty());
        assert_eq!(report.failed[0].1, TRASH_ONLY);
        assert!(path.exists());
    }

    /// I1: two weeks without a change, never less.
    #[test]
    fn a_session_is_offered_after_fourteen_idle_days() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        file(h, &format!("{PROJECT}/{S1}.jsonl"), 15);
        file(h, &format!("{PROJECT}/{S2}.jsonl"), 13);
        let items = transcripts(&ScanContext::unchecked(), h, &NOBODY);
        assert_eq!(names(&items), [format!("{S1}.jsonl")]);
        assert_eq!(TRANSCRIPT_IDLE_DAYS, 14);
    }

    /// A day folder Codex holds a file in (a session resumed there) stays,
    /// and so does every day while a Codex process would not list its files.
    #[test]
    fn a_codex_day_with_a_session_open_stays() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let open = file(h, ".codex/sessions/2026/03/31/rollout-a.jsonl", 60);
        age_dirs(h, &open, 60);
        let idle = file(h, ".codex/sessions/2026/04/02/rollout-b.jsonl", 60);
        age_dirs(h, &idle, 60);
        let day = |d: &str| h.join(".codex/sessions/2026").join(d);
        let held = HeldPaths::new([(open.clone(), "codex".to_string())]);
        let ctx = ScanContext::unchecked();
        let items = transcripts(&ctx, h, &held);
        let paths: Vec<_> = items.iter().map(|i| i.path.clone()).collect();
        assert_eq!(paths, [day("04/02")]);
        assert!(ctx.take_findings().refused[&day("03/31")].contains("session open"));
        assert!(check_transcript(h, &day("03/31"), &held).is_err());
        assert_eq!(check_transcript(h, &day("04/02"), &held), Ok(()));
        // Another program's file there is not Codex's session.
        let other = HeldPaths::new([(open.clone(), "mdworker_shared".to_string())]);
        assert_eq!(transcripts(&ScanContext::unchecked(), h, &other).len(), 2);
        // Fail closed: Codex would not list its open files.
        let unknown = HeldPaths::default().with_files_unread(["codex".to_string()]);
        assert!(transcripts(&ScanContext::unchecked(), h, &unknown).is_empty());
        assert!(check_transcript(h, &day("04/02"), &unknown).is_err());
        // The real path, as the process list names it, counts too.
        let real = std::fs::canonicalize(&open).unwrap();
        let held_real = HeldPaths::new([(real, "codex".to_string())]);
        assert_eq!(
            transcripts(&ScanContext::unchecked(), h, &held_real).len(),
            1
        );
    }

    /// A session carries its project's folder name, traced back on disk
    /// through the encoding, which cannot tell `/`, `.` and `-` apart.
    #[test]
    fn a_session_names_its_project_when_its_folder_can_be_traced() {
        let home = tempfile::tempdir().unwrap();
        let real = std::fs::canonicalize(home.path()).unwrap();
        let code = real.join("Code/tiny-cli/.claude/worktrees/look-v2");
        fs::create_dir_all(&code).unwrap();
        let mut listings = Listings::default();
        let encoded = project_folder_name(&code.display().to_string());
        assert_eq!(project_of(&encoded, &mut listings), Some("look-v2".into()));
        let tiny = project_folder_name(&real.join("Code/tiny-cli").display().to_string());
        assert_eq!(project_of(&tiny, &mut listings), Some("tiny-cli".into()));
        // Gone from disk, or two folders that encode alike: not told.
        let gone = project_folder_name(&real.join("Code/removed").display().to_string());
        assert_eq!(project_of(&gone, &mut Listings::default()), None);
        fs::create_dir_all(real.join("Code/a-b")).unwrap();
        fs::create_dir_all(real.join("Code/a/b")).unwrap();
        let twins = project_folder_name(&real.join("Code/a-b").display().to_string());
        assert_eq!(project_of(&twins, &mut Listings::default()), None);
        // The items carry it; Codex days do not.
        let h = &real;
        let project = format!(".claude/projects/{tiny}");
        file(h, &format!("{project}/{S1}.jsonl"), 20);
        let codex = file(h, ".codex/sessions/2026/03/31/rollout-a.jsonl", 60);
        age_dirs(h, &codex, 60);
        let items = transcripts(&ScanContext::unchecked(), h, &NOBODY);
        let session = items
            .iter()
            .find(|i| i.path.ends_with(format!("{S1}.jsonl")))
            .unwrap();
        assert!(session.evidence.contains(&Evidence::AgentProject {
            name: "tiny-cli".into()
        }));
        let day = items.iter().find(|i| i.path.ends_with("31")).unwrap();
        assert!(!day
            .evidence
            .iter()
            .any(|e| matches!(e, Evidence::AgentProject { .. })));
    }

    #[test]
    fn a_log_link_is_never_offered() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let log = file(h, ".claude/debug/a.txt", 10);
        std::os::unix::fs::symlink(&log, h.join(".claude/debug/latest")).unwrap();
        let items = logs(&ScanContext::unchecked(), h);
        assert_eq!(names(&items), ["a.txt"]);
    }

    #[test]
    fn claude_code_names_a_project_folder_by_its_path() {
        assert_eq!(project_folder_name("/Users/me/🚀 app"), "-Users-me----app");
        assert_eq!(
            project_folder_name("/Users/kyantran/Documents/Development/Personal/tinysift/.claude/worktrees/launch-init-settings-button-20139b"),
            "-Users-kyantran-Documents-Development-Personal-tinysift--claude-worktrees-launch-init-settings-button-20139b"
        );
    }

    #[test]
    fn an_idle_codex_day_is_offered_and_a_day_with_a_fresh_session_is_not() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let old = file(
            h,
            ".codex/sessions/2026/03/31/rollout-2026-03-31T22-04-21-a.jsonl.zst",
            60,
        );
        file(
            h,
            ".codex/sessions/2026/03/31/rollout-2026-03-31T22-05-16-b.jsonl",
            61,
        );
        age_dirs(h, &old, 60);
        let resumed = file(
            h,
            ".codex/sessions/2026/04/02/rollout-2026-04-02T10-00-00-c.jsonl",
            2,
        );
        file(
            h,
            ".codex/sessions/2026/04/02/rollout-2026-04-02T09-00-00-d.jsonl",
            58,
        );
        age_dirs(h, &resumed, 58);
        file(
            h,
            ".codex/sessions/2026/11/28/rollout-2026-11-28T09-00-00-e.jsonl",
            1,
        );
        file(h, ".codex/sessions/notes/x.jsonl", 90);
        file(h, ".codex/history.jsonl", 90);
        let items = transcripts(&ScanContext::unchecked(), h, &NOBODY);
        let paths: Vec<_> = items.iter().map(|i| i.path.clone()).collect();
        let day = h.join(".codex/sessions/2026/03/31");
        assert_eq!(paths, std::slice::from_ref(&day));
        assert_eq!(check_transcript(h, &day, &NOBODY), Ok(()));
        assert!(check_transcript(h, &h.join(".codex/sessions/2026/04/02"), &NOBODY).is_err());
        assert!(check_transcript(h, &h.join(".codex/sessions/notes"), &NOBODY).is_err());
        assert!(check_transcript(h, &h.join(".codex/sessions/2026/03"), &NOBODY).is_err());
    }

    #[test]
    fn logs_older_than_a_week_are_offered_as_safe() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let old = file(h, ".claude/shell-snapshots/snapshot-zsh-1.sh", 10);
        file(h, ".claude/shell-snapshots/snapshot-zsh-2.sh", 2);
        file(h, ".claude/debug/latest.txt", 9);
        let items = logs(&ScanContext::unchecked(), h);
        assert_eq!(names(&items), ["latest.txt", "snapshot-zsh-1.sh"]);
        assert!(items
            .iter()
            .all(|i| i.risk == RiskLevel::Safe && i.category_id == LOGS_ID));
        assert!(old.exists());
    }

    #[test]
    fn only_uuid_names_are_sessions() {
        assert!(is_uuid(S1));
        for bad in [
            "memory",
            "1a1e181d-c53d-4b26-8e28",
            "zzzzzzzz-c53d-4b26-8e28-3c7478cbd80a",
            "",
        ] {
            assert!(!is_uuid(bad), "{bad}");
        }
    }
}
