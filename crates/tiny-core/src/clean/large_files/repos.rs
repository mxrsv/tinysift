//! Large files inside git projects (LW1): which of them git does not track,
//! and where a project's linked worktrees are. Git is only asked to read its
//! index, with the options every inspected repository gets
//! (`project_activity::run_git`): no hook, monitor or fetch may run.

use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::OnceLock;

use crate::clean::providers::project_activity::{fetch_refusal, run_git};
use crate::runner::CommandRunner;
use crate::worktrees::git_missing;

/// Paths given to one `git` at most, far below the argument limit.
const PATHS_PER_CALL: usize = 200;
/// A worktree link holds one path, never more than this.
const LINK_BYTES: u64 = 8 * 1024;

/// Which files a project's git does not track; tests answer from a table.
pub trait RepoFiles {
    /// Those of `paths` (absolute, inside `repo`) git holds no copy of.
    /// `None` when git cannot say: nothing may then be claimed about them.
    /// A folder is untracked only when every file in it is.
    /// `around`: the paths belong to another project, which lies in `repo`.
    /// `cancel` is read before every question.
    fn untracked(
        &self,
        repo: &Path,
        paths: &[PathBuf],
        around: bool,
        cancel: Option<&AtomicBool>,
    ) -> Option<Vec<PathBuf>>;
}

/// Asks the Mac's `git`. Without Apple's command line tools it answers for no
/// project: `/usr/bin/git` would then offer to install them mid-scan.
pub struct GitRepoFiles<'r> {
    runner: &'r dyn CommandRunner,
    missing: OnceLock<bool>,
}

impl<'r> GitRepoFiles<'r> {
    pub fn new(runner: &'r dyn CommandRunner) -> Self {
        Self {
            runner,
            missing: OnceLock::new(),
        }
    }

    /// For tests on a machine whose git is not Apple's.
    #[cfg(test)]
    pub(super) fn with_git(runner: &'r dyn CommandRunner) -> Self {
        Self {
            runner,
            missing: OnceLock::from(false),
        }
    }

    /// Looked for once, at the first project with a large file.
    fn is_missing(&self) -> bool {
        *self
            .missing
            .get_or_init(|| git_missing(self.runner).is_some())
    }
}

impl RepoFiles for GitRepoFiles<'_> {
    fn untracked(
        &self,
        repo: &Path,
        paths: &[PathBuf],
        around: bool,
        cancel: Option<&AtomicBool>,
    ) -> Option<Vec<PathBuf>> {
        let folder = repo.to_str()?;
        if self.is_missing() {
            return None;
        }
        if !matches!(fetch_refusal(self.runner, folder), Ok(None)) {
            return None;
        }
        let asking = self.asking(repo, folder, around)?;
        // Git matches letters outside ASCII byte by byte, so a name with
        // some is asked for on its own.
        let (plain, accented): (Vec<_>, Vec<_>) = paths
            .iter()
            .cloned()
            .partition(|path| path.to_str().is_some_and(str::is_ascii));
        let mut untracked = Vec::new();
        for chunk in plain.chunks(PATHS_PER_CALL) {
            self.split(&asking, chunk, cancel, &mut untracked)?;
        }
        for path in accented {
            if stopped(cancel) {
                return None;
            }
            if !self.tracks_accented(&asking, &path)? {
                untracked.push(path);
            }
        }
        Some(untracked)
    }
}

/// A project git can be asked about.
struct Asking<'a> {
    repo: &'a Path,
    folder: &'a str,
    /// Its config says it has no files.
    bare: bool,
}

impl GitRepoFiles<'_> {
    /// How to ask git what `repo` tracks; `None` when its answer would not be
    /// about `repo` or git no longer knows. A broken `.git` makes git answer
    /// for a project further up, a `core.worktree` for another folder; a lost
    /// index makes it answer that nothing is tracked, which is true only
    /// before the first commit, and in a bare repository `around` a file's
    /// own project: that one keeps worktrees and never had an index.
    fn asking<'a>(&self, repo: &'a Path, folder: &'a str, around: bool) -> Option<Asking<'a>> {
        let line = |args: &[&str]| {
            run_git(self.runner, folder, args)
                .ok()
                .filter(|outcome| outcome.success())
                .map(|outcome| PathBuf::from(outcome.stdout.trim_end_matches('\n')))
        };
        let same = |a: &Path, b: &Path| {
            let identity = |path: &Path| fs::metadata(path).map(|m| (m.dev(), m.ino())).ok();
            identity(a).is_some_and(|known| identity(b) == Some(known))
        };
        let top = line(&["rev-parse", "--show-toplevel"]);
        // Bare, or a project whose `core.bare` is wrong: git reads its index
        // only when told where the files are.
        let bare = top.is_none()
            && line(&["rev-parse", "--is-bare-repository"]).as_deref() == Some(Path::new("true"));
        let ours = match top {
            Some(top) => same(repo, &top),
            None if !bare => false,
            None => line(&["rev-parse", "--absolute-git-dir"])
                .is_some_and(|store| same(&store_of(&repo.join(".git")), &store)),
        };
        if !ours {
            return None;
        }
        let asking = Asking { repo, folder, bare };
        let index = line(&["rev-parse", "--git-path", "index"])?;
        if fs::metadata(repo.join(index)).is_ok_and(|m| m.is_file()) || (bare && around) {
            return Some(asking);
        }
        // No commit yet: `--verify` ends with status 1 and says nothing.
        run_git(
            self.runner,
            folder,
            &["rev-parse", "--verify", "-q", "HEAD"],
        )
        .is_ok_and(|outcome| outcome.status == Some(1))
        .then_some(asking)
    }

    /// Adds the untracked ones of `paths`, all ASCII: a group git lists
    /// nothing for is untracked whole, any other is halved until one path is
    /// left. The answer is never matched by name, since git may spell a name
    /// in another letter case than the disk does.
    fn split(
        &self,
        asking: &Asking<'_>,
        paths: &[PathBuf],
        cancel: Option<&AtomicBool>,
        untracked: &mut Vec<PathBuf>,
    ) -> Option<()> {
        if paths.is_empty() {
            return Some(());
        }
        if stopped(cancel) {
            return None;
        }
        let specs = paths
            .iter()
            .map(|path| {
                Some(format!(
                    ":(top,literal,icase){}",
                    inside(asking.repo, path)?
                ))
            })
            .collect::<Option<Vec<_>>>()?;
        if self.listed(asking, &specs)?.is_empty() {
            untracked.extend_from_slice(paths);
        } else if paths.len() > 1 {
            let (left, right) = paths.split_at(paths.len() / 2);
            self.split(asking, left, cancel, untracked)?;
            self.split(asking, right, cancel, untracked)?;
        }
        Some(())
    }

    /// Whether git tracks `path` or a file under it, whatever Unicode form
    /// and letter case the index holds: git lists every name that agrees in
    /// its ASCII part, and those are compared composed and in lower case.
    fn tracks_accented(&self, asking: &Asking<'_>, path: &Path) -> Option<bool> {
        let name = inside(asking.repo, path)?;
        let pattern = ascii_pattern(name);
        let specs = [
            format!(":(top,glob,icase){pattern}"),
            format!(":(top,glob,icase){pattern}/**"),
        ];
        let wanted = composed(name).to_lowercase();
        Some(self.listed(asking, &specs)?.split('\0').any(|listed| {
            composed(listed)
                .to_lowercase()
                .strip_prefix(&wanted)
                .is_some_and(|rest| rest.is_empty() || rest.starts_with('/'))
        }))
    }

    fn listed(&self, asking: &Asking<'_>, specs: &[String]) -> Option<String> {
        let mut args = Vec::new();
        if asking.bare {
            args.extend(["--git-dir=.git", "--work-tree=."]);
        }
        args.extend(["ls-files", "-z", "--"]);
        args.extend(specs.iter().map(String::as_str));
        let outcome = run_git(self.runner, asking.folder, &args).ok()?;
        outcome.success().then_some(outcome.stdout)
    }
}

fn stopped(cancel: Option<&AtomicBool>) -> bool {
    cancel.is_some_and(|flag| flag.load(Ordering::Acquire))
}

fn inside<'p>(repo: &Path, path: &'p Path) -> Option<&'p str> {
    path.strip_prefix(repo).ok()?.to_str()
}

/// `name` as a glob with `*` for each run of letters outside ASCII and the
/// letter before it, which a decomposed name keeps apart from its accent.
fn ascii_pattern(name: &str) -> String {
    let mut pattern: Vec<String> = Vec::new();
    for letter in name.chars() {
        if !letter.is_ascii() {
            if pattern
                .last()
                .is_some_and(|last| last != "/" && last != "*")
            {
                pattern.pop();
            }
            if pattern.last().is_none_or(|last| last != "*") {
                pattern.push("*".into());
            }
        } else if matches!(letter, '*' | '?' | '[' | ']' | '\\') {
            pattern.push(format!("\\{letter}"));
        } else {
            pattern.push(letter.into());
        }
    }
    pattern.concat()
}

/// `name` in Unicode's composed form, the way git stores names on a Mac.
#[cfg(target_os = "macos")]
fn composed(name: &str) -> String {
    use objc2::rc::autoreleasepool;
    use objc2_foundation::NSString;
    autoreleasepool(|_| {
        NSString::from_str(name)
            .precomposedStringWithCanonicalMapping()
            .to_string()
    })
}

#[cfg(not(target_os = "macos"))]
fn composed(name: &str) -> String {
    name.to_string()
}

/// The working folders `git worktree add` linked to the project at `repo`,
/// as its `.git/worktrees` names them. They may be gone or lie anywhere, so
/// the caller checks each before it looks inside.
pub(super) fn linked_worktrees(git: &Path) -> Vec<PathBuf> {
    let Ok(entries) = fs::read_dir(store_of(git).join("worktrees")) else {
        return Vec::new();
    };
    let mut found: Vec<PathBuf> = entries
        .flatten()
        .filter_map(|entry| {
            let link = PathBuf::from(small_text(&entry.path().join("gitdir"))?);
            let folder = link.parent()?;
            if link.file_name()? != ".git" {
                return None;
            }
            // With `worktree.useRelativePaths` the link starts from its entry.
            match folder.is_absolute() {
                true => Some(folder.to_path_buf()),
                false => fs::canonicalize(entry.path().join(folder)).ok(),
            }
        })
        .collect();
    found.sort();
    found
}

/// The folder git keeps a project in: `git` itself, or the one it names when
/// it is a `.git` file.
fn store_of(git: &Path) -> PathBuf {
    small_text(git)
        .and_then(|text| {
            let named = text.strip_prefix("gitdir:")?.trim_start().to_string();
            Some(git.parent()?.join(named))
        })
        .unwrap_or_else(|| git.to_path_buf())
}

/// One of git's one-line files. Anything but a small regular file is not
/// git's, and a pipe would block.
fn small_text(file: &Path) -> Option<String> {
    fs::symlink_metadata(file)
        .ok()
        .filter(|m| m.is_file() && m.len() <= LINK_BYTES)?;
    let text = fs::read_to_string(file).ok()?;
    Some(text.trim_end_matches(['\n', '\r']).to_string())
}
