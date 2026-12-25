//! The background jobs launchd starts (LaunchAgents and LaunchDaemons), read
//! for the build output they run from: a program in `target/release` or a
//! virtualenv's `python`. Such a job may not run during the scan, so no
//! process shows that its folder is needed.
//!
//! The files are searched as text, never parsed: a path inside a shell line
//! (`cd ~/app && .venv/bin/python run.py`) counts as well as a program. Every
//! doubt keeps the folder; a match too many costs a listing, one too few a job.

use std::path::{Path, PathBuf};

use super::is_node_modules;

/// The user's own jobs, below the home folder.
const USER_JOBS: &str = "Library/LaunchAgents";
/// Jobs installed for everyone. They can name a folder in the home too.
const SHARED_JOBS: [&str; 2] = ["/Library/LaunchAgents", "/Library/LaunchDaemons"];
const BINARY_PLIST: &[u8] = b"bplist";

/// Where people link the commands they built, below the home and outside it.
const HOME_COMMANDS: [&str; 2] = [".local/bin", "bin"];
const SHARED_COMMANDS: [&str; 2] = ["/usr/local/bin", "/opt/homebrew/bin"];

/// Why build output a command links into is never offered.
pub(crate) const LINKED_TO: &str = "a command in your PATH is a link into it";
/// Why build output a job runs from is never offered.
pub(crate) const RUNS_FROM_IT: &str = "a background job (LaunchAgent) runs from it";

#[derive(Debug)]
pub(crate) struct LaunchAgents {
    home: Option<PathBuf>,
    jobs: Vec<Job>,
    /// The files that linked commands lead to.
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
        let mut agents = Self::read(super::home(), &SHARED_JOBS.map(Path::new));
        for folder in SHARED_COMMANDS {
            read_commands(Path::new(folder), &mut agents.commands);
        }
        agents
    }

    pub(crate) fn read(home: Option<PathBuf>, shared: &[&Path]) -> Self {
        let mut jobs = Vec::new();
        let complete = home
            .as_ref()
            .is_none_or(|home| read_folder(&home.join(USER_JOBS), &mut jobs));
        // Some shared jobs are readable by root alone; those name no build output of a user.
        for folder in shared {
            read_folder(folder, &mut jobs);
        }
        let mut commands = Vec::new();
        for folder in home
            .iter()
            .flat_map(|home| HOME_COMMANDS.map(|dir| home.join(dir)))
        {
            read_commands(&folder, &mut commands);
        }
        Self {
            home,
            jobs,
            commands,
            complete,
        }
    }

    /// Why build output `folder` must stay: a job runs from it, or a command
    /// in the user's PATH links into it.
    pub(crate) fn refusal(&self, folder: &Path) -> Option<&'static str> {
        if self.run_from(folder) {
            return Some(RUNS_FROM_IT);
        }
        let real = std::fs::canonicalize(folder).unwrap_or_else(|_| folder.to_path_buf());
        let linked = self.commands.iter().any(|file| file.starts_with(&real));
        linked.then_some(LINKED_TO)
    }

    /// Whether a job may need build output `folder` without naming it: it
    /// names something in the same repository (a script that starts the
    /// program, a workspace's root), or not every job could be read.
    pub(crate) fn may_need(&self, folder: &Path) -> bool {
        let project = folder.parent().unwrap_or(folder);
        // A repository of the home itself (dotfiles) holds every job.
        let top = super::repository_root_of(project)
            .filter(|root| self.home.as_deref() != Some(root))
            .unwrap_or(project);
        !self.complete || self.names(top, true)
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

/// Adds what the links in `folder` lead to. A folder that is not there, or a
/// link that leads nowhere, names no command.
fn read_commands(folder: &Path, commands: &mut Vec<PathBuf>) {
    let Ok(entries) = std::fs::read_dir(folder) else {
        return;
    };
    let links = entries
        .flatten()
        .filter(|entry| entry.file_type().is_ok_and(|kind| kind.is_symlink()));
    commands.extend(links.filter_map(|link| std::fs::canonicalize(link.path()).ok()));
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
                .chunks_exact(2)
                .map(|pair| u16::from_be_bytes([pair[0], pair[1]]));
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
        let built = home.path().join("tool/target/release");
        fs::create_dir_all(&built).unwrap();
        fs::write(built.join("tool"), "x").unwrap();
        fs::create_dir_all(home.path().join(".local/bin")).unwrap();
        let link = home.path().join(".local/bin/tool");
        std::os::unix::fs::symlink(built.join("tool"), link).unwrap();
        let agents = LaunchAgents::read(Some(home.path().to_path_buf()), &[]);
        let target = home.path().join("tool/target");
        assert_eq!(agents.refusal(&target), Some(LINKED_TO));
        assert_eq!(agents.refusal(&home.path().join("tool/dist")), None);
    }
}
