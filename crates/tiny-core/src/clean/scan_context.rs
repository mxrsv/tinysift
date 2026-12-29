//! State shared by one discovery run: cancellation, the running-app probe,
//! and what the walks could not read or where they started.
//!
//! Providers receive it in `discover`; the checked discovery drains the
//! findings after each provider so they are attributed to that category.

use std::cell::{OnceCell, RefCell};
use std::collections::{BTreeMap, BTreeSet};
use std::io;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use crate::engine_error;
use crate::error::Result;

use super::freed_size::SharedBlocks;
use super::left_out::LeftOutFolders;
use super::process::{AppProbe, PgrepChecker};
use super::providers::launch_agents::LaunchAgents;
use super::providers::project_activity::Activity;
use super::providers::project_quiet::QuietAnswers;
use super::providers::project_walk::ProjectWalk;

/// Entries under one walked path that could not be read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Unreadable {
    pub entries: u64,
    /// First error seen, for diagnostics.
    pub first_error: String,
}

/// What the walks recorded while one provider ran.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct ScanFindings {
    /// Keyed by the path the walk started from (an item or a search root).
    pub unreadable: BTreeMap<PathBuf, Unreadable>,
    /// Directories discovery listed or walked; execution only acts inside them.
    pub roots: BTreeSet<PathBuf>,
    /// Items whose size counts blocks the volume could not show as unshared,
    /// so deleting one may free less.
    pub size_upper_bound: BTreeSet<PathBuf>,
    /// Blocks each item shares with files outside it, keyed like
    /// `size_upper_bound`.
    pub shared: BTreeMap<PathBuf, SharedBlocks>,
    /// Paths found but never offered because a safety check could not
    /// answer, with why.
    pub refused: BTreeMap<PathBuf, String>,
    /// Cache folders left out only because their app runs, with the process
    /// name that was found running. Unlike `refused`, a scan after that app
    /// quits offers them.
    pub held: BTreeMap<PathBuf, String>,
    /// Caches found and measured that nothing can clean safely now.
    pub locked: Vec<LockedCache>,
}

/// A cache a scan names but does not offer, with why. Unlike `refused`, it is
/// one a person would look for, so a client lists it with its size.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LockedCache {
    pub path: PathBuf,
    pub reason: LockReason,
    pub size: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum LockReason {
    /// No installed pnpm names this store as its own.
    NoMatchingPnpm,
    /// A project that uses the store is on a drive that is not connected.
    DriveDisconnected { drive: String },
    /// Chrome runs without a window.
    HeadlessChromeRunning,
    /// A program in it runs.
    PackageRunning,
    /// Something in it changed less than a day ago.
    UsedRecently,
    /// A safety check gave no answer.
    Unknown { detail: String },
}

impl ScanFindings {
    /// Folds what a worker recorded into `self`, leaving exactly what one
    /// context would hold had the worker's walks run on it: counts add up and
    /// the first error already seen is kept.
    pub fn absorb(&mut self, other: ScanFindings) {
        for (path, theirs) in other.unreadable {
            self.unreadable
                .entry(path)
                .and_modify(|ours| ours.entries += theirs.entries)
                .or_insert(theirs);
        }
        self.roots.extend(other.roots);
        self.size_upper_bound.extend(other.size_upper_bound);
        self.shared.extend(other.shared);
        self.refused.extend(other.refused);
        self.held.extend(other.held);
        self.locked.extend(other.locked);
    }
}

/// The probe of a worker context: workers never decide anything about
/// running apps, so a call is a bug and must be visible.
struct NoProbe;

impl AppProbe for NoProbe {
    fn probe(&self, name: &str) -> std::result::Result<bool, String> {
        Err(format!("worker contexts cannot probe for {name}"))
    }
}

static WORKER_PROBE: NoProbe = NoProbe;

pub struct ScanContext<'a> {
    cancel: Option<&'a AtomicBool>,
    probe: &'a dyn AppProbe,
    /// Set by the desktop and the CLI: refuse protected paths at discovery.
    protected_home: Option<PathBuf>,
    /// Set by the CLI: a tool empties its own cache wherever it lies, so only
    /// a category removed by path must keep inside the home folder.
    tools_reach_outside_home: bool,
    findings: RefCell<ScanFindings>,
    /// Each dev root walked once for every project provider of this scan.
    project_walks: RefCell<BTreeMap<PathBuf, Arc<ProjectWalk>>>,
    /// A scan of one folder (FS15): the project walk never goes into a
    /// macOS package, whose contents are an app's or a document's own.
    skips_packages: bool,
    /// Roots the person added (`CleanOptions::project_folders`): their walk
    /// steps over packages and cloud apps' folders.
    added_roots: Vec<PathBuf>,
    /// Whether held folders are measured (`CleanOptions::measure_held`).
    measures_held: bool,
    /// Folders nothing is listed in (`CleanOptions::left_out`).
    left_out: LeftOutFolders,
    /// What git said about each project manifest this scan, per idle days.
    activities: RefCell<BTreeMap<(PathBuf, u64), Activity>>,
    /// The same about each git work tree, by its root.
    repositories: RefCell<BTreeMap<(PathBuf, u64), Activity>>,
    /// What `project_quiet` asked about each work tree.
    quiet: QuietAnswers,
    /// The background jobs, read when the first build output is judged.
    launch_agents: OnceCell<LaunchAgents>,
    /// Memoized `AppProbe` answers for the duration of this read-only discovery scan.
    probes: RefCell<BTreeMap<String, std::result::Result<bool, String>>>,
    /// Memoized `fetch_refusal` answers keyed by git work-tree root.
    git_fetch_refusals: RefCell<BTreeMap<PathBuf, Option<String>>>,
    /// Memoized `no_repository_filter` answers keyed by git work-tree root.
    git_no_filters: RefCell<BTreeMap<PathBuf, bool>>,
}

static LEGACY_PROBE: PgrepChecker = PgrepChecker;

impl<'a> ScanContext<'a> {
    pub fn new(cancel: Option<&'a AtomicBool>, probe: &'a dyn AppProbe) -> Self {
        Self {
            cancel,
            probe,
            protected_home: None,
            tools_reach_outside_home: false,
            findings: RefCell::new(ScanFindings::default()),
            project_walks: RefCell::default(),
            skips_packages: false,
            added_roots: Vec::new(),
            measures_held: false,
            left_out: LeftOutFolders::default(),
            activities: RefCell::default(),
            repositories: RefCell::default(),
            quiet: QuietAnswers::default(),
            launch_agents: OnceCell::new(),
            probes: RefCell::default(),
            git_fetch_refusals: RefCell::default(),
            git_no_filters: RefCell::default(),
        }
    }

    /// Leave out `/`, `home`, its ancestors and tool-printed paths outside
    /// `home` (`trash_plan::protected_reason`), which the executor refuses.
    pub fn refusing_protected_paths(self, home: PathBuf) -> Self {
        Self {
            protected_home: Some(home),
            ..self
        }
    }

    /// Keep listing a cache outside the home folder when `sift` empties it
    /// through its own tool (`uv cache prune`), which no executor refuses.
    pub(crate) fn letting_tools_reach_outside_home(self) -> Self {
        Self {
            tools_reach_outside_home: true,
            ..self
        }
    }

    pub(crate) fn tools_reach_outside_home(&self) -> bool {
        self.tools_reach_outside_home
    }

    /// A scan of one folder (`CleanOptions::root`, FS15): the project walk
    /// steps over macOS packages (an `.app`, a Logic project), as Finder
    /// shows them as one file. The whole-home scan never sets this.
    pub fn skipping_packages(self, skips: bool) -> Self {
        Self {
            skips_packages: skips,
            ..self
        }
    }

    /// The folders the person added to the project folders. Below them the walk
    /// steps over packages, whose build output is the app's own, and over a
    /// cloud app's folder: Desktop and Downloads can hold either.
    pub fn with_added_roots(self, added: &[PathBuf]) -> Self {
        Self {
            added_roots: added.to_vec(),
            ..self
        }
    }

    /// Give held folders their size (`CleanOptions::measure_held`).
    pub fn measuring_held(self, measures: bool) -> Self {
        Self {
            measures_held: measures,
            ..self
        }
    }

    /// List nothing in `folders`, nor a folder that holds one.
    pub fn leaving_out(self, folders: LeftOutFolders) -> Self {
        Self {
            left_out: folders,
            ..self
        }
    }

    pub(crate) fn left_out(&self) -> &LeftOutFolders {
        &self.left_out
    }

    pub(crate) fn measures_held(&self) -> bool {
        self.measures_held
    }

    /// Whether the walk of `root` steps over packages.
    pub(crate) fn skips_packages(&self, root: &Path) -> bool {
        self.skips_packages || self.is_added(root)
    }

    pub(crate) fn is_added(&self, root: &Path) -> bool {
        self.added_roots.iter().any(|added| added == root)
    }

    pub fn protected_home(&self) -> Option<&Path> {
        self.protected_home.as_deref()
    }

    /// The CLI's context: never cancelled, and a failed `pgrep` counts as
    /// "not running", exactly as before checked discovery existed.
    pub fn unchecked() -> ScanContext<'static> {
        ScanContext::new(None, &LEGACY_PROBE)
    }

    /// The flag a worker thread needs to build its own [`Self::worker`].
    /// The context itself is not `Sync`, but the flag is.
    pub fn cancel_flag(&self) -> Option<&'a AtomicBool> {
        self.cancel
    }

    /// A context for one parallel task: it shares the cancel flag, records
    /// into findings of its own and answers no app probe. Hand its
    /// `take_findings` back to the parent through [`Self::absorb`].
    pub fn worker(cancel: Option<&'a AtomicBool>) -> Self {
        Self::new(cancel, &WORKER_PROBE)
    }

    /// Records what a worker context found, as if it had run here.
    pub fn absorb(&self, findings: ScanFindings) {
        self.findings.borrow_mut().absorb(findings);
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancel.is_some_and(|flag| flag.load(Ordering::Acquire))
    }

    /// Memoized probe lookup for this read-only discovery pass.
    fn cached_probe(&self, app: &str) -> std::result::Result<bool, String> {
        if let Some(answer) = self.probes.borrow().get(app) {
            return answer.clone();
        }
        let answer = self.probe.probe(app);
        self.probes
            .borrow_mut()
            .insert(app.to_string(), answer.clone());
        answer
    }

    /// Whether `app` is running. A failed probe is an error, never "not running".
    pub fn app_running(&self, app: &str) -> Result<bool> {
        self.cached_probe(app)
            .map_err(|detail| engine_error!("running-app check for {app} failed: {detail}"))
    }

    /// Per-path gate during discovery: skip a path only when its app is
    /// known to be running. An unknown answer keeps the path as a
    /// candidate; execution re-checks it and refuses it if still unknown,
    /// so one failed probe never hides the rest of the category.
    pub fn known_running(&self, app: &str) -> bool {
        self.cached_probe(app) == Ok(true)
    }

    pub fn probe(&self) -> &dyn AppProbe {
        self.probe
    }

    /// Records a read failure under `walk_root`. A missing path is not a
    /// limitation: most providers probe paths that may not exist.
    pub fn note_unreadable(&self, walk_root: &Path, error: &io::Error) {
        if error.kind() == io::ErrorKind::NotFound {
            return;
        }
        self.findings
            .borrow_mut()
            .unreadable
            .entry(walk_root.to_path_buf())
            .and_modify(|u| u.entries += 1)
            .or_insert_with(|| Unreadable {
                entries: 1,
                first_error: error.to_string(),
            });
    }

    /// Records a path left out because a safety check could not answer, so
    /// the category says why instead of looking empty.
    pub fn note_refused(&self, path: &Path, reason: String) {
        self.findings
            .borrow_mut()
            .refused
            .insert(path.to_path_buf(), reason);
    }

    /// The first of `apps` known to be running, which holds a path back
    /// during discovery ([`Self::known_running`]).
    pub fn first_running<'n>(&self, apps: &[&'n str]) -> Option<&'n str> {
        apps.iter().copied().find(|app| self.known_running(app))
    }

    /// Records a folder the provider would offer if `process` did not run.
    /// Its size is read beside the rest of the scan (`discover::sized_held`).
    pub fn note_held(&self, path: &Path, process: &str) {
        self.findings
            .borrow_mut()
            .held
            .insert(path.to_path_buf(), process.to_string());
    }

    /// Records a cache nothing can clean safely now. An empty one is not worth
    /// a line.
    pub fn note_locked(&self, path: &Path, reason: LockReason, size: u64) {
        if size > 0 {
            self.findings.borrow_mut().locked.push(LockedCache {
                path: path.to_path_buf(),
                reason,
                size,
            });
        }
    }

    pub fn note_size_upper_bound(&self, item: &Path) {
        self.findings
            .borrow_mut()
            .size_upper_bound
            .insert(item.to_path_buf());
    }

    pub fn note_shared_blocks(&self, item: &Path, shared: SharedBlocks) {
        self.findings
            .borrow_mut()
            .shared
            .insert(item.to_path_buf(), shared);
    }

    pub fn add_root(&self, root: &Path) {
        self.findings.borrow_mut().roots.insert(root.to_path_buf());
    }

    /// The walk of `root` this scan already made, or the one `walk` makes now.
    pub(crate) fn project_walk(
        &self,
        root: &Path,
        walk: impl FnOnce(&Self) -> Arc<ProjectWalk>,
    ) -> Arc<ProjectWalk> {
        if let Some(walked) = self.project_walks.borrow().get(root) {
            return walked.clone();
        }
        let walked = walk(self);
        self.project_walks
            .borrow_mut()
            .insert(root.to_path_buf(), walked.clone());
        walked
    }

    pub(crate) fn known_activity(&self, manifest: &Path, idle_days: u64) -> Option<Activity> {
        let key = (manifest.to_path_buf(), idle_days);
        self.activities.borrow().get(&key).cloned()
    }

    pub(crate) fn note_activity(&self, manifest: &Path, idle_days: u64, activity: Activity) {
        let key = (manifest.to_path_buf(), idle_days);
        self.activities.borrow_mut().insert(key, activity);
    }

    pub(crate) fn known_repository(&self, root: &Path, idle_days: u64) -> Option<Activity> {
        let key = (root.to_path_buf(), idle_days);
        self.repositories.borrow().get(&key).cloned()
    }

    pub(crate) fn note_repository(&self, root: &Path, idle_days: u64, activity: Activity) {
        let key = (root.to_path_buf(), idle_days);
        self.repositories.borrow_mut().insert(key, activity);
    }

    pub(crate) fn launch_agents(&self) -> &LaunchAgents {
        self.launch_agents.get_or_init(LaunchAgents::read_now)
    }

    /// Judges by `agents` instead of this Mac's own.
    #[cfg(test)]
    pub(crate) fn with_launch_agents(self, agents: LaunchAgents) -> Self {
        Self {
            launch_agents: OnceCell::from(agents),
            ..self
        }
    }

    pub(crate) fn quiet(&self) -> &QuietAnswers {
        &self.quiet
    }

    pub(crate) fn known_git_fetch_refusal(&self, root: &Path) -> Option<Option<String>> {
        self.git_fetch_refusals.borrow().get(root).cloned()
    }

    pub(crate) fn note_git_fetch_refusal(&self, root: &Path, refusal: Option<String>) {
        self.git_fetch_refusals
            .borrow_mut()
            .insert(root.to_path_buf(), refusal);
    }

    pub(crate) fn known_git_no_filter(&self, root: &Path) -> Option<bool> {
        self.git_no_filters.borrow().get(root).copied()
    }

    pub(crate) fn note_git_no_filter(&self, root: &Path, clean: bool) {
        self.git_no_filters
            .borrow_mut()
            .insert(root.to_path_buf(), clean);
    }

    pub fn take_findings(&self) -> ScanFindings {
        self.findings.take()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::freed_size::SharedBlocks;
    use crate::clean::process::test_support::{FailingProbe, MockChecker};

    #[test]
    fn missing_paths_are_not_limitations() {
        let ctx = ScanContext::unchecked();
        ctx.note_unreadable(Path::new("/a"), &io::ErrorKind::NotFound.into());
        ctx.note_unreadable(Path::new("/a"), &io::ErrorKind::PermissionDenied.into());
        ctx.note_unreadable(Path::new("/a"), &io::ErrorKind::PermissionDenied.into());
        let findings = ctx.take_findings();
        assert_eq!(findings.unreadable[Path::new("/a")].entries, 2);
        assert!(ctx.take_findings().unreadable.is_empty(), "take drains");
    }

    #[test]
    fn cancellation_follows_the_flag() {
        let flag = AtomicBool::new(false);
        let mock = MockChecker::none();
        let ctx = ScanContext::new(Some(&flag), &mock);
        assert!(!ctx.is_cancelled());
        flag.store(true, Ordering::Release);
        assert!(ctx.is_cancelled());
    }

    #[test]
    fn worker_shares_the_flag_records_apart_and_never_probes() {
        let flag = AtomicBool::new(false);
        let mock = MockChecker::none();
        let parent = ScanContext::new(Some(&flag), &mock);
        let worker = ScanContext::worker(parent.cancel_flag());
        worker.note_unreadable(Path::new("/a"), &io::ErrorKind::PermissionDenied.into());
        assert!(parent.take_findings().unreadable.is_empty());
        assert!(worker.app_running("Xcode").is_err());
        assert!(!worker.known_running("Xcode"));
        flag.store(true, Ordering::Release);
        assert!(worker.is_cancelled());
    }

    #[test]
    fn absorb_adds_counts_and_keeps_the_first_error() {
        let denied = || io::Error::from(io::ErrorKind::PermissionDenied);
        let other = || io::Error::other("later");
        let parent = ScanContext::unchecked();
        parent.note_unreadable(Path::new("/a"), &denied());
        parent.add_root(Path::new("/r1"));
        let worker = ScanContext::worker(None);
        worker.note_unreadable(Path::new("/a"), &other());
        worker.note_unreadable(Path::new("/a"), &other());
        worker.note_unreadable(Path::new("/b"), &other());
        worker.add_root(Path::new("/r2"));
        worker.note_size_upper_bound(Path::new("/b"));
        worker.note_shared_blocks(Path::new("/b"), SharedBlocks::default());
        worker.note_refused(Path::new("/c"), "why".into());
        // The same calls on one context are the reference.
        let one = ScanContext::unchecked();
        one.note_unreadable(Path::new("/a"), &denied());
        one.add_root(Path::new("/r1"));
        one.note_unreadable(Path::new("/a"), &other());
        one.note_unreadable(Path::new("/a"), &other());
        one.note_unreadable(Path::new("/b"), &other());
        one.add_root(Path::new("/r2"));
        one.note_size_upper_bound(Path::new("/b"));
        one.note_shared_blocks(Path::new("/b"), SharedBlocks::default());
        one.note_refused(Path::new("/c"), "why".into());
        parent.absorb(worker.take_findings());
        let merged = parent.take_findings();
        assert_eq!(merged, one.take_findings());
        assert_eq!(merged.unreadable[Path::new("/a")].entries, 3);
        assert_eq!(
            merged.unreadable[Path::new("/a")].first_error,
            denied().to_string()
        );
    }

    #[test]
    fn failed_probe_is_an_error_not_not_running() {
        let ctx = ScanContext::new(None, &FailingProbe);
        assert!(ctx.app_running("Xcode").is_err());
    }
}
