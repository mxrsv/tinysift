//! Each case in a temp folder that stands for the home, with its own
//! `.Trash`. Nothing here touches the real Trash.

use std::cell::Cell;
use std::io;
use std::path::PathBuf;

use super::*;
use crate::clean::fs_safe::fingerprint;
use crate::clean::process::test_support::{FailingProbe, MockChecker};
use tempfile::TempDir;

struct Home {
    root: PathBuf,
    _dir: TempDir,
}

impl Home {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        // Test-owned fixtures use physical paths, not macOS's /var temp alias.
        let root = fs::canonicalize(dir.path()).unwrap();
        fs::create_dir(root.join(".Trash")).unwrap();
        fs::create_dir(root.join("Folder")).unwrap();
        Self { root, _dir: dir }
    }

    /// `Folder/name`, holding its own name, moved to the Trash.
    fn trashed(&self, name: &str) -> TrashedItem {
        let original = self.root.join("Folder").join(name);
        fs::write(&original, name).unwrap();
        self.trash(original)
    }

    fn trash(&self, original: PathBuf) -> TrashedItem {
        let trashed = self.root.join(".Trash").join(original.file_name().unwrap());
        let fingerprint = fingerprint(&original).unwrap();
        fs::rename(&original, &trashed).unwrap();
        TrashedItem {
            added: added_at(&trashed),
            moved: UndoItem {
                original,
                trashed,
                fingerprint,
            },
            apps: Vec::new(),
            parts: Vec::new(),
        }
    }
}

fn one(item: &TrashedItem) -> PutBackOutcome {
    put_back(std::slice::from_ref(item), &[], &MockChecker::none()).remove(0)
}

fn back() -> PutBackOutcome {
    PutBackOutcome::Moved(UndoOutcome::Restored)
}

#[test]
fn a_file_and_a_folder_go_back_as_the_same_items() {
    let home = Home::new();
    let file = home.trashed("a.dmg");
    let folder = home.root.join("Folder/cache");
    fs::create_dir(&folder).unwrap();
    fs::write(folder.join("inside"), b"1234").unwrap();
    let folder = home.trash(folder);
    for item in [&file, &folder] {
        assert_eq!(in_trash(item), InTrash::Yes);
        assert_eq!(one(item), back());
        assert_eq!(in_trash(item), InTrash::No);
        assert_eq!(
            fingerprint(&item.moved.original).unwrap(),
            item.moved.fingerprint
        );
    }
    assert_eq!(fs::read(&file.moved.original).unwrap(), b"a.dmg");
    assert_eq!(
        fs::read(folder.moved.original.join("inside")).unwrap(),
        b"1234"
    );
}

#[test]
fn an_item_that_cannot_go_back_stays_and_never_stops_the_others() {
    let home = Home::new();
    let taken = home.trashed("taken");
    let emptied = home.trashed("emptied");
    let swapped = home.trashed("swapped");
    let fine = home.trashed("fine");
    fs::write(&taken.moved.original, b"made again").unwrap();
    fs::remove_file(&emptied.moved.trashed).unwrap();
    fs::remove_file(&swapped.moved.trashed).unwrap();
    fs::write(&swapped.moved.trashed, b"another file").unwrap();
    assert_eq!(in_trash(&emptied), InTrash::No);
    assert_eq!(in_trash(&swapped), InTrash::Replaced);
    let items = [taken, emptied, swapped, fine];
    assert_eq!(
        put_back(&items, &[], &MockChecker::none()),
        vec![
            PutBackOutcome::Moved(UndoOutcome::OriginalExists),
            PutBackOutcome::Moved(UndoOutcome::NotInTrash),
            PutBackOutcome::Moved(UndoOutcome::Replaced),
            back(),
        ]
    );
    let [taken, _, swapped, _] = &items;
    assert_eq!(fs::read(&taken.moved.original).unwrap(), b"made again");
    assert_eq!(fs::read(&taken.moved.trashed).unwrap(), b"taken");
    assert_eq!(fs::read(&swapped.moved.trashed).unwrap(), b"another file");
    assert!(!swapped.moved.original.exists());
}

#[test]
fn a_folder_that_is_gone_or_a_link_now_gets_nothing() {
    let home = Home::new();
    let item = home.trashed("a");
    let folder = home.root.join("Folder");
    fs::remove_dir(&folder).unwrap();
    let missing = PutBackOutcome::Moved(UndoOutcome::FolderMissing);
    assert_eq!(one(&item), missing);
    assert!(!folder.exists(), "no folder is made");

    let elsewhere = home.root.join("Elsewhere");
    fs::create_dir(&elsewhere).unwrap();
    std::os::unix::fs::symlink(&elsewhere, &folder).unwrap();
    assert_eq!(one(&item), missing);
    assert_eq!(fs::read_dir(&elsewhere).unwrap().count(), 0);

    // A link further up, with a real folder under it.
    fs::remove_file(&folder).unwrap();
    fs::create_dir(&folder).unwrap();
    fs::create_dir(folder.join("deep")).unwrap();
    let deep = folder.join("deep/b");
    fs::write(&deep, b"b").unwrap();
    let deep = home.trash(deep);
    fs::rename(&folder, elsewhere.join("Folder")).unwrap();
    std::os::unix::fs::symlink(elsewhere.join("Folder"), &folder).unwrap();
    assert_eq!(one(&deep), missing);
    assert_eq!(in_trash(&deep), InTrash::Yes);
}

#[test]
fn an_open_app_or_a_check_that_fails_keeps_the_item_in_the_trash() {
    let home = Home::new();
    let mut item = home.trashed("Cache");
    item.apps = vec!["Safari".into(), "Slack".into()];
    let open = MockChecker::with_running(["Slack"]);
    let items = [item];
    assert_eq!(
        put_back(&items, &[], &open),
        vec![PutBackOutcome::AppRunning("Slack".into())]
    );
    assert!(matches!(
        put_back(&items, &[], &FailingProbe)[..],
        [PutBackOutcome::AppCheckFailed(_)]
    ));
    assert_eq!(in_trash(&items[0]), InTrash::Yes);
    assert_eq!(one(&items[0]), back());
}

/// Makes a file at the original path during the app check, the last moment
/// before the item's own checks.
struct MakesFile {
    path: PathBuf,
    calls: Cell<u32>,
}

impl AppProbe for MakesFile {
    fn probe(&self, _: &str) -> Result<bool, String> {
        self.calls.set(self.calls.get() + 1);
        fs::write(&self.path, b"new").unwrap();
        Ok(false)
    }
}

#[test]
fn a_file_the_app_makes_during_its_check_is_not_replaced() {
    let home = Home::new();
    let mut item = home.trashed("Cache");
    item.apps = vec!["Safari".into()];
    let probe = MakesFile {
        path: item.moved.original.clone(),
        calls: Cell::new(0),
    };
    assert_eq!(
        put_back(std::slice::from_ref(&item), &[], &probe),
        vec![PutBackOutcome::Moved(UndoOutcome::OriginalExists)]
    );
    assert_eq!(probe.calls.get(), 1);
    assert_eq!(fs::read(&item.moved.original).unwrap(), b"new");
    assert_eq!(in_trash(&item), InTrash::Yes);
}

/// A look at the Trash that fails for any reason but "nothing there" is not
/// an emptied Trash. A link loop fails the look for every user, root included.
#[test]
fn a_trash_that_cannot_be_read_is_not_an_emptied_one() {
    let home = Home::new();
    let item = home.trashed("a");
    let trash = home.root.join(".Trash");
    fs::rename(&trash, home.root.join("kept")).unwrap();
    std::os::unix::fs::symlink(&trash, &trash).unwrap();
    assert_eq!(in_trash(&item), InTrash::Unreadable);
    assert!(matches!(
        one(&item),
        PutBackOutcome::Moved(UndoOutcome::Failed(_))
    ));
    // Quitting an app would not let TinySift look.
    let mut item = item;
    item.apps = vec!["Safari".into()];
    let probe = MockChecker::with_running(["Safari"]);
    let said = put_back(std::slice::from_ref(&item), &[], &probe).remove(0);
    assert!(matches!(
        said,
        PutBackOutcome::Moved(UndoOutcome::Failed(_))
    ));
    assert!(!item.moved.original.exists());
}

#[test]
fn what_macos_answers_without_full_disk_access_is_a_refusal() {
    for code in [libc::EPERM, libc::EACCES] {
        let error = io::Error::from_raw_os_error(code);
        assert!(!is_missing(&error));
        assert!(matches!(
            crate::clean::undo::refused(&error),
            UndoOutcome::NoPermission(_)
        ));
    }
    assert!(is_missing(&io::Error::from_raw_os_error(libc::ENOENT)));
}

/// Someone put the item back by hand and it went to the Trash again: that
/// move is not the recorded one. Only APFS records the date.
#[cfg(target_os = "macos")]
#[test]
fn an_item_moved_to_the_trash_again_by_someone_else_is_not_offered() {
    let home = Home::new();
    let mut item = home.trashed("a");
    assert_eq!(in_trash(&item), InTrash::Yes);
    item.added = item.added.map(|then| then - 60);
    assert_eq!(in_trash(&item), InTrash::No);
    let outcome = put_back(std::slice::from_ref(&item), &[], &MockChecker::none()).remove(0);
    assert_eq!(outcome, PutBackOutcome::Moved(UndoOutcome::NotInTrash));
}

/// A category that knows what `self.1` says of anything it lists.
struct Knows(&'static str, Running);

impl CleanProvider for Knows {
    fn id(&self) -> &'static str {
        self.0
    }
    fn label(&self) -> &'static str {
        self.0
    }
    fn inclusion_reason(&self) -> String {
        String::new()
    }
    fn risk(&self) -> crate::clean::types::RiskLevel {
        crate::clean::types::RiskLevel::Review
    }
    fn discover(
        &self,
        _ctx: &crate::clean::scan_context::ScanContext<'_>,
    ) -> crate::error::Result<Vec<crate::clean::types::CleanItem>> {
        Ok(Vec::new())
    }
    fn blocks_put_back(&self, _path: &std::path::Path) -> Running {
        self.1.clone()
    }
}

#[test]
fn a_program_only_a_category_knows_keeps_the_item_in_the_trash() {
    let home = Home::new();
    let mut item = home.trashed("a");
    let part = |id: &str| MovedPart {
        category_id: id.into(),
        path: item.moved.original.clone(),
    };
    item.parts = vec![part("own"), part("carried")];
    let ask = |carried: Option<Running>| {
        let mut providers: Vec<Box<dyn CleanProvider>> =
            vec![Box::new(Knows("own", Running::Nobody))];
        providers.extend(carried.map(|r| Box::new(Knows("carried", r)) as Box<dyn CleanProvider>));
        put_back(
            std::slice::from_ref(&item),
            &providers,
            &MockChecker::none(),
        )
        .remove(0)
    };
    assert_eq!(
        ask(Some(Running::By("Gradle".into()))),
        PutBackOutcome::AppRunning("Gradle".into())
    );
    assert_eq!(
        ask(Some(Running::CannotTell("no list".into()))),
        PutBackOutcome::AppCheckFailed("no list".into())
    );
    assert!(
        matches!(ask(None), PutBackOutcome::AppCheckFailed(_)),
        "a category no longer there cannot be asked"
    );
    assert_eq!(in_trash(&item), InTrash::Yes);
    assert_eq!(ask(Some(Running::Nobody)), back());
}

#[test]
fn what_quitting_cannot_change_is_said_before_an_open_app() {
    let home = Home::new();
    let open = |item: &TrashedItem| {
        let probe = MockChecker::with_running(["Safari"]);
        put_back(std::slice::from_ref(item), &[], &probe).remove(0)
    };
    let mut item = home.trashed("a");
    item.apps = vec!["Safari".into()];
    assert_eq!(open(&item), PutBackOutcome::AppRunning("Safari".into()));
    fs::write(&item.moved.original, "new").unwrap();
    let said = PutBackOutcome::Moved(UndoOutcome::OriginalExists);
    assert_eq!(open(&item), said);
    fs::remove_dir_all(home.root.join("Folder")).unwrap();
    let said = PutBackOutcome::Moved(UndoOutcome::FolderMissing);
    assert_eq!(open(&item), said);
    fs::write(&item.moved.trashed, "changed in the Trash").unwrap();
    let said = PutBackOutcome::Moved(UndoOutcome::Replaced);
    assert_eq!(open(&item), said);
    fs::remove_file(&item.moved.trashed).unwrap();
    let said = PutBackOutcome::Moved(UndoOutcome::NotInTrash);
    assert_eq!(open(&item), said);
}
