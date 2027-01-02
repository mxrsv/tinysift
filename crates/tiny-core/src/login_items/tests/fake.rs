//! A fake Mac for Login Items tests: launchd (`print`, `print-disabled`,
//! `disable`, `enable`, `bootout`, `bootstrap`) and `codesign`, answering
//! from state the test sets and changing it as the real tools would,
//! including their ambiguous exit codes. Every call is logged. Nothing here
//! touches the real launchd, login items or signatures.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;

use crate::login_items::deny::CODESIGN;
use crate::login_items::launch_plist;
use crate::login_items::launchd::{Override, LAUNCHCTL};
use crate::login_items::{Env, GuardedFolders, MemoryList, RecordStore, Roots};
use crate::runner::{CommandError, CommandOutcome, CommandOutput, CommandRunner};

pub const UID: u32 = 501;

#[derive(Default)]
pub struct State {
    /// Loaded in `gui/501`: label → pid (`None` = loaded, not running).
    pub gui: HashMap<String, Option<u32>>,
    /// The file a loaded job was read from, for `print gui/501/<label>`.
    pub job_files: HashMap<String, PathBuf>,
    pub system: HashMap<String, Option<u32>>,
    pub overrides: HashMap<String, Override>,
    pub system_overrides: HashMap<String, Override>,
    /// Verbs that fail without changing anything (`disable`, `bootout`, …).
    pub failing: HashSet<&'static str>,
    pub apple_signed: HashSet<PathBuf>,
    pub teams: HashMap<PathBuf, String>,
    /// `codesign` never answers about these, as while macOS asks.
    pub unanswered: HashSet<PathBuf>,
    /// `codesign` answers the Apple test about these, then hangs on the team.
    pub teamless: HashSet<PathBuf>,
    /// The applications Spotlight lists, each with its bundle id.
    pub spotlight: Vec<(PathBuf, String)>,
    next_pid: u32,
}

#[derive(Default)]
pub struct FakeMac {
    pub state: Mutex<State>,
    pub calls: Mutex<Vec<String>>,
}

fn exit(status: i32, stdout: String, stderr: &str) -> Result<CommandOutcome, CommandError> {
    Ok(CommandOutcome {
        status: Some(status),
        stdout,
        stderr: stderr.to_string(),
    })
}

fn table(name: &str, services: &HashMap<String, Option<u32>>) -> String {
    let mut out = format!("{name} = {{\n\ttype = login\n\tservices = {{\n");
    let mut labels: Vec<_> = services.iter().collect();
    labels.sort();
    for (label, pid) in labels {
        out.push_str(&format!("\t\t{:>8}      - \t{label}\n", pid.unwrap_or(0)));
    }
    out.push_str("\t}\n}\n");
    out
}

fn overrides_table(overrides: &HashMap<String, Override>) -> String {
    let mut out = "\tdisabled services = {\n".to_string();
    let mut entries: Vec<_> = overrides.iter().collect();
    entries.sort_by_key(|(label, _)| label.to_string());
    for (label, value) in entries {
        let value = match value {
            Override::Enabled => "enabled",
            Override::Disabled => "disabled",
        };
        out.push_str(&format!("\t\t\"{label}\" => {value}\n"));
    }
    out.push_str("\t}\n");
    out
}

impl FakeMac {
    pub fn with(self, edit: impl FnOnce(&mut State)) -> Self {
        edit(&mut self.state.lock().unwrap());
        self
    }

    pub fn launchctl_calls(&self) -> Vec<String> {
        self.calls
            .lock()
            .unwrap()
            .iter()
            .filter(|c| c.starts_with("launchctl"))
            .cloned()
            .collect()
    }

    /// `launchctl` calls that change something.
    pub fn launchctl_writes(&self) -> Vec<String> {
        self.launchctl_calls()
            .into_iter()
            .filter(|c| !c.starts_with("launchctl print"))
            .collect()
    }

    pub fn codesign_calls(&self) -> usize {
        self.calls
            .lock()
            .unwrap()
            .iter()
            .filter(|c| c.starts_with("codesign"))
            .count()
    }

    fn launchctl(&self, args: &[&str]) -> Result<CommandOutcome, CommandError> {
        let mut state = self.state.lock().unwrap();
        let gui = format!("gui/{UID}");
        let label_of = |target: &str| target.strip_prefix(&format!("{gui}/")).map(str::to_string);
        match args {
            ["print", domain] if *domain == gui => exit(0, table(domain, &state.gui), ""),
            ["print", "system"] => exit(0, table("system", &state.system), ""),
            ["print", target] if label_of(target).is_some_and(|l| state.gui.contains_key(&l)) => {
                let label = label_of(target).unwrap();
                let file = state.job_files.get(&label).map_or_else(
                    || "(submitted by test)".into(),
                    |path| path.display().to_string(),
                );
                exit(
                    0,
                    format!("{target} = {{\n\tactive count = 0\n\tpath = {file}\n}}\n"),
                    "",
                )
            }
            ["print-disabled", domain] if *domain == gui => {
                exit(0, overrides_table(&state.overrides), "")
            }
            ["print-disabled", "system"] => exit(0, overrides_table(&state.system_overrides), ""),
            [verb @ ("disable" | "enable"), target] => {
                let Some(label) = label_of(target) else {
                    return exit(64, String::new(), "Unrecognized target");
                };
                if state.failing.contains(verb) {
                    return exit(1, String::new(), "Operation not permitted");
                }
                let value = if *verb == "disable" {
                    Override::Disabled
                } else {
                    Override::Enabled
                };
                state.overrides.insert(label, value);
                exit(0, String::new(), "")
            }
            ["bootout", target] => {
                let Some(label) = label_of(target) else {
                    return exit(64, String::new(), "Unrecognized target");
                };
                if state.failing.contains("bootout") {
                    return exit(5, String::new(), "Boot-out failed: 5: Input/output error");
                }
                match state.gui.remove(&label) {
                    Some(_) => exit(0, String::new(), ""),
                    None => exit(3, String::new(), "Boot-out failed: 3: No such process"),
                }
            }
            ["bootstrap", domain, plist] if *domain == gui => {
                let Ok(job) = launch_plist::read(Path::new(plist)) else {
                    return exit(5, String::new(), "Bootstrap failed: 5: Input/output error");
                };
                let label = job.label.unwrap_or_default();
                let disabled = state.overrides.get(&label) == Some(&Override::Disabled);
                if state.failing.contains("bootstrap") || disabled || state.gui.contains_key(&label)
                {
                    return exit(5, String::new(), "Bootstrap failed: 5: Input/output error");
                }
                state.next_pid += 1;
                let pid = (job.run_at_load || job.keep_alive).then_some(40_000 + state.next_pid);
                state.gui.insert(label, pid);
                exit(0, String::new(), "")
            }
            _ => exit(113, String::new(), "Could not find service"),
        }
    }

    fn codesign(&self, args: &[&str]) -> Result<CommandOutcome, CommandError> {
        let state = self.state.lock().unwrap();
        let hangs = args.last().is_some_and(|path| {
            state.unanswered.contains(Path::new(path))
                || (args[0] == "-dv" && state.teamless.contains(Path::new(path)))
        });
        if hangs {
            return Err(CommandError::Timeout {
                bin: CODESIGN.into(),
                timeout_ms: 15_000,
            });
        }
        match args {
            ["--verify", "-R=anchor apple", "--", path] => {
                if state.apple_signed.contains(Path::new(path)) {
                    exit(0, String::new(), "")
                } else {
                    exit(3, String::new(), "test-requirement: code failed to satisfy")
                }
            }
            ["-dv", "--verbose=2", "--", path] => match state.teams.get(Path::new(path)) {
                Some(team) => exit(0, String::new(), &format!("TeamIdentifier={team}\n")),
                None => exit(1, String::new(), "code object is not signed at all"),
            },
            _ => exit(2, String::new(), "usage"),
        }
    }
}

impl CommandRunner for FakeMac {
    fn which(&self, _bin: &str) -> bool {
        true
    }

    fn run(&self, bin: &str, args: &[&str]) -> CommandOutput {
        self.calls
            .lock()
            .unwrap()
            .push(format!("run {bin} {}", args.join(" ")));
        CommandOutput {
            success: false,
            stdout: String::new(),
        }
    }

    fn output(
        &self,
        bin: &str,
        args: &[&str],
        _timeout: Duration,
    ) -> Result<CommandOutcome, CommandError> {
        let name = Path::new(bin)
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_default();
        self.calls
            .lock()
            .unwrap()
            .push(format!("{name} {}", args.join(" ")));
        match bin {
            LAUNCHCTL => self.launchctl(args),
            CODESIGN => self.codesign(args),
            "mdfind" => {
                let state = self.state.lock().unwrap();
                let line = |(path, id): &(PathBuf, String)| {
                    format!("{}   kMDItemCFBundleIdentifier = {id}\n", path.display())
                };
                exit(0, state.spotlight.iter().map(line).collect(), "")
            }
            _ => Err(CommandError::NotFound(bin.to_string())),
        }
    }
}

/// A launchd plist body.
pub fn xml(body: &str) -> String {
    format!(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\"><dict>{body}</dict></plist>\n"
    )
}

/// A job with `label` running `program` plus `extra` keys.
pub fn job(label: &str, program: &str, extra: &str) -> String {
    xml(&format!(
        "<key>Label</key><string>{label}</string><key>Program</key><string>{program}</string>{extra}"
    ))
}

/// Temporary folders standing in for the Launch folders, the apps and
/// the record store.
pub struct Fixture {
    pub dir: tempfile::TempDir,
    pub roots: Roots,
    pub store: RecordStore,
}

impl Fixture {
    pub fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        // macOS's temporary folder lies behind a link, and no write passes one.
        let root = dir.path().canonicalize().unwrap();
        let roots = Roots {
            user_agents: root.join("home/Library/LaunchAgents"),
            global_agents: root.join("Library/LaunchAgents"),
            global_daemons: root.join("Library/LaunchDaemons"),
            app_dirs: vec![root.join("Applications")],
        };
        for folder in [
            &roots.user_agents,
            &roots.global_agents,
            &roots.global_daemons,
            &roots.app_dirs[0],
        ] {
            fs::create_dir_all(folder).unwrap();
        }
        let store = RecordStore::at(root.join("home/store"));
        Self { dir, roots, store }
    }

    pub fn home(&self) -> PathBuf {
        let library = self.roots.user_agents.parent().unwrap();
        library.parent().unwrap().to_path_buf()
    }

    pub fn put(&self, folder: &Path, name: &str, body: &str) -> PathBuf {
        let path = folder.join(name);
        fs::create_dir_all(folder).unwrap();
        fs::write(&path, body).unwrap();
        path
    }

    pub fn user_agent(&self, label: &str, program: &str, extra: &str) -> PathBuf {
        self.put(
            &self.roots.user_agents,
            &format!("{label}.plist"),
            &job(label, program, extra),
        )
    }

    /// An app bundle with an executable named after it.
    pub fn app(&self, name: &str, bundle_id: &str) -> PathBuf {
        let app = self.roots.app_dirs[0].join(format!("{name}.app"));
        make_bundle(&app, name, bundle_id);
        app
    }

    pub fn env<'a>(&self, runner: &'a FakeMac, list: &'a MemoryList) -> Env<'a> {
        Env {
            uid: UID,
            roots: self.roots.clone(),
            runner,
            list,
            store: self.store.clone(),
            guarded: GuardedFolders::none(),
        }
    }
}

pub fn make_bundle(app: &Path, exe: &str, bundle_id: &str) {
    fs::create_dir_all(app.join("Contents/MacOS")).unwrap();
    fs::write(
        app.join("Contents/Info.plist"),
        xml(&format!(
            "<key>CFBundleIdentifier</key><string>{bundle_id}</string><key>CFBundleExecutable</key><string>{exe}</string>"
        )),
    )
    .unwrap();
    fs::write(app.join("Contents/MacOS").join(exe), b"").unwrap();
}
