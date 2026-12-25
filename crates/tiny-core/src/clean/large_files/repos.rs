//! Large files inside git projects (LW1): which of them git does not track,
//! and where a project's linked worktrees are. Git is only asked to read its
//! index, with the options every inspected repository gets
//! (`project_activity::run_git`): no hook, monitor or fetch may run.

use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

use crate::clean::providers::project_activity::{fetch_refusal, run_git};
use crate::runner::CommandRunner;

/// Paths given to one `git` at most, far below the argument limit.
const PATHS_PER_CALL: usize = 200;
/// A worktree link holds one path, never more than this.
const LINK_BYTES: u64 = 8 * 1024;

/// Which files a project's git does not track; tests answer from a table.
pub trait RepoFiles {
    /// Those of `paths` (absolute, inside `repo`) git holds no copy of.
    /// `None` when git cannot say: nothing may then be claimed about them.
    /// A folder is untracked only when every file in it is.
    fn untracked(&self, repo: &Path, paths: &[PathBuf]) -> Option<Vec<PathBuf>>;
}

/// Asks the Mac's `git`.
pub struct GitRepoFiles<'r>(pub &'r dyn CommandRunner);

impl RepoFiles for GitRepoFiles<'_> {
    fn untracked(&self, repo: &Path, paths: &[PathBuf]) -> Option<Vec<PathBuf>> {
        let folder = repo.to_str()?;
        if !matches!(fetch_refusal(self.0, folder), Ok(None)) || !self.speaks_for(repo, folder) {
            return None;
        }
        // Git matches letters outside ASCII byte by byte, so a name with
        // some is asked for on its own.
        let (plain, accented): (Vec<_>, Vec<_>) = paths
            .iter()
            .cloned()
            .partition(|path| path.to_str().is_some_and(str::is_ascii));
        let mut untracked = Vec::new();
        for chunk in plain.chunks(PATHS_PER_CALL) {
            self.split(repo, folder, chunk, &mut untracked)?;
        }
        for path in accented {
            if !self.tracks_accented(repo, folder, &path)? {
                untracked.push(path);
            }
        }
        Some(untracked)
    }
}

impl GitRepoFiles<'_> {
    /// True when git, asked in `repo`, answers for `repo` and knows what it
    /// tracks. A broken `.git` makes git answer for a project further up, a
    /// `core.worktree` for another folder; a lost index makes it answer that
    /// nothing is tracked, which is true only before the first commit.
    fn speaks_for(&self, repo: &Path, folder: &str) -> bool {
        let line = |args: &[&str]| {
            run_git(self.0, folder, args)
                .ok()
                .filter(|outcome| outcome.success())
                .map(|outcome| PathBuf::from(outcome.stdout.trim_end_matches('\n')))
        };
        let same = line(&["rev-parse", "--show-toplevel"]).is_some_and(|top| {
            let identity = |path: &Path| fs::metadata(path).map(|m| (m.dev(), m.ino())).ok();
            identity(repo).is_some_and(|here| identity(&top) == Some(here))
        });
        if !same {
            return false;
        }
        let index = line(&["rev-parse", "--git-path", "index"]);
        if index.is_some_and(|index| fs::metadata(repo.join(index)).is_ok_and(|m| m.is_file())) {
            return true;
        }
        // No commit yet: `--verify` ends with status 1 and says nothing.
        run_git(self.0, folder, &["rev-parse", "--verify", "-q", "HEAD"])
            .is_ok_and(|outcome| outcome.status == Some(1))
    }

    /// Adds the untracked ones of `paths`, all ASCII: a group git lists
    /// nothing for is untracked whole, any other is halved until one path is
    /// left. The answer is never matched by name, since git may spell a name
    /// in another letter case than the disk does.
    fn split(
        &self,
        repo: &Path,
        folder: &str,
        paths: &[PathBuf],
        untracked: &mut Vec<PathBuf>,
    ) -> Option<()> {
        if paths.is_empty() {
            return Some(());
        }
        let specs = paths
            .iter()
            .map(|path| Some(format!(":(top,literal,icase){}", inside(repo, path)?)))
            .collect::<Option<Vec<_>>>()?;
        if self.listed(folder, &specs)?.is_empty() {
            untracked.extend_from_slice(paths);
        } else if paths.len() > 1 {
            let (left, right) = paths.split_at(paths.len() / 2);
            self.split(repo, folder, left, untracked)?;
            self.split(repo, folder, right, untracked)?;
        }
        Some(())
    }

    /// Whether git tracks `path` or a file under it, whatever Unicode form
    /// and letter case the index holds: git lists every name that agrees in
    /// its ASCII part, and those are compared composed and in lower case.
    fn tracks_accented(&self, repo: &Path, folder: &str, path: &Path) -> Option<bool> {
        let name = inside(repo, path)?;
        let pattern = ascii_pattern(name);
        let specs = [
            format!(":(top,glob,icase){pattern}"),
            format!(":(top,glob,icase){pattern}/**"),
        ];
        let wanted = composed(name).to_lowercase();
        Some(self.listed(folder, &specs)?.split('\0').any(|listed| {
            composed(listed)
                .to_lowercase()
                .strip_prefix(&wanted)
                .is_some_and(|rest| rest.is_empty() || rest.starts_with('/'))
        }))
    }

    fn listed(&self, folder: &str, specs: &[String]) -> Option<String> {
        let mut args = vec!["ls-files", "-z", "--"];
        args.extend(specs.iter().map(String::as_str));
        let outcome = run_git(self.0, folder, &args).ok()?;
        outcome.success().then_some(outcome.stdout)
    }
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
pub(super) fn linked_worktrees(repo: &Path) -> Vec<PathBuf> {
    let Ok(entries) = fs::read_dir(repo.join(".git/worktrees")) else {
        return Vec::new();
    };
    let mut found: Vec<PathBuf> = entries
        .flatten()
        .filter_map(|entry| {
            let file = entry.path().join("gitdir");
            // Anything but a small regular file (a pipe would block) is not git's.
            fs::symlink_metadata(&file)
                .ok()
                .filter(|m| m.is_file() && m.len() <= LINK_BYTES)?;
            let text = fs::read_to_string(file).ok()?;
            let link = Path::new(text.trim_end_matches(['\n', '\r']));
            // A relative link (`worktree.useRelativePaths`) would need `..`
            // resolved by hand; such a worktree is found where it lies.
            let folder = link.is_absolute().then(|| link.parent()).flatten()?;
            (link.file_name()? == ".git").then(|| folder.to_path_buf())
        })
        .collect();
    found.sort();
    found
}
