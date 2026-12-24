//! Folders macOS asks the person about before a program reads them. A read
//! nobody asked for (at launch) opens nothing there, or the first thing the
//! app shows is a permission question about a folder it never mentioned.

use std::path::{Path, PathBuf};

/// Under the home folder: Files & Folders' three, then iCloud Drive and
/// other cloud providers.
const IN_HOME: &[&str] = &[
    "Desktop",
    "Documents",
    "Downloads",
    "Library/Mobile Documents",
    "Library/CloudStorage",
];
/// Removable and network volumes are asked about too.
const VOLUMES: &str = "/Volumes";

/// The folders a read leaves alone; empty when the person asked for it.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GuardedFolders {
    roots: Vec<PathBuf>,
}

impl GuardedFolders {
    /// Nothing is left alone.
    pub fn none() -> Self {
        Self::default()
    }

    /// Everything macOS asks about, for this home folder.
    pub fn for_home(home: &Path) -> Self {
        let mut roots = vec![PathBuf::from(VOLUMES)];
        for folder in IN_HOME {
            let root = home.join(folder);
            // Resolving reads links and names, never what a folder holds.
            if let Ok(real) = root.canonicalize() {
                if real != root {
                    roots.push(real);
                }
            }
            roots.push(root);
        }
        Self { roots }
    }

    /// Whether opening `path` could make macOS ask: it, or what its links
    /// lead to, lies in one of the folders.
    pub fn covers(&self, path: &Path) -> bool {
        !self.roots.is_empty()
            && (self.holds(path) || path.canonicalize().is_ok_and(|real| self.holds(&real)))
    }

    /// Letter case is ignored, as the startup disk ignores it.
    fn holds(&self, path: &Path) -> bool {
        self.roots.iter().any(|root| {
            let mut parts = path.components();
            root.components().all(|wanted| {
                parts
                    .next()
                    .is_some_and(|part| part.as_os_str().eq_ignore_ascii_case(wanted.as_os_str()))
            })
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_covers_the_folders_whatever_the_case_and_nothing_beside_them() {
        let guarded = GuardedFolders::for_home(Path::new("/Users/nobody-here"));
        for path in [
            "/Users/nobody-here/Documents/a/run.sh",
            "/Users/nobody-here/documents/run.sh",
            "/Users/nobody-here/Desktop/A.app",
            "/Users/nobody-here/Downloads",
            "/Users/nobody-here/Library/Mobile Documents/com~apple~CloudDocs/x",
            "/Users/nobody-here/Library/CloudStorage/Dropbox/x",
            "/Volumes/USB/tool",
        ] {
            assert!(guarded.covers(Path::new(path)), "{path}");
            assert!(!GuardedFolders::none().covers(Path::new(path)), "{path}");
        }
        for path in [
            "/Users/nobody-here/Documents-old/run.sh",
            "/Users/nobody-here/Library/LaunchAgents/x.plist",
            "/Users/someone-else/Documents/run.sh",
            "/Applications/A.app",
        ] {
            assert!(!guarded.covers(Path::new(path)), "{path}");
        }
    }

    #[test]
    fn a_link_that_leads_into_a_folder_is_covered() {
        let dir = tempfile::tempdir().unwrap();
        let home = dir.path().join("home");
        std::fs::create_dir_all(home.join("Documents")).unwrap();
        std::fs::write(home.join("Documents/tool"), b"").unwrap();
        let link = dir.path().join("tool");
        std::os::unix::fs::symlink(home.join("Documents/tool"), &link).unwrap();
        assert!(GuardedFolders::for_home(&home).covers(&link));
    }
}
