//! Clean History for Swift: the last runs the Projects sheet finished, and
//! what git ignores in a worktree, asked before the confirmation shows it.
//! Outside the gate: nothing here moves or deletes a file.

use std::path::PathBuf;

use tiny_core::runner::RealRunner;
use tiny_core::worktrees::history::{Cleaned, History, MovedWorktree, Run, State};
use tiny_core::worktrees::ignored::{self, Ignored};
use tiny_core::worktrees::repo;

use super::now;
use crate::{FfiError, TinySession};

/// What git ignores in a worktree and no build brings back.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiIgnored {
    /// Paths in it, a folder with a trailing `/`; `.env` files first.
    pub names: Vec<String>,
    /// How many more there are than `names` holds.
    pub more: u64,
    /// Why git could not say; `names` may then lack some.
    pub unread: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWorktreeIgnored {
    pub path: String,
    pub ignored: FfiIgnored,
}

/// A worktree TinySift moved to the Trash.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiMovedWorktree {
    pub path: String,
    /// Its repository's name.
    pub repo: String,
    /// The branch's short name; `None` when detached.
    pub branch: Option<String>,
    /// The full commit ID of `HEAD`.
    pub head: String,
    /// The size its confirmation showed.
    pub bytes: Option<u64>,
    pub ignored: FfiIgnored,
    /// Where it is in the Trash; `None` when macOS did not say.
    pub trash_path: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCleaned {
    Worktrees {
        worktrees: Vec<FfiMovedWorktree>,
    },
    BuildOutput {
        folders: u64,
        projects: u64,
        bytes: u64,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCleanRun {
    /// Unix seconds.
    pub at: i64,
    pub what: FfiCleaned,
}

#[uniffi::export]
impl TinySession {
    /// The last 20 runs, and older moves still in the Trash, newest first.
    pub fn clean_history(&self) -> Result<Vec<FfiCleanRun>, FfiError> {
        let history = History::for_home(&self.worktree_home()?);
        let runs = history.runs().map_err(|e| FfiError::Io {
            detail: e.to_string(),
        })?;
        Ok(runs.into_iter().map(Into::into).collect())
    }

    /// Writes down a run that cleaned build output only.
    pub fn clean_history_add_build_output(
        &self,
        folders: u64,
        projects: u64,
        bytes: u64,
    ) -> Result<(), FfiError> {
        History::for_home(&self.worktree_home()?)
            .add_build_output(folders, projects, bytes, now())
            .map_err(|e| FfiError::Io {
                detail: e.to_string(),
            })
    }

    /// What git ignores in each of `paths` that the last `worktree_list`
    /// showed; another path is left out. Runs inspect-only git: call it off
    /// the main thread.
    pub fn worktree_ignored(&self, paths: Vec<String>) -> Vec<FfiWorktreeIgnored> {
        let listed = self.worktrees().listed_paths();
        paths
            .into_iter()
            .filter(|path| listed.contains(&PathBuf::from(path)))
            .map(|path| FfiWorktreeIgnored {
                ignored: ignored::of(&RealRunner, path.as_ref()).into(),
                path,
            })
            .collect()
    }
}

impl From<Ignored> for FfiIgnored {
    fn from(ignored: Ignored) -> Self {
        Self {
            names: ignored.names,
            more: ignored.more,
            unread: ignored.unread,
        }
    }
}

impl From<MovedWorktree> for FfiMovedWorktree {
    fn from(worktree: MovedWorktree) -> Self {
        Self {
            path: worktree.path.to_string_lossy().into_owned(),
            repo: repo::name(&worktree.git_dir),
            branch: worktree.branch,
            head: worktree.head,
            bytes: worktree.bytes,
            ignored: worktree.ignored.into(),
            trash_path: match worktree.state {
                State::Moving => None,
                State::Moved { to } => to.map(|to| to.to_string_lossy().into_owned()),
            },
        }
    }
}

impl From<Run> for FfiCleanRun {
    fn from(run: Run) -> Self {
        let what = match run.what {
            Cleaned::Worktrees(worktrees) => FfiCleaned::Worktrees {
                worktrees: worktrees.into_iter().map(Into::into).collect(),
            },
            Cleaned::BuildOutput {
                folders,
                projects,
                bytes,
            } => FfiCleaned::BuildOutput {
                folders,
                projects,
                bytes,
            },
        };
        Self { at: run.at, what }
    }
}
