use std::os::unix::fs::PermissionsExt;

use super::super::{in_trash, InTrash};
use super::*;
use crate::clean::fs_safe::fingerprint;
use tempfile::TempDir;

fn part(category_id: &str, path: PathBuf) -> MovedPart {
    MovedPart {
        category_id: category_id.into(),
        path,
    }
}

struct Home {
    root: PathBuf,
    store: PutBackStore,
    now: SystemTime,
    _dir: TempDir,
}

impl Home {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let root = fs::canonicalize(dir.path()).unwrap();
        fs::create_dir(root.join(".Trash")).unwrap();
        Self {
            store: PutBackStore::for_home(&root),
            root,
            now: SystemTime::now(),
            _dir: dir,
        }
    }

    /// `name` in the Trash, moved there from the home.
    fn item(&self, name: &str) -> KeptItem {
        let trashed = self.root.join(".Trash").join(name);
        fs::write(&trashed, name).unwrap();
        KeptItem {
            id: name.into(),
            category_id: "downloads-old".into(),
            size: 7,
            trashed: TrashedItem {
                moved: UndoItem {
                    original: self.root.join(name),
                    fingerprint: fingerprint(&trashed).unwrap(),
                    trashed,
                },
                apps: vec!["Slack".into()],
                parts: vec![
                    part("downloads-old", self.root.join(name)),
                    part("chat-caches", self.root.join(name).join("inside")),
                ],
                added: None,
            },
            put_back: false,
        }
    }

    fn run(&self, id: &str, days_ago: u64, names: &[&str]) -> KeptRun {
        KeptRun {
            id: id.into(),
            at: self.now - Duration::from_secs(days_ago * 24 * 60 * 60),
            items: names.iter().map(|name| self.item(name)).collect(),
        }
    }

    fn listed(&self) -> Vec<(String, Vec<String>)> {
        let runs = self.store.runs(self.now).unwrap().into_iter();
        runs.map(|run| (run.id, run.items.into_iter().map(|item| item.id).collect()))
            .collect()
    }

    fn file(&self) -> &Path {
        &self.store.file.path
    }

    /// Edits the stored text, as another disk or a later file would read.
    fn rewrite(&self, edit: impl Fn(&mut serde_json::Value)) {
        let mut document = serde_json::from_slice(&fs::read(self.file()).unwrap()).unwrap();
        edit(&mut document);
        fs::write(self.file(), serde_json::to_vec(&document).unwrap()).unwrap();
    }
}

fn names(listed: &[(String, Vec<String>)]) -> Vec<&str> {
    listed.iter().map(|(id, _)| id.as_str()).collect()
}

#[test]
fn a_run_comes_back_as_it_was_from_an_owner_only_file() {
    let home = Home::new();
    assert!(home.listed().is_empty());
    assert!(!home.file().exists(), "reading makes nothing");
    let run = home.run("one", 0, &["a", "b"]);
    home.store.add(&run, home.now).unwrap();
    let mode = fs::metadata(home.file()).unwrap().permissions().mode();
    assert_eq!(mode & 0o777, 0o600);
    let kept = home.store.runs(home.now).unwrap().remove(0);
    assert_eq!((kept.id.as_str(), kept.at), ("one", run.at));
    for (was, is) in run.items.iter().zip(&kept.items) {
        assert_eq!(in_trash(&is.trashed), InTrash::Yes);
        assert_eq!(is.trashed.moved.fingerprint, was.trashed.moved.fingerprint);
        assert_eq!(is.trashed.moved.original, was.trashed.moved.original);
        assert_eq!(is.trashed.apps, ["Slack"]);
        assert_eq!(is.trashed.parts, was.trashed.parts);
        assert_eq!((is.size, &is.category_id), (7, &was.category_id));
    }
}

#[test]
fn a_run_ends_after_thirty_days_or_with_its_items() {
    let home = Home::new();
    for (id, days, file) in [("old", 31, "a"), ("last", 30, "b"), ("new", 1, "c")] {
        home.store
            .add(&home.run(id, days, &[file]), home.now)
            .unwrap();
    }
    assert_eq!(names(&home.listed()), ["last", "new"]);
    fs::remove_file(home.root.join(".Trash/b")).unwrap();
    home.store.forget("new", &["c".into()], home.now).unwrap();
    let text = fs::read_to_string(home.file()).unwrap();
    for id in ["old", "last", "new"] {
        assert!(!text.contains(id), "{id} is forgotten: {text}");
    }
}

/// Without its Trash folder (another disk, not mounted) an item is kept in the
/// file and offered nowhere.
#[test]
fn an_item_that_cannot_be_looked_for_is_not_forgotten() {
    let home = Home::new();
    home.store
        .add(&home.run("one", 0, &["a"]), home.now)
        .unwrap();
    let away = home.root.join("away");
    fs::rename(home.root.join(".Trash"), &away).unwrap();
    assert!(home.listed().is_empty());
    home.store.prune(home.now).unwrap();
    fs::rename(&away, home.root.join(".Trash")).unwrap();
    assert_eq!(names(&home.listed()), ["one"]);
}

#[test]
fn another_volume_or_an_inode_used_again_is_not_the_item() {
    let home = Home::new();
    home.store
        .add(&home.run("one", 0, &["a"]), home.now)
        .unwrap();
    let good = fs::read(home.file()).unwrap();
    home.rewrite(|d| d["runs"][0]["items"][0]["volume"] = "another".into());
    assert!(home.listed().is_empty());
    fs::write(home.file(), &good).unwrap();
    assert_eq!(names(&home.listed()), ["one"]);
    if created(&home.root.join(".Trash/a")).is_some() {
        home.rewrite(|d| {
            d["runs"][0]["items"][0]["created"][0] = 1.into();
        });
        assert!(home.listed().is_empty());
    }
}

#[test]
fn a_damaged_or_newer_file_shows_no_list_and_is_left_alone() {
    let home = Home::new();
    let run = home.run("one", 0, &["a"]);
    home.store.add(&run, home.now).unwrap();
    home.rewrite(|d| d["version"] = 2.into());
    let newer = fs::read(home.file()).unwrap();
    for text in [&b"{ not json"[..], &newer] {
        fs::write(home.file(), text).unwrap();
        assert!(home.store.runs(home.now).is_err());
        assert!(home.store.add(&run, home.now).is_err());
        assert_eq!(fs::read(home.file()).unwrap(), text);
    }
}

/// Old archives hold such dates; one must not cost the run its record.
#[test]
fn a_file_dated_before_1970_is_kept() {
    for before in [
        Duration::new(3, 500_000_000),
        Duration::new(0, 500_000_000),
        Duration::from_secs(2),
    ] {
        let home = Home::new();
        let mut run = home.run("one", 0, &["a", "b"]);
        let trashed = run.items[0].trashed.moved.trashed.clone();
        let file = fs::File::options().write(true).open(&trashed).unwrap();
        file.set_modified(SystemTime::UNIX_EPOCH - before).unwrap();
        run.items[0].trashed.moved.fingerprint = fingerprint(&trashed).unwrap();
        home.store.add(&run, home.now).unwrap();
        let kept = home.store.runs(home.now).unwrap().remove(0);
        assert_eq!(kept.items.len(), 2);
        assert_eq!(in_trash(&kept.items[0].trashed), InTrash::Yes, "{before:?}");
    }
}

/// Crash reports of the whole Mac, and iCloud Drive's own Trash.
#[test]
fn the_other_places_a_clean_moves_between_are_kept() {
    let home = Home::new();
    let mut run = home.run("one", 0, &["a", "b"]);
    run.items[0].trashed.moved.original = Path::new(SYS_DIAG).join("a.ips");
    let cloud = home
        .root
        .join("Library/Mobile Documents/com~apple~CloudDocs/.Trash");
    fs::create_dir_all(&cloud).unwrap();
    fs::rename(&run.items[1].trashed.moved.trashed, cloud.join("b")).unwrap();
    run.items[1].trashed.moved.trashed = cloud.join("b");
    home.store.add(&run, home.now).unwrap();
    assert_eq!(home.listed()[0].1, ["a", "b"]);
}

#[test]
fn a_later_move_to_the_same_place_ends_the_older_one() {
    let home = Home::new();
    let first = home.run("one", 1, &["a", "b"]);
    home.store.add(&first, home.now).unwrap();
    let again = KeptRun {
        id: "two".into(),
        at: home.now,
        items: vec![first.items[0].clone()],
    };
    home.store.add(&again, home.now).unwrap();
    let list = |id: &str, item: &str| (id.to_string(), vec![item.to_string()]);
    assert_eq!(home.listed(), [list("one", "b"), list("two", "a")]);
}

/// The file is data: it cannot send TinySift outside the home or to a file
/// that is in no Trash.
#[test]
fn a_path_no_clean_would_write_is_not_offered() {
    let home = Home::new();
    let run = home.run("one", 0, &["a"]);
    fs::write(home.root.join("live"), "a").unwrap();
    home.store.add(&run, home.now).unwrap();
    let good = fs::read(home.file()).unwrap();
    let text = |path: PathBuf| path.to_str().unwrap().to_string();
    for (key, path) in [
        ("trashed", text(home.root.join(".Trash/../live"))),
        ("trashed", text(home.root.join("live"))),
        ("trashed", text(home.root.join("Work/.Trash/a"))),
        ("original", "/Library/LaunchDaemons/a".to_string()),
        ("original", text(home.root.join("../a"))),
    ] {
        fs::write(home.file(), &good).unwrap();
        home.rewrite(|d| d["runs"][0]["items"][0][key] = path.clone().into());
        assert!(home.listed().is_empty(), "{key} {path}");
    }
}

#[test]
fn pruning_and_clearing_leave_no_name_behind() {
    let home = Home::new();
    home.store.prune(home.now).unwrap();
    home.store.clear().unwrap();
    assert!(!home.file().exists(), "neither makes the file");
    home.store
        .add(&home.run("one", 0, &["a", "b"]), home.now)
        .unwrap();
    fs::remove_file(home.root.join(".Trash/a")).unwrap();
    home.store.prune(home.now).unwrap();
    assert_eq!(home.listed()[0].1, ["b"]);
    assert!(!fs::read_to_string(home.file())
        .unwrap()
        .contains(".Trash/a"));
    fs::write(home.file(), "{ not json, .Trash/b").unwrap();
    home.store.clear().unwrap();
    assert!(!fs::read_to_string(home.file()).unwrap().contains(".Trash"));
    assert!(home.listed().is_empty());
}

/// Another disk at the same place has a Trash of its own, which says nothing
/// about this item.
#[test]
fn another_volume_at_its_place_does_not_end_an_item() {
    let home = Home::new();
    home.store
        .add(&home.run("one", 0, &["a"]), home.now)
        .unwrap();
    home.rewrite(|d| d["runs"][0]["items"][0]["volume"] = "another".into());
    fs::remove_file(home.root.join(".Trash/a")).unwrap();
    home.store.prune(home.now).unwrap();
    let text = fs::read_to_string(home.file()).unwrap();
    assert!(text.contains("another"), "kept for its own disk: {text}");
}

/// What is written can always be read back: the oldest runs go first, and a
/// run too large on its own leaves the file as it was.
#[test]
fn a_list_too_large_to_read_back_is_never_written() {
    let home = Home::new();
    let heavy = |id: &str, file: &str, megabytes: usize| {
        let mut run = home.run(id, 0, &[file]);
        run.items[0].trashed.apps = vec!["x".repeat(megabytes << 20)];
        run
    };
    home.store.add(&heavy("one", "a", 9), home.now).unwrap();
    home.store.add(&heavy("two", "b", 9), home.now).unwrap();
    assert_eq!(names(&home.listed()), ["two"]);
    assert!(home.store.add(&heavy("three", "c", 17), home.now).is_err());
    assert_eq!(names(&home.listed()), ["two"]);
}
