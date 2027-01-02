//! What apps that are no longer on this Mac left in `~/Library`, found by
//! bundle identifier. Read-only: moving any of it is
//! [`execute_checked_leftovers`](super::execute_checked_leftovers)' job, which
//! takes a scan made again for the run.
//!
//! The clean category `app-orphans` guesses from folder names. This scan
//! lists an app only when all of this holds, and leaves out the ones it
//! cannot tell:
//!
//! - the name is a valid bundle identifier and not one of macOS's own;
//! - nothing present has the same vendor, the identifier's first two labels, or
//!   three below a host many share ([`PresentApps`]). That covers most helpers and extensions; those with
//!   another vendor are read from inside the installed apps;
//! - the identifier was an app's, not a library's: it has a container or a
//!   saved window state, or settings and data under the same identifier;
//! - no installed command-line tool has a name the identifier gives the app or
//!   its vendor: `paint` and `com.acme.paint`;
//! - all of it could be read, and nothing in it changed for [`IDLE_DAYS`].
//!   One that fails this keeps every app of its vendor off the list: the rest
//!   may be its parts.
//!
//! A folder with a plain name joins the one listed app whose identifier names the
//! app so (`Notion` and `notion.id`), when nothing on this Mac goes by it and no
//! program is inside it.
//!
//! What fails only the vendor test, a gone app whose container holds documents,
//! and folders with a plain name that nothing explains, are told apart ([`UnsureLeftovers`]): they are for looking, and no
//! route moves them.
//!
//! An app on a disk that is not connected, or one outside the app folders that
//! Spotlight has not indexed and that is not running, can still be listed.

use std::collections::{BTreeMap, HashSet};
use std::ffi::OsStr;
use std::fs;
use std::io;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use rayon::prelude::*;

mod names;

use names::{installed_tools, join_folders, names_of, plain_folders, plain_name, system_parts};

use super::named::SHARED_NAMES;
use super::ownership::valid_bundle_id;
use super::AppEntry;
use crate::clean::fs_safe::{is_dir_safe, size_all_newest_checked};
use crate::clean::providers::app_orphans::{normalise, spotlight_bundle_ids};
use crate::clean::scan_context::ScanContext;
use crate::engine_error;
use crate::error::Result;
use crate::plist::{
    read_container_app, read_launch_argument_paths, read_launch_program, LaunchProgram,
};
use crate::runner::CommandRunner;

/// An app whose files changed within this many days may still be in use from
/// somewhere the scan cannot see, such as a drive that is not connected.
pub const IDLE_DAYS: i64 = 14;
const SECONDS_PER_DAY: i64 = 86_400;

/// Folders whose jobs name the app they belong to.
const SYSTEM_LAUNCH_DIRS: [&str; 2] = ["/Library/LaunchAgents", "/Library/LaunchDaemons"];
const USER_LAUNCH_DIR: &str = "Library/LaunchAgents";

/// What an entry of a place proves about the identifier it is named with.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Proof {
    /// macOS makes it for apps only.
    App,
    /// Apps keep settings there; some libraries and tools do too.
    Settings,
    /// Anything may write there under any identifier.
    Data,
}

struct Place {
    /// Under the home folder.
    folder: &'static str,
    /// What follows the identifier in the entry's name.
    suffix: &'static str,
    /// Whether the entry is a folder rather than a file.
    is_folder: bool,
    proof: Proof,
}

const fn place(folder: &'static str, suffix: &'static str, is_folder: bool, proof: Proof) -> Place {
    Place {
        folder,
        suffix,
        is_folder,
        proof,
    }
}

impl Place {
    /// The identifier an entry's name gives. A name with another place's
    /// suffix gives none: `x.y.savedState`.
    fn id_in<'a>(&self, name: &'a OsStr) -> Option<&'a str> {
        let id = name.to_str()?.strip_suffix(self.suffix)?;
        (valid_bundle_id(id) && !is_macos_own(id)).then_some(id)
    }
}

/// Reading another app's container without Full Disk Access makes macOS ask
/// the person, so it is read only when the caller says it may be.
const CONTAINERS: Place = place("Library/Containers", "", true, Proof::App);

/// Group containers are left out: apps share them.
const PLACES: [Place; 8] = [
    place("Library/Application Support", "", true, Proof::Data),
    place("Library/Caches", "", true, Proof::Data),
    place("Library/HTTPStorages", "", true, Proof::Data),
    place("Library/HTTPStorages", ".binarycookies", false, Proof::Data),
    place("Library/WebKit", "", true, Proof::Data),
    place("Library/Logs", "", true, Proof::Data),
    place("Library/Preferences", ".plist", false, Proof::Settings),
    place(
        "Library/Saved Application State",
        ".savedState",
        true,
        Proof::App,
    ),
];

/// Everything on this Mac by vendor, by app and by name: installed apps, running
/// programs and launch jobs.
#[derive(Debug, Default)]
pub struct PresentApps {
    vendors: HashSet<String>,
    /// The labels that name each app ([`app_key`]).
    apps: HashSet<String>,
    /// [`normalise`]d names a folder may have because of something present: the
    /// labels of every identifier and, from [`present_apps`], the names of apps,
    /// tools and parts of macOS.
    names: HashSet<String>,
    /// [`normalise`]d names of the command-line tools a person installed: one may
    /// keep its files under an identifier that nothing on this Mac declares.
    tools: HashSet<String>,
    /// Where apps, running programs and the programs of launch jobs are: a folder
    /// that holds one is in use, whatever it is called.
    programs: Vec<PathBuf>,
    /// Apps on this Mac whose identifier, or a helper's, could not be read:
    /// what they keep may be listed as a gone app's.
    pub unidentified: Vec<PathBuf>,
}

impl PresentApps {
    pub fn from_ids<I: IntoIterator<Item = S>, S: AsRef<str>>(ids: I) -> Self {
        let mut present = Self::default();
        for id in ids {
            let id = id.as_ref();
            present.vendors.extend(vendor(id));
            present.apps.insert(app_key(id));
            present.names.extend(id.split('.').map(normalise));
        }
        present
    }

    /// Whether the app of `id`, not only its vendor, is on this Mac.
    fn has(&self, id: &str) -> bool {
        let key = app_key(id);
        self.apps.contains(&key)
            || key
                .match_indices('.')
                .any(|(at, _)| self.apps.contains(&key[..at]))
    }

    /// These and the names of the apps at `paths`, from their file names alone.
    pub(crate) fn with_names_of<'a>(mut self, paths: impl Iterator<Item = &'a Path>) -> Self {
        self.names.extend(paths.filter_map(plain_name));
        self
    }

    /// Whether something on this Mac goes by the plain name `folder`.
    fn uses_name(&self, folder: &str) -> bool {
        self.names.contains(&normalise(folder))
    }

    /// Whether an app here may be the one called `name`, also renamed with more
    /// after it: `Foo Old`, `Foo 2`.
    pub(crate) fn goes_by(&self, name: &str) -> bool {
        let name = normalise(name);
        self.names.iter().any(|here| here.starts_with(&name))
    }

    /// Whether a program on this Mac is inside `folder`.
    fn runs_from(&self, folder: &Path) -> bool {
        self.programs.iter().any(|path| path.starts_with(folder))
    }

    /// Whether `path` holds a program on this Mac now, or is a folder with a
    /// plain name that something here goes by.
    pub(super) fn claims_path(&self, path: &Path) -> bool {
        let name = path.file_name().and_then(OsStr::to_str);
        self.runs_from(path)
            || (is_dir_safe(path)
                && name.is_some_and(|name| !valid_bundle_id(name) && self.uses_name(name)))
    }

    /// Whether an installed command-line tool goes by a label of `id`: `paintcli`
    /// and `com.robots.tools.paintcli`, `docker` and `com.docker.docker`. The first
    /// label of three or more is a domain's, and shared ones name a host.
    pub(super) fn has_tool_of(&self, id: &str) -> bool {
        let domain = usize::from(id.split('.').count() > 2);
        let mut labels = id.split('.').skip(domain);
        labels.any(|label| !is_shared_label(label) && self.tools.contains(&normalise(label)))
    }

    /// Whether something on this Mac has the vendor of `id`.
    pub(crate) fn claims(&self, id: &str) -> bool {
        vendor(id).is_none_or(|vendor| self.vendors.contains(&vendor))
    }
}

/// An identifier's first two labels, lowercased: identifiers are compared
/// without case. Three when the second names a host or a runtime, whose apps have
/// nothing else in common: `com.github.acme`, `com.electron.paint`.
pub(super) fn vendor(id: &str) -> Option<String> {
    let mut labels = id.split('.');
    let (first, second) = (labels.next()?, labels.next()?);
    if first.is_empty() || second.is_empty() {
        return None;
    }
    let is_shared = is_shared_label(second) || second.eq_ignore_ascii_case("electron");
    let mut vendor = format!("{first}.{second}");
    if let Some(third) = labels.next().filter(|_| is_shared) {
        vendor = format!("{vendor}.{third}");
    }
    Some(vendor.to_ascii_lowercase())
}

/// The labels of `id` that name an app, lowercased.
fn app_key(id: &str) -> String {
    let labels: Vec<&str> = id.split('.').take(app_labels(id)).collect();
    labels.join(".").to_ascii_lowercase()
}

/// Everything that shows an app is still on this Mac: `inventory` (the apps in
/// the app folders, with the bundles inside them), Spotlight's applications
/// anywhere, the apps it leaves out, plug-ins, what is running and the launch
/// jobs. `full_access` also reads running programs where macOS would ask the
/// person first. An error when Spotlight knows no app or a folder of jobs
/// cannot be read: every app would then look gone. Setting `cancel` ends it
/// early with a part result the caller must drop.
pub fn present_apps(
    home: &Path,
    inventory: &[AppEntry],
    runner: &dyn CommandRunner,
    full_access: bool,
    cancel: Option<&AtomicBool>,
) -> Result<PresentApps> {
    let spotlight = spotlight_bundle_ids(runner)?;
    if spotlight.ids.is_empty() {
        return Err(engine_error!(
            "Spotlight lists no apps, so what is installed is unknown"
        ));
    }
    let mut ids = spotlight.ids;
    let library = home.join("Library");
    let containers = ["Containers", "Group Containers"].map(|dir| library.join(dir));
    let is_contained = |path: &Path| containers.iter().any(|dir| path.starts_with(dir));
    // Spotlight takes a data folder named `com.acme.app` for an application.
    // Looking inside another app's container would make macOS ask.
    let is_data = |path: &Path| {
        path.starts_with(&library) && !((full_access || !is_contained(path)) && may_be_app(path))
    };
    let mut programs = spotlight.paths;
    // One with an identifier is a real application: it is not opened to tell.
    let data: HashSet<&PathBuf> = spotlight
        .unidentified
        .iter()
        .filter(|path| is_data(path))
        .collect();
    // Inside another app's container it was not opened to tell: it may be an
    // application, so its name counts. A container itself is none.
    let untold = data.iter().filter(|path| {
        !full_access
            && is_contained(path)
            && !containers.iter().any(|dir| path.parent() == Some(dir))
    });
    let mut names: HashSet<String> = untold.filter_map(|path| plain_name(path)).collect();
    programs.retain(|path| !data.contains(path));
    names.extend(programs.iter().filter_map(|app| plain_name(app)));
    if full_access {
        // Those outside the app folders; macOS's own are in their folders.
        let elsewhere = programs.par_iter().filter(|app| {
            !app.starts_with("/System") && !inventory.iter().any(|known| known.path == **app)
        });
        names.par_extend(elsewhere.flat_map_iter(|app| names_of(app, bundle_id(app))));
    }
    let mut unidentified: Vec<PathBuf> = spotlight.unidentified;
    unidentified.retain(|path| {
        if path.starts_with("/System") || inventory.iter().any(|app| path.starts_with(&app.path)) {
            return false;
        }
        if !full_access {
            return !is_contained(path) && !is_data(path);
        }
        // Spotlight has no identifier for some builds that name themselves, and
        // one it cannot tell would lock the whole list: their files say.
        // One that is not there may be on its way back, from an updater say.
        if fs::symlink_metadata(path).is_ok() && !may_be_app(path) {
            return false;
        }
        let (inside, told) = ids_of_app(path, None);
        ids.extend(inside);
        !told
    });
    let cancelled = || cancel.is_some_and(|flag| flag.load(Ordering::Acquire));
    let applications = Path::new(super::APPLICATIONS_DIR);
    let mut others = unindexed_apps(home, applications, &cancelled);
    for folder in [applications, &home.join("Applications")] {
        let (apps, unread) = apps_in_subfolders(folder, full_access);
        others.extend(apps);
        unidentified.extend(unread);
    }
    others.retain(|path| !inventory.iter().any(|app| app.path == *path));
    let listed = inventory
        .iter()
        .map(|app| (app.path.clone(), app.bundle_id.clone()));
    let found = others.into_iter().map(|app| {
        let id = bundle_id(&app);
        (app, id)
    });
    for (app, id) in found.chain(listed) {
        if cancelled() {
            break;
        }
        ids.extend(id.clone());
        names.extend(names_of(&app, id.clone()));
        programs.push(app.clone());
        // Apple's own hold only Apple's, and Xcode alone has thousands of folders.
        if !id.as_deref().is_some_and(is_macos_own) {
            let (inside, told) = ids_of_app(&app, id.as_deref());
            if !told {
                unidentified.push(app);
            }
            ids.extend(inside);
        }
    }
    let tools = installed_tools(home);
    // The link an app put there outlives it: `/usr/local/bin/code`. Without
    // `full_access` a link is not followed, and nothing may be moved.
    let tool_names = tools
        .par_iter()
        .filter(|tool| !(full_access && leads_to_nothing(tool)))
        .filter_map(|tool| plain_name(tool))
        .collect();
    let parts = system_parts();
    names.extend(
        tools
            .iter()
            .chain(&parts)
            .filter_map(|tool| plain_name(tool)),
    );
    names.extend(SHARED_NAMES.iter().map(|name| normalise(name)));
    let running = crate::processes::running_executables();
    names.extend(running.iter().filter_map(|exe| plain_name(exe)));
    programs.extend(running.iter().cloned());
    let (running, unread) = running_bundle_ids(home, &running, full_access);
    ids.extend(running);
    unidentified.extend(unread);
    for library in [Path::new("/Library"), &library] {
        let (plug_ins, unread) = plug_in_ids(library, full_access);
        ids.extend(plug_ins);
        unidentified.extend(unread);
    }
    let system_dirs = SYSTEM_LAUNCH_DIRS.map(PathBuf::from);
    for dir in system_dirs.iter().chain([&home.join(USER_LAUNCH_DIR)]) {
        for job in launch_jobs(dir)? {
            ids.push(job.label);
            programs.extend(job.programs);
        }
    }
    unidentified.sort();
    unidentified.dedup();
    let mut present = PresentApps::from_ids(ids);
    present.names.extend(names);
    present.tools = tool_names;
    if full_access {
        // A tool in `/usr/local/bin` is often a link to where it is.
        let links: Vec<PathBuf> = programs
            .par_iter()
            .chain(&tools)
            .chain(&parts)
            .filter_map(|path| fs::canonicalize(path).ok().filter(|real| real != path))
            .collect();
        programs.extend(links);
    }
    present.programs = programs;
    present.unidentified = unidentified;
    Ok(present)
}

/// Whether the program of a launch job is known to be gone: the job outlived its
/// app. One on a disk that is not connected may come back, and so may one that a
/// link leads to.
pub(crate) fn is_gone(program: &Path) -> bool {
    let is_link = |path: &Path| fs::symlink_metadata(path).is_ok_and(|meta| meta.is_symlink());
    program.is_absolute()
        && !program.ancestors().any(is_link)
        && !program.starts_with("/Volumes")
        && fs::metadata(program).is_err_and(|e| {
            matches!(
                e.kind(),
                io::ErrorKind::NotFound | io::ErrorKind::NotADirectory
            )
        })
}

/// Whether `tool` is a link to a program that is gone ([`is_gone`]). One that
/// passes through a disk that is not connected may come back.
fn leads_to_nothing(tool: &Path) -> bool {
    let mut at = tool.to_path_buf();
    for hops in 0..MAX_LINKS {
        let Ok(to) = fs::read_link(&at) else {
            return hops > 0 && is_gone(&at);
        };
        at = at.parent().unwrap_or(Path::new("/")).join(to);
        // `..` is not resolved, so the folder is looked for anywhere.
        if at.iter().any(|part| part == "Volumes") {
            return false;
        }
    }
    false
}
/// As many as macOS itself follows.
const MAX_LINKS: usize = 32;

struct LaunchJob {
    /// The name of its file, which is its identifier by convention.
    label: String,
    /// What it runs, and the paths it is given: a shell's script.
    programs: Vec<PathBuf>,
}

/// The launch jobs in `dir` without those whose program is gone. A missing
/// folder has none.
fn launch_jobs(dir: &Path) -> Result<Vec<LaunchJob>> {
    let unread = |e: io::Error| engine_error!("cannot read {}: {e}", dir.display());
    let entries = match fs::read_dir(dir) {
        Ok(entries) => entries,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Vec::new()),
        Err(e) => return Err(unread(e)),
    };
    let mut jobs = Vec::new();
    for entry in entries {
        let entry = entry.map_err(unread)?;
        let name = entry.file_name();
        if let Some(label) = name.to_str().and_then(|name| name.strip_suffix(".plist")) {
            let program = match read_launch_program(&entry.path()) {
                LaunchProgram::Runs(program) => Some(program),
                _ => None,
            };
            if !program.as_deref().is_some_and(is_gone) {
                jobs.push(LaunchJob {
                    label: label.to_string(),
                    programs: program
                        .into_iter()
                        .chain(read_launch_argument_paths(&entry.path()))
                        .collect(),
                });
            }
        }
    }
    Ok(jobs)
}

/// Folders of the home where tools keep whole apps that Spotlight leaves out.
const TOOL_APP_DIRS: [&str; 2] = ["Library/Application Support", "Library/Caches"];
/// How far below such a folder an app is looked for:
/// `~/.cache/puppeteer/chrome/<version>/<build>/X.app` is five down.
const TOOL_APP_DEPTH: usize = 5;
/// Folders of many small parts and no app.
const NO_APPS_INSIDE: [&str; 3] = [".git", "_cacache", "node_modules"];

/// The apps Spotlight does not index: in a hidden folder of the home or of
/// `applications`, and in [`TOOL_APP_DIRS`]. The Trash is left out: an app
/// there is gone, and macOS asks before it is read. So is macOS's own data,
/// where Contacts' folder makes it ask too. Links are not followed.
fn unindexed_apps(
    home: &Path,
    applications: &Path,
    cancelled: &(dyn Fn() -> bool + Sync),
) -> Vec<PathBuf> {
    let subfolders = |folder: &Path| -> Vec<PathBuf> {
        let entries = fs::read_dir(folder).into_iter().flatten().flatten();
        entries
            .filter(|entry| entry.file_type().is_ok_and(|kind| kind.is_dir()))
            .map(|entry| entry.path())
            .collect()
    };
    let is_hidden = |path: &PathBuf| {
        let name = path.file_name().and_then(OsStr::to_str);
        name.is_some_and(|name| name.starts_with('.') && name != ".Trash")
    };
    let hidden = [home, applications]
        .into_iter()
        .flat_map(|root| subfolders(root).into_iter().filter(is_hidden));
    let mut folders: Vec<PathBuf> = hidden
        .chain(TOOL_APP_DIRS.map(|dir| home.join(dir)))
        .collect();
    let list = |folder: &PathBuf| match cancelled() {
        true => Vec::new(),
        false => subfolders(folder),
    };
    // Tens of thousands of folders on a developer's Mac.
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(4)
        .thread_name(|i| format!("tiny-unindexed-apps-{i}"))
        .build()
        .ok();
    let mut apps = Vec::new();
    for _ in 0..TOOL_APP_DEPTH {
        let below: Vec<PathBuf> = match &pool {
            Some(pool) => pool.install(|| folders.par_iter().flat_map_iter(list).collect()),
            None => folders.iter().flat_map(list).collect(),
        };
        let (found, rest): (Vec<_>, Vec<_>) = below
            .into_iter()
            .partition(|path| path.extension() == Some(OsStr::new("app")) && is_bundle(path));
        apps.extend(found);
        folders = rest.into_iter().filter(|path| !is_skipped(path)).collect();
    }
    apps
}

/// The apps in the folders of `applications`, one level down, which can be
/// links to where Spotlight does not look, and the folders that could not be
/// read. Links are followed only with `full_access`: they can lead where macOS
/// would ask. One that leads nowhere is an unplugged drive's or a stale one.
fn apps_in_subfolders(applications: &Path, full_access: bool) -> (Vec<PathBuf>, Vec<PathBuf>) {
    let is_app = |path: &Path| path.extension() == Some(OsStr::new("app"));
    let leads_nowhere = |e: &io::Error| {
        matches!(
            e.kind(),
            io::ErrorKind::NotFound | io::ErrorKind::NotADirectory
        ) || e.raw_os_error() == Some(libc::ELOOP)
    };
    let mut unread = Vec::new();
    let mut folders = |folder: &Path, wanted: &dyn Fn(&Path) -> bool| -> Vec<PathBuf> {
        let entries = match fs::read_dir(folder) {
            Ok(entries) => entries,
            Err(e) => {
                if !leads_nowhere(&e) {
                    unread.push(folder.to_path_buf());
                }
                return Vec::new();
            }
        };
        let mut found = Vec::new();
        for entry in entries {
            let Ok((path, kind)) = entry.and_then(|e| Ok((e.path(), e.file_type()?))) else {
                unread.push(folder.to_path_buf());
                continue;
            };
            if !wanted(&path) {
                continue;
            }
            if kind.is_dir() {
                found.push(path);
            } else if kind.is_symlink() && full_access {
                match fs::metadata(&path) {
                    Ok(meta) if meta.is_dir() => found.push(path),
                    Err(e) if !leads_nowhere(&e) => unread.push(path),
                    _ => {}
                }
            }
        }
        found
    };
    let mut apps = Vec::new();
    for folder in folders(applications, &|path| !is_app(path)) {
        apps.extend(folders(&folder, &is_app));
    }
    apps.retain(|app| may_be_app(app));
    (apps, unread)
}

fn is_skipped(folder: &Path) -> bool {
    let name = folder.file_name().and_then(OsStr::to_str);
    name.is_none_or(|name| {
        name == "AddressBook" || is_macos_own(name) || NO_APPS_INSIDE.contains(&name)
    })
}

/// Whether a folder is an app and not data named like one.
fn is_bundle(folder: &Path) -> bool {
    ["Contents/Info.plist", "Info.plist"]
        .iter()
        .any(|plist| folder.join(plist).is_file())
}

/// Whether `folder` is an app or cannot be looked at to tell. One only named like
/// an app has none of these parts.
fn may_be_app(folder: &Path) -> bool {
    ["Contents", "Wrapper", "Info.plist"].iter().any(|part| {
        !fs::symlink_metadata(folder.join(part)).is_err_and(|e| {
            matches!(
                e.kind(),
                io::ErrorKind::NotFound | io::ErrorKind::NotADirectory
            )
        })
    })
}

/// Whether a bundle's plist could be read, so that one without an identifier
/// has none. A linked plist is not read.
fn can_read_plist(bundle: &Path) -> bool {
    ["Contents/Info.plist", "Info.plist"].iter().any(|plist| {
        let plist = bundle.join(plist);
        fs::symlink_metadata(&plist).is_ok_and(|meta| meta.is_file())
            && fs::File::open(&plist).is_ok()
    })
}

/// How far below an app its helpers are looked for:
/// `Contents/Frameworks/X.framework/Versions/A/Helpers/Y.app` is six down.
const HELPER_DEPTH: usize = 6;

/// The identifiers of an app and of the apps, extensions and services inside
/// it, and whether all of them could be read. Links are not followed.
pub(super) fn bundle_ids_inside(app: &Path) -> (Vec<String>, bool) {
    let mut complete = true;
    let mut ids: Vec<String> = bundle_id(app).into_iter().collect();
    let mut folders = vec![(app.to_path_buf(), 0)];
    while let Some((folder, depth)) = folders.pop() {
        let Ok(entries) = fs::read_dir(&folder) else {
            complete = false;
            continue;
        };
        for entry in entries {
            let Ok(entry) = entry else {
                complete = false;
                continue;
            };
            if !entry.file_type().is_ok_and(|kind| kind.is_dir()) {
                continue;
            }
            let path = entry.path();
            let extension = path.extension().and_then(OsStr::to_str);
            if matches!(extension, Some("app" | "appex" | "xpc" | "systemextension")) {
                match bundle_id(&path) {
                    Some(id) => ids.push(id),
                    None => complete = false,
                }
            }
            if depth < HELPER_DEPTH {
                folders.push((path, depth + 1));
            }
        }
    }
    (ids, complete)
}

/// The identifiers of an app and of what is inside it, and whether they tell all:
/// every part could be read and the app names itself, or `known` does.
fn ids_of_app(app: &Path, known: Option<&str>) -> (Vec<String>, bool) {
    let (inside, complete) = bundle_ids_inside(app);
    // An iPhone or iPad app keeps its bundle, and its identifier, in `Wrapper`.
    let own = known.is_some()
        || bundle_id(app).is_some()
        || (app.join("Wrapper").is_dir() && !inside.is_empty());
    (inside, complete && own)
}

/// A bundle's identifier, from a Mac bundle's `Contents` or, for an iPhone or
/// iPad app, its top level.
fn bundle_id(bundle: &Path) -> Option<String> {
    ["Contents/Info.plist", "Info.plist"]
        .iter()
        .find_map(|plist| crate::plist::read_string(&bundle.join(plist), "CFBundleIdentifier"))
}

/// Whether macOS itself put `path` there. The data volume, which holds what the
/// person installed, is mounted below `/System` too.
fn is_on_system_volume(path: &Path) -> bool {
    path.starts_with("/System") && !path.starts_with("/System/Volumes/Data")
}

/// Folders of the home that macOS may ask about before a program reads them.
const ASKED_ABOUT: [&str; 4] = ["Desktop", "Documents", "Downloads", "Library"];

/// The identifier of every bundle the programs `running` lie in, a helper's
/// and its app's, and the apps none could be read for. macOS's own without one
/// are not told: they name no other vendor. Without `full_access`, programs in
/// a folder macOS may ask about, or on another disk, are left to Spotlight.
fn running_bundle_ids(
    home: &Path,
    running: &[PathBuf],
    full_access: bool,
) -> (Vec<String>, Vec<PathBuf>) {
    let asks = |exe: &Path| {
        exe.starts_with("/Volumes")
            || ASKED_ABOUT
                .iter()
                .any(|dir| exe.starts_with(home.join(dir)))
    };
    let folders: HashSet<&Path> = running
        .iter()
        .filter(|exe| full_access || !asks(exe))
        .filter_map(|exe| exe.parent())
        .collect();
    let (mut ids, mut unread) = (HashSet::new(), Vec::new());
    for folder in folders {
        let bundles = || folder.ancestors().filter(|f| f.extension().is_some());
        let inside: Vec<String> = bundles().filter_map(bundle_id).collect();
        let app = bundles().find(|f| f.extension() == Some(OsStr::new("app")));
        if let (true, Some(app)) = (inside.is_empty(), app) {
            if !is_on_system_volume(app) {
                unread.push(app.to_path_buf());
            }
        }
        ids.extend(inside);
    }
    (ids.into_iter().collect(), unread)
}

/// Folders of `/Library` and `~/Library` that hold installed software that is
/// no app and that Spotlight's applications leave out.
const PLUG_IN_DIRS: [&str; 10] = [
    "Audio/Plug-Ins",
    "Extensions",
    "Input Methods",
    "Internet Plug-Ins",
    "Java/JavaVirtualMachines",
    "PreferencePanes",
    "QuickLook",
    "Screen Savers",
    "Spotlight",
    "SystemExtensions",
];
/// `Audio/Plug-Ins/VST3/<vendor>/X.vst3` is three down.
const PLUG_IN_DEPTH: usize = 3;

/// The identifiers of the plug-ins in a `Library` folder, and what could not be
/// read. A plug-in without an identifier names no vendor and is passed over, as
/// is a hidden folder, where macOS stages its own. A plug-in, or a folder of
/// them, may be a link, as Homebrew's Java is; it is followed only with
/// `full_access`, since it can lead where macOS would ask.
fn plug_in_ids(library: &Path, full_access: bool) -> (Vec<String>, Vec<PathBuf>) {
    let (mut ids, mut unread) = (Vec::new(), Vec::new());
    let mut folders: Vec<(PathBuf, usize)> = PLUG_IN_DIRS
        .iter()
        .map(|dir| (library.join(dir), 1))
        .collect();
    while let Some((folder, depth)) = folders.pop() {
        let entries = match fs::read_dir(&folder) {
            Ok(entries) => entries,
            Err(e) if e.kind() == io::ErrorKind::NotFound => continue,
            Err(_) => {
                unread.push(folder);
                continue;
            }
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let is_folder = entry.file_type().is_ok_and(|kind| {
                kind.is_dir() || (kind.is_symlink() && full_access && path.is_dir())
            });
            if !is_folder || entry.file_name().as_encoded_bytes().starts_with(b".") {
                continue;
            }
            if is_bundle(&path) {
                match bundle_id(&path) {
                    Some(id) => ids.push(id),
                    None if !can_read_plist(&path) => unread.push(path),
                    None => {}
                }
            } else if depth < PLUG_IN_DEPTH {
                folders.push((path, depth + 1));
            }
        }
    }
    (ids, unread)
}

/// One file or folder a gone app left.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GoneItem {
    pub path: PathBuf,
    pub size: u64,
}

/// One app that is gone and what it left.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GoneApp {
    /// The labels all its identifiers share: its own, or the start of its
    /// parts' when only those are left.
    pub bundle_id: String,
    /// What it was called, when its container or a folder of its own says so.
    pub name: Option<String>,
    /// Largest first; its helpers' and extensions' included.
    pub items: Vec<GoneItem>,
    pub size: u64,
    /// Unix seconds.
    pub last_changed: i64,
}

/// Why something is only shown.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UnsureWhy {
    /// The app is gone, but something else of the vendor named here is on this Mac and
    /// may use what it left.
    VendorPresent(String),
    /// Nothing on this Mac goes by the folder's name, and nothing proves an app.
    NameOnly,
    /// The app is gone, and its container has files where an app keeps what the
    /// person made ([`holds_documents`]).
    HoldsDocuments,
}

/// What may be left over, for looking only.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UnsureLeftovers {
    /// `None` for a folder known only by its name.
    pub bundle_id: Option<String>,
    pub name: Option<String>,
    /// Largest first.
    pub items: Vec<GoneItem>,
    pub size: u64,
    /// Unix seconds.
    pub last_changed: i64,
    pub why: UnsureWhy,
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct GoneApps {
    /// Largest first.
    pub apps: Vec<GoneApp>,
    /// Largest first. Never part of what a run can move.
    pub unsure: Vec<UnsureLeftovers>,
    /// Places that could not be read in full. An app found there may be
    /// missing: one whose last change is unknown is not listed.
    pub unread_places: Vec<PathBuf>,
    /// A place, or an entry in it, could not be looked at at all. What it
    /// holds may be a listed app's and have changed yesterday, so nothing
    /// listed may be moved.
    pub unlisted: bool,
}

/// Finds the apps that are gone from `home`. `with_containers` also reads the
/// other apps' containers. Setting `cancel` ends it early with a part result
/// the caller must drop.
pub fn find_gone_apps(
    home: &Path,
    present: &PresentApps,
    with_containers: bool,
    now: i64,
    cancel: Option<&AtomicBool>,
) -> GoneApps {
    let mut found: Vec<Found> = Vec::new();
    let mut unread_places = Vec::new();
    let mut unlisted = false;
    let places = PLACES.iter().chain(with_containers.then_some(&CONTAINERS));
    for place in places {
        let folder = home.join(place.folder);
        if let Err(e) = fs::symlink_metadata(&folder) {
            if e.kind() == io::ErrorKind::NotFound {
                continue;
            }
        }
        // A link is not followed, so what it leads to is unknown.
        let is_folder = is_dir_safe(&folder);
        let listing = ScanContext::worker(cancel);
        if is_folder {
            found.extend(entries_of_gone(place, &folder, present, &listing));
        }
        if !is_folder || !listing.take_findings().unreadable.is_empty() {
            unread_places.push(folder);
            unlisted = true;
        }
    }

    let (siblings, found): (Vec<Found>, Vec<Found>) = found
        .into_iter()
        .partition(|found| present.claims(&found.id));
    // An app can have installed others in its own folder, which stay with it. It
    // still says that its vendor is in use. So does one a tool has the name of.
    let (held, mut kept): (Vec<Group>, Vec<Group>) = groups(found).into_iter().partition(|group| {
        let mut found = group.found.iter();
        found.any(|found| present.runs_from(&found.path) || present.has_tool_of(&found.id))
    });
    let mut in_use: HashSet<Option<String>> = held.iter().map(|group| vendor(&group.id)).collect();
    // What proves no app makes no row, but a recent change in it still says
    // that its vendor is in use.
    let vendors: HashSet<Option<String>> = kept
        .iter()
        .filter(|group| group.was_an_app)
        .map(|group| vendor(&group.id))
        .collect();
    let unlisted_groups;
    (kept, unlisted_groups) = kept
        .into_iter()
        .partition(|group| vendors.contains(&vendor(&group.id)));
    let (siblings, unproven): (Vec<Group>, Vec<Group>) = groups(siblings)
        .into_iter()
        .partition(|group| group.was_an_app);

    let listing = ScanContext::worker(cancel);
    let folders = plain_folders(home, present, &listing);
    let others: Vec<&Group> = [&held, &unlisted_groups, &siblings, &unproven]
        .into_iter()
        .flatten()
        .collect();
    unlisted |= !listing.take_findings().unreadable.is_empty();
    let unexplained = join_folders(&mut kept, &others, folders)
        .into_iter()
        .filter(|folder| folder.in_support)
        .map(|folder| Group {
            id: folder.found.id.clone(),
            was_an_app: false,
            name: Some(folder.found.id.clone()),
            found: vec![folder.found],
        });
    let listed: Vec<(Group, Standing)> = kept
        .into_iter()
        .map(|group| (group, Standing::Gone))
        .chain(siblings.into_iter().map(|group| (group, Standing::Sibling)))
        .chain(unexplained.map(|group| (group, Standing::Unexplained)))
        .collect();

    let paths: Vec<&Path> = listed
        .iter()
        .flat_map(|(group, _)| group.found.iter().map(|found| found.path.as_path()))
        .collect();
    let sizing = ScanContext::worker(cancel);
    let mut measured = size_all_newest_checked(&paths, &sizing).into_iter();
    let unreadable = sizing.take_findings().unreadable;
    let mut apps: Vec<GoneApp> = Vec::new();
    let mut unsure: Vec<UnsureLeftovers> = Vec::new();
    for (group, standing) in listed {
        let mut sized: Vec<(u64, i64, PathBuf)> = group
            .found
            .into_iter()
            .zip(measured.by_ref())
            .map(|(found, (size, newest))| (size, newest.unwrap_or(found.changed), found.path))
            .collect();
        sized.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.2.cmp(&b.2)));
        let unread: Vec<PathBuf> = sized
            .iter()
            .filter(|(.., path)| unreadable.contains_key(path))
            .filter_map(|(.., path)| path.parent().map(Path::to_path_buf))
            .collect();
        let last_changed = sized.iter().map(|(_, at, _)| *at).max().unwrap_or(now);
        let is_idle = now - last_changed >= IDLE_DAYS * SECONDS_PER_DAY;
        let former = sized.iter().find_map(|(.., path)| former_app(path));
        // Kept somewhere no list of apps reaches.
        let is_back = former.as_deref().is_some_and(is_bundle);
        if !unread.is_empty() || !is_idle || is_back {
            if standing == Standing::Gone {
                unread_places.extend(unread);
                in_use.insert(vendor(&group.id));
            }
            continue;
        }
        let name = former
            .as_deref()
            .and_then(Path::file_stem)
            .map(|name| name.to_string_lossy().into_owned())
            .or(group.name);
        let size = sized.iter().map(|(size, ..)| size).sum();
        let items: Vec<GoneItem> = sized
            .into_iter()
            .map(|(size, _, path)| GoneItem { path, size })
            .collect();
        let why = match standing {
            Standing::Gone if !group.was_an_app => continue,
            Standing::Gone if items.iter().any(|item| holds_documents(&item.path)) => {
                UnsureWhy::HoldsDocuments
            }
            Standing::Gone => {
                apps.push(GoneApp {
                    bundle_id: group.id,
                    name,
                    items,
                    size,
                    last_changed,
                });
                continue;
            }
            Standing::Sibling => UnsureWhy::VendorPresent(vendor_name(&group.id)),
            Standing::Unexplained if size < MIN_UNEXPLAINED_BYTES => continue,
            Standing::Unexplained => UnsureWhy::NameOnly,
        };
        unsure.push(UnsureLeftovers {
            bundle_id: group.was_an_app.then_some(group.id),
            name,
            items,
            size,
            last_changed,
            why,
        });
    }
    apps.retain(|app| !in_use.contains(&vendor(&app.bundle_id)));
    unsure.retain(|one| {
        let id = one.bundle_id.as_deref();
        one.why != UnsureWhy::HoldsDocuments || !in_use.contains(&id.and_then(vendor))
    });
    apps.sort_by(|a, b| {
        b.size
            .cmp(&a.size)
            .then_with(|| a.bundle_id.cmp(&b.bundle_id))
    });
    unsure.sort_by(|a, b| {
        let key = |one: &UnsureLeftovers| (one.bundle_id.clone(), one.name.clone());
        b.size.cmp(&a.size).then_with(|| key(a).cmp(&key(b)))
    });
    unread_places.sort();
    unread_places.dedup();
    GoneApps {
        apps,
        unsure,
        unread_places,
        unlisted,
    }
}

/// What the scan knows of a group's app.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Standing {
    /// Nothing of its vendor is on this Mac.
    Gone,
    /// It is gone, and something else of its vendor is not.
    Sibling,
    /// A folder with a plain name nothing goes by.
    Unexplained,
}

/// Smaller folders nothing explains are not worth a look, and are many.
const MIN_UNEXPLAINED_BYTES: u64 = 10_000_000;

/// The path of the app a container in [`CONTAINERS`] was made for.
fn former_app(container: &Path) -> Option<PathBuf> {
    if !container.parent()?.ends_with(CONTAINERS.folder) {
        return None;
    }
    read_container_app(&container.join(".com.apple.containermanagerd.metadata.plist"))
        .filter(|app| app.is_absolute() && app.extension() == Some(OsStr::new("app")))
}

/// What macOS makes in every container's `Data`, which stands for the home. The
/// other folders it makes there are links to the home's own, or `Documents`.
const CONTAINER_PARTS: [&str; 3] = ["Library", "SystemData", "tmp"];
/// Where macOS keeps documents a person never saved.
const UNSAVED_DOCUMENTS: &str = "Library/Autosave Information";

/// Whether `container`, one in [`CONTAINERS`], has something a person can see where
/// they would see it in their home: a drawing, a recording, a virtual machine. One
/// that cannot be read may have. What an app keeps below `Library` cannot be told
/// from its own data.
fn holds_documents(container: &Path) -> bool {
    if !container
        .parent()
        .is_some_and(|parent| parent.ends_with(CONTAINERS.folder))
    {
        return false;
    }
    let data = container.join("Data");
    has_visible(&data.join(UNSAVED_DOCUMENTS), &|_| true)
        || has_visible(&data, &|entry| {
            let is_part = CONTAINER_PARTS
                .iter()
                .any(|part| entry.file_name() == *part);
            !is_part
                && entry.file_type().map_or(true, |kind| {
                    !kind.is_symlink() && (!kind.is_dir() || has_visible(&entry.path(), &|_| true))
                })
        })
}

/// Whether `folder` has an entry that is not hidden and that `counts`, or cannot be
/// read to tell. A link or a missing folder has none.
fn has_visible(folder: &Path, counts: &dyn Fn(&fs::DirEntry) -> bool) -> bool {
    if fs::symlink_metadata(folder).is_ok_and(|meta| !meta.is_dir()) {
        return false;
    }
    match fs::read_dir(folder) {
        Ok(mut entries) => entries.any(|entry| {
            entry.map_or(true, |entry| {
                !entry.file_name().as_encoded_bytes().starts_with(b".") && counts(&entry)
            })
        }),
        Err(e) => e.kind() != io::ErrorKind::NotFound,
    }
}

/// The label that names the vendor of `id`: `adobe` in `com.adobe.xd`.
fn vendor_name(id: &str) -> String {
    let vendor = vendor(id).unwrap_or_default();
    vendor.rsplit('.').next().unwrap_or_default().to_string()
}

fn groups(found: Vec<Found>) -> Vec<Group> {
    by_app(found)
        .into_iter()
        .map(|found| Group {
            id: shared_labels(&found),
            was_an_app: was_an_app(&found),
            name: None,
            found,
        })
        .collect()
}

/// An entry of a place, named with a bundle identifier.
#[derive(Debug)]
struct Found {
    id: String,
    path: PathBuf,
    proof: Proof,
    /// The entry's own modification time, for a folder that holds no file.
    changed: i64,
}

/// What one app, or something that may be none, left.
struct Group {
    id: String,
    was_an_app: bool,
    /// What a folder of its own is called.
    name: Option<String>,
    found: Vec<Found>,
}

/// The entries of `folder` of apps that are not in `present`, those of a vendor
/// that is included. Names are read
/// before anything else: Preferences can hold a hundred thousand files that
/// name no app.
fn entries_of_gone(
    place: &Place,
    folder: &Path,
    present: &PresentApps,
    listing: &ScanContext<'_>,
) -> Vec<Found> {
    let entries = match fs::read_dir(folder) {
        Ok(entries) => entries,
        Err(e) => {
            listing.note_unreadable(folder, &e);
            return Vec::new();
        }
    };
    let mut found = Vec::new();
    for entry in entries {
        let entry = match entry {
            Ok(entry) => entry,
            Err(e) => {
                listing.note_unreadable(folder, &e);
                continue;
            }
        };
        let name = entry.file_name();
        let Some(id) = place.id_in(&name).filter(|id| !present.has(id)) else {
            continue;
        };
        let path = entry.path();
        match fs::symlink_metadata(&path) {
            Ok(meta)
                if (if place.is_folder {
                    meta.is_dir()
                } else {
                    meta.is_file()
                }) =>
            {
                found.push(Found {
                    id: id.to_string(),
                    proof: place.proof,
                    changed: meta.mtime(),
                    path,
                });
            }
            Ok(_) => {}
            Err(e) => listing.note_unreadable(folder, &e),
        }
    }
    found
}

/// macOS's own names, `com.apple.` also behind a prefix (`group.com.apple.`).
pub(super) fn is_macos_own(id: &str) -> bool {
    format!(".{}.", id.to_ascii_lowercase()).contains(".com.apple.")
}

/// Second labels that name a host or a country's domain, not a vendor:
/// `com.github.acme.Paint`, `uk.co.acme.Paint`.
const SHARED_SECOND_LABELS: [&str; 10] = [
    "github", "gitlab", "ac", "co", "com", "edu", "gov", "ne", "net", "org",
];

fn is_shared_label(label: &str) -> bool {
    SHARED_SECOND_LABELS
        .iter()
        .any(|shared| shared.eq_ignore_ascii_case(label))
}

/// How many labels name an app: `com.acme.Paint`. What follows names a part or
/// an edition of it.
pub(super) fn app_labels(id: &str) -> usize {
    match id.split('.').nth(1) {
        Some(second) if is_shared_label(second) => 4,
        _ => 3,
    }
}

/// Groups by app, without case: identifiers that share the labels that name an
/// app, or that extend a shorter one found.
fn by_app(found: Vec<Found>) -> Vec<Vec<Found>> {
    let ids: HashSet<String> = found
        .iter()
        .map(|found| found.id.to_ascii_lowercase())
        .collect();
    let mut groups: BTreeMap<String, Vec<Found>> = BTreeMap::new();
    for found in found {
        let id = found.id.to_ascii_lowercase();
        let named_by = app_labels(&id);
        let app = id
            .match_indices('.')
            .enumerate()
            .map(|(dots, (at, _))| (dots + 1, &id[..at]))
            .find(|(labels, shorter)| *labels == named_by || ids.contains(*shorter))
            .map_or(id.as_str(), |(_, shorter)| shorter)
            .to_string();
        groups.entry(app).or_default().push(found);
    }
    groups.into_values().collect()
}

/// The labels the identifiers of `found` all start with, as the first writes them.
fn shared_labels(found: &[Found]) -> String {
    let mut shared: Vec<&str> = found
        .first()
        .map_or_else(Vec::new, |first| first.id.split('.').collect());
    for other in found {
        let same = shared
            .iter()
            .zip(other.id.split('.'))
            .take_while(|(a, b)| a.eq_ignore_ascii_case(b))
            .count();
        shared.truncate(same);
    }
    shared.join(".")
}

/// Whether one identifier in `found` proves it was an app's. The settings of
/// one library and the data of another prove nothing.
fn was_an_app(found: &[Found]) -> bool {
    let has = |id: &str, proof| {
        found
            .iter()
            .any(|found| found.proof == proof && found.id.eq_ignore_ascii_case(id))
    };
    found.iter().any(|one| {
        one.proof == Proof::App || (one.proof == Proof::Settings && has(&one.id, Proof::Data))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;
    use std::time::{Duration, SystemTime};

    const NOW: i64 = 1_800_000_000;
    const OLD: i64 = NOW - 30 * SECONDS_PER_DAY;

    struct Home(tempfile::TempDir);

    impl Home {
        fn new() -> Self {
            Self(tempfile::tempdir().unwrap())
        }

        fn path(&self, below: &str) -> PathBuf {
            self.0.path().join("Library").join(below)
        }

        /// A file of `len` bytes last changed at `at`.
        fn file(&self, below: &str, len: usize, at: i64) {
            let path = self.path(below);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(&path, vec![1; len]).unwrap();
            let time = SystemTime::UNIX_EPOCH + Duration::from_secs(at.try_into().unwrap());
            fs::File::options()
                .write(true)
                .open(&path)
                .unwrap()
                .set_modified(time)
                .unwrap();
        }

        fn scan(&self, present: &[&str]) -> GoneApps {
            self.scan_with(present, true)
        }

        fn scan_with(&self, present: &[&str], containers: bool) -> GoneApps {
            let present = PresentApps::from_ids(present);
            find_gone_apps(self.0.path(), &present, containers, NOW, None)
        }

        fn ids(&self, present: &[&str]) -> Vec<String> {
            let apps = self.scan(present).apps;
            apps.into_iter().map(|app| app.bundle_id).collect()
        }
    }

    #[test]
    fn a_gone_app_is_one_row_with_everything_it_left() {
        let home = Home::new();
        home.file("Containers/org.acme.Paint/Data/Library/a", 9_000, OLD);
        home.file(
            "Containers/org.acme.Paint.Widget/Data/Library/b",
            10,
            OLD + 5,
        );
        home.file("Preferences/org.acme.paint.plist", 10, OLD);
        home.file("HTTPStorages/org.acme.Paint.binarycookies", 10, OLD);
        let scan = home.scan(&["com.other.App"]);
        assert_eq!(scan.apps.len(), 1);
        let app = &scan.apps[0];
        assert!(app.bundle_id.eq_ignore_ascii_case("org.acme.Paint"));
        assert_eq!(app.items.len(), 4);
        assert_eq!(app.items[0].path, home.path("Containers/org.acme.Paint"));
        assert!(app.size >= 9_000);
        assert_eq!(app.last_changed, OLD + 5);
        assert!(scan.unread_places.is_empty());
    }

    #[test]
    fn anything_present_from_the_same_vendor_keeps_an_app_off_the_list() {
        let home = Home::new();
        home.file("Containers/org.acme.Paint/Data/Library/a", 10, OLD);
        for present in [
            "org.acme.Paint",
            "ORG.ACME.PAINT",
            "org.acme.Paint.helper",
            "org.acme.Draw",
            "org.acme",
        ] {
            assert!(home.ids(&[present]).is_empty(), "{present}");
        }
        assert_eq!(home.ids(&["org.acmecorp.Draw"]), ["org.acme.Paint"]);
    }

    /// Adobe XD is gone and Photoshop is not: shown with the reason, never listed
    /// as what a run can move.
    #[test]
    fn a_gone_app_whose_vendor_is_still_here_is_only_shown() {
        let home = Home::new();
        home.file("Containers/com.acme.Draw/Data/Library/a", 9_000, OLD);
        home.file("Caches/com.acme.Draw.Share/a", 10, OLD);
        home.file("Containers/com.acme.Fresh/Data/Library/a", 10, NOW);
        // Nothing proves these an app.
        home.file("Caches/com.acme.updater/a", 10, OLD);
        home.file("Containers/com.acme.Paint.Share/Data/Library/a", 10, OLD);
        let scan = home.scan(&["com.acme.Paint"]);
        assert!(scan.apps.is_empty());
        assert_eq!(scan.unsure.len(), 1, "{:?}", scan.unsure);
        let shown = &scan.unsure[0];
        assert_eq!(shown.bundle_id.as_deref(), Some("com.acme.Draw"));
        assert_eq!(shown.items.len(), 2);
        assert_eq!(shown.why, UnsureWhy::VendorPresent("acme".into()));
        // What the vendor keeps in use says nothing about the vendor's gone apps
        // once nothing of it is here.
        assert!(home.scan(&["com.other.App"]).unsure.is_empty());
    }

    #[test]
    fn apps_that_share_only_a_host_or_a_runtime_are_no_vendors() {
        for (gone, other, same) in [
            (
                "com.github.author.Paint",
                "com.github.other.Draw",
                "com.github.author.Draw",
            ),
            (
                "com.electron.paint",
                "com.electron.draw",
                "com.electron.paint.helper",
            ),
        ] {
            let home = Home::new();
            home.file(&format!("Containers/{gone}/Data/Library/a"), 10, OLD);
            assert_eq!(home.ids(&[other]), [gone]);
            assert!(home.ids(&[same]).is_empty(), "{same}");
        }
    }

    #[test]
    fn a_folder_with_a_plain_name_joins_the_one_app_whose_identifier_has_it() {
        let home = Home::new();
        home.file("Preferences/org.acme.Paint-Box.plist", 10, OLD);
        home.file("Caches/org.acme.Paint-Box/a", 10, OLD);
        home.file("Application Support/Paint Box/a", 9_000, OLD);
        home.file("Logs/Paint Box/a", 10, OLD);
        home.file("Application Support/Paint Box 2/a", 10, OLD);
        home.file("Application Support/Box/a", 10, OLD);
        let scan = home.scan(&["com.other.App"]);
        assert_eq!(scan.apps.len(), 1);
        assert_eq!(scan.apps[0].name.as_deref(), Some("Paint Box"));
        assert_eq!(scan.apps[0].items.len(), 4);
        assert_eq!(
            scan.apps[0].items[0].path,
            home.path("Application Support/Paint Box")
        );
        // Something here goes by the name.
        let scan = home.scan(&["net.site.paintbox"]);
        assert_eq!(scan.apps[0].items.len(), 2);
        assert_eq!(scan.apps[0].name, None);
        // A recent change in the folder keeps the whole app off the list.
        home.file("Application Support/Paint Box/b", 10, NOW);
        assert!(home.ids(&["com.other.App"]).is_empty());
    }

    #[test]
    fn a_folder_two_apps_or_a_kind_of_app_could_name_joins_none() {
        let home = Home::new();
        home.file("Containers/org.acme.Paint/Data/Library/a", 10, OLD);
        home.file("Containers/org.acme.Draw/Data/Library/a", 10, OLD);
        home.file("Containers/net.site.Desktop/Data/Library/a", 10, OLD);
        home.file("Containers/com.kept.Zoomer/Data/Library/a", 10, OLD);
        for folder in ["Acme", "Desktop", "Zoomer"] {
            home.file(&format!("Application Support/{folder}/a"), 10, OLD);
        }
        let scan = home.scan(&["com.kept.App"]);
        assert_eq!(scan.apps.len(), 3);
        assert!(scan.apps.iter().all(|app| app.items.len() == 1));
    }

    /// The label that names the app, or its maker where that says nothing.
    #[test]
    fn only_the_label_of_the_app_itself_names_its_folder() {
        for (id, folder, joins) in [
            ("notion.id", "Notion", true),
            ("com.figma.Desktop", "Figma", true),
            ("com.github.author.Paint", "Paint", true),
            ("com.acme.Paint", "Acme", false),
            ("com.acme.Paint.Backup", "Backup", false),
            ("com.acme.Paint.Brushes", "Brushes", false),
            ("com.github.Beta", "Beta", false),
        ] {
            let home = Home::new();
            home.file(&format!("Containers/{id}/Data/Library/a"), 10, OLD);
            home.file(&format!("Application Support/{folder}/a"), 10, OLD);
            let scan = home.scan(&["net.other.App"]);
            assert_eq!(scan.apps.len(), 1, "{id}");
            assert_eq!(scan.apps[0].items.len() == 2, joins, "{id} and {folder}");
        }
        // The first label of what is here counts as a name too.
        let home = Home::new();
        home.file("Containers/net.syncthing.gui/Data/Library/a", 10, OLD);
        home.file("Application Support/Syncthing/a", 10, OLD);
        assert_eq!(home.scan(&["net.other.App"]).apps[0].items.len(), 2);
        assert_eq!(home.scan(&["syncthing.agent"]).apps[0].items.len(), 1);
    }

    #[test]
    fn a_folder_that_holds_a_program_or_games_joins_nothing() {
        let home = Home::new();
        home.file(
            "Saved Application State/com.valve.steam.savedState/a",
            10,
            OLD,
        );
        home.file("Application Support/Steam/steamapps/common/G/data", 10, OLD);
        home.file("Containers/com.acme.Paint/Data/Library/a", 10, OLD);
        home.file("Application Support/Paint/bin/tool", 10, OLD);
        let mut present = PresentApps::from_ids(["net.other.App"]);
        let scan = |present: &PresentApps| {
            let apps = find_gone_apps(home.0.path(), present, true, NOW, None).apps;
            apps.iter().map(|app| app.items.len()).sum::<usize>()
        };
        // Paint's folder and not Steam's.
        assert_eq!(scan(&present), 3);
        let folder = home.path("Application Support/Paint");
        assert!(!present.claims_path(&folder));
        present.programs.push(folder.join("bin/tool"));
        assert_eq!(scan(&present), 2);
        assert!(present.claims_path(&folder));
        // Under the identifier too: the launcher is gone, a game it installed is not.
        let named = home.path("Containers/com.acme.Paint");
        present.programs = vec![named.join("Data/Game.app")];
        assert_eq!(scan(&present), 1);
        assert!(present.claims_path(&named));
    }

    /// An app kept for the program inside its folder still speaks for its vendor
    /// and for its name.
    #[test]
    fn an_app_kept_for_a_program_inside_keeps_what_it_would_have_kept() {
        let home = Home::new();
        home.file("Containers/com.acme.Tool/Data/Library/a", 10, OLD);
        home.file("Application Support/com.acme.Tool/bin/tool", 10, OLD);
        home.file("Containers/com.acme.Paint/Data/Library/a", 10, OLD);
        home.file("Containers/org.other.Tool/Data/Library/a", 10, OLD);
        home.file("Application Support/Tool/a", 10, OLD);
        let mut present = PresentApps::from_ids(["net.third.App"]);
        let program = home.path("Application Support/com.acme.Tool/bin/tool");
        present.programs.push(program);
        let scan = find_gone_apps(home.0.path(), &present, true, NOW, None);
        let listed: Vec<_> = scan
            .apps
            .iter()
            .map(|app| (app.bundle_id.as_str(), app.items.len()))
            .collect();
        assert_eq!(listed, [("org.other.Tool", 1)]);
    }

    /// A tool declares no identifier, so its name is all that ties it to its files.
    #[test]
    fn an_installed_tool_keeps_what_goes_by_its_name() {
        let home = Home::new();
        for id in [
            "com.robots.paintcli",
            "com.robots.Other",
            "org.tools.kit.paintcli",
            // One row with the next, named by the shorter.
            "net.wharf",
            "net.wharf.paintcli",
            "zz.paintcli.app",
        ] {
            home.file(&format!("Application Support/{id}/a"), 10, OLD);
            home.file(&format!("Preferences/{id}.plist"), 10, OLD);
        }
        home.file("Containers/org.acme.Gone/Data/Library/a", 10, OLD);
        home.file("Containers/com.github.wharf/Data/Library/a", 10, OLD);
        home.file("Containers/uk.far.away/Data/Library/a", 10, OLD);
        // The folder of a temporary directory is behind a link on macOS.
        let root = fs::canonicalize(home.0.path()).unwrap();
        let bin = root.join(".local/bin");
        fs::create_dir_all(&bin).unwrap();
        for tool in ["paint-cli", "github", "com"] {
            fs::write(bin.join(tool), "").unwrap();
        }
        // What a gone app put there leads nowhere.
        symlink("../../Gone.app/gone", bin.join("gone")).unwrap();
        // The disk behind a chain of links may come back.
        symlink("/Volumes/NotHere/away", root.join("middle")).unwrap();
        symlink("../../middle", bin.join("away")).unwrap();
        symlink("loop", bin.join("loop")).unwrap();
        let runner = crate::clean::runner::test_support::MockRunner::new().with_exit(
            "mdfind",
            &crate::clean::providers::app_orphans::MDFIND_ARGS,
            0,
            "/Applications/A.app   kMDItemCFBundleIdentifier = net.other.App\n",
        );
        let listed = |full_access| {
            let present = present_apps(&root, &[], &runner, full_access, None).unwrap();
            assert!(present.has_tool_of("com.robots.PaintCLI"));
            let apps = find_gone_apps(&root, &present, true, NOW, None).apps;
            let mut ids: Vec<_> = apps.into_iter().map(|app| app.bundle_id).collect();
            ids.sort();
            ids
        };
        assert_eq!(listed(true), ["com.github.wharf", "org.acme.Gone"]);
        assert_eq!(listed(false), ["com.github.wharf"]);
    }

    #[test]
    fn a_large_idle_folder_nothing_explains_is_only_shown() {
        let home = Home::new();
        let large = usize::try_from(MIN_UNEXPLAINED_BYTES).unwrap() + 1;
        home.file("Application Support/OldRecorder/a", large, OLD);
        home.file("Application Support/Small/a", 10, OLD);
        home.file("Application Support/Fresh/a", large, NOW);
        home.file("Application Support/Kept/a", large, OLD);
        home.file("Application Support/.hidden/a", large, OLD);
        home.file("Application Support/Ünder/a", large, OLD);
        home.file("Caches/OldCache/a", large, OLD);
        symlink(
            home.path("Caches/OldCache"),
            home.path("Application Support/Link"),
        )
        .unwrap();
        let scan = home.scan(&["com.other.kept"]);
        assert!(scan.apps.is_empty());
        assert_eq!(scan.unsure.len(), 1, "{:?}", scan.unsure);
        assert_eq!(scan.unsure[0].name.as_deref(), Some("OldRecorder"));
        assert_eq!(scan.unsure[0].bundle_id, None);
        assert_eq!(scan.unsure[0].why, UnsureWhy::NameOnly);
    }

    #[test]
    #[cfg(target_os = "macos")]
    fn a_container_names_its_app_and_tells_when_that_is_still_there() {
        let home = Home::new();
        home.file("Containers/org.acme.Paint/Data/Library/a", 10, OLD);
        let app = home.0.path().join("Tools/Paint Pro.app");
        let record =
            home.path("Containers/org.acme.Paint/.com.apple.containermanagerd.metadata.plist");
        let text = format!(
            "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>MCMMetadataInfo</key><dict><key>SandboxProfileDataValidationInfo</key><dict><key>Parameters</key><dict><key>application_bundle</key><string>{}</string></dict></dict></dict></dict></plist>",
            app.display()
        );
        home.file(
            "Containers/org.acme.Paint/.com.apple.containermanagerd.metadata.plist",
            1,
            OLD,
        );
        fs::write(&record, text).unwrap();
        let old = SystemTime::UNIX_EPOCH + Duration::from_secs(OLD.try_into().unwrap());
        let file = fs::File::options().write(true).open(&record).unwrap();
        file.set_modified(old).unwrap();
        let scan = home.scan(&["com.other.App"]);
        assert_eq!(scan.apps[0].name.as_deref(), Some("Paint Pro"));
        fs::create_dir_all(app.join("Contents")).unwrap();
        fs::write(app.join("Contents/Info.plist"), "x").unwrap();
        assert!(home.ids(&["com.other.App"]).is_empty());
    }

    /// What the person made is never offered to be moved with an app's settings.
    #[test]
    fn a_gone_app_whose_container_holds_documents_is_only_shown() {
        let home = Home::new();
        home.file("Preferences/org.acme.Paint.plist", 5, OLD);
        home.file("Containers/org.acme.Paint/Data/Library/a", 10, OLD);
        home.file("Containers/org.acme.Paint/Data/Documents/.DS_Store", 1, OLD);
        // macOS links the others to the home's own.
        let pictures = home.0.path().join("Pictures");
        fs::create_dir_all(&pictures).unwrap();
        fs::write(pictures.join("cat.png"), "x").unwrap();
        symlink(
            &pictures,
            home.path("Containers/org.acme.Paint/Data/Pictures"),
        )
        .unwrap();
        assert_eq!(home.ids(&["com.other.App"]), ["org.acme.Paint"]);

        for folder in [
            "Documents/Mine.drawing",
            "Movies/Mine",
            "Drawings/Mine",
            "Mine.drawing",
            "Library/Autosave Information/Unsaved.drawing",
        ] {
            let made = format!("Containers/org.acme.Paint/Data/{folder}/a");
            home.file(&made, 1_000, OLD);
            let scan = home.scan(&["com.other.App"]);
            assert!(scan.apps.is_empty(), "{folder}");
            let [shown] = &scan.unsure[..] else {
                panic!("{folder}: {:?}", scan.unsure);
            };
            assert_eq!(shown.why, UnsureWhy::HoldsDocuments);
            assert_eq!(shown.bundle_id.as_deref(), Some("org.acme.Paint"));
            assert_eq!(shown.items.len(), 2);
            fs::remove_dir_all(home.path(&made).parent().unwrap()).unwrap();
        }

        // One of its vendor in use says it may not be gone.
        home.file("Containers/org.acme.Paint/Data/Documents/a", 1, OLD);
        home.file("Caches/org.acme.Draw/b", 1, NOW);
        assert_eq!(home.scan(&["com.other.App"]), GoneApps::default());
    }

    #[test]
    fn names_that_are_no_gone_apps_are_left_out() {
        let home = Home::new();
        for name in [
            "com.apple.Notes",
            "group.com.apple.notes",
            "AddressBook",
            "3F2504E0-4F89-11D3-9A0C-0305E82C3301",
            "org.acme.My App",
        ] {
            home.file(&format!("Containers/{name}/Data/Library/a"), 10, OLD);
        }
        home.file("Group Containers/org.acme.Shared/a", 10, OLD);
        // A file where the place holds folders, and the reverse.
        home.file("Containers/org.acme.File", 10, OLD);
        home.file("Preferences/org.acme.Folder.plist/a", 10, OLD);
        assert_eq!(home.ids(&["com.other.App"]), Vec::<String>::new());
    }

    #[test]
    fn data_alone_or_settings_alone_do_not_prove_an_app() {
        let home = Home::new();
        home.file("Caches/com.crash.sdk/a", 10, OLD);
        home.file("Application Support/com.crash.sdk/a", 10, OLD);
        home.file("Preferences/io.tool.cli.plist", 10, OLD);
        // Settings of one library, data of two others.
        home.file("Logs/net.lib.sdk/a", 10, OLD);
        home.file("Preferences/net.lib.sdk.core.plist", 10, OLD);
        home.file("Caches/net.lib.sdk.net/a", 10, OLD);
        home.file("Preferences/org.acme.Paint.plist", 10, OLD);
        home.file("Caches/org.acme.Paint/a", 10, OLD);
        home.file(
            "Saved Application State/net.site.Draw.savedState/a",
            10,
            OLD,
        );
        let mut ids = home.ids(&["com.other.App"]);
        ids.sort();
        assert_eq!(ids, ["net.site.Draw", "org.acme.Paint"]);
    }

    #[test]
    fn a_recent_change_anywhere_keeps_an_app_off_the_list() {
        let home = Home::new();
        let edge = NOW - IDLE_DAYS * SECONDS_PER_DAY;
        home.file("Containers/org.acme.Paint/Data/Library/a", 10, OLD);
        home.file("Preferences/org.acme.Paint.plist", 10, edge + 1);
        assert!(home.ids(&["com.other.App"]).is_empty());
        home.file("Preferences/org.acme.Paint.plist", 10, edge);
        assert_eq!(home.ids(&["com.other.App"]), ["org.acme.Paint"]);
    }

    #[test]
    fn an_app_that_may_be_in_use_keeps_its_vendors_other_parts_off_the_list() {
        let home = Home::new();
        home.file("Containers/org.acme.Paint/Data/Library/a", 10, NOW);
        home.file("Containers/org.acme.PaintHelper/Data/Library/a", 10, OLD);
        home.file("Containers/net.site.Draw/Data/Library/a", 10, OLD);
        assert_eq!(home.ids(&["com.other.App"]), ["net.site.Draw"]);
    }

    #[test]
    fn a_recent_change_in_data_that_proves_no_app_still_keeps_its_vendor_off_the_list() {
        for recent in ["org.acme.paint.core", "org.acme.Other"] {
            let home = Home::new();
            home.file("Containers/org.acme.paint.Share/Data/Library/a", 10, OLD);
            assert_eq!(home.ids(&["com.other.App"]), ["org.acme.paint.Share"]);
            home.file(&format!("Caches/{recent}/a"), 10, NOW);
            assert!(home.ids(&["com.other.App"]).is_empty(), "{recent}");
        }
    }

    #[test]
    fn parts_and_editions_of_one_app_are_one_row() {
        let home = Home::new();
        for id in [
            // Only parts are left.
            "org.acme.paint-pro.Share",
            "org.acme.paint-pro.Preview",
            // An edition, its part, and a part of another edition.
            "net.site.draw.mas",
            "net.site.draw.mas.Focus",
            "net.site.draw.Focus",
            // One part alone keeps its whole name.
            "org.lone.Writer.Widget",
            // Two apps of one author, on a host and under a country's domain.
            "com.github.author.One",
            "com.github.author.Two",
            "uk.co.maker.One",
            "uk.co.maker.Two",
        ] {
            home.file(&format!("Containers/{id}/Data/Library/a"), 10, OLD);
        }
        let mut ids = home.ids(&["com.other.App"]);
        ids.sort();
        assert_eq!(
            ids,
            [
                "com.github.author.One",
                "com.github.author.Two",
                "net.site.draw",
                "org.acme.paint-pro",
                "org.lone.Writer.Widget",
                "uk.co.maker.One",
                "uk.co.maker.Two",
            ]
        );
    }

    #[test]
    fn containers_are_read_only_when_allowed() {
        let home = Home::new();
        home.file("Containers/org.acme.Paint/Data/Library/a", 10, OLD);
        assert!(home.scan_with(&["com.other.App"], false).apps.is_empty());
    }

    #[test]
    fn links_are_not_followed() {
        let home = Home::new();
        home.file("Elsewhere/org.acme.Paint/a", 10, OLD);
        fs::create_dir_all(home.path("Containers")).unwrap();
        symlink(
            home.path("Elsewhere/org.acme.Paint"),
            home.path("Containers/org.acme.Paint"),
        )
        .unwrap();
        symlink(home.path("Elsewhere"), home.path("Saved Application State")).unwrap();
        assert!(home.ids(&["com.other.App"]).is_empty());
    }

    #[test]
    fn a_place_that_cannot_be_listed_is_told_from_an_app_that_cannot_be_read() {
        use std::os::unix::fs::PermissionsExt;
        let home = Home::new();
        home.file("Caches/net.site.Draw/a", 10, OLD);
        home.file("Preferences/net.site.Draw.plist", 10, OLD);
        home.file("Containers/net.site.Draw/Data/Library/a", 10, NOW);
        let containers = home.path("Containers");
        let mode =
            |bits| fs::set_permissions(&containers, fs::Permissions::from_mode(bits)).unwrap();
        mode(0o000);
        let scan = home.scan(&["com.other.App"]);
        mode(0o755);
        // Its recent change was not seen.
        assert_eq!(scan.apps.len(), 1);
        assert!(scan.unlisted);
        assert_eq!(scan.unread_places, [containers]);

        let home = Home::new();
        home.file("Containers/net.site.Draw/Data/Library/a", 10, OLD);
        assert!(!home.scan(&["com.other.App"]).unlisted);
        symlink(home.path("Elsewhere"), home.path("Caches")).unwrap();
        assert!(home.scan(&["com.other.App"]).unlisted);
    }

    #[test]
    #[cfg(target_os = "macos")]
    fn a_running_program_names_its_app_and_an_unreadable_one_is_told() {
        let home = Home::new();
        let plist = |app: &str, id: &str| {
            let contents = home.0.path().join(app).join("Contents");
            fs::create_dir_all(&contents).unwrap();
            let text = format!(
                "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>{id}</string></dict></plist>"
            );
            fs::write(contents.join("Info.plist"), text).unwrap();
        };
        plist("Downloads/Pad.app", "io.pad.App");
        let exe = |app: &str| home.0.path().join(app).join("Contents/MacOS/x");
        let running = [
            exe("Downloads/Pad.app"),
            exe("Downloads/Odd.app"),
            home.0.path().join("Downloads/tool"),
        ];
        let (ids, unread) = running_bundle_ids(home.0.path(), &running, true);
        assert_eq!(ids, ["io.pad.App"]);
        assert_eq!(unread, [home.0.path().join("Downloads/Odd.app")]);
        // macOS would ask before these are read.
        let (ids, unread) = running_bundle_ids(home.0.path(), &running, false);
        assert!(ids.is_empty() && unread.is_empty());
    }

    #[test]
    fn a_running_part_of_macos_without_an_identifier_is_not_told() {
        let home = Home::new();
        // `liquiddetectiond.app` runs from there with no identifier.
        let odd = |folder: &str| Path::new(folder).join("TinySiftTestOdd.app");
        let system = odd("/System/Library/CoreServices");
        let data = odd("/System/Volumes/Data/Applications");
        let running = [&system, &data].map(|app| app.join("Contents/MacOS/x"));
        let (ids, unread) = running_bundle_ids(home.0.path(), &running, false);
        assert!(ids.is_empty());
        assert_eq!(unread, [data]);
    }

    #[test]
    #[cfg(target_os = "macos")]
    fn installed_plug_ins_are_found() {
        let home = Home::new();
        for (bundle, id) in [
            ("PreferencePanes/A.prefPane", "org.pane.A"),
            ("Audio/Plug-Ins/VST3/Maker/B.vst3", "org.sound.B"),
            ("Java/JavaVirtualMachines/c.jdk", "net.java.c"),
        ] {
            let contents = home.path(bundle).join("Contents");
            fs::create_dir_all(&contents).unwrap();
            let text = format!(
                "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>{id}</string></dict></plist>"
            );
            fs::write(contents.join("Info.plist"), text).unwrap();
        }
        let links = home.path("QuickLook");
        fs::create_dir_all(&links).unwrap();
        let elsewhere = home.0.path().join("linked");
        fs::rename(home.path("Java/JavaVirtualMachines/c.jdk"), &elsewhere).unwrap();
        symlink(&elsewhere, links.join("c.jdk")).unwrap();
        // A whole folder of plug-ins kept somewhere else.
        let moved = home.0.path().join("sounds");
        fs::rename(home.path("Audio/Plug-Ins/VST3"), &moved).unwrap();
        symlink(&moved, home.path("Audio/Plug-Ins/VST3")).unwrap();
        fs::create_dir_all(home.path("PreferencePanes/.staging")).unwrap();
        let close = |path: &Path, bits| {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(path, fs::Permissions::from_mode(bits)).unwrap();
        };
        let staging = home.path("PreferencePanes/.staging");
        close(&staging, 0o000);
        let (mut ids, unread) = plug_in_ids(&home.path(""), true);
        ids.sort();
        assert_eq!(ids, ["net.java.c", "org.pane.A", "org.sound.B"]);
        assert!(unread.is_empty());
        let (ids, _) = plug_in_ids(&home.path(""), false);
        assert_eq!(ids, ["org.pane.A"]);

        use crate::clean::runner::test_support::MockRunner;
        let maker = home.path("Audio/Plug-Ins/Closed");
        let linked = home.0.path().join("store/Z.app/Contents");
        fs::create_dir_all(&linked).unwrap();
        let text = "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>zq.linked.Z</string></dict></plist>";
        fs::write(linked.join("Info.plist"), text).unwrap();
        // An iPad app and a folder only named like an app lock nothing.
        let store = home.0.path().join("store");
        fs::create_dir_all(store.join("Pad.app/Wrapper/Pad.app")).unwrap();
        fs::copy(
            linked.join("Info.plist"),
            store.join("Pad.app/Wrapper/Pad.app/Info.plist"),
        )
        .unwrap();
        fs::create_dir_all(store.join("Notes.app/text")).unwrap();
        let shut = home.0.path().join("Applications/Shut");
        fs::create_dir_all(&shut).unwrap();
        close(&shut, 0o000);
        // Links that are no app, and a link to itself, lock nothing.
        symlink(shut.join("x"), store.join("logs")).unwrap();
        let loops = home.0.path().join("Applications/Loop");
        symlink(&loops, &loops).unwrap();
        // An app whose insides are closed is no folder only named like one.
        let closed = home.0.path().join("Applications/Games/Closed.app");
        fs::create_dir_all(closed.join("Contents")).unwrap();
        close(&closed.join("Contents"), 0o000);
        // A plug-in whose plist is a link has no identifier that can be read.
        let pane = home.path("PreferencePanes/L.prefPane");
        fs::create_dir_all(pane.join("Contents")).unwrap();
        symlink(linked.join("Info.plist"), pane.join("Contents/Info.plist")).unwrap();
        fs::create_dir_all(home.0.path().join("Applications")).unwrap();
        symlink(
            home.0.path().join("store"),
            home.0.path().join("Applications/Linked Apps"),
        )
        .unwrap();
        fs::create_dir_all(&maker).unwrap();
        close(&maker, 0o000);
        let runner = MockRunner::new().with_exit(
            "mdfind",
            &crate::clean::providers::app_orphans::MDFIND_ARGS,
            0,
            "/Applications/A.app   kMDItemCFBundleIdentifier = com.other.App\n",
        );
        let present = present_apps(home.0.path(), &[], &runner, true, None).unwrap();
        let (behind_link, _) = apps_in_subfolders(&home.0.path().join("Applications"), false);
        close(&maker, 0o755);
        close(&shut, 0o755);
        close(&closed.join("Contents"), 0o755);
        close(&staging, 0o755);
        assert!(present.claims("org.pane.Other"));
        assert!(present.claims("zq.linked.Other"));
        assert_eq!(behind_link, std::slice::from_ref(&closed));
        for unread in [&maker, &shut, &pane, &closed] {
            assert!(present.unidentified.contains(unread), "{unread:?}");
        }
        let apps = home.0.path().join("Applications/Linked Apps");
        assert!(!present.unidentified.iter().any(|p| p.starts_with(&apps)));
        assert!(!present.unidentified.contains(&loops));
    }

    #[test]
    fn launch_jobs_name_their_apps_and_a_missing_folder_has_none() {
        let home = Home::new();
        home.file("LaunchAgents/org.acme.Paint.agent.plist", 1, OLD);
        home.file("LaunchAgents/notes.txt", 1, OLD);
        let jobs = launch_jobs(&home.path("LaunchAgents")).unwrap();
        let labels: Vec<&str> = jobs.iter().map(|job| job.label.as_str()).collect();
        assert_eq!(labels, ["org.acme.Paint.agent"]);
        assert!(launch_jobs(&home.path("Missing")).unwrap().is_empty());
        home.file("NotAFolder", 1, OLD);
        assert!(launch_jobs(&home.path("NotAFolder")).is_err());
    }

    /// Logi Tune's jobs outlived it, and hid everything it left.
    #[test]
    #[cfg(target_os = "macos")]
    fn a_job_whose_program_is_gone_names_no_app() {
        let home = Home::new();
        let job = |name: &str, body: &str| {
            let path = home.path("LaunchAgents").join(name);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            let text = format!(
                "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict>{body}</dict></plist>"
            );
            fs::write(path, text).unwrap();
        };
        job(
            "org.gone.a.plist",
            "<key>Program</key><string>/nowhere/a</string>",
        );
        job(
            "org.gone.b.plist",
            "<key>ProgramArguments</key><array><string>/nowhere/b</string></array>",
        );
        job(
            "org.kept.a.plist",
            "<key>Program</key><string>/bin/sh</string>",
        );
        job("org.kept.b.plist", "<key>Label</key><string>b</string>");
        job(
            "org.kept.c.plist",
            "<key>Program</key><string>tool</string>",
        );
        job(
            "org.kept.d.plist",
            "<key>Program</key><string>/Volumes/TinySiftTestAway/d</string>",
        );
        let paint = home.path("Paint.app");
        symlink("/Volumes/TinySiftTestAway/Paint.app", &paint).unwrap();
        job(
            "org.kept.e.plist",
            &format!("<key>Program</key><string>{}/a</string>", paint.display()),
        );
        let jobs = launch_jobs(&home.path("LaunchAgents")).unwrap();
        let mut labels: Vec<_> = jobs.into_iter().map(|job| job.label).collect();
        labels.sort();
        assert_eq!(
            labels,
            [
                "org.kept.a",
                "org.kept.b",
                "org.kept.c",
                "org.kept.d",
                "org.kept.e"
            ]
        );
    }

    #[test]
    fn an_app_that_cannot_be_read_in_full_is_left_out() {
        use std::os::unix::fs::PermissionsExt;
        let home = Home::new();
        home.file("Containers/org.acme.Paint/Data/Library/a", 10, OLD);
        home.file("Containers/org.acme.Paint/Closed/b", 10, NOW);
        home.file("Containers/org.acme.PaintHelper/Data/Library/a", 10, OLD);
        home.file("Containers/net.site.Draw/Data/Library/a", 10, OLD);
        let closed = home.path("Containers/org.acme.Paint/Closed");
        let mode = |bits| fs::set_permissions(&closed, fs::Permissions::from_mode(bits)).unwrap();
        mode(0o000);
        let scan = home.scan(&["com.other.App"]);
        mode(0o755);
        assert_eq!(scan.apps.len(), 1);
        assert_eq!(scan.apps[0].bundle_id, "net.site.Draw");
        assert_eq!(scan.unread_places, [home.path("Containers")]);
    }

    #[test]
    #[cfg(target_os = "macos")]
    fn apps_spotlight_does_not_index_are_found() {
        let root = tempfile::tempdir().unwrap();
        let (home, applications) = (root.path().join("home"), root.path().join("Applications"));
        let app = |path: PathBuf| {
            fs::create_dir_all(path.join("Contents")).unwrap();
            let text = r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.tool.App</string></dict></plist>"#;
            fs::write(path.join("Contents/Info.plist"), text).unwrap();
            path
        };
        let mut expected = [
            app(home.join(".tool/use/Tool.app")),
            app(home.join(".cache/tool/chrome/1.2/build/Tool.app")),
            app(home.join("Library/Caches/tool/build/Tool.app")),
            app(applications.join(".Service/Service.app")),
        ];
        app(home.join(".cache/tool/chrome/1.2/build/deeper/Tool.app"));
        app(home.join(".cache/node_modules/Tool.app"));
        app(home.join(".Trash/Old.app"));
        app(home.join("Visible/Seen.app"));
        app(home.join("Library/Application Support/AddressBook/Asks.app"));
        // Data, not an app.
        fs::create_dir_all(home.join("Library/Caches/com.acme.app")).unwrap();
        let mut found = unindexed_apps(&home, &applications, &|| false);
        found.sort();
        expected.sort();
        assert_eq!(found, expected);
    }

    /// A helper may carry another vendor's identifier (an Electron window in
    /// a `com.maker` app), so the installed app must speak for it.
    #[test]
    #[cfg(target_os = "macos")]
    fn an_installed_app_speaks_for_the_bundles_inside_it() {
        let apps = tempfile::tempdir().unwrap();
        let plist = |below: &str, id: &str| {
            let path = apps.path().join(below).join("Info.plist");
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            let text = format!(
                r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>{id}</string></dict></plist>"#
            );
            fs::write(path, text).unwrap();
        };
        let updater = "Maker.app/Contents/Frameworks/U.framework/Versions/A/Helpers/Up.app";
        plist("Maker.app/Contents", "com.maker.App");
        plist(
            "Maker.app/Contents/MacOS/Window.app/Contents",
            "org.shell.window",
        );
        plist(&format!("{updater}/Contents"), "net.update.Up");
        plist(
            "Maker.app/Contents/Frameworks/S.framework/Versions/A/Resources/Auto.app/Contents",
            "org.sparkle.Auto",
        );
        plist("Pad.app/Wrapper/Pad.app", "io.pad.App");
        let (mut ids, complete) = bundle_ids_inside(&apps.path().join("Maker.app"));
        ids.sort();
        assert!(complete);
        assert_eq!(
            ids,
            [
                "com.maker.App",
                "net.update.Up",
                "org.shell.window",
                "org.sparkle.Auto"
            ]
        );
        let (ids, complete) = bundle_ids_inside(&apps.path().join("Pad.app"));
        assert!(complete);
        assert_eq!(ids, ["io.pad.App"]);
        fs::create_dir_all(apps.path().join("Maker.app/Contents/Helpers/Odd.app")).unwrap();
        assert!(!bundle_ids_inside(&apps.path().join("Maker.app")).1);
    }

    #[test]
    fn no_app_in_spotlight_is_an_error() {
        use crate::clean::runner::test_support::MockRunner;
        let home = Home::new();
        let empty = MockRunner::new().with_exit(
            "mdfind",
            &crate::clean::providers::app_orphans::MDFIND_ARGS,
            0,
            "",
        );
        let present = present_apps(home.0.path(), &[], &empty, false, None);
        assert!(present.is_err());
    }

    #[test]
    fn an_app_with_no_identifier_is_named() {
        use crate::clean::runner::test_support::MockRunner;
        let home = Home::new();
        let nameless = home.0.path().join("Applications/Nameless.app");
        fs::create_dir_all(&nameless).unwrap();
        let listed = AppEntry {
            name: "Nameless".into(),
            path: nameless.clone(),
            bundle_id: None,
            size: 0,
            last_used_days: None,
        };
        let spotlight = format!(
            "/Applications/A.app   kMDItemCFBundleIdentifier = com.other.App\n\
             /Tools/Odd.app   kMDItemCFBundleIdentifier = (null)\n\
             /System/Library/Part.app   kMDItemCFBundleIdentifier = (null)\n\
             {}   kMDItemCFBundleIdentifier = (null)\n\
             {}   kMDItemCFBundleIdentifier = (null)\n",
            home.path("WebKit/com.acme.app").display(),
            nameless.display()
        ) + &format!(
            "{}   kMDItemCFBundleIdentifier = org.x.y\n",
            home.path("Containers/org.vm.Host/Data/Paint.app").display()
        );
        let runner = MockRunner::new().with_exit(
            "mdfind",
            &crate::clean::providers::app_orphans::MDFIND_ARGS,
            0,
            &spotlight,
        );
        let present = present_apps(home.0.path(), &[listed], &runner, false, None).unwrap();
        assert!(present.claims("com.other.Draw"));
        let mut expected = [PathBuf::from("/Tools/Odd.app"), nameless];
        expected.sort();
        assert_eq!(present.unidentified, expected);
        // The data folder is no program, or it would keep itself off the list.
        assert!(!present.runs_from(&home.path("WebKit/com.acme.app")));
        assert!(present.runs_from(Path::new("/Tools")));
        // One with an identifier counts wherever it is, by its name too.
        assert!(present.uses_name("Paint"));
        assert!(present.runs_from(&home.path("Containers/org.vm.Host")));
    }

    /// Without full access nothing in another app's container is opened, so one
    /// with no identifier may be an application or data named like one.
    #[test]
    fn what_may_be_an_app_in_a_container_counts_by_its_name() {
        use crate::clean::runner::test_support::MockRunner;
        let home = Home::new();
        let nameless = |place: &str| {
            let path = home.path(place);
            format!("{}   kMDItemCFBundleIdentifier = (null)\n", path.display())
        };
        let spotlight = "/Applications/A.app   kMDItemCFBundleIdentifier = com.other.App\n"
            .to_string()
            + &nameless("Containers/org.vm.Host/Data/Zqsketch.app")
            + &nameless("Group Containers/org.vm/Tools/Zqdoodle.app")
            + &nameless("Containers/zqquill.app")
            + &nameless("Caches/Zqscribble.app");
        let runner = MockRunner::new().with_exit(
            "mdfind",
            &crate::clean::providers::app_orphans::MDFIND_ARGS,
            0,
            &spotlight,
        );
        let present =
            |full_access| present_apps(home.0.path(), &[], &runner, full_access, None).unwrap();
        let asked = present(false);
        assert!(asked.uses_name("Zqsketch"));
        assert!(asked.uses_name("Zqdoodle"));
        assert!(!asked.uses_name("zqquill"), "a container is no app");
        assert!(!asked.uses_name("Zqscribble"), "read, and no app");
        // With full access it is read: these hold no app.
        assert!(!present(true).uses_name("Zqsketch"));
    }

    /// With full access it is opened: what it keeps under its identifier is not
    /// a gone app's, and one that names none keeps the list from being moved.
    #[test]
    #[cfg(target_os = "macos")]
    fn an_app_spotlight_cannot_name_is_read_with_full_access() {
        use crate::clean::runner::test_support::MockRunner;
        let home = Home::new();
        let app_at = |path: PathBuf, body: &str| {
            fs::create_dir_all(path.join("Contents")).unwrap();
            let text = format!(
                "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict>{body}</dict></plist>"
            );
            fs::write(path.join("Contents/Info.plist"), text).unwrap();
            path
        };
        let app = |place: &str, body: &str| app_at(home.path(place), body);
        let id = |id: &str| format!("<key>CFBundleIdentifier</key><string>{id}</string>");
        let known = app(
            "Containers/org.vm.Host/Data/Zqsketch.app",
            &id("com.zqsketch.App"),
        );
        app(
            "Containers/org.vm.Host/Data/Zqsketch.app/Contents/Helpers/H.app",
            &id("net.zqhelper.H"),
        );
        app(
            "Containers/org.vm.Host/Data/Zqpad.app/Wrapper/Pad.app",
            &id("io.zqpad.App"),
        );
        let pad = home.path("Containers/org.vm.Host/Data/Zqpad.app");
        let nameless = app("Containers/org.vm.Host/Data/Zqodd.app", "");
        // Only named like an app.
        let data = home.path("Containers/org.vm.Host/Data/Zqdata.app");
        fs::create_dir_all(data.join("text")).unwrap();
        let mut spotlight =
            "/Applications/A.app   kMDItemCFBundleIdentifier = com.other.App\n".to_string();
        // A build of one's own, in no folder of apps.
        let build = app_at(
            home.0.path().join("builds/Zqbuild.app"),
            &id("com.zqbuild.App"),
        );
        let odd = app_at(home.0.path().join("builds/Zqnone.app"), "");
        let only_named = home.0.path().join("builds/Zqnotes.app");
        fs::create_dir_all(only_named.join("text")).unwrap();
        let missing = home.0.path().join("builds/Zqupdating.app");
        for path in [
            &known,
            &pad,
            &nameless,
            &data,
            &build,
            &odd,
            &only_named,
            &missing,
        ] {
            spotlight += &format!("{}   kMDItemCFBundleIdentifier = (null)\n", path.display());
        }
        let runner = MockRunner::new().with_exit(
            "mdfind",
            &crate::clean::providers::app_orphans::MDFIND_ARGS,
            0,
            &spotlight,
        );
        let present = present_apps(home.0.path(), &[], &runner, true, None).unwrap();
        assert!(present.claims("com.zqsketch.App"));
        assert!(present.claims("net.zqhelper.H"));
        assert!(present.claims("io.zqpad.App"));
        // The Mac that runs this may have some of its own.
        let unread_here = |present: &PresentApps| -> Vec<PathBuf> {
            let mut paths = present.unidentified.clone();
            paths.retain(|path| path.starts_with(home.0.path()));
            paths
        };
        assert!(present.claims("com.zqbuild.App"));
        assert_eq!(
            unread_here(&present),
            [nameless, odd.clone(), missing.clone()]
        );
        // Without it nothing there is opened.
        let asked = present_apps(home.0.path(), &[], &runner, false, None).unwrap();
        assert!(!asked.claims("com.zqsketch.App"));
        assert!(!asked.claims("com.zqbuild.App"));
        assert_eq!(unread_here(&asked), [build, odd, only_named, missing]);
    }
}
