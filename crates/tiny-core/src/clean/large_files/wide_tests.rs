//! The wider rules (spec 2026-12-25-large-files-wider-scan) on temp-dir
//! fixtures with 1 MB limits and real `git` projects. Nothing reads the real
//! home.

use std::collections::HashSet;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::AtomicBool;
use std::time::{Duration, SystemTime};

use tempfile::TempDir;

use crate::clean::fs_safe::PathFingerprint;

use super::last_used::NoLastUsed;
use super::packages::{holds_only, stamp, Unstamped};
use super::repos::{GitRepoFiles, RepoFiles};
use super::*;
use crate::runner::RealRunner;

const MB: usize = 1 << 20;
const DAY: Duration = Duration::from_secs(86_400);

struct Home {
    _dir: TempDir,
    root: PathBuf,
    now: SystemTime,
}

/// Git that cannot answer.
struct NoAnswer;

impl RepoFiles for NoAnswer {
    fn untracked(
        &self,
        _repo: &Path,
        _paths: &[PathBuf],
        _around: bool,
        _cancel: Option<&AtomicBool>,
    ) -> Option<Vec<PathBuf>> {
        None
    }
}

impl Home {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().canonicalize().unwrap().join("home");
        fs::create_dir_all(root.join("Documents")).unwrap();
        Self {
            _dir: dir,
            root,
            now: SystemTime::now(),
        }
    }

    /// A 2 MB file changed `days` ago; contents differ by path.
    fn file(&self, relative: &str, days: u32) -> PathBuf {
        let path = self.root.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        let seed = relative.len();
        let block: Vec<u8> = (0..2 * MB).map(|i| ((i + seed) % 251) as u8).collect();
        let mut out = fs::File::create(&path).unwrap();
        out.write_all(&block).unwrap();
        out.set_modified(self.now - DAY * days).unwrap();
        path
    }

    fn small(&self, relative: &str) {
        let path = self.root.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, "x").unwrap();
    }

    fn git(&self, folder: &str, args: &[&str]) {
        let folder = self.root.join(folder);
        fs::create_dir_all(&folder).unwrap();
        let out = Command::new("/usr/bin/git")
            .args(["-c", "user.name=t", "-c", "user.email=t@example.com"])
            .args(["-c", "commit.gpgsign=false"])
            .args(args)
            .current_dir(&folder)
            .env("GIT_CONFIG_GLOBAL", "/dev/null")
            .env("GIT_CONFIG_NOSYSTEM", "1")
            .output()
            .unwrap();
        assert!(out.status.success(), "{args:?}: {out:?}");
    }

    fn scan_asking(&self, repos: Option<&dyn RepoFiles>) -> HomeScan {
        self.scan_with(repos, true)
    }

    fn scan_with(&self, repos: Option<&dyn RepoFiles>, media_libraries: bool) -> HomeScan {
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
            repos,
            media_libraries,
            now: self.now,
            claimed: &HashSet::new(),
        };
        scan_home(&walk, None, None)
    }

    fn scan(&self) -> HomeScan {
        self.scan_asking(Some(&GitRepoFiles::with_git(&RealRunner)))
    }

    /// `(home-relative path, reason)` of every row, by path.
    fn rows(&self, scan: &HomeScan) -> Vec<(String, String)> {
        let mut rows: Vec<_> = scan
            .files
            .iter()
            .map(|f| {
                let path = f.path.strip_prefix(&self.root).unwrap();
                (path.to_string_lossy().into_owned(), f.reason.clone())
            })
            .collect();
        rows.sort();
        rows
    }

    fn paths(&self, scan: &HomeScan) -> Vec<String> {
        self.rows(scan).into_iter().map(|(path, _)| path).collect()
    }
}

#[test]
fn a_project_lists_what_git_does_not_track_and_nothing_else() {
    let home = Home::new();
    home.git("code/web-film", &["init", "-q"]);
    fs::write(home.root.join("code/web-film/.gitignore"), "out/\n").unwrap();
    home.file("code/web-film/assets/intro.mov", 5);
    home.file("code/web-film/Data Set.parquet", 5);
    home.git("code/web-film", &["add", "."]);
    home.git("code/web-film", &["commit", "-qm", "x"]);
    home.file("code/web-film/out/raw [1].mov", 5);
    home.file("code/web-film/new.parquet", 5);
    let scan = home.scan();
    assert_eq!(
        home.rows(&scan),
        [
            (
                "code/web-film/new.parquet".to_string(),
                "PARQUET file in project web-film · git has no copy".to_string()
            ),
            (
                "code/web-film/out/raw [1].mov".to_string(),
                "Video in project web-film · git has no copy".to_string()
            ),
        ]
    );
    assert!(scan.unchecked_projects.is_empty());
    // Without the wider rules the project is left alone, as before.
    assert!(home.scan_asking(None).files.is_empty());
}

#[test]
fn a_project_git_cannot_answer_for_lists_nothing_and_is_named() {
    let home = Home::new();
    home.git("code/app", &["init", "-q"]);
    home.file("code/app/raw.mov", 5);
    let scan = home.scan_asking(Some(&NoAnswer));
    assert!(scan.files.is_empty());
    assert_eq!(scan.unchecked_projects, [home.root.join("code/app")]);
}

#[test]
fn a_project_that_could_fetch_is_not_asked() {
    let home = Home::new();
    home.git("code/app", &["init", "-q"]);
    home.git("code/app", &["config", "remote.origin.promisor", "true"]);
    home.file("code/app/raw.mov", 5);
    let scan = home.scan();
    assert!(scan.files.is_empty());
    assert_eq!(scan.unchecked_projects.len(), 1);
}

#[test]
fn a_tracked_file_is_no_copy_row_either() {
    let home = Home::new();
    home.git("code/app", &["init", "-q"]);
    let folder = home.root.join("code/app");
    home.file("code/app/clips/take.zip", 5);
    home.git("code/app", &["add", "-f", "."]);
    let repo = GitRepoFiles::with_git(&RealRunner);
    let tracked = folder.join("clips/take.zip");
    let other = home.file("code/app/clips/other.zip", 5);
    assert_eq!(
        repo.untracked(&folder, &[tracked.clone(), other.clone()], false, None),
        Some(vec![other])
    );
    // A folder that holds a tracked file is tracked.
    assert_eq!(
        repo.untracked(&folder, &[folder.join("clips")], false, None),
        Some(vec![])
    );
    // Git's spelling and the disk's may differ in case.
    assert_eq!(
        repo.untracked(&folder, &[folder.join("clips/TAKE.zip")], false, None),
        Some(vec![])
    );
}

#[test]
fn a_linked_worktree_is_searched_once_even_in_a_hidden_folder() {
    let home = Home::new();
    home.git("code/app", &["init", "-q"]);
    home.small("code/app/a.txt");
    home.git("code/app", &["add", "."]);
    home.git("code/app", &["commit", "-qm", "x"]);
    for tree in [
        ".claude/worktrees/beats",
        "../plain-tree",
        // Smart Clean lists these worktrees whole.
        "../../.codex/worktrees/one",
    ] {
        home.git("code/app", &["worktree", "add", "-q", "--detach", tree]);
    }
    home.file("code/app/.claude/worktrees/beats/out/raw.mov", 5);
    home.file("code/app/.claude/settings/other.mov", 5);
    home.file("code/plain-tree/raw.mov", 5);
    home.file(".codex/worktrees/one/raw.mov", 5);
    let scan = home.scan();
    assert_eq!(
        home.paths(&scan),
        [
            "code/app/.claude/worktrees/beats/out/raw.mov",
            "code/plain-tree/raw.mov"
        ]
    );
}

#[test]
fn a_worktree_link_that_leaves_the_home_or_passes_a_symlink_is_not_followed() {
    let home = Home::new();
    home.git("code/app", &["init", "-q"]);
    let outside = home.root.parent().unwrap().join("outside");
    fs::create_dir_all(&outside).unwrap();
    fs::write(outside.join(".git"), "gitdir: x").unwrap();
    fs::write(outside.join("raw.mov"), vec![7u8; 2 * MB]).unwrap();
    std::os::unix::fs::symlink(&outside, home.root.join("link")).unwrap();
    for (name, target) in [("a", outside.clone()), ("b", home.root.join("link"))] {
        let entry = home.root.join("code/app/.git/worktrees").join(name);
        fs::create_dir_all(&entry).unwrap();
        fs::write(
            entry.join("gitdir"),
            format!("{}/.git\n", target.to_str().unwrap()),
        )
        .unwrap();
    }
    assert!(home.scan().files.is_empty());
}

#[test]
fn a_file_is_listed_whatever_its_age() {
    let home = Home::new();
    home.file("Documents/customers.parquet", 6);
    home.file("Documents/old.parquet", 400);
    let scan = home.scan();
    assert_eq!(
        home.rows(&scan),
        [
            (
                "Documents/customers.parquet".to_string(),
                "PARQUET file · changed 6 days ago".to_string()
            ),
            (
                "Documents/old.parquet".to_string(),
                "PARQUET file · changed 400 days ago".to_string()
            ),
        ]
    );
    assert!(scan.files.iter().all(|f| f.changed.is_some()));
    assert_eq!(
        home.paths(&home.scan_asking(None)),
        ["Documents/old.parquet"]
    );
}

#[test]
fn old_downloads_still_belong_to_smart_clean() {
    let home = Home::new();
    home.file("Downloads/new.parquet", 6);
    home.file("Downloads/old.parquet", 400);
    assert_eq!(home.paths(&home.scan()), ["Downloads/new.parquet"]);
}

#[test]
fn a_folder_named_build_is_skipped_only_in_a_project() {
    let home = Home::new();
    home.file("Movies/build/cut.mov", 5);
    home.file("code/site/dist/bundle.mov", 5);
    home.small("code/site/package.json");
    home.file("code/site/node_modules/x/clip.mov", 5);
    assert_eq!(home.paths(&home.scan()), ["Movies/build/cut.mov"]);
}

/// Smart Clean lists these folders, whatever their names; a file in one is
/// never a second row here.
#[test]
fn what_smart_clean_proves_is_build_output_is_not_searched() {
    let home = Home::new();
    home.file("code/app/target-ci/debug/app.mov", 5);
    home.small("code/app/target-ci/.rustc_info.json");
    fs::write(
        home.root.join("code/app/target-ci/CACHEDIR.TAG"),
        "Signature: 8a477f597d28d172789f06886806bc55\n# created by cargo",
    )
    .unwrap();
    home.file("code/game/cmake-build-debug/game.mov", 5);
    home.small("code/game/cmake-build-debug/CMakeCache.txt");
    home.file("Movies/cmake-build-debug/cut.mov", 5);
    // Proven, but Smart Clean never looks for projects on the Desktop.
    home.file("Desktop/game/cmake-build-debug/game.mov", 5);
    home.small("Desktop/game/cmake-build-debug/CMakeCache.txt");
    assert_eq!(
        home.paths(&home.scan()),
        [
            "Desktop/game/cmake-build-debug/game.mov",
            "Movies/cmake-build-debug/cut.mov"
        ]
    );
}

#[test]
fn a_document_package_is_one_row_with_its_newest_change() {
    let home = Home::new();
    home.file("Music/Album demo.logicx/Media/take 1.wav", 40);
    home.file("Music/Album demo.logicx/Media/take 2.wav", 90);
    for folder in ["Media", ""] {
        let dir = home.root.join("Music/Album demo.logicx").join(folder);
        let opened = fs::File::open(dir).unwrap();
        opened.set_modified(home.now - DAY * 41).unwrap();
    }
    home.file("Projects/App.logicx/Contents/MacOS/app.mov", 5);
    let scan = home.scan();
    assert_eq!(
        home.rows(&scan),
        [(
            "Music/Album demo.logicx".to_string(),
            "Logic project · changed 40 days ago".to_string()
        )]
    );
    let row = &scan.files[0];
    assert_eq!(
        (row.name.as_str(), row.group),
        ("Album demo", Group::OnlyCopy)
    );
    assert!(row.frees.bytes >= 4 * MB as u64);
    assert_eq!(row.package, stamp(&row.path, None).ok());
}

#[test]
fn a_package_in_a_project_is_listed_only_when_git_tracks_none_of_it() {
    let home = Home::new();
    home.git("code/band", &["init", "-q"]);
    home.file("code/band/Kept.logicx/Media/a.wav", 5);
    home.git("code/band", &["add", "."]);
    home.file("code/band/Kept.logicx/Media/b.wav", 5);
    home.file("code/band/Loose.logicx/Media/a.wav", 5);
    let scan = home.scan();
    assert_eq!(
        home.rows(&scan),
        [(
            "code/band/Loose.logicx".to_string(),
            "Logic project in project band · git has no copy".to_string()
        )]
    );
}

#[test]
fn a_media_library_is_listed_for_its_app_and_never_as_a_file() {
    let home = Home::new();
    home.file("Pictures/Trips.photoslibrary/originals/a.mov", 5);
    home.file("Movies/Cuts.fcpbundle/clip.mov", 5);
    home.file("Music/Music/Media/song.m4a", 5);
    home.file("Music/iTunes/iTunes Media/old.m4a", 5);
    let scan = home.scan();
    assert!(scan.files.is_empty());
    let mut names: Vec<_> = scan.owned.iter().map(|item| item.name.as_str()).collect();
    names.sort_unstable();
    assert_eq!(
        names,
        [
            "Cuts · Final Cut Pro library",
            "Music · Music library",
            "Trips · Photos library",
            "iTunes · Music library"
        ]
    );
    assert!(home.scan_asking(None).owned.is_empty());
    // Without the access macOS would ask for, its guarded libraries are
    // neither listed nor entered; Final Cut Pro's is a plain folder.
    let scan = home.scan_with(Some(&GitRepoFiles::with_git(&RealRunner)), false);
    assert!(scan.files.is_empty() && scan.frees_nothing.is_empty());
    let names: Vec<_> = scan.owned.iter().map(|item| item.name.as_str()).collect();
    assert_eq!(names, ["Cuts · Final Cut Pro library"]);
}

#[test]
fn a_package_stamp_sees_a_change_deep_inside() {
    let home = Home::new();
    let deep = home.file("Song.logicx/Media/Audio/take.wav", 40);
    let package = home.root.join("Song.logicx");
    let before = stamp(&package, None).unwrap();
    assert_eq!(stamp(&package, None), Ok(before.clone()));
    let mut file = fs::OpenOptions::new().append(true).open(&deep).unwrap();
    file.write_all(b"more").unwrap();
    drop(file);
    assert_ne!(stamp(&package, None), Ok(before));
    let cancel = std::sync::atomic::AtomicBool::new(true);
    assert_eq!(stamp(&package, Some(&cancel)), Err(Unstamped::Cancelled));
}

/// Git reads a dead `.git` as no project and answers for the one above; a
/// `core.worktree` points it elsewhere; a lost index lists nothing. None of
/// these says that a file is untracked.
#[test]
fn a_project_git_answers_wrongly_for_lists_nothing() {
    let home = Home::new();
    home.git("code/app", &["init", "-q"]);
    home.file("code/app/nest/raw.mov", 5);
    home.git("code/app", &["add", "."]);
    home.git("code/app", &["commit", "-qm", "x"]);
    fs::create_dir(home.root.join("code/app/nest/.git")).unwrap();
    home.git("code/moved", &["init", "-q"]);
    home.git("code/moved", &["config", "core.worktree", "../.."]);
    home.file("code/moved/raw.mov", 5);
    home.git("code/lost", &["init", "-q"]);
    home.file("code/lost/raw.mov", 5);
    home.git("code/lost", &["add", "."]);
    home.git("code/lost", &["commit", "-qm", "x"]);
    fs::remove_file(home.root.join("code/lost/.git/index")).unwrap();
    let scan = home.scan();
    assert_eq!(home.paths(&scan), [""; 0]);
    assert_eq!(scan.unchecked_projects.len(), 3);
}

#[test]
fn an_accented_name_is_found_in_git_whatever_its_case_and_form() {
    let home = Home::new();
    home.git("code/app", &["init", "-q"]);
    home.git("code/app", &["config", "core.precomposeunicode", "false"]);
    home.file("code/app/Bản dựng [1].mov", 5);
    home.git("code/app", &["add", "."]);
    home.file("code/app/Bản nháp [1].mov", 5);
    assert_eq!(home.paths(&home.scan()), ["code/app/Bản nháp [1].mov"]);
    #[cfg(target_os = "macos")]
    {
        let repo = home.root.join("code/app");
        // Composed on disk, asked for decomposed.
        let asked = repo.join("Ba\u{309}n du\u{31b}\u{323}ng [1].mov");
        let git = GitRepoFiles::with_git(&RealRunner);
        assert_eq!(git.untracked(&repo, &[asked], false, None), Some(vec![]));
    }
}

#[test]
fn a_bare_repository_and_a_versioned_package_are_not_listed() {
    let home = Home::new();
    home.git("backup/film.git", &["init", "-q", "--bare"]);
    home.file("backup/film.git/objects/pack/pack-0a.pack", 5);
    home.git("Music/Song.logicx", &["init", "-q"]);
    home.file("Music/Song.logicx/take.wav", 5);
    assert_eq!(home.paths(&home.scan()), [""; 0]);
}

/// Git may still name a worktree by the spelling it had when it was made.
#[test]
fn one_folder_under_two_spellings_is_searched_once() {
    let home = Home::new();
    home.git("code/app", &["init", "-q"]);
    home.small("code/app/a.txt");
    home.git("code/app", &["add", "."]);
    home.git("code/app", &["commit", "-qm", "x"]);
    home.git(
        "code/app",
        &["worktree", "add", "-q", "--detach", "../tree"],
    );
    fs::rename(home.root.join("code/tree"), home.root.join("code/Tree")).unwrap();
    home.file("code/Tree/raw.mov", 5);
    assert_eq!(
        home.scan().files.len() + home.scan().unchecked_projects.len(),
        1
    );
}

/// It may be the library of an app that is using it.
#[cfg(target_os = "macos")]
#[test]
fn a_package_of_an_unknown_kind_is_listed_without_a_way_to_move_it() {
    let home = Home::new();
    let package = home.file("Music/Sounds.bundle/a.wav", 5);
    let scan = home.scan();
    assert_eq!(home.paths(&scan), [""; 0]);
    assert_eq!(scan.owned.len(), 1);
    assert_eq!(scan.owned[0].path, package.parent().unwrap());
    assert!(scan.owned[0].reason.starts_with("Remove it in the app"));
}

#[test]
fn a_package_is_an_archives_copy_only_when_the_archive_holds_all_of_it() {
    let home = Home::new();
    let package = home.root.join("Music/Song.logicx");
    let known: HashSet<_> = [
        home.file("Music/Song.logicx/Media/take.wav", 5),
        home.file("Music/Song.logicx/ProjectData", 5),
    ]
    .iter()
    .map(|path| PathFingerprint::of(&fs::symlink_metadata(path).unwrap()).identity())
    .collect();
    home.small("Music/Song.logicx/.DS_Store");
    assert!(holds_only(&package, &known));
    home.small("Music/Song.logicx/Media/new.txt");
    assert!(!holds_only(&package, &known));
}

/// A bare store in `.git`, one with the index of its time as a normal clone,
/// and a project whose `core.bare` is wrong keep no worktree out.
#[test]
fn a_worktree_is_searched_whatever_the_project_around_calls_itself() {
    let home = Home::new();
    for name in ["bare", "turned", "wrong"] {
        home.git(name, &["init", "-q"]);
        home.small(&format!("{name}/a.txt"));
        home.file(&format!("{name}/kept.mov"), 5);
        home.git(name, &["add", "."]);
        home.git(name, &["commit", "-qm", "x"]);
        home.git(name, &["worktree", "add", "-q", "--detach", "main"]);
        home.git(name, &["config", "core.bare", "true"]);
        home.file(&format!("{name}/main/raw.mov"), 5);
    }
    fs::remove_file(home.root.join("bare/.git/index")).unwrap();
    fs::rename(
        home.root.join("turned/.git"),
        home.root.join("turned/.bare"),
    )
    .unwrap();
    fs::write(home.root.join("turned/.git"), "gitdir: ./.bare\n").unwrap();
    home.git("turned", &["worktree", "repair", "main"]);
    home.file("wrong/new.mov", 5);
    let scan = home.scan();
    assert_eq!(
        home.paths(&scan),
        [
            "bare/main/raw.mov",
            "turned/main/raw.mov",
            "wrong/main/raw.mov",
            "wrong/new.mov"
        ]
    );
    // Its commits hold `kept.mov`, and no index is left to say so.
    assert_eq!(scan.unchecked_projects, [home.root.join("bare")]);
}

#[test]
fn a_home_in_git_is_asked_about_the_projects_in_it() {
    let home = Home::new();
    home.git(".", &["init", "-q"]);
    home.file("notes/raw.mov", 5);
    home.git(".", &["add", "."]);
    home.git("notes", &["init", "-q"]);
    home.file("notes/new.mov", 5);
    assert_eq!(home.paths(&home.scan()), ["notes/new.mov"]);
}

/// The project around still tracks what `git init` later cut off from it.
#[test]
fn a_project_made_inside_another_is_asked_for_both() {
    let home = Home::new();
    home.git("code/app", &["init", "-q"]);
    home.file("code/app/nest/raw.mov", 5);
    home.git("code/app", &["add", "."]);
    home.git("code/app", &["commit", "-qm", "x"]);
    home.git("code/app/nest", &["init", "-q"]);
    home.file("code/app/nest/new.mov", 5);
    let scan = home.scan();
    assert_eq!(home.paths(&scan), ["code/app/nest/new.mov"]);
    assert!(scan.unchecked_projects.is_empty());
}

#[test]
fn a_submodule_answers_for_its_own_files() {
    let home = Home::new();
    home.git("code/part", &["init", "-q"]);
    home.file("code/part/kept.mov", 5);
    home.git("code/part", &["add", "."]);
    home.git("code/part", &["commit", "-qm", "x"]);
    home.git("code/app", &["init", "-q"]);
    let add = ["-c", "protocol.file.allow=always", "submodule", "add", "-q"];
    home.git("code/app", &[&add[..], &["../part", "part"]].concat());
    home.file("code/app/part/new.mov", 5);
    assert_eq!(home.paths(&home.scan()), ["code/app/part/new.mov"]);
}

/// Both layouts people keep worktrees in: inside the bare repository, and
/// beside a `.bare` folder that a `.git` file names.
#[test]
fn worktrees_of_a_bare_repository_are_searched() {
    let home = Home::new();
    home.git("src", &["init", "-q"]);
    home.small("src/a.txt");
    home.git("src", &["add", "."]);
    home.git("src", &["commit", "-qm", "x"]);
    let add = ["worktree", "add", "-q", "--detach"];
    home.git(".", &["clone", "-q", "--bare", "src", "inside"]);
    home.git("inside", &[&add[..], &["feature/one"]].concat());
    home.file("inside/feature/one/raw.mov", 5);
    home.git(".", &["clone", "-q", "--bare", "src", "beside/.bare"]);
    fs::write(home.root.join("beside/.git"), "gitdir: ./.bare\n").unwrap();
    home.git("beside", &[&add[..], &["main"]].concat());
    home.git("beside", &[&add[..], &[".trees/two"]].concat());
    home.file("beside/main/raw.mov", 5);
    home.file("beside/.trees/two/raw.mov", 5);
    let scan = home.scan();
    assert_eq!(
        home.paths(&scan),
        [
            "beside/.trees/two/raw.mov",
            "beside/main/raw.mov",
            "inside/feature/one/raw.mov"
        ]
    );
    assert!(scan.unchecked_projects.is_empty());
}

#[test]
fn a_library_that_cannot_be_read_is_reported() {
    use std::os::unix::fs::PermissionsExt;
    let home = Home::new();
    home.file("Pictures/T.photoslibrary/originals/a.heic", 5);
    let library = home.root.join("Pictures/T.photoslibrary");
    let mode = |bits| fs::set_permissions(&library, fs::Permissions::from_mode(bits)).unwrap();
    mode(0o000);
    if fs::read_dir(&library).is_ok() {
        return; // root reads everything
    }
    let scan = home.scan();
    mode(0o755);
    assert!(scan.owned.is_empty());
    assert_eq!(scan.unreadable, [library]);
}

#[test]
fn a_package_with_a_project_deep_inside_is_not_offered() {
    let home = Home::new();
    home.file("Music/Song.logicx/Media/take.wav", 5);
    home.git("Music/Song.logicx/Media/notes", &["init", "-q"]);
    assert_eq!(home.paths(&home.scan()), [""; 0]);
}

/// Without Apple's tools `/usr/bin/git` offers to install them, so it is
/// never started.
#[test]
fn no_git_is_started_without_apples_tools() {
    use crate::runner::test_support::MockRunner;
    let runner = MockRunner::new();
    let repos = GitRepoFiles::new(&runner);
    for _ in 0..2 {
        let asked = [PathBuf::from("/u/app/a.mov")];
        assert_eq!(
            repos.untracked(Path::new("/u/app"), &asked, false, None),
            None
        );
    }
    let calls = runner.output_calls.lock().unwrap().clone();
    assert_eq!(calls, ["/usr/bin/xcode-select -p"], "asked once");
}

/// An installer in a folder that is a project follows git as any file does.
#[test]
fn an_installer_git_tracks_or_cannot_answer_for_is_not_listed() {
    let home = Home::new();
    let loose = home.file("Desktop/Loose.mov", 5);
    let tracked = home.file("Downloads/Tracked.mov", 5);
    home.git("Downloads", &["init", "-q"]);
    home.git("Downloads", &["add", "-f", "."]);
    let free = home.file("Downloads/Free.mov", 5);
    let broken = home.file("Documents/Broken.mov", 5);
    fs::create_dir(home.root.join("Documents/.git")).unwrap();
    let mut files = home.scan_asking(None).files;
    let like = files.pop().expect("a row to copy");
    let mut files: Vec<_> = [&loose, &tracked, &free, &broken]
        .into_iter()
        .map(|path| super::LargeFile {
            path: path.clone(),
            ..like.clone()
        })
        .collect();
    let repos = GitRepoFiles::with_git(&RealRunner);
    let unchecked = super::drop_tracked(&mut files, &repos, &home.root, None);
    let left: Vec<_> = files.into_iter().map(|f| f.path).collect();
    assert_eq!(left, [loose, free]);
    assert_eq!(unchecked, [home.root.join("Documents")]);
}
