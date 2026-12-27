//! `npx-packages`: the packages `npx` downloaded to run once,
//! `<npm cache>/_npx/<hash>`, each folder a small install of its own that npm
//! never removes. `npx` downloads a package again the next time it is asked
//! for.
//!
//! They are often servers that keep running (an agent's MCP servers), and
//! Node reads a module when it first needs it, so a folder is offered only
//! while no process was started from it or holds a file in it, and nothing in
//! it changed within the last day (an install under way). `npm` never offers
//! them (`never_cache`), and only `CleanOptions::npx_packages` lists them.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};

use super::ai_models::trash_instead_of_delete;
use super::dev_caches::tool_path;
use super::{execute_per_item, home, CleanProvider};
use crate::clean::fs_safe::{dir_size_newest_checked, is_dir_safe, list_children};
use crate::clean::open_files::OpenFiles;
use crate::clean::process::command_line_running;
use crate::clean::scan_context::{LockReason, ScanContext};
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};
use crate::error::Result;
use crate::options::CleanOptions;
use crate::runner::CommandRunner;

pub(crate) const ID: &str = "npx-packages";
const LABEL: &str = "npx packages";
/// Below npm's cache folder.
const NPX: &str = "_npx";
/// npm's cache folder when npm cannot be asked: a Finder-launched app does
/// not find an npm that only a version manager installed.
const DEFAULT_CACHE: &str = ".npm";
/// npm names each folder by the first 16 hex digits of a hash of the
/// packages asked for.
const HASH_LENGTH: usize = 16;
/// What `npx` writes in each folder; it names the packages.
const MANIFEST: &str = "package.json";
/// Far above any manifest npx writes.
const MANIFEST_MAX: u64 = 1024 * 1024;
const DAY: i64 = 24 * 60 * 60;

pub struct NpxPackages {
    runner: Arc<dyn CommandRunner>,
    open_files: Arc<dyn OpenFiles + Send + Sync>,
    home: Option<PathBuf>,
}

impl NpxPackages {
    pub fn new(
        runner: Arc<dyn CommandRunner>,
        open_files: Arc<dyn OpenFiles + Send + Sync>,
    ) -> Self {
        Self {
            runner,
            open_files,
            home: home(),
        }
    }

    fn default_root(&self) -> Option<PathBuf> {
        Some(self.home.as_ref()?.join(DEFAULT_CACHE).join(NPX))
    }

    /// The `_npx` folder of the cache npm names, or of its default one.
    fn root(&self) -> Option<PathBuf> {
        let named = self
            .runner
            .which("npm")
            .then(|| tool_path(self.runner.as_ref(), "npm", &["config", "get", "cache"]))
            .and_then(|asked| asked.ok().flatten())
            .map(|cache| cache.join(NPX));
        named.or_else(|| self.default_root())
    }

    /// Why `folder` must stay now.
    fn lock(&self, folder: &Path, hash: &str, newest: Option<i64>) -> Option<LockReason> {
        // The hash is hex digits only, so it is a literal in the pattern.
        match command_line_running(self.runner.as_ref(), &command_line(hash)) {
            Ok(false) => {}
            Ok(true) => return Some(LockReason::PackageRunning),
            Err(detail) => return Some(LockReason::Unknown { detail }),
        }
        if self.open_files.holder_inside(folder).is_some() {
            return Some(LockReason::PackageRunning);
        }
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |since| since.as_secs() as i64);
        newest
            .is_some_and(|at| at > now - DAY)
            .then_some(LockReason::UsedRecently)
    }
}

/// `pgrep -f` pattern for a process started from the folder of `hash`.
fn command_line(hash: &str) -> String {
    format!("/{NPX}/{hash}/")
}

/// The hash `path` is named by, when it is a real folder npx made.
fn hash_of(path: &Path) -> Option<&str> {
    path.file_name()?.to_str().filter(|name| {
        name.len() == HASH_LENGTH
            && name
                .bytes()
                .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
            && is_dir_safe(path)
    })
}

/// The packages the folder was made for, from the manifest npx wrote; empty
/// when it cannot be read.
fn packages(folder: &Path) -> Vec<String> {
    #[derive(serde::Deserialize)]
    struct Manifest {
        #[serde(default)]
        dependencies: BTreeMap<String, serde_json::Value>,
    }
    let path = folder.join(MANIFEST);
    let small = std::fs::symlink_metadata(&path)
        .is_ok_and(|meta| meta.file_type().is_file() && meta.len() <= MANIFEST_MAX);
    if !small {
        return Vec::new();
    }
    std::fs::read_to_string(&path)
        .ok()
        .and_then(|text| serde_json::from_str::<Manifest>(&text).ok())
        .map(|manifest| manifest.dependencies.into_keys().collect())
        .unwrap_or_default()
}

impl CleanProvider for NpxPackages {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Packages npx downloaded to run, with no running process started from them; npx downloads them again when asked for".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn allowed_by(&self, opts: &CleanOptions) -> bool {
        opts.npx_packages
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        self.runner.which("npm") || self.default_root().is_some_and(|root| is_dir_safe(&root))
    }
    fn roots_from_tool_output(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let Some(root) = self.root().filter(|root| is_dir_safe(root)) else {
            return Ok(Vec::new());
        };
        let mut items = Vec::new();
        for folder in list_children(&root, ctx) {
            let Some(hash) = hash_of(&folder) else {
                continue;
            };
            let (size, newest) = dir_size_newest_checked(&folder, ctx);
            if size == 0 {
                continue;
            }
            if let Some(reason) = self.lock(&folder, hash, newest) {
                ctx.note_locked(&folder, reason, size);
                continue;
            }
            ctx.add_root(&folder);
            let names = packages(&folder);
            items.push(CleanItem {
                category_id: ID.to_string(),
                category_label: LABEL.to_string(),
                path: folder,
                size,
                risk: RiskLevel::Review,
                evidence: if names.is_empty() {
                    Vec::new()
                } else {
                    vec![Evidence::NpxPackages { names }]
                },
            });
        }
        Ok(items)
    }
    /// The scan's rules again, right before the folder goes. What cannot be
    /// read may be new, so it refuses.
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let hash = hash_of(path).ok_or("not a folder npx made")?;
        if self.root().as_deref() != path.parent() {
            return Err("npm now uses another cache folder".into());
        }
        let ctx = ScanContext::worker(None);
        let (_, newest) = dir_size_newest_checked(path, &ctx);
        if !ctx.take_findings().unreadable.is_empty() {
            return Err("part of it could not be read".into());
        }
        match self.lock(path, hash, newest) {
            None => Ok(()),
            Some(LockReason::PackageRunning) => Err("a tool in it is running".into()),
            Some(LockReason::UsedRecently) => Err("it changed in the last 24 hours".into()),
            Some(reason) => Err(format!("{reason:?}")),
        }
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, trash_instead_of_delete(action), ID)
    }
}

#[cfg(test)]
mod tests;
