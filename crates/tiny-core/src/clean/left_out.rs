//! Folders the user told the app to leave alone: Smart Clean, Large Files
//! and Duplicates list nothing in them. The list only takes away from a scan.
//! It is no "always keep" rule ([`protection`](super::protection)), which
//! lists an item and refuses to move it.
//!
//! A folder is known by its device and inode as well as by its spelling, so
//! another case, another Unicode form or a link on the way to it is still
//! that folder. One that is gone matches by its spelling until it returns.

use std::collections::HashSet;
use std::fs::{self, Metadata};
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

type Identity = (u64, u64);

fn identity(meta: &Metadata) -> Identity {
    (meta.dev(), meta.ino())
}

/// The list, read once when a scan starts.
#[derive(Debug, Clone, Default)]
pub struct LeftOutFolders {
    /// As the user picked them, and where they really are when that differs.
    spelled: Vec<PathBuf>,
    folders: HashSet<Identity>,
    /// Every folder that holds one of `folders`.
    above: HashSet<Identity>,
}

impl LeftOutFolders {
    pub fn new(folders: &[PathBuf]) -> Self {
        let mut list = Self::default();
        for folder in folders {
            if let Ok(meta) = fs::metadata(folder) {
                list.folders.insert(identity(&meta));
            }
            let real = fs::canonicalize(folder).ok().filter(|real| real != folder);
            for path in std::iter::once(folder.clone()).chain(real) {
                let above = path.ancestors().skip(1);
                list.above
                    .extend(above.filter_map(|dir| Some(identity(&fs::metadata(dir).ok()?))));
                list.spelled.push(path);
            }
        }
        list
    }

    pub fn is_empty(&self) -> bool {
        self.spelled.is_empty()
    }

    /// Whether the folder at `path`, reached from one that is not left out,
    /// is a folder of the list: all a walk going down needs to ask.
    pub fn stops_at(&self, path: &Path) -> bool {
        !self.is_empty()
            && (self.spelled.iter().any(|folder| folder == path)
                || fs::symlink_metadata(path)
                    .is_ok_and(|meta| self.folders.contains(&identity(&meta))))
    }

    /// Whether `path` is a folder of the list or lies in one.
    pub fn covers(&self, path: &Path) -> bool {
        if self.is_empty() || !path.is_absolute() {
            return false;
        }
        self.stops_at(path)
            || self.spelled.iter().any(|folder| path.starts_with(folder))
            || path.ancestors().skip(1).any(|dir| {
                fs::metadata(dir).is_ok_and(|meta| self.folders.contains(&identity(&meta)))
            })
    }

    /// Whether taking `path` would take something of the list: it is covered,
    /// or a folder of the list lies in it.
    pub fn touched_by(&self, path: &Path) -> bool {
        self.covers(path)
            || self.spelled.iter().any(|folder| folder.starts_with(path))
            || (!self.is_empty()
                && fs::symlink_metadata(path)
                    .is_ok_and(|meta| self.above.contains(&identity(&meta))))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    fn tree() -> (tempfile::TempDir, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().canonicalize().unwrap();
        fs::create_dir_all(root.join("work/keep/deep")).unwrap();
        fs::create_dir_all(root.join("work/keeper")).unwrap();
        (dir, root)
    }

    #[test]
    fn a_folder_covers_itself_and_what_is_in_it_and_nothing_beside_it() {
        let (_dir, root) = tree();
        let list = LeftOutFolders::new(&[root.join("work/keep")]);
        assert!(list.stops_at(&root.join("work/keep")));
        assert!(!list.stops_at(&root.join("work/keep/deep")));
        assert!(list.covers(&root.join("work/keep")));
        assert!(list.covers(&root.join("work/keep/deep/file")));
        assert!(!list.covers(&root.join("work/keeper")));
        assert!(!list.covers(&root.join("work")));
        assert!(list.touched_by(&root.join("work")));
        assert!(!list.touched_by(&root.join("work/keeper")));
    }

    #[test]
    fn a_link_on_the_way_to_a_folder_does_not_hide_it() {
        let (_dir, root) = tree();
        symlink(root.join("work"), root.join("link")).unwrap();
        let by_link = LeftOutFolders::new(&[root.join("link/keep")]);
        assert!(by_link.covers(&root.join("work/keep/deep")));
        assert!(by_link.touched_by(&root.join("work")));
        let by_name = LeftOutFolders::new(&[root.join("work/keep")]);
        assert!(by_name.covers(&root.join("link/keep/deep")));
        // Taking the link takes nothing it leads to.
        assert!(!by_name.touched_by(&root.join("link")));
    }

    #[test]
    fn a_folder_that_is_gone_matches_by_name() {
        let (_dir, root) = tree();
        let list = LeftOutFolders::new(&[root.join("work/gone")]);
        assert!(list.covers(&root.join("work/gone/later")));
        assert!(list.touched_by(&root.join("work")));
        assert!(!list.covers(&root.join("work/keep")));
    }

    #[test]
    fn an_empty_list_leaves_nothing_out() {
        let (_dir, root) = tree();
        let list = LeftOutFolders::new(&[]);
        assert!(!list.stops_at(&root) && !list.covers(&root) && !list.touched_by(&root));
    }
}
