//! The preview's single use, against a temporary home, a launchd that only
//! lists and a Trash that only records.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;
use std::time::Duration;

use tiny_core::clean::finder_trash::TrashError;
use tiny_core::clean::protection::RuleScope;
use tiny_core::login_items::MemoryList;
use tiny_core::runner::{CommandError, CommandOutcome, CommandOutput};

use super::*;

/// launchd with one job that is not ours; any change panics.
struct Launchd;

impl CommandRunner for Launchd {
    fn which(&self, bin: &str) -> bool {
        panic!("{bin} must not be looked up")
    }
    fn run(&self, bin: &str, _: &[&str]) -> CommandOutput {
        panic!("{bin} must not run")
    }
    fn output(
        &self,
        bin: &str,
        args: &[&str],
        _: Duration,
    ) -> Result<CommandOutcome, CommandError> {
        if bin == "mdfind" {
            return Ok(CommandOutcome {
                status: Some(0),
                stdout: "/Finder.app kMDItemCFBundleIdentifier = com.apple.finder\n".into(),
                stderr: String::new(),
            });
        }
        assert!(args[0].starts_with("print"), "{args:?}");
        Ok(CommandOutcome {
            status: Some(0),
            stdout: "x = {\n\tservices = {\n\t\t 1 0 \tcom.apple.Finder\n\t}\n}\n".into(),
            stderr: String::new(),
        })
    }
}

#[derive(Default)]
struct RecordingTrash(Mutex<Vec<PathBuf>>);

impl Trash for RecordingTrash {
    fn move_to_trash(&self, path: &Path) -> Result<(), TrashError> {
        self.0.lock().unwrap().push(path.to_path_buf());
        Ok(())
    }
}

struct World {
    root: PathBuf,
    home: PathBuf,
    session: std::sync::Arc<TinySession>,
    trash: RecordingTrash,
}

impl Drop for World {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

impl World {
    fn new() -> Self {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let tmp = std::fs::canonicalize(std::env::temp_dir()).unwrap();
        let root = tmp.join(format!(
            "tiny-ffi-startup-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let home = root.join("home");
        for folder in ["Applications", "Library/LaunchAgents"] {
            std::fs::create_dir_all(home.join(folder)).unwrap();
        }
        let session = TinySession::new();
        session.inject_clean_inputs(&home, &home, home.join("rules"));
        Self {
            root,
            home,
            session,
            trash: RecordingTrash::default(),
        }
    }

    /// The startup file of an app that is not in `~/Applications`; its row's ID.
    fn left(&self, label: &str) -> String {
        let program = self.home.join("Applications/Zz Gone.app/Contents/MacOS/x");
        let path = self
            .home
            .join(format!("Library/LaunchAgents/{label}.plist"));
        let body = format!(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\"><dict><key>Label</key><string>{label}</string><key>Program</key><string>{}</string></dict></plist>",
            program.display()
        );
        std::fs::write(&path, body).unwrap();
        format!("gui:{}", path.display())
    }

    fn preview(&self, ids: &[&String]) -> Result<FfiStartupFilesPreview, FfiError> {
        let ids: Vec<String> = ids.iter().map(|id| (*id).clone()).collect();
        self.session
            .startup_preview(&ids, &self.seams(&MemoryList::with(&[])))
    }

    fn run(&self, preview: &str) -> Result<FfiStartupFilesReport, FfiError> {
        self.session
            .move_startup_files(preview, &self.seams(&MemoryList::with(&[])))
    }

    fn seams<'a>(&'a self, list: &'a MemoryList) -> Seams<'a> {
        Seams {
            runner: &Launchd,
            list,
            trash: &self.trash,
        }
    }

    fn moved(&self) -> usize {
        self.trash.0.lock().unwrap().len()
    }
}

#[test]
fn a_preview_names_its_files_and_moves_them_once() {
    let w = World::new();
    let (a, b) = (w.left("zz.gone.a"), w.left("zz.gone.b"));
    let other = w.left("zz.gone.c");
    let preview = w.preview(&[&b, &a]).unwrap();
    let ids: Vec<&String> = preview.files.iter().map(|file| &file.id).collect();
    assert_eq!(ids, [&b, &a]);
    assert_eq!(preview.files[0].app, "Zz Gone");
    assert_eq!(w.moved(), 0);

    assert!(matches!(w.run("s0"), Err(FfiError::PreviewInvalid { .. })));
    let report = w.run(&preview.preview_id).unwrap();
    assert_eq!((report.moved_count, report.stopped), (2, None));
    assert!(!report.results.iter().any(|one| one.still_loaded));
    assert!(report.results.iter().all(|one| one.id != other));
    assert_eq!(w.moved(), 2);
    assert!(matches!(
        w.run(&preview.preview_id),
        Err(FfiError::PreviewInvalid { .. })
    ));
    assert_eq!(w.moved(), 2);
    assert!(!w.session.is_busy());
}

#[test]
fn a_wrong_selection_makes_no_preview_and_drops_the_last() {
    let w = World::new();
    let a = w.left("zz.gone.a");
    let wrong = "gui:/etc/hosts".to_string();
    for ids in [&[][..], &[&a, &wrong], &[&a, &a]] {
        let last = w.preview(&[&a]).unwrap();
        assert!(matches!(w.preview(ids), Err(FfiError::InvalidInput { .. })));
        assert!(matches!(
            w.run(&last.preview_id),
            Err(FfiError::PreviewInvalid { .. })
        ));
    }
    assert_eq!(w.moved(), 0);
}

#[test]
fn an_old_preview_changed_rules_or_a_busy_session_move_nothing() {
    let w = World::new();
    let a = w.left("zz.gone.a");
    for wall in [false, true] {
        let preview = w.preview(&[&a]).unwrap();
        {
            let mut state = w.session.login_items_state();
            let stored = state.startup.as_mut().unwrap();
            if wall {
                stored.expires_at_wall = SystemTime::now();
            } else {
                stored.expires_at = Instant::now();
            }
        }
        assert!(matches!(
            w.run(&preview.preview_id),
            Err(FfiError::PreviewInvalid { .. })
        ));
    }

    let preview = w.preview(&[&a]).unwrap();
    let write = w.session.begin().unwrap();
    assert!(matches!(w.run(&preview.preview_id), Err(FfiError::Busy)));
    assert!(matches!(w.preview(&[&a]), Err(FfiError::Busy)));
    drop(write);

    let store = w.session.protection_store(&w.home);
    let mut lease = store.lease().unwrap();
    let revision = lease.snapshot().revision;
    lease
        .add(revision, &w.home.join("Applications"), RuleScope::Directory)
        .unwrap();
    drop(lease);
    assert!(matches!(
        w.run(&preview.preview_id),
        Err(FfiError::ProtectionChanged)
    ));
    assert_eq!(w.moved(), 0);
}
