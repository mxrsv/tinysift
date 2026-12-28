//! The background jobs launchd starts (LaunchAgents and LaunchDaemons), read
//! for the build output they run from: a program in `target/release` or a
//! virtualenv's `python`. Such a job may not run during the scan, so no
//! process shows that its folder is needed.
//!
//! The files are searched as text, never parsed: a path inside a shell line
//! (`cd ~/app && .venv/bin/python run.py`) counts as well as a program. Every
//! doubt keeps the folder; a match too many costs a listing, one too few a job.

use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use super::is_node_modules;
use super::python_caches::VENV_CONFIG;

/// The user's own jobs, below the home folder.
const USER_JOBS: &str = "Library/LaunchAgents";
/// Jobs installed for everyone. They can name a folder in the home too.
const SHARED_JOBS: [&str; 2] = ["/Library/LaunchAgents", "/Library/LaunchDaemons"];
const BINARY_PLIST: &[u8] = b"bplist";

/// Where people link the commands they built, below the home and outside it.
const HOME_COMMANDS: [&str; 2] = [".local/bin", "bin"];
const SHARED_COMMANDS: [&str; 2] = ["/usr/local/bin", "/opt/homebrew/bin"];

/// The links are read once for a run of checks: a package manager keeps
/// thousands of them, and a clean asks for each folder. Short, so that a link
/// made between the scan and the clean is seen.
const FRESH_FOR: Duration = Duration::from_secs(5);
/// More links in a row than this is a loop.
const MOST_LINKS: usize = 16;

/// Why build output a command links into is never offered.
pub(crate) const LINKED_TO: &str = "a command in your PATH links to it or its project";
/// Why build output a job runs from is never offered.
pub(crate) const RUNS_FROM_IT: &str = "a background job (LaunchAgent) runs from it";

#[derive(Debug)]
pub(crate) struct LaunchAgents {
    home: Option<PathBuf>,
    jobs: Vec<Job>,
    /// The files that linked commands lead to, each link on the way included.
    commands: Vec<PathBuf>,
    /// Every job of the user's own could be read.
    pub complete: bool,
}

#[derive(Debug)]
struct Job {
    /// Lowercase, as the home's volume usually ignores case.
    text: String,
    /// A binary plist puts a string's end next to any byte.
    binary: bool,
}

impl LaunchAgents {
    pub(crate) fn read_now() -> Self {
        let home = super::home();
        let commands = known_commands(home.as_deref());
        Self::with(home, &SHARED_JOBS.map(Path::new), commands)
    }

    /// The jobs and commands of `home`, for tests: none of this Mac's own.
    #[cfg(test)]
    pub(crate) fn read(home: Option<PathBuf>, shared: &[&Path]) -> Self {
        let commands = linked_commands(home.as_deref(), &[]);
        Self::with(home, shared, commands)
    }

    fn with(home: Option<PathBuf>, shared: &[&Path], commands: Vec<PathBuf>) -> Self {
        let mut jobs = Vec::new();
        let complete = home
            .as_ref()
            .is_none_or(|home| read_folder(&home.join(USER_JOBS), &mut jobs));
        // Some shared jobs are readable by root alone; those name no build output of a user.
        for folder in shared {
            read_folder(folder, &mut jobs);
        }
        Self {
            home,
            jobs,
            commands,
            complete,
        }
    }

    /// Why build output `folder` must stay: a job runs from it, or a command
    /// in the user's PATH links into it. A command that is any file of the
    /// project needs its `node_modules` or virtualenv (`npm link`).
    pub(crate) fn refusal(&self, folder: &Path) -> Option<&'static str> {
        if self.run_from(folder) {
            return Some(RUNS_FROM_IT);
        }
        let real = std::fs::canonicalize(folder).unwrap_or_else(|_| folder.to_path_buf());
        let whole_project = is_node_modules(folder) || folder.join(VENV_CONFIG).is_file();
        let needs = match real.parent() {
            Some(project) if whole_project && project.parent().is_some() => project,
            _ => &real,
        };
        let linked = self.commands.iter().any(|file| file.starts_with(needs));
        linked.then_some(LINKED_TO)
    }

    /// Whether a job or a linked command may need build output `folder`
    /// without naming it: it names something in the same repository (a script
    /// that starts the program, `bin/cli.js` that loads `dist`), or not every
    /// job could be read.
    pub(crate) fn may_need(&self, folder: &Path) -> bool {
        let project = folder.parent().unwrap_or(folder);
        // A repository of the home itself (dotfiles) holds every job.
        let top = super::repository_root_of(project)
            .filter(|root| self.home.as_deref() != Some(root))
            .unwrap_or(project);
        let real = std::fs::canonicalize(top).unwrap_or_else(|_| top.to_path_buf());
        !self.complete
            || self.names(top, true)
            || self.commands.iter().any(|file| file.starts_with(&real))
    }

    /// Whether a job runs from build output `folder`: it names the folder or
    /// something in it, or runs in the project folder around it. Node looks
    /// for `node_modules` above the script it runs, so a job that names any
    /// file of the project runs from that one.
    pub(crate) fn run_from(&self, folder: &Path) -> bool {
        if self.jobs.is_empty() {
            return false;
        }
        let project = folder.parent().filter(|dir| dir.parent().is_some());
        self.names(folder, true)
            || project.is_some_and(|dir| self.names(dir, is_node_modules(folder)))
    }

    /// A job names `path`; with `inside`, a path below it counts too.
    fn names(&self, path: &Path, inside: bool) -> bool {
        let spelled = self.spellings(path);
        self.jobs
            .iter()
            .any(|job| spelled.iter().any(|path| job.names(path, inside)))
    }

    /// `path` as a job may write it, in lowercase.
    fn spellings(&self, path: &Path) -> Vec<String> {
        let mut spelled = vec![path.to_string_lossy().to_lowercase()];
        let below = self.home.as_ref().and_then(|h| path.strip_prefix(h).ok());
        if let Some(below) = below {
            let below = below.to_string_lossy().to_lowercase();
            spelled.extend(["~/", "$home/", "${home}/"].map(|home| format!("{home}{below}")));
        }
        spelled
    }
}

impl Job {
    fn names(&self, path: &str, inside: bool) -> bool {
        self.text.match_indices(path).any(|(at, _)| {
            let after = &self.text[at + path.len()..];
            let below = after.strip_prefix('/');
            if below.is_some() && inside {
                return true;
            }
            self.binary || !below.unwrap_or(after).starts_with(in_a_name)
        })
    }
}

fn in_a_name(c: char) -> bool {
    c.is_alphanumeric() || matches!(c, '-' | '_' | '.')
}

/// When, for which home, and what `known_commands` read last.
type KnownCommands = (Instant, Option<PathBuf>, Vec<PathBuf>);

/// `linked_commands` for the user at `home`, read at most every `FRESH_FOR`.
fn known_commands(home: Option<&Path>) -> Vec<PathBuf> {
    static KNOWN: Mutex<Option<KnownCommands>> = Mutex::new(None);
    let mut known = KNOWN.lock().unwrap_or_else(|e| e.into_inner());
    match known.as_ref() {
        Some((at, of, commands)) if of.as_deref() == home && at.elapsed() < FRESH_FOR => {
            commands.clone()
        }
        _ => {
            let commands = linked_commands(home, &SHARED_COMMANDS.map(Path::new));
            *known = Some((
                Instant::now(),
                home.map(Path::to_path_buf),
                commands.clone(),
            ));
            commands
        }
    }
}

/// What the links in the command folders of `home` and in `shared` lead to. A
/// folder that is not there, or a link that leads nowhere, names no command.
fn linked_commands(home: Option<&Path>, shared: &[&Path]) -> Vec<PathBuf> {
    let mut folders: Vec<PathBuf> = shared.iter().map(|dir| dir.to_path_buf()).collect();
    folders.extend(
        home.into_iter()
            .flat_map(|home| HOME_COMMANDS.map(|dir| home.join(dir))),
    );
    let mut commands = Vec::new();
    for entries in folders.iter().flat_map(std::fs::read_dir) {
        for entry in entries.flatten() {
            if entry.file_type().is_ok_and(|kind| kind.is_symlink()) {
                follow(entry.path(), &mut commands);
            }
        }
    }
    commands
}

/// Adds every file the link `path` leads through: a virtualenv's `python` is
/// itself a link, to the system's.
fn follow(mut path: PathBuf, commands: &mut Vec<PathBuf>) {
    for _ in 0..MOST_LINKS {
        let Ok(target) = std::fs::read_link(&path) else {
            return;
        };
        let next = path.parent().unwrap_or(&path).join(target);
        let (Some(folder), Some(name)) = (next.parent(), next.file_name()) else {
            return;
        };
        let Ok(folder) = std::fs::canonicalize(folder) else {
            return;
        };
        path = folder.join(name);
        commands.push(path.clone());
    }
}

/// Adds the jobs in `folder` to `jobs`. False when one could not be read.
fn read_folder(folder: &Path, jobs: &mut Vec<Job>) -> bool {
    let entries = match std::fs::read_dir(folder) {
        Ok(entries) => entries,
        Err(e) => return e.kind() == std::io::ErrorKind::NotFound,
    };
    let mut complete = true;
    for entry in entries {
        let Ok(entry) = entry else {
            complete = false;
            continue;
        };
        let path = entry.path();
        // A job may be a link into a dotfiles folder: launchd follows it.
        if !std::fs::metadata(&path).is_ok_and(|meta| meta.is_file()) {
            continue;
        }
        match std::fs::read(&path) {
            Ok(bytes) => jobs.push(job(&bytes)),
            Err(_) => complete = false,
        }
    }
    complete
}

fn job(bytes: &[u8]) -> Job {
    let mut text = String::from_utf8_lossy(bytes).into_owned();
    let binary = bytes.starts_with(BINARY_PLIST);
    if binary {
        // A binary plist holds a string outside ASCII as UTF-16, at an even or an odd offset.
        for start in [0, 1] {
            let units = bytes[start..]
                .as_chunks::<2>()
                .0
                .iter()
                .map(|pair| u16::from_be_bytes(*pair));
            text.extend(
                char::decode_utf16(units).map(|c| c.unwrap_or(char::REPLACEMENT_CHARACTER)),
            );
        }
    } else {
        for (entity, plain) in [
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&amp;", "&"),
        ] {
            text = text.replace(entity, plain);
        }
    }
    Job {
        text: text.to_lowercase(),
        binary,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    const APP: &str = "Projects/app";

    /// The agents of a home whose one job holds `text`, and that home.
    fn agents(text: &[u8]) -> (tempfile::TempDir, LaunchAgents) {
        let home = tempfile::tempdir().unwrap();
        let jobs = home.path().join(USER_JOBS);
        fs::create_dir_all(&jobs).unwrap();
        fs::write(jobs.join("com.example.job.plist"), text).unwrap();
        let agents = LaunchAgents::read(Some(home.path().to_path_buf()), &[]);
        (home, agents)
    }

    /// Whether a job holding `text`, with `@` standing for the home, runs from `output`.
    fn runs(text: &str, output: &str) -> bool {
        let home = tempfile::tempdir().unwrap();
        let jobs = home.path().join(USER_JOBS);
        fs::create_dir_all(&jobs).unwrap();
        let text = text.replace('@', home.path().to_str().unwrap());
        fs::write(jobs.join("job.plist"), format!("<string>{text}</string>")).unwrap();
        LaunchAgents::read(Some(home.path().to_path_buf()), &[])
            .run_from(&home.path().join(APP).join(output))
    }

    #[test]
    fn a_program_inside_the_folder_keeps_it() {
        assert!(runs("@/Projects/app/.venv/bin/python", ".venv"));
        assert!(runs("@/Projects/app/target/release/app", "target"));
        assert!(runs("exec ~/Projects/app/target/release/app", "target"));
        assert!(runs(
            "exec ${HOME}/Projects/app/target/release/app",
            "target"
        ));
        assert!(
            runs("@/projects/APP/target/release/app", "target"),
            "another case"
        );
    }

    #[test]
    fn a_job_in_the_project_folder_keeps_its_output() {
        assert!(runs("@/Projects/app", "target"));
        assert!(runs("@/Projects/app/", "target"));
        assert!(runs(
            "cd ~/Projects/app && .venv/bin/python run.py",
            ".venv"
        ));
    }

    #[test]
    fn a_script_of_the_project_keeps_only_its_node_modules() {
        assert!(runs("@/Projects/app/server.js", "node_modules"));
        assert!(!runs("@/Projects/app/backup.sh", "target"));
    }

    #[test]
    fn a_folder_with_a_longer_name_is_another_folder() {
        assert!(!runs("@/Projects/app-two", "target"));
        assert!(!runs("@/Projects/app/target-ci/release/app", "target"));
        assert!(!runs("@/Projects", "node_modules"));
    }

    #[test]
    fn a_binary_plist_and_an_escaped_name_are_read() {
        let (home, _) = agents(b"");
        let venv = home.path().join("Projects/caf\u{e9}/.venv");
        let program = format!("{}/bin/python", venv.display());
        let mut binary = b"bplist00\xd1".to_vec();
        binary.extend(program.encode_utf16().flat_map(u16::to_be_bytes));
        let jobs = home.path().join(USER_JOBS);
        fs::write(jobs.join("com.example.job.plist"), binary).unwrap();
        let read = || LaunchAgents::read(Some(home.path().to_path_buf()), &[]);
        assert!(read().run_from(&venv));

        let escaped = home.path().join("a&b/target");
        let text = format!(
            "<string>{}/a&amp;b/target/x</string>",
            home.path().display()
        );
        fs::write(jobs.join("com.example.job.plist"), text).unwrap();
        assert!(read().run_from(&escaped));
    }

    #[test]
    fn a_home_without_jobs_is_complete_and_keeps_nothing() {
        let home = tempfile::tempdir().unwrap();
        let agents = LaunchAgents::read(Some(home.path().to_path_buf()), &[]);
        assert!(agents.complete);
        assert!(!agents.run_from(&home.path().join("app/target")));
    }

    #[test]
    fn jobs_that_cannot_be_listed_leave_it_incomplete() {
        let home = tempfile::tempdir().unwrap();
        fs::create_dir_all(home.path().join("Library")).unwrap();
        fs::write(home.path().join(USER_JOBS), "a file, not a folder").unwrap();
        assert!(!LaunchAgents::read(Some(home.path().to_path_buf()), &[]).complete);
    }

    #[test]
    fn a_shared_job_and_a_linked_one_count() {
        let (home, _) = agents(b"");
        let target = home.path().join("app/target");
        let shared = home.path().join("shared");
        fs::create_dir_all(&shared).unwrap();
        let text = format!("<string>{}/release/app</string>", target.display());
        fs::write(shared.join("job.plist"), &text).unwrap();
        let read = |shared: &[&Path]| LaunchAgents::read(Some(home.path().to_path_buf()), shared);
        assert!(!read(&[]).run_from(&target));
        assert!(read(&[&shared]).run_from(&target));
        let link = home.path().join(USER_JOBS).join("linked.plist");
        std::os::unix::fs::symlink(shared.join("job.plist"), link).unwrap();
        assert!(read(&[]).run_from(&target));
    }

    #[test]
    fn a_job_elsewhere_in_the_repository_may_need_the_output() {
        let (home, _) = agents(b"");
        let mono = home.path().join("mono");
        fs::create_dir_all(mono.join(".git")).unwrap();
        let output = mono.join("packages/web/.next");
        let read = |text: String| {
            fs::write(
                home.path().join(USER_JOBS).join("com.example.job.plist"),
                text,
            )
            .unwrap();
            LaunchAgents::read(Some(home.path().to_path_buf()), &[])
        };
        for named in ["mono", "mono/run.sh"] {
            let agents = read(home.path().join(named).display().to_string());
            assert!(agents.may_need(&output), "{named}");
            assert_eq!(agents.refusal(&output), None, "{named}");
        }
        let other = read(home.path().join("monorail/run.sh").display().to_string());
        assert!(!other.may_need(&output));
        // A repository of the home holds every job, and says nothing.
        fs::create_dir_all(home.path().join(".git")).unwrap();
        let agents = read(home.path().join("mono/run.sh").display().to_string());
        assert!(!agents.may_need(&home.path().join("app/target")));
    }

    #[test]
    fn output_a_command_links_into_is_kept() {
        let home = tempfile::tempdir().unwrap();
        let tool = home.path().join("tool");
        for file in ["target/release/tool", "node_modules/dep/i.js", "cli.js"] {
            fs::create_dir_all(tool.join(file).parent().unwrap()).unwrap();
            fs::write(tool.join(file), "x").unwrap();
        }
        fs::create_dir_all(tool.join(".venv/bin")).unwrap();
        fs::write(tool.join(".venv").join(VENV_CONFIG), "").unwrap();
        std::os::unix::fs::symlink("/bin/sh", tool.join(".venv/bin/python")).unwrap();
        fs::create_dir_all(home.path().join(".local/bin")).unwrap();
        let link = home.path().join(".local/bin/tool");
        for (target, kept) in [
            (
                "target/release/tool",
                ["target", "node_modules", ".venv"].as_slice(),
            ),
            ("cli.js", &["node_modules", ".venv"]),
            (".venv/bin/python", &["node_modules", ".venv"]),
        ] {
            std::os::unix::fs::symlink(tool.join(target), &link).unwrap();
            let agents = LaunchAgents::read(Some(home.path().to_path_buf()), &[]);
            for output in ["target", "node_modules", ".venv", "dist"] {
                let expected = kept.contains(&output).then_some(LINKED_TO);
                let output = tool.join(output);
                assert_eq!(agents.refusal(&output), expected, "{target} {output:?}");
                assert!(agents.may_need(&output), "{target} may load {output:?}");
            }
            fs::remove_file(&link).unwrap();
        }
    }
}
