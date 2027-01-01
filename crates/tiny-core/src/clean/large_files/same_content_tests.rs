//! Large files compared by content (`HomeWalk::compare`) on temp-dir fixtures
//! with 1 MB limits. Nothing reads the real home.

use std::collections::HashSet;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::SystemTime;

use tempfile::TempDir;

use super::boundary_tests::zip;
use super::last_used::NoLastUsed;
use super::repos::RepoFiles;
use super::*;
use crate::progress::Progress;

const MB: usize = 1 << 20;

struct Home {
    _dir: TempDir,
    root: PathBuf,
    claimed: HashSet<PathBuf>,
    tracked: Tracked,
    within: Option<PathBuf>,
}

/// Git that has exactly these files.
struct Tracked(Vec<PathBuf>);

impl RepoFiles for Tracked {
    fn untracked(
        &self,
        _repo: &Path,
        paths: &[PathBuf],
        _around: bool,
        _cancel: Option<&AtomicBool>,
    ) -> Option<Vec<PathBuf>> {
        let free = paths.iter().filter(|p| !self.0.contains(p));
        Some(free.cloned().collect())
    }
}

/// 2 MB that differ by `seed` only in the middle, where no partial read looks.
fn bytes(seed: u8) -> Vec<u8> {
    let mut bytes = vec![7u8; 2 * MB];
    bytes[MB] = seed;
    bytes
}

impl Home {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().canonicalize().unwrap().join("home");
        fs::create_dir_all(&root).unwrap();
        Self {
            _dir: dir,
            root,
            claimed: HashSet::new(),
            tracked: Tracked(Vec::new()),
            within: None,
        }
    }

    fn write(&self, relative: &str, bytes: &[u8]) -> PathBuf {
        let path = self.root.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, bytes).unwrap();
        path
    }

    fn scan(&self) -> HomeScan {
        self.scan_until(None, None)
    }

    fn scan_until(
        &self,
        cancel: Option<&AtomicBool>,
        progress: crate::progress::ProgressCallback<'_>,
    ) -> HomeScan {
        let min = MB as u64;
        let walk = HomeWalk {
            left_out: &Default::default(),
            home: &self.root,
            limits: Limits {
                copy_min_bytes: min,
                only_copy_min_bytes: min,
                other_min_bytes: min,
                owned_min_bytes: min,
                cloud_min_bytes: min,
                ..Limits::default()
            },
            last_used: &NoLastUsed,
            repos: Some(&self.tracked),
            media_libraries: false,
            compare: Some(CompareContents {
                within: self.within.as_deref(),
            }),
            now: SystemTime::now(),
            claimed: &self.claimed,
        };
        scan_home(&walk, cancel, progress)
    }
}

/// `(file name, group, name of the file that stays)`, in name order.
fn rows(scan: &HomeScan) -> Vec<(String, &'static str, Option<String>)> {
    let name = |path: &Path| path.file_name().unwrap().to_string_lossy().into_owned();
    let mut rows: Vec<_> = scan
        .files
        .iter()
        .map(|f| {
            let stays = f.copy.as_ref().map(|c| name(&c.keeper));
            (name(&f.path), f.group.id(), stays)
        })
        .collect();
    rows.sort();
    rows
}

fn copy(row: &str, stays: &str) -> (String, &'static str, Option<String>) {
    (row.into(), "copies", Some(stays.into()))
}

fn alone(row: &str) -> (String, &'static str, Option<String>) {
    (row.into(), "no_copy_found", None)
}

#[test]
fn a_copy_under_another_name_in_another_folder_is_found() {
    let home = Home::new();
    let keeper = home.write("Movies/Demo.mov", &bytes(1));
    home.write("Downloads/Demo final.mov", &bytes(1));
    home.write("Documents/data.zip", &bytes(2));
    home.write("Documents/notes.xyz", &vec![1u8; 3 * MB]);
    let scan = home.scan();
    // `data.zip` has their length and the same first and last bytes.
    assert_eq!(
        rows(&scan),
        [
            copy("Demo final.mov", "Demo.mov"),
            alone("data.zip"),
            alone("notes.xyz"),
        ]
    );
    let row = scan.files.iter().find(|f| f.copy.is_some()).unwrap();
    let of = row.copy.as_ref().unwrap();
    assert_eq!(of.keeper, keeper);
    assert_eq!(of.keep_rule.id(), "not_in_downloads_or_backup");
    assert_eq!((of.facts, of.keeper_duration_ms), (None, None));
    assert!(row.frees.bytes >= 2 * MB as u64);
}

#[test]
fn of_three_identical_files_one_stays_for_the_other_two() {
    let home = Home::new();
    for file in ["Movies/a.mp4", "Desktop/a (1).mp4", "Downloads/b.mp4"] {
        home.write(file, &bytes(1));
    }
    assert_eq!(
        rows(&home.scan()),
        [copy("a (1).mp4", "a.mp4"), copy("b.mp4", "a.mp4")]
    );
}

#[test]
fn a_file_that_is_not_offered_stays_for_its_copy() {
    // An installer's own row, and a file git has.
    for tracked in [false, true] {
        let mut home = Home::new();
        fs::create_dir_all(home.root.join("code/.git")).unwrap();
        let fixed = home.write("code/app.dmg", &bytes(1));
        home.write("Movies/app copy.dmg", &bytes(1));
        match tracked {
            true => home.tracked = Tracked(vec![fixed]),
            false => home.claimed = HashSet::from([fixed]),
        }
        let scan = home.scan();
        assert_eq!(rows(&scan), [copy("app copy.dmg", "app.dmg")]);
        let of = scan.files[0].copy.as_ref().unwrap();
        assert_eq!(of.keep_rule, KeepRule::NotOffered);
    }
}

#[test]
fn a_model_a_tool_keeps_stays_for_the_one_in_plain_sight() {
    let home = Home::new();
    home.write("Models/x.gguf", &bytes(1));
    home.write(".local/share/tool/models/y.gguf", &bytes(1));
    let scan = home.scan();
    assert_eq!(rows(&scan), [copy("x.gguf", "y.gguf")]);
    let of = scan.files[0].copy.as_ref().unwrap();
    assert_eq!(of.keep_rule, KeepRule::KeptByTool);
}

#[test]
fn in_a_folder_scan_the_copy_outside_it_stays() {
    let mut home = Home::new();
    home.write("Movies/a.mp4", &bytes(1));
    home.write("Downloads/b.mp4", &bytes(1));
    home.within = Some(home.root.join("Movies"));
    assert_eq!(rows(&home.scan()), [copy("a.mp4", "b.mp4")]);
}

#[test]
fn a_hard_link_is_no_copy() {
    let home = Home::new();
    let file = home.write("Movies/a.mp4", &bytes(1));
    fs::hard_link(&file, home.root.join("Movies/b.mp4")).unwrap();
    assert!(home.scan().files.iter().all(|f| f.copy.is_none()));
}

/// A file that cannot be read may hold the same bytes as any of its length.
#[test]
fn nothing_is_claimed_beside_a_file_that_cannot_be_read() {
    let home = Home::new();
    let shut = home.write("Movies/shut.mp4", &bytes(1));
    home.write("Movies/open.mp4", &bytes(1));
    home.write("Movies/other.mp4", &vec![1u8; 3 * MB]);
    fs::set_permissions(&shut, fs::Permissions::from_mode(0o000)).unwrap();
    if fs::File::open(&shut).is_ok() {
        return; // root reads anything
    }
    let only = |name: &str| (name.to_string(), "only_copy", None);
    assert_eq!(
        rows(&home.scan()),
        [only("open.mp4"), alone("other.mp4"), only("shut.mp4")]
    );
}

/// Two rows of Copies never need each other to stay, so all can be picked.
#[test]
fn an_archive_row_and_a_copy_row_never_need_each_other() {
    let film = bytes(1);
    let packed = zip(&[("set/", Vec::new()), ("set/film.mp4", film.clone())]);
    // The archive has a copy itself.
    let home = Home::new();
    home.write("Movies/set.zip", &packed);
    home.write("Movies/set/film.mp4", &film);
    home.write("Downloads/set.zip", &packed);
    let scan = home.scan();
    assert_eq!(rows(&scan)[1], copy("set.zip", "set.zip"));
    assert_eq!(rows(&scan)[0], alone("film.mp4"));
    assert_eq!(scan.files.len(), 2);
    // Its unpacked file is the copy that goes.
    let home = Home::new();
    home.write("Downloads/set.zip", &packed);
    home.write("Downloads/set/film.mp4", &film);
    home.write("Movies/film.mp4", &film);
    assert_eq!(
        rows(&home.scan()),
        [copy("film.mp4", "film.mp4"), alone("set.zip")]
    );
    // Neither: the archive's row, as without a comparison.
    let home = Home::new();
    home.write("Downloads/set.zip", &packed);
    home.write("Downloads/set/film.mp4", &film);
    let scan = home.scan();
    assert_eq!(rows(&scan), [("set.zip".into(), "copies", None)]);
    assert!(scan.files[0].extracted.is_some());
}

#[test]
fn a_length_no_other_file_has_is_never_read() {
    let home = Home::new();
    home.write("Movies/a.mp4", &bytes(1));
    home.write("Movies/b.mp4", &vec![1u8; 3 * MB]);
    let seen = Mutex::new(Vec::new());
    let note = |p: Progress| seen.lock().unwrap().push(p.operation);
    assert_eq!(
        rows(&home.scan_until(None, Some(&note))),
        [alone("a.mp4"), alone("b.mp4")]
    );
    assert!(seen.lock().unwrap().iter().all(|op| op == "scan"));
}

#[test]
fn a_stop_while_reading_claims_nothing() {
    let home = Home::new();
    home.write("Movies/a.mp4", &bytes(1));
    home.write("Downloads/b.mp4", &bytes(1));
    let stop = AtomicBool::new(false);
    let note = |p: Progress| {
        if p.operation == "compare" {
            stop.store(true, Ordering::Release);
        }
    };
    let scan = home.scan_until(Some(&stop), Some(&note));
    assert!(stop.load(Ordering::Acquire));
    assert!(rows(&scan)
        .iter()
        .all(|(_, group, _)| *group == "only_copy"));
}
