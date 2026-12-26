//! What the Projects sheet cleaned, for Clean History: the last
//! [`MAX_RUNS`] runs in `~/Library/Application Support/Tiny/clean-history.json`,
//! and older ones while a worktree of theirs may still be in the Trash: this
//! is all that names it before the Trash is emptied.
//!
//! A worktree is written down before it goes to the Trash, with its branch,
//! commit and the files git ignores in it, because after the move git is
//! asked to forget it (`git worktree prune`) and nothing else says what it
//! was. A worktree that cannot be written down is not moved: a history that
//! cannot be read takes no writes, since a new one would hide what it held.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use super::ignored::Ignored;
use super::json_file::{JsonFile, HOME_RELATIVE};

const FILE_NAME: &str = "clean-history.json";
const VERSION: u32 = 1;
pub const MAX_RUNS: usize = 20;
/// The most kept for worktrees that may still be in the Trash.
const MAX_RUNS_IN_TRASH: usize = 500;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
struct Document {
    version: u32,
    /// Oldest first.
    runs: Vec<Run>,
}

/// One Clean or one move the person confirmed.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Run {
    /// Unix seconds.
    pub at: i64,
    pub what: Cleaned,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Cleaned {
    Worktrees(Vec<MovedWorktree>),
    BuildOutput {
        folders: u64,
        projects: u64,
        bytes: u64,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MovedWorktree {
    pub path: PathBuf,
    /// Its repository's git directory.
    pub git_dir: PathBuf,
    /// The branch's short name; `None` when detached.
    pub branch: Option<String>,
    pub head: String,
    /// As the confirmation showed it.
    pub bytes: Option<u64>,
    pub ignored: Ignored,
    pub state: State,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum State {
    /// Written right before the move. It stays so only when TinySift ended
    /// before it could write how the move went.
    Moving,
    /// In the Trash, at `to` when macOS said where.
    Moved { to: Option<PathBuf> },
}

#[derive(Debug, Clone)]
pub struct History {
    file: JsonFile,
}

impl History {
    pub fn at(path: PathBuf) -> Self {
        Self {
            file: JsonFile { path },
        }
    }

    pub fn for_home(home: &Path) -> Self {
        Self::at(home.join(HOME_RELATIVE).join(FILE_NAME))
    }

    /// Newest first. A worktree whose move never got to be written down is
    /// listed only when its folder is no longer in its place. A file that
    /// cannot be read is an error, never an empty history.
    pub fn runs(&self) -> io::Result<Vec<Run>> {
        let mut runs = self.read()?;
        for run in &mut runs {
            if let Cleaned::Worktrees(worktrees) = &mut run.what {
                worktrees
                    .retain(|w| w.state != State::Moving || fs::symlink_metadata(&w.path).is_err());
            }
        }
        runs.retain(|run| !matches!(&run.what, Cleaned::Worktrees(w) if w.is_empty()));
        runs.reverse();
        Ok(runs)
    }

    /// Starts one run of moves at `at`; nothing is written until a worktree
    /// is about to move.
    pub fn moves(&self, at: i64) -> Moves<'_> {
        Moves { history: self, at }
    }

    pub fn add_build_output(
        &self,
        folders: u64,
        projects: u64,
        bytes: u64,
        at: i64,
    ) -> io::Result<()> {
        let what = Cleaned::BuildOutput {
            folders,
            projects,
            bytes,
        };
        self.change(|runs| runs.push(Run { at, what }))
    }

    /// A history of another version, or one that cannot be read, is an error:
    /// it is never taken for an empty one.
    fn read(&self) -> io::Result<Vec<Run>> {
        match self.file.read::<Document>()? {
            None => Ok(Vec::new()),
            Some(document) if document.version == VERSION => Ok(document.runs),
            Some(_) => Err(io::Error::other("the history has another version")),
        }
    }

    fn change(&self, edit: impl FnOnce(&mut Vec<Run>)) -> io::Result<()> {
        let _lock = self.file.lock()?;
        let mut runs = self.read()?;
        edit(&mut runs);
        let mut older = runs.len().saturating_sub(MAX_RUNS);
        runs.retain(|run| {
            let recent = older == 0;
            older = older.saturating_sub(1);
            recent || may_be_in_trash(run)
        });
        runs.drain(..runs.len().saturating_sub(MAX_RUNS_IN_TRASH));
        self.file.write(&Document {
            version: VERSION,
            runs,
        })
    }
}

/// Whether a worktree of `run` is in the Trash, or macOS does not let
/// TinySift look.
fn may_be_in_trash(run: &Run) -> bool {
    let Cleaned::Worktrees(worktrees) = &run.what else {
        return false;
    };
    worktrees.iter().any(|worktree| match &worktree.state {
        State::Moved { to: Some(to) } => !matches!(
            fs::symlink_metadata(to),
            Err(e) if e.kind() == io::ErrorKind::NotFound
        ),
        _ => true,
    })
}

/// The worktrees of one confirmed move, written one by one.
pub struct Moves<'a> {
    history: &'a History,
    at: i64,
}

impl Moves<'_> {
    pub(super) fn about_to_move(&self, worktree: MovedWorktree) -> io::Result<()> {
        self.edit(|worktrees| worktrees.push(worktree))
    }

    pub(super) fn moved(&self, path: &Path, to: Option<PathBuf>) -> io::Result<()> {
        let mut found = false;
        self.edit(|worktrees| {
            if let Some(worktree) = worktrees.iter_mut().rfind(|w| w.path == path) {
                worktree.state = State::Moved { to };
                found = true;
            }
        })?;
        // Not so when the file was removed since.
        found
            .then_some(())
            .ok_or_else(|| io::Error::other("it is no longer in the history"))
    }

    /// The Trash refused it.
    pub(super) fn stayed(&self, path: &Path) -> io::Result<()> {
        self.edit(|worktrees| worktrees.retain(|w| w.path != path || w.state != State::Moving))
    }

    fn edit(&self, edit: impl FnOnce(&mut Vec<MovedWorktree>)) -> io::Result<()> {
        self.history.change(|runs| {
            let index = runs
                .iter()
                .rposition(|run| run.at == self.at && matches!(run.what, Cleaned::Worktrees(_)));
            let index = index.unwrap_or_else(|| {
                runs.push(Run {
                    at: self.at,
                    what: Cleaned::Worktrees(Vec::new()),
                });
                runs.len() - 1
            });
            if let Cleaned::Worktrees(worktrees) = &mut runs[index].what {
                edit(worktrees);
                if worktrees.is_empty() {
                    runs.remove(index);
                }
            }
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn worktree(path: &Path) -> MovedWorktree {
        MovedWorktree {
            path: path.to_path_buf(),
            git_dir: "/repo/.git".into(),
            branch: Some("feat".into()),
            head: "abc".into(),
            bytes: Some(7),
            ignored: Ignored::default(),
            state: State::Moving,
        }
    }

    #[test]
    fn a_run_keeps_what_moved_and_drops_what_stayed() {
        let dir = tempfile::tempdir().unwrap();
        let history = History::at(dir.path().join("tiny/clean-history.json"));
        assert!(history.runs().unwrap().is_empty());
        let (gone, stays) = (dir.path().join("gone"), dir.path().join("stays"));
        fs::create_dir(&stays).unwrap();

        let moves = history.moves(5);
        moves.about_to_move(worktree(&gone)).unwrap();
        moves.about_to_move(worktree(&stays)).unwrap();
        // As after a crash: only the folder that is not there was moved.
        let Cleaned::Worktrees(shown) = &history.runs().unwrap()[0].what else {
            panic!("worktrees expected");
        };
        assert_eq!(shown.len(), 1);
        assert_eq!((&shown[0].path, &shown[0].state), (&gone, &State::Moving));

        let to = Some(PathBuf::from("/Trash/gone"));
        moves.moved(&gone, to.clone()).unwrap();
        moves.stayed(&stays).unwrap();
        history.add_build_output(3, 2, 9, 6).unwrap();
        let runs = history.runs().unwrap();
        assert_eq!(runs.iter().map(|r| r.at).collect::<Vec<_>>(), [6, 5]);
        let Cleaned::Worktrees(moved) = &runs[1].what else {
            panic!("worktrees expected");
        };
        assert_eq!(moved.len(), 1);
        assert_eq!(moved[0].state, State::Moved { to });

        let refused = history.moves(7);
        refused.about_to_move(worktree(&stays)).unwrap();
        refused.stayed(&stays).unwrap();
        assert_eq!(
            history.runs().unwrap().len(),
            2,
            "a run that moved nothing is none"
        );
    }

    #[test]
    fn the_last_twenty_runs_stay_and_an_unreadable_file_takes_no_writes() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("clean-history.json");
        let history = History::at(path.clone());
        for at in 0..25 {
            history.add_build_output(1, 1, 1, at).unwrap();
        }
        let ats = |history: &History| -> Vec<i64> {
            history.runs().unwrap().iter().map(|r| r.at).collect()
        };
        assert_eq!(ats(&history), (5..25).rev().collect::<Vec<_>>());

        // Twenty-five moves still in the Trash outlast the twenty; one that
        // left it does not.
        let gone = dir.path().join("gone");
        let in_trash = dir.path().join("in-trash");
        fs::create_dir(&in_trash).unwrap();
        let emptied = dir.path().join("emptied");
        for at in 100..126 {
            let moves = history.moves(at);
            moves.about_to_move(worktree(&gone)).unwrap();
            let to = if at == 103 { &emptied } else { &in_trash };
            moves.moved(&gone, Some(to.clone())).unwrap();
        }
        history.add_build_output(1, 1, 1, 200).unwrap();
        let mut kept: Vec<i64> = (100..126).filter(|at| *at != 103).collect();
        kept.push(200);
        kept.reverse();
        assert_eq!(ats(&history), kept);

        fs::write(&path, b"{not json").unwrap();
        assert!(history.runs().is_err(), "unreadable is not empty");
        assert!(history.add_build_output(1, 1, 1, 30).is_err());
        assert!(history.moves(30).about_to_move(worktree(&gone)).is_err());
        assert_eq!(fs::read(&path).unwrap(), b"{not json");
    }
}
