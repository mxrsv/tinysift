//! Startup files removed apps left behind: which are offered, and the move,
//! against fixture folders, the fake launchd and a Trash that is a folder.

use std::path::PathBuf;
use std::sync::Mutex;

use super::*;
use crate::clean::checked_execute::{ItemOutcome, SkipReason};
use crate::clean::finder_trash::{Trash, TrashError};
use crate::clean::protection::RuleScope;
use crate::clean::protection_store::ProtectionStore;
use crate::login_items::startup_files::{
    freeze, move_to_trash, MoveContext, StartupFile, StartupFilesReport,
};

type Hook<'a> = Box<dyn Fn(&Path) + Send + Sync + 'a>;

/// Moves into a folder of the fixture. `after` runs once a file has moved.
struct FolderTrash<'a> {
    folder: PathBuf,
    moved: Mutex<Vec<PathBuf>>,
    fails: bool,
    after: Option<Hook<'a>>,
}

impl Trash for FolderTrash<'_> {
    fn move_to_trash(&self, path: &Path) -> Result<(), TrashError> {
        if self.fails {
            return Err(TrashError::Failed("no".into()));
        }
        fs::rename(path, self.folder.join(path.file_name().unwrap())).unwrap();
        self.moved.lock().unwrap().push(path.to_path_buf());
        if let Some(after) = &self.after {
            after(path);
        }
        Ok(())
    }
}

struct World {
    fx: Fixture,
    mac: FakeMac,
    list: MemoryList,
    rules: ProtectionStore,
}

impl World {
    fn new() -> Self {
        let fx = Fixture::new();
        fx.app("Kept", "com.example.kept");
        let rules = ProtectionStore::at(fx.home().join("store/clean-protection"));
        Self {
            // A session always holds jobs; an empty table is one not read.
            mac: FakeMac::default().with(|s| {
                s.gui.insert("com.apple.Finder".into(), Some(1));
                let finder = "/System/Library/CoreServices/Finder.app";
                s.spotlight = vec![(finder.into(), "com.apple.finder".into())];
            }),
            list: MemoryList::with(&[]),
            fx,
            rules,
        }
    }

    fn env(&self) -> Env<'_> {
        self.fx.env(&self.mac, &self.list)
    }

    fn program(&self, app: &str) -> String {
        let root = &self.fx.roots.app_dirs[0];
        root.join(format!("{app}.app/Contents/MacOS/{app}"))
            .to_string_lossy()
            .into_owned()
    }

    /// A startup file whose app `Gone` is not there.
    fn left(&self, label: &str) -> PathBuf {
        self.fx.user_agent(label, &self.program("Gone"), "")
    }

    /// The labels offered now.
    fn offered(&self) -> Vec<String> {
        let mut labels: Vec<String> = discover_startup_files(&self.env())
            .items
            .into_iter()
            .filter(|i| i.removable)
            .filter_map(|i| i.label)
            .collect();
        labels.sort();
        labels
    }

    fn listed(&self, paths: &[&PathBuf]) -> Vec<StartupFile> {
        let ids: Vec<String> = paths.iter().map(|path| agent_id(path)).collect();
        freeze(&self.env(), &ids).unwrap()
    }

    fn trash<'a>(&self) -> FolderTrash<'a> {
        let folder = self.fx.home().join(".Trash");
        fs::create_dir_all(&folder).unwrap();
        FolderTrash {
            folder,
            moved: Mutex::default(),
            fails: false,
            after: None,
        }
    }

    fn run(&self, files: &[StartupFile], trash: &FolderTrash<'_>) -> StartupFilesReport {
        let policy = self.rules.lease().unwrap();
        move_to_trash(
            &self.env(),
            files,
            &MoveContext {
                home: &self.fx.home(),
                trash,
                policy: &policy,
            },
        )
    }

    /// Lists `path`, lets `change` happen, then moves: it must be skipped.
    fn skipped_after(&self, path: &PathBuf, change: impl FnOnce()) -> SkipReason {
        let files = self.listed(&[path]);
        change();
        let trash = self.trash();
        let report = self.run(&files, &trash);
        assert!(trash.moved.lock().unwrap().is_empty());
        match &report.results[0].outcome {
            ItemOutcome::Skipped(reason) => reason.clone(),
            other => panic!("{other:?}"),
        }
    }
}

#[test]
fn only_what_a_removed_app_left_in_the_users_folder_is_offered() {
    let w = World::new();
    w.left("dev.t.gone");
    w.fx.user_agent("dev.t.kept", &w.program("Kept"), "");
    // A helper outside the app, whose app is named by its id.
    let helper = w.fx.roots.global_agents.parent().unwrap().join("Gone/h");
    let named = "<key>AssociatedBundleIdentifiers</key><string>com.removed.gone</string>";
    w.fx.user_agent("dev.t.helper", &helper.to_string_lossy(), named);
    for folder in [&w.fx.roots.global_agents, &w.fx.roots.global_daemons] {
        let body = job("dev.t.admin", &w.program("Gone"), "");
        w.fx.put(folder, "dev.t.admin.plist", &body);
    }
    assert_eq!(w.offered(), ["dev.t.gone", "dev.t.helper"]);
    // A plain read never says so, and does not ask Spotlight.
    w.mac.calls.lock().unwrap().clear();
    assert!(discover(&w.env()).items.iter().all(|i| !i.removable));
    let calls = w.mac.calls.lock().unwrap();
    assert!(!calls.iter().any(|call| call.starts_with("mdfind")));
}

/// The app is not where its startup file says, and it is not gone.
#[test]
fn an_app_that_is_elsewhere_on_this_mac_keeps_its_file() {
    let w = World::new();
    w.left("dev.t.gone");
    let helper = w.fx.roots.global_agents.parent().unwrap().join("Gone/h");
    let named = "<key>AssociatedBundleIdentifiers</key><string>com.removed.paint</string>";
    w.fx.user_agent("org.t.helper", &helper.to_string_lossy(), named);
    let both = ["dev.t.gone", "org.t.helper"];
    assert_eq!(w.offered(), both);

    let with = |path: &str, id: &str| {
        let mut state = w.mac.state.lock().unwrap();
        state.spotlight.truncate(1);
        state.spotlight.push((path.into(), id.into()));
    };
    // Moved, under its name; then renamed, known by its vendor.
    with("/Users/x/Downloads/Gone.app", "net.other");
    assert_eq!(w.offered(), ["org.t.helper"]);
    with("/Volumes/Away/Moved.app", "dev.t.app");
    assert_eq!(w.offered(), ["org.t.helper"]);
    with("/Applications/Gone Old.app", "net.other");
    assert_eq!(w.offered(), ["org.t.helper"]);
    with("/Applications/A/B/Paint.app", "com.removed.paint");
    assert_eq!(w.offered(), ["dev.t.gone"]);
    with("/Applications/Else.app", "net.else");
    assert_eq!(w.offered(), both);

    // It runs, and Spotlight does not know it.
    let running = "application.com.removed.paint.1.2";
    let mut state = w.mac.state.lock().unwrap();
    state.gui.insert(running.into(), Some(8));
    drop(state);
    assert_eq!(w.offered(), ["dev.t.gone"]);

    // Spotlight lists nothing, so what is installed is not known.
    w.mac.state.lock().unwrap().spotlight.clear();
    assert!(w.offered().is_empty());
}

#[test]
fn anything_that_might_still_be_wanted_is_not_offered() {
    let w = World::new();
    let gone = w.program("Gone");
    let named = "<key>AssociatedBundleIdentifiers</key><string>com.example.gone</string>";
    // A helper app in a Library names no product; TinySift's own helper.
    let updater = w.fx.home().join("Library/Vendor/Updater.app/x");
    w.fx.user_agent("dev.t.updater", &updater.to_string_lossy(), "");
    let ours = "<key>AssociatedBundleIdentifiers</key><string>com.mxrsv.tinysift</string>";
    w.fx.user_agent("dev.t.ours", "/Library/Nowhere/ours", ours);
    // Nothing names an app.
    w.fx.user_agent("dev.t.nobody", "/Library/Nowhere/tool", "");
    // The app is gone, its program is not.
    let tool = w.fx.put(&w.fx.home().join("Library/Tools"), "tool", "x");
    w.fx.user_agent("dev.t.works", &tool.to_string_lossy(), named);
    // A build folder, a disk that is not connected, a way around the folder.
    let build = w.fx.home().join("code/Gone.app/Contents/MacOS/Gone");
    w.fx.user_agent("dev.t.build", &build.to_string_lossy(), "");
    w.fx.user_agent(
        "dev.t.disk",
        "/Volumes/Away/Gone.app/Contents/MacOS/Gone",
        "",
    );
    let around = format!("{}/../code/Gone.app/x", w.fx.roots.app_dirs[0].display());
    w.fx.user_agent("dev.t.around", &around, "");
    // Its label is an installed app's, or extends one, or is Apple's.
    for label in ["com.example.kept", "com.example.kept.helper", "com.Apple.x"] {
        w.fx.user_agent(label, &gone, "");
    }
    // It needs an administrator, runs now, or has no label of its own.
    let session = "<key>LimitLoadToSessionType</key><string>Background</string>";
    w.fx.user_agent("dev.t.background", &gone, session);
    w.left("dev.t.running");
    w.mac
        .state
        .lock()
        .unwrap()
        .gui
        .insert("dev.t.running".into(), Some(9));
    let agents = &w.fx.roots.user_agents;
    let unnamed = fake::xml(&format!("<key>Program</key><string>{gone}</string>"));
    w.fx.put(agents, "unnamed.plist", &unnamed);
    w.fx.put(agents, "empty.plist", &job("", &gone, ""));
    w.fx.put(agents, "slash.plist", &job("dev/t", &gone, ""));
    // A link to a file kept elsewhere.
    let real = w.fx.put(
        &w.fx.home().join("dotfiles"),
        "l.plist",
        &job("dev.t.link", &gone, ""),
    );
    std::os::unix::fs::symlink(real, agents.join("l.plist")).unwrap();
    assert_eq!(w.offered(), Vec::<String>::new());
}

#[test]
fn nothing_is_offered_when_launchd_or_the_app_folder_was_not_read() {
    let w = World::new();
    w.left("dev.t.gone");
    w.mac.state.lock().unwrap().gui.clear();
    assert!(w.offered().is_empty());

    let w = World::new();
    w.left("dev.t.gone");
    assert_eq!(w.offered(), ["dev.t.gone"]);
    fs::rename(&w.fx.roots.app_dirs[0], w.fx.home().join("away")).unwrap();
    assert!(w.offered().is_empty());
}

#[test]
fn a_folder_reached_through_a_link_offers_nothing() {
    let w = World::new();
    w.left("dev.t.gone");
    let agents = &w.fx.roots.user_agents;
    let real = w.fx.home().join("agents");
    fs::rename(agents, &real).unwrap();
    std::os::unix::fs::symlink(&real, agents).unwrap();
    assert!(w.offered().is_empty());
}

#[test]
fn a_listed_file_moves_and_launchd_forgets_its_job() {
    let w = World::new();
    let (loaded, idle) = (w.left("dev.t.loaded"), w.left("dev.t.idle"));
    {
        let mut state = w.mac.state.lock().unwrap();
        state.gui.insert("dev.t.loaded".into(), None);
        state
            .job_files
            .insert("dev.t.loaded".into(), loaded.clone());
    }
    turn_off(&w.env(), &SignatureCache::default(), &agent_id(&idle)).unwrap();
    assert_eq!(w.fx.store.read().unwrap().len(), 1);
    let before = w.mac.launchctl_writes().len();

    let files = w.listed(&[&loaded, &idle]);
    assert_eq!(files[0].app, "Gone");
    let trash = w.trash();
    let report = w.run(&files, &trash);
    assert!(report.stopped.is_none());
    for result in &report.results {
        assert_eq!(result.outcome, ItemOutcome::MovedToTrash);
        assert!(!result.still_loaded);
    }
    assert_eq!(*trash.moved.lock().unwrap(), [loaded, idle]);
    assert_eq!(
        w.mac.launchctl_writes()[before..],
        ["launchctl bootout gui/501/dev.t.loaded"]
    );
    // launchd still has it disabled, so the record of who did it stays.
    assert_eq!(w.fx.store.read().unwrap().len(), 1);
    assert!(w.offered().is_empty());
}

#[test]
fn a_job_launchd_read_from_another_file_is_left_alone() {
    let w = World::new();
    let path = w.left("dev.t.gone");
    let other = w.fx.roots.global_agents.join("dev.t.gone.plist");
    {
        let mut state = w.mac.state.lock().unwrap();
        state.gui.insert("dev.t.gone".into(), None);
        state.job_files.insert("dev.t.gone".into(), other);
    }
    let report = w.run(&w.listed(&[&path]), &w.trash());
    assert_eq!(report.results[0].outcome, ItemOutcome::MovedToTrash);
    assert!(!report.results[0].still_loaded);
    assert!(w.mac.launchctl_writes().is_empty());
}

#[test]
fn a_job_that_stays_loaded_is_told() {
    let w = World::new();
    let path = w.left("dev.t.gone");
    {
        let mut state = w.mac.state.lock().unwrap();
        state.gui.insert("dev.t.gone".into(), None);
        state.job_files.insert("dev.t.gone".into(), path.clone());
        state.failing.insert("bootout");
    }
    let report = w.run(&w.listed(&[&path]), &w.trash());
    assert_eq!(report.results[0].outcome, ItemOutcome::MovedToTrash);
    assert!(report.results[0].still_loaded);
}

#[test]
fn a_file_edited_during_the_run_stays() {
    let w = World::new();
    let (first, second) = (w.left("dev.t.a"), w.left("dev.t.b"));
    let files = w.listed(&[&first, &second]);
    let mut trash = w.trash();
    let edit = "<key>Nice</key><integer>1</integer>";
    trash.after = Some(Box::new(|_| {
        drop(w.fx.user_agent("dev.t.b", &w.program("Gone"), edit))
    }));
    let report = w.run(&files, &trash);
    assert!(matches!(
        report.results[1].outcome,
        ItemOutcome::Skipped(SkipReason::Changed)
    ));
    assert!(second.exists());
}

#[test]
fn what_changed_since_the_list_stays() {
    // The app is back.
    let w = World::new();
    let path = w.left("dev.t.gone");
    let back = || drop(w.fx.app("Gone", "com.example.gone"));
    assert_eq!(w.skipped_after(&path, back), SkipReason::Changed);

    // Another file under the same name, still left behind.
    let w = World::new();
    let path = w.left("dev.t.gone");
    let edited = || {
        drop(w.fx.user_agent(
            "dev.t.gone",
            &w.program("Gone"),
            "<key>Nice</key><integer>1</integer>",
        ))
    };
    assert_eq!(w.skipped_after(&path, edited), SkipReason::Changed);

    // It runs now.
    let w = World::new();
    let path = w.left("dev.t.gone");
    let runs = || {
        let mut state = w.mac.state.lock().unwrap();
        state.gui.insert("dev.t.gone".into(), Some(7));
    };
    assert_eq!(w.skipped_after(&path, runs), SkipReason::Changed);

    // The person keeps the file.
    let w = World::new();
    let path = w.left("dev.t.gone");
    let keep = || {
        let mut lease = w.rules.lease().unwrap();
        let revision = lease.snapshot().revision;
        lease.add(revision, &path, RuleScope::File).unwrap();
    };
    assert!(matches!(
        w.skipped_after(&path, keep),
        SkipReason::Kept { .. }
    ));
}

#[test]
fn an_app_that_comes_back_during_the_run_keeps_its_file() {
    let w = World::new();
    let (first, second) = (w.left("dev.t.a"), w.left("dev.t.b"));
    let files = w.listed(&[&first, &second]);
    let mut trash = w.trash();
    trash.after = Some(Box::new(|_| drop(w.fx.app("Gone", "com.example.gone"))));
    let report = w.run(&files, &trash);
    assert_eq!(report.results[0].outcome, ItemOutcome::MovedToTrash);
    assert_eq!(
        report.results[1].outcome,
        ItemOutcome::Skipped(SkipReason::Changed)
    );
    assert!(second.exists());
}

#[test]
fn a_refused_move_leaves_the_file_and_its_job() {
    let w = World::new();
    let path = w.left("dev.t.gone");
    {
        let mut state = w.mac.state.lock().unwrap();
        state.gui.insert("dev.t.gone".into(), None);
        state.job_files.insert("dev.t.gone".into(), path.clone());
    }
    let mut trash = w.trash();
    trash.fails = true;
    let report = w.run(&w.listed(&[&path]), &trash);
    assert!(matches!(
        report.results[0].outcome,
        ItemOutcome::Failed {
            source_present: true,
            ..
        }
    ));
    assert!(!report.results[0].still_loaded);
    assert!(w.mac.launchctl_writes().is_empty());
    assert!(path.exists());
}

#[test]
fn an_id_that_is_not_left_behind_freezes_nothing() {
    let w = World::new();
    let gone = agent_id(&w.left("dev.t.gone"));
    let kept = agent_id(&w.fx.user_agent("dev.t.kept", &w.program("Kept"), ""));
    for wrong in [kept, "gui:/etc/hosts".into(), String::new()] {
        assert!(freeze(&w.env(), &[gone.clone(), wrong]).is_err());
    }
}
