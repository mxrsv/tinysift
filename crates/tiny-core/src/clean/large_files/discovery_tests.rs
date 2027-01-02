//! Groups 3 and 4 on temp-dir fixtures with small limits (1 MB instead of
//! 100 MB). Nothing reads the real home.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicBool;
use std::sync::Mutex;
use std::time::{Duration, SystemTime};

use tempfile::TempDir;

use super::discovery::{flags_are_dataless, scan_home_on};
use super::last_used::{parse_mdls_date, LastUsed, NoLastUsed};
use super::*;

const MB: usize = 1 << 20;
const DAY: Duration = Duration::from_secs(86_400);

struct Home {
    _dir: TempDir,
    root: PathBuf,
    now: SystemTime,
}

impl Home {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let base = dir.path().canonicalize().unwrap();
        let root = base.join("home");
        fs::create_dir_all(root.join("Documents")).unwrap();
        Self {
            _dir: dir,
            root,
            now: SystemTime::now(),
        }
    }

    /// A file of `megabytes` MB changed `days` ago, at `relative` in the home.
    fn file(&self, relative: &str, megabytes: usize, days: u64) -> PathBuf {
        let path = self.root.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        let block: Vec<u8> = (0..MB).map(|i| (i % 251) as u8).collect();
        let mut out = fs::File::create(&path).unwrap();
        for _ in 0..megabytes {
            out.write_all(&block).unwrap();
        }
        out.set_modified(self.now - DAY * days as u32).unwrap();
        path
    }

    fn scan_with(&self, used: &dyn LastUsed, claimed: &HashSet<PathBuf>) -> HomeScan {
        let walk = HomeWalk {
            left_out: &Default::default(),
            home: &self.root,
            limits: Limits {
                copy_min_bytes: MB as u64,
                only_copy_min_bytes: MB as u64,
                other_min_bytes: MB as u64,
                other_min_age_days: 90,
                old_downloads_days: Some(30),
                owned_min_bytes: MB as u64,
                cloud_min_bytes: MB as u64,
            },
            last_used: used,
            repos: None,
            media_libraries: false,
            compare: None,
            now: self.now,
            claimed,
        };
        scan_home(&walk, None, None)
    }

    fn scan_on(&self, device: u64) -> HomeScan {
        let claimed = HashSet::new();
        let walk = HomeWalk {
            left_out: &Default::default(),
            home: &self.root,
            limits: Limits {
                copy_min_bytes: MB as u64,
                only_copy_min_bytes: MB as u64,
                other_min_bytes: MB as u64,
                other_min_age_days: 90,
                old_downloads_days: Some(30),
                owned_min_bytes: MB as u64,
                cloud_min_bytes: MB as u64,
            },
            last_used: &NoLastUsed,
            repos: None,
            media_libraries: false,
            compare: None,
            now: self.now,
            claimed: &claimed,
        };
        scan_home_on(&walk, device, None, None)
    }

    fn scan(&self) -> HomeScan {
        self.scan_with(&NoLastUsed, &HashSet::new())
    }

    fn names(&self, scan: &HomeScan) -> Vec<String> {
        scan.files.iter().map(|f| f.name.clone()).collect()
    }
}

#[derive(Default)]
struct Used(Mutex<HashMap<PathBuf, SystemTime>>);

impl LastUsed for Used {
    fn last_used(&self, path: &Path) -> Option<SystemTime> {
        self.0.lock().unwrap().get(path).copied()
    }
}

#[test]
fn a_video_is_only_copy_whatever_its_age_and_says_when_it_changed() {
    let home = Home::new();
    home.file("Documents/stream.mp4", 2, 31);
    home.file("Documents/today.MOV", 2, 0);
    let scan = home.scan();
    let by_name: HashMap<_, _> = scan.files.iter().map(|f| (f.name.as_str(), f)).collect();
    assert_eq!(by_name["stream"].group, Group::OnlyCopy);
    assert_eq!(by_name["stream"].reason, "Video · changed 31 days ago");
    assert_eq!(by_name["today"].group, Group::OnlyCopy);
    assert_eq!(by_name["today"].reason, "Video · changed today");
    assert!(by_name["stream"].matched_app.is_none());
}

#[test]
fn every_video_extension_counts_and_a_small_video_does_not() {
    let home = Home::new();
    for ext in VIDEO_EXTENSIONS {
        home.file(&format!("Documents/clip.{ext}"), 2, 1);
    }
    home.file("Documents/small/clip.mp4", 0, 1);
    let scan = home.scan();
    assert_eq!(scan.files.len(), VIDEO_EXTENSIONS.len());
    assert!(scan.files.iter().all(|f| f.group == Group::OnlyCopy));
}

#[test]
fn other_large_files_need_the_size_and_ninety_days() {
    let home = Home::new();
    home.file("Documents/old.pkg", 2, 91);
    home.file("Documents/edge.pkg", 2, 90);
    home.file("Documents/young.pkg", 2, 89);
    home.file("Documents/tiny.pkg", 0, 400);
    let scan = home.scan();
    let mut names = home.names(&scan);
    names.sort();
    assert_eq!(names, ["edge", "old"]);
    let old = scan.files.iter().find(|f| f.name == "old").unwrap();
    assert_eq!(old.group, Group::OtherLarge);
    assert_eq!(old.reason, "Installer package · not changed for 91 days");
}

#[test]
fn a_kind_comes_from_the_extension_or_says_it_is_a_file() {
    let home = Home::new();
    home.file("Documents/a.vmdk", 2, 100);
    home.file("Documents/b.xyz", 2, 100);
    home.file("Documents/c", 2, 100);
    let reasons: HashMap<_, _> = home
        .scan()
        .files
        .into_iter()
        .map(|f| (f.name, f.reason))
        .collect();
    assert_eq!(reasons["a"], "Virtual disk · not changed for 100 days");
    assert_eq!(reasons["b"], "XYZ file · not changed for 100 days");
    assert_eq!(reasons["c"], "File · not changed for 100 days");
}

#[test]
fn a_newer_spotlight_date_keeps_a_file_out_and_an_older_one_is_ignored() {
    let home = Home::new();
    let used_lately = home.file("Documents/used.psd", 2, 200);
    let used_long_ago = home.file("Documents/stale.psd", 2, 200);
    let used_old_enough = home.file("Documents/opened.psd", 2, 200);
    let used = Used::default();
    {
        let mut table = used.0.lock().unwrap();
        table.insert(used_lately, home.now - DAY * 3);
        table.insert(used_long_ago, home.now - DAY * 400);
        table.insert(used_old_enough, home.now - DAY * 120);
    }
    let scan = home.scan_with(&used, &HashSet::new());
    let reasons: HashMap<_, _> = scan.files.iter().map(|f| (f.name.as_str(), f)).collect();
    assert!(!reasons.contains_key("used"));
    assert_eq!(reasons["stale"].reason, "Image · not changed for 200 days");
    assert_eq!(reasons["opened"].reason, "Image · not used for 120 days");
}

#[test]
fn spotlight_is_never_asked_about_a_recent_file() {
    struct Panics;
    impl LastUsed for Panics {
        fn last_used(&self, _: &Path) -> Option<SystemTime> {
            panic!("asked about a file that is too recent or too small");
        }
    }
    let home = Home::new();
    home.file("Documents/young.bin", 2, 10);
    home.file("Documents/video.mp4", 2, 500);
    assert_eq!(home.scan_with(&Panics, &HashSet::new()).files.len(), 1);
}

#[test]
fn rows_sort_by_what_they_free_across_both_groups() {
    let home = Home::new();
    home.file("Documents/two.zip", 2, 100);
    home.file("Documents/four.mp4", 4, 5);
    home.file("Documents/three.zip", 3, 100);
    assert_eq!(home.names(&home.scan()), ["four", "three", "two"]);
}

#[test]
fn a_file_another_group_claimed_is_left_out() {
    let home = Home::new();
    let claimed = home.file("Downloads/Cap.dmg", 2, 100);
    // Younger than Old Downloads' 30 days, which would otherwise own it.
    home.file("Downloads/Orphan.dmg", 2, 10);
    let scan = home.scan_with(&NoLastUsed, &HashSet::from([claimed]));
    assert_eq!(home.names(&scan), ["Orphan"]);
    // A disk image no installed app matched: group 3.
    assert_eq!(scan.files[0].group, Group::OnlyCopy);
}

// ---------- NL1: never listed ----------

#[test]
fn an_app_bundle_and_a_package_library_are_never_listed() {
    let home = Home::new();
    home.file("Applications/Big.app/Contents/Resources/data.bin", 2, 400);
    home.file(
        "Pictures/Photos Library.photoslibrary/originals/a.mov",
        2,
        400,
    );
    home.file("Music/Music Library.musiclibrary/a.m4a", 2, 400);
    home.file("Movies/Movie.fcpbundle/media/a.mov", 2, 400);
    home.file("Movies/iMovie Library.imovielibrary/a.mov", 2, 400);
    home.file("Music/Music/Media/song.m4a", 2, 400);
    home.file("Movies/TV/Media/show.mp4", 2, 400);
    home.file("Documents/Windows.utm/Data/disk.qcow2", 2, 400);
    assert!(home.scan().files.is_empty());
}

#[test]
fn mail_messages_and_ios_backups_under_library_are_never_listed() {
    let home = Home::new();
    home.file("Library/Mail/V10/big.mbox", 2, 400);
    home.file("Library/Messages/Attachments/big.mov", 2, 400);
    home.file(
        "Library/Application Support/MobileSync/Backup/ab12/Manifest.db",
        2,
        400,
    );
    home.file("Library/Containers/com.app/Data/big.zip", 2, 400);
    assert!(home.scan().files.is_empty());
}

#[test]
fn a_file_inside_a_git_work_tree_is_never_listed() {
    let home = Home::new();
    home.file("Documents/repo/assets/big.mov", 2, 400);
    fs::create_dir_all(home.root.join("Documents/repo/.git")).unwrap();
    // A submodule or linked worktree has a `.git` file instead.
    home.file("Documents/linked/data/big.zip", 2, 400);
    fs::write(home.root.join("Documents/linked/.git"), "gitdir: elsewhere").unwrap();
    home.file("Documents/plain/big.zip", 2, 400);
    assert_eq!(home.names(&home.scan()), ["big"]);
    assert!(home.scan().files[0].path.ends_with("plain/big.zip"));
}

#[test]
fn a_home_that_holds_dotfiles_in_git_is_still_walked() {
    let home = Home::new();
    fs::create_dir_all(home.root.join(".git")).unwrap();
    home.file("Documents/big.zip", 2, 400);
    assert_eq!(home.scan().files.len(), 1);
}

#[test]
fn smart_cleans_categories_are_never_listed() {
    let home = Home::new();
    for path in [
        ".Trash/old.zip",
        ".cache/pip/big.whl",
        ".cargo/registry/big.crate",
        "Documents/app/node_modules/big.zip",
        "Documents/app/target/debug/big.zip",
        "Documents/app/build/big.zip",
        "Library/Developer/Xcode/DerivedData/big.zip",
        "Documents/App/DerivedData/big.zip",
        "Documents/App/Pods/big.zip",
        "Documents/.hidden-big.zip",
    ] {
        home.file(path, 2, 400);
    }
    assert!(home.scan().files.is_empty());
}

#[test]
fn nothing_outside_the_home_is_reached_through_a_symlink() {
    let home = Home::new();
    let outside = home._dir.path().canonicalize().unwrap().join("outside");
    fs::create_dir_all(&outside).unwrap();
    let mut out = fs::File::create(outside.join("big.zip")).unwrap();
    out.write_all(&vec![7u8; 2 * MB]).unwrap();
    std::os::unix::fs::symlink(&outside, home.root.join("Documents/link")).unwrap();
    std::os::unix::fs::symlink(outside.join("big.zip"), home.root.join("Documents/big.zip"))
        .unwrap();
    assert!(home.scan().files.is_empty());
}

#[test]
fn an_icloud_placeholder_is_never_listed() {
    // `SF_DATALESS` cannot be set without the kernel, so the flag test is
    // checked directly and the placeholder's shape (a big length with no
    // blocks on disk) through the walk.
    assert!(flags_are_dataless(0x4000_0000 | 0x20));
    assert!(!flags_are_dataless(0x20));
    let home = Home::new();
    let path = home.root.join("Documents/placeholder.mov");
    let file = fs::File::create(&path).unwrap();
    file.set_len(3_000 * MB as u64).unwrap();
    file.set_modified(home.now - DAY * 400).unwrap();
    assert!(home.scan().files.is_empty());
}

#[test]
fn a_file_that_frees_nothing_is_not_offered() {
    // A full APFS clone frees 0 bytes (the volume answers on macOS only).
    #[cfg(target_os = "macos")]
    {
        use std::os::unix::ffi::OsStrExt;
        extern "C" {
            fn clonefile(
                src: *const libc::c_char,
                dst: *const libc::c_char,
                flags: u32,
            ) -> libc::c_int;
        }
        let home = Home::new();
        let src = home.file("Documents/orig.zip", 2, 400);
        let dst = home.root.join("Documents/clone.zip");
        let c = |p: &Path| std::ffi::CString::new(p.as_os_str().as_bytes()).unwrap();
        let rc = unsafe { clonefile(c(&src).as_ptr(), c(&dst).as_ptr(), 0) };
        if rc == 0 {
            // The clone and the original share every block: neither frees it.
            assert!(home.scan().files.is_empty());
        }
    }
}

#[test]
fn a_hard_linked_file_frees_nothing_while_a_link_stays_and_is_listed_once_for_group_5() {
    let home = Home::new();
    let first = home.file("Documents/a.zip", 2, 400);
    fs::hard_link(&first, home.root.join("Documents/b.zip")).unwrap();
    let scan = home.scan();
    assert!(scan.files.is_empty(), "{:?}", home.names(&scan));
    assert_eq!(scan.frees_nothing.len(), 1);
    // The walk's handover follows the size filter (FN1, LV-L5).
    assert!(scan.frees_nothing[0].follows_size_filter);
    // The other link outside the home changes nothing.
    let alone = Home::new();
    let one = alone.file("Documents/c.zip", 2, 400);
    let outside = alone._dir.path().join("elsewhere.zip");
    fs::hard_link(&one, &outside).unwrap();
    let scan = alone.scan();
    assert!(scan.files.is_empty());
    assert_eq!(scan.frees_nothing.len(), 1);
}

#[test]
fn a_folder_on_another_volume_is_not_entered() {
    use std::os::unix::fs::MetadataExt;
    let home = Home::new();
    home.file("Documents/big.zip", 2, 400);
    let device = fs::metadata(&home.root).unwrap().dev();
    assert_eq!(home.names(&home.scan_on(device)), ["big"]);
    // Every subfolder now reads as a mount of some other volume.
    assert!(home.scan_on(device + 1).files.is_empty());
}

#[cfg(target_os = "macos")]
#[test]
fn a_package_macos_knows_is_never_entered_even_off_the_list() {
    let home = Home::new();
    // `.rtfd` is a package type the system declares; it is not in the list.
    home.file("Documents/Letter.rtfd/video.zip", 2, 400);
    home.file("Documents/plain/big.zip", 2, 400);
    assert_eq!(home.names(&home.scan()), ["big"]);
}

#[test]
fn a_folder_that_cannot_be_listed_is_reported_not_hidden() {
    use std::os::unix::fs::PermissionsExt;
    let home = Home::new();
    let locked = home.root.join("Documents/locked");
    fs::create_dir_all(&locked).unwrap();
    fs::set_permissions(&locked, fs::Permissions::from_mode(0o000)).unwrap();
    let scan = home.scan();
    fs::set_permissions(&locked, fs::Permissions::from_mode(0o755)).unwrap();
    // Root can list anything; only assert where the permission held.
    if fs::read_dir(&locked).is_ok() && scan.unreadable.is_empty() {
        return;
    }
    assert_eq!(scan.unreadable, [locked]);
}

#[test]
fn a_cancelled_walk_stops_and_a_finished_one_reports_done() {
    let home = Home::new();
    home.file("Documents/a.zip", 2, 400);
    let cancel = AtomicBool::new(true);
    let claimed = HashSet::new();
    let walk = HomeWalk {
        left_out: &Default::default(),
        home: &home.root,
        limits: Limits {
            copy_min_bytes: MB as u64,
            only_copy_min_bytes: MB as u64,
            other_min_bytes: MB as u64,
            other_min_age_days: 90,
            old_downloads_days: Some(30),
            owned_min_bytes: MB as u64,
            cloud_min_bytes: MB as u64,
        },
        last_used: &NoLastUsed,
        repos: None,
        media_libraries: false,
        compare: None,
        now: home.now,
        claimed: &claimed,
    };
    assert!(scan_home(&walk, Some(&cancel), None).files.is_empty());
    let messages = Mutex::new(Vec::new());
    let on_progress = |p: crate::progress::Progress| messages.lock().unwrap().push(p.message);
    scan_home(&walk, None, Some(&on_progress));
    assert_eq!(
        messages.lock().unwrap().last().map(String::as_str),
        Some("Done")
    );
}

#[test]
fn the_default_limits_are_the_specs() {
    let limits = Limits::default();
    assert_eq!(limits.other_min_bytes, 100_000_000);
    assert_eq!(limits.only_copy_min_bytes, 100_000_000);
    assert_eq!(limits.other_min_age_days, 90);
    assert_eq!(limits.cloud_min_bytes, 500_000_000);
}

#[test]
fn an_ai_model_in_a_hidden_folder_is_only_copy_whatever_its_age() {
    let home = Home::new();
    home.file(".local/share/whisper-cpp/models/ggml-large.bin", 2, 73);
    home.file(".paseo/models/local-speech/encoder.int8.onnx", 2, 0);
    home.file(".cache/whisper/large-v3.pt", 2, 400);
    home.file(".config/tool/weights.safetensors", 2, 5);
    home.file("Documents/models/llama.gguf", 2, 1);
    let scan = home.scan();
    let mut by_name: Vec<(&str, Group, &str)> = scan
        .files
        .iter()
        .map(|f| (f.name.as_str(), f.group, f.reason.as_str()))
        .collect();
    by_name.sort_by_key(|(name, _, _)| *name);
    assert_eq!(
        by_name,
        [
            ("encoder.int8", Group::OnlyCopy, "AI model · changed today"),
            (
                "ggml-large",
                Group::OnlyCopy,
                "AI model · changed 73 days ago"
            ),
            (
                "large-v3",
                Group::OnlyCopy,
                "AI model · changed 400 days ago"
            ),
            ("llama", Group::OnlyCopy, "AI model · changed 1 day ago"),
            ("weights", Group::OnlyCopy, "AI model · changed 5 days ago"),
        ]
    );
    assert!(scan.files.iter().all(|f| f.lens == Lens::Other));
}

#[test]
fn a_hidden_folder_lists_nothing_but_ai_models() {
    let home = Home::new();
    for path in [
        // Not a model: any other file, and a `.bin` outside a models folder.
        ".codex/thread_history.sqlite",
        ".local/share/tool/data.bin",
        ".local/bin/claude",
        ".grok/downloads/stream.mp4",
        ".backup/old.zip",
        // Hidden names stay unlisted, whatever their kind.
        "Documents/.draft.gguf",
        ".hidden.gguf",
    ] {
        home.file(path, 2, 400);
    }
    let scan = home.scan();
    assert!(scan.files.is_empty(), "{:?}", home.names(&scan));
    assert!(scan.owned.is_empty() && scan.frees_nothing.is_empty());
}

#[test]
fn a_bin_file_is_a_model_only_under_models_in_a_hidden_folder() {
    let home = Home::new();
    // In the user's own folders a `.bin` is any other file, a glTF buffer
    // under `models` included: group 4 once it is 90 days old.
    home.file("Documents/Blender/models/city/scene.bin", 2, 0);
    home.file("Documents/models/weights.bin", 2, 0);
    home.file("Documents/models/old.bin", 2, 400);
    // In a hidden folder, under `models` or `model` (any case) only.
    home.file(".local/share/whisper-cpp/models/base.bin", 2, 0);
    home.file(".tool/Model/v2/tiny.BIN", 2, 0);
    home.file(".tool/3D Models/scene.bin", 2, 0);
    home.file(".tool/remodel/plan.bin", 2, 0);
    let scan = home.scan();
    let mut rows: Vec<(&str, Group)> = scan
        .files
        .iter()
        .map(|f| (f.name.as_str(), f.group))
        .collect();
    rows.sort_by_key(|(name, _)| *name);
    assert_eq!(
        rows,
        [
            ("base", Group::OnlyCopy),
            ("old", Group::OtherLarge),
            ("tiny", Group::OnlyCopy)
        ]
    );
}

#[test]
fn a_skipped_hidden_folder_is_matched_without_letter_case() {
    let home = Home::new();
    home.file(".LMStudio/models/org/name/model.gguf", 2, 0);
    home.file(".Cache/UV/archive/model.onnx", 2, 0);
    home.file(".PyEnv/versions/model.pt", 2, 0);
    let scan = home.scan();
    assert!(scan.files.is_empty(), "{:?}", home.names(&scan));
}

#[test]
fn a_hidden_folder_that_cannot_be_read_is_not_reported() {
    let home = Home::new();
    home.file(".config/locked/model.gguf", 2, 0);
    let locked = home.root.join(".config/locked");
    let mode = |m| fs::set_permissions(&locked, std::os::unix::fs::PermissionsExt::from_mode(m));
    mode(0o000).unwrap();
    let scan = home.scan();
    mode(0o755).unwrap();
    assert!(
        scan.files.is_empty() && scan.unreadable.is_empty(),
        "{:?}",
        scan.unreadable
    );
}

#[test]
fn a_hidden_model_that_frees_nothing_goes_to_group_5_once() {
    let home = Home::new();
    let model = home.file(".local/models/a.gguf", 2, 0);
    fs::hard_link(&model, home.root.join(".local/models/b.gguf")).unwrap();
    let scan = home.scan();
    assert!(scan.files.is_empty());
    assert_eq!(scan.frees_nothing.len(), 1);
}

#[test]
fn some_hidden_folders_are_never_entered_even_for_a_model() {
    let home = Home::new();
    for path in [
        // Smart Clean's model stores (LV-L5 (3)).
        ".cache/huggingface/hub/models--org--name/blobs/model.safetensors",
        ".lmstudio/models/org/name/model.gguf",
        ".ollama/models/blobs/models/sha256.bin",
        // The Trash, a known location, and a tool tree.
        ".Trash/model.gguf",
        ".colima/_lima/models/model.gguf",
        ".npm/_cacache/model.onnx",
        // A git work tree inside a hidden folder no Smart Clean category lists.
        ".sandbox/worktrees/app/model.gguf",
        // An app bundle inside a hidden folder.
        ".tools/Viewer.app/Contents/Resources/model.onnx",
        // Folders other Smart Clean categories list.
        ".cache/uv/archive-v0/abc/pkg/model.onnx",
        ".codex/sessions/2026/model.gguf",
        ".claude/sessions/model.gguf",
        ".cache/codex-runtimes/model.onnx",
        "Code/app/.next/cache/model.onnx",
        "Code/tool/.venv/lib/model.pt",
    ] {
        home.file(path, 2, 400);
    }
    fs::write(
        home.root.join(".sandbox/worktrees/app/.git"),
        "gitdir: elsewhere",
    )
    .unwrap();
    let scan = home.scan();
    assert!(scan.files.is_empty(), "{:?}", home.names(&scan));
    // Next to those, a model in another hidden folder is still listed.
    home.file(".cache/huggingface/other/model.safetensors", 2, 400);
    assert_eq!(home.names(&home.scan()), ["model"]);
}

#[test]
fn a_spotlight_date_parses_with_its_zone_and_null_is_none() {
    let at = |s| {
        parse_mdls_date(s)
            .unwrap()
            .duration_since(SystemTime::UNIX_EPOCH)
            .unwrap()
            .as_secs()
    };
    assert_eq!(at("1970-01-02 00:00:00 +0000"), 86_400);
    assert_eq!(at("2026-11-01 08:30:00 +0000"), 1_793_521_800);
    assert_eq!(at("2026-11-01 15:30:00 +0700"), 1_793_521_800);
    assert!(parse_mdls_date("(null)").is_none());
    assert!(parse_mdls_date("").is_none());
}
