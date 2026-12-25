//! Large files inside git projects (LW1): which of them git does not track,
//! and where a project's linked worktrees are. Git is only asked to read its
//! index, with the options every inspected repository gets
//! (`project_activity::run_git`): no hook, monitor or fetch may run.

use std::fs;
use std::path::{Path, PathBuf};

use crate::clean::providers::project_activity::{fetch_refusal, run_git};
use crate::runner::CommandRunner;

/// Paths given to one `git` at most, far below the argument limit.
const PATHS_PER_CALL: usize = 200;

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
        if !matches!(fetch_refusal(self.0, folder), Ok(None)) {
            return None;
        }
        let mut untracked = Vec::new();
        for chunk in paths.chunks(PATHS_PER_CALL) {
            self.split(repo, folder, chunk, &mut untracked)?;
        }
        Some(untracked)
    }
}

impl GitRepoFiles<'_> {
    /// Adds the untracked ones of `paths`: a group git lists nothing for is
    /// untracked whole, any other is halved until one path is left. The
    /// answer is never matched by name, since git may spell a name with
    /// other letter case or Unicode form than the disk does.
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
        if !self.lists_any(repo, folder, paths)? {
            untracked.extend_from_slice(paths);
        } else if paths.len() > 1 {
            let (left, right) = paths.split_at(paths.len() / 2);
            self.split(repo, folder, left, untracked)?;
            self.split(repo, folder, right, untracked)?;
        }
        Some(())
    }

    fn lists_any(&self, repo: &Path, folder: &str, paths: &[PathBuf]) -> Option<bool> {
        let specs = paths
            .iter()
            .map(|path| {
                let inside = path.strip_prefix(repo).ok()?.to_str()?;
                Some(format!(":(top,literal,icase){inside}"))
            })
            .collect::<Option<Vec<_>>>()?;
        let mut args = vec!["ls-files", "-z", "--"];
        args.extend(specs.iter().map(String::as_str));
        let outcome = run_git(self.0, folder, &args).ok()?;
        outcome.success().then_some(!outcome.stdout.is_empty())
    }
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
            let text = fs::read_to_string(entry.path().join("gitdir")).ok()?;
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
