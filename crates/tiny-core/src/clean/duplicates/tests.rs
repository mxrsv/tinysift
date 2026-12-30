//! Duplicates on temp-dir fixtures with a 1-byte floor where size does not
//! matter. Nothing reads the real home.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicBool;

use tempfile::TempDir;

use super::matcher::scan_duplicates_on;
use super::*;
use crate::scan::ignore::IgnoreRules;

const KB: usize = 1024;

struct Home {
    _dir: TempDir,
    root: PathBuf,
}

impl Home {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().canonicalize().unwrap().join("home");
        fs::create_dir_all(&root).unwrap();
        Self { _dir: dir, root }
    }

    /// `len` bytes from `seed` at `relative`.
    fn file(&self, relative: &str, len: usize, seed: u8) -> PathBuf {
        let mut bytes: Vec<u8> = (0..len)
            .map(|i| (i % 251) as u8 ^ seed.wrapping_mul(31))
            .collect();
        if seed != 0 && len > 0 {
            bytes[0] = seed;
        }
        self.write(relative, &bytes)
    }

    fn write(&self, relative: &str, bytes: &[u8]) -> PathBuf {
        let path = self.root.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, bytes).unwrap();
        path
    }

    fn scan(&self) -> DuplicateScan {
        self.scan_from(&self.root, &IgnoreRules::default(), 1, None)
    }

    fn scan_from(
        &self,
        start: &Path,
        ignore: &IgnoreRules,
        min_bytes: u64,
        cancel: Option<&AtomicBool>,
    ) -> DuplicateScan {
        let device = std::os::unix::fs::MetadataExt::dev(&fs::metadata(&self.root).unwrap());
        scan_duplicates_on(
            &DuplicatesWalk {
                left_out: &Default::default(),
                home: &self.root,
                start,
                min_bytes,
                min_photo_or_document_bytes: min_bytes,
                ignore,
                folders: false,
                icloud: None,
                drives: &[],
            },
            device,
            cancel,
            None,
        )
        .expect("not cancelled")
    }
}

fn paths(group: &DuplicateGroup) -> Vec<PathBuf> {
    group.members.iter().map(|m| m.path.clone()).collect()
}

/// A clone of `from` at `to`; `false` when the temp dir is not on APFS.
fn clone(from: &Path, to: &Path) -> bool {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;
    let (from, to) = (
        CString::new(from.as_os_str().as_bytes()).unwrap(),
        CString::new(to.as_os_str().as_bytes()).unwrap(),
    );
    // SAFETY: both are NUL-terminated paths that outlive the call.
    unsafe { libc::clonefile(from.as_ptr(), to.as_ptr(), 0) == 0 }
}

#[test]
fn identical_content_with_different_names_groups() {
    let home = Home::new();
    let a = home.file("Documents/report.pdf", 64 * KB, 1);
    let b = home.file("Downloads/report (1).pdf", 64 * KB, 1);
    let c = home.file("Pictures/old scan.pdf", 64 * KB, 1);
    let scan = home.scan();
    assert_eq!(scan.groups.len(), 1);
    let group = &scan.groups[0];
    let mut expected = vec![a, b, c];
    expected.sort();
    assert_eq!(paths(group), expected);
    assert_eq!(group.bytes, 64 * KB as u64);
    assert_eq!(group.kind, Kind::Document);
}

#[test]
fn same_size_with_different_content_is_not_a_group() {
    let home = Home::new();
    home.file("Documents/a.bin", 64 * KB, 1);
    home.file("Documents/b.bin", 64 * KB, 2);
    assert!(home.scan().groups.is_empty());
}

#[test]
fn same_head_and_tail_with_a_different_middle_is_not_a_group() {
    let home = Home::new();
    let mut bytes: Vec<u8> = (0..256 * KB).map(|i| (i % 251) as u8).collect();
    home.write("Documents/a.bin", &bytes);
    bytes[128 * KB] ^= 0xff;
    home.write("Documents/b.bin", &bytes);
    let scan = home.scan();
    assert!(scan.groups.is_empty());
    assert_eq!(scan.shared_groups, 0);
}

#[test]
fn two_hard_links_of_one_inode_are_not_a_group() {
    let home = Home::new();
    let a = home.file("Documents/a.bin", 64 * KB, 1);
    fs::hard_link(&a, home.root.join("Documents/b.bin")).unwrap();
    let scan = home.scan();
    assert!(scan.groups.is_empty());
    assert_eq!(scan.shared_groups, 0);
}

#[test]
fn a_hard_link_is_one_member_with_its_links() {
    let home = Home::new();
    let a = home.file("Documents/a.bin", 64 * KB, 1);
    let b = home.root.join("Documents/b.bin");
    fs::hard_link(&a, &b).unwrap();
    let c = home.file("Pictures/c.bin", 64 * KB, 1);
    let scan = home.scan();
    assert_eq!(scan.groups.len(), 1);
    let group = &scan.groups[0];
    assert_eq!(group.members.len(), 2);
    let linked = group.members.iter().find(|m| m.path == a).unwrap();
    assert_eq!(linked.other_links, vec![b]);
    assert!(group.members.iter().any(|m| m.path == c));
}

#[test]
fn a_hard_link_outside_the_scan_locks_its_member() {
    let home = Home::new();
    let a = home.file("Documents/a.bin", 64 * KB, 1);
    // `.hidden` is never walked: its link keeps the blocks.
    fs::create_dir_all(home.root.join(".hidden")).unwrap();
    fs::hard_link(&a, home.root.join(".hidden/a.bin")).unwrap();
    let c = home.file("Pictures/c.bin", 64 * KB, 1);
    let scan = home.scan();
    assert_eq!(scan.groups.len(), 1);
    let group = &scan.groups[0];
    let at = |p: &Path| group.members.iter().position(|m| m.path == p).unwrap();
    let with_c_kept = group.evaluate(at(&c), &[at(&a)]);
    assert_eq!(
        with_c_kept.members[at(&a)].lock,
        Some(Lock::SharesBlocksOutside)
    );
    assert_eq!(with_c_kept.frees.bytes, 0);
    let with_a_kept = group.evaluate(at(&a), &[at(&c)]);
    assert!(with_a_kept.frees.bytes > 0);
}

/// A copy at `relative` with a hard link in a folder the scan never enters,
/// which keeps its blocks.
fn linked_outside(home: &Home, relative: &str) -> PathBuf {
    let file = home.file(relative, 64 * KB, 1);
    let outside = home.root.join(".hidden");
    fs::create_dir_all(&outside).unwrap();
    fs::hard_link(&file, outside.join(relative.replace('/', "-"))).unwrap();
    file
}

#[test]
fn a_copy_with_a_link_outside_is_kept_when_only_that_frees_something() {
    let home = Home::new();
    // The oldest and the shortest path: K1 keeps it, and moving the others
    // frees nothing.
    let own = home.file("Docs/a.bin", 64 * KB, 1);
    let first = linked_outside(&home, "Pictures/a.bin");
    linked_outside(&home, "Pictures/longer name.bin");
    let mut scan = home.scan();
    assert_eq!(scan.shared_groups, 0);
    assert_eq!(scan.groups.len(), 1, "the group frees one copy");
    let group = scan.groups.remove(0);
    assert_eq!(group.members[group.keeper].path, first);
    assert_eq!(group.keep_reason.id(), "shares_space_outside");
    let figures = group.evaluate(group.keeper, &group.all_copies(group.keeper));
    let at = group.members.iter().position(|m| m.path == own).unwrap();
    assert_eq!(figures.frees.bytes, group.members[at].allocated);
    assert_eq!(figures.members[at].lock, None);
}

#[test]
fn a_copy_in_downloads_never_replaces_a_well_placed_keeper() {
    let home = Home::new();
    home.file("Documents/a.bin", 64 * KB, 1);
    linked_outside(&home, "Downloads/a.bin");
    let scan = home.scan();
    assert!(scan.groups.is_empty(), "{:?}", scan.groups);
    assert_eq!(scan.shared_groups, 1);
}

#[test]
fn a_sparse_copy_is_not_said_to_share_its_space() {
    let home = Home::new();
    home.write("Documents/a.img", &vec![0; 256 * KB]);
    let sparse = home.root.join("Pictures/a.img");
    fs::create_dir_all(sparse.parent().unwrap()).unwrap();
    let file = fs::File::create(&sparse).unwrap();
    file.set_len(256 * KB as u64).unwrap();
    let scan = home.scan();
    for group in &scan.groups {
        assert_ne!(group.keep_reason.id(), "shares_space_outside");
    }
}

#[test]
fn copies_that_all_have_a_link_outside_are_counted_and_not_listed() {
    let home = Home::new();
    linked_outside(&home, "Documents/a.bin");
    linked_outside(&home, "Documents/b.bin");
    let scan = home.scan();
    assert!(scan.groups.is_empty(), "{:?}", scan.groups);
    assert_eq!(scan.shared_groups, 1);
}

#[test]
fn an_apfs_clone_pair_frees_nothing_and_is_not_listed() {
    let home = Home::new();
    let a = home.file("Documents/a.bin", 256 * KB, 1);
    fs::create_dir_all(home.root.join("Pictures")).unwrap();
    if !clone(&a, &home.root.join("Pictures/a copy.bin")) {
        eprintln!("skipped: the temp dir is not on APFS");
        return;
    }
    let scan = home.scan();
    assert!(scan.groups.is_empty(), "{:?}", scan.groups);
    assert_eq!(scan.shared_groups, 1);
}

#[test]
fn three_copies_with_one_clone_pair_free_exactly_one_copy() {
    let home = Home::new();
    let x = home.file("Documents/x.bin", 256 * KB, 1);
    let y = home.root.join("Documents/y.bin");
    if !clone(&x, &y) {
        eprintln!("skipped: the temp dir is not on APFS");
        return;
    }
    let z = home.file("Pictures/z.bin", 256 * KB, 1);
    let scan = home.scan();
    assert_eq!(scan.groups.len(), 1);
    let group = &scan.groups[0];
    let at = |p: &Path| group.members.iter().position(|m| m.path == p).unwrap();
    let one_copy = group.members[at(&z)].allocated;
    // Keeping z: x and y free their shared blocks once, together.
    let keep_z = group.evaluate(at(&z), &[at(&x), at(&y)]);
    assert_eq!(keep_z.frees.bytes, one_copy);
    assert_eq!(keep_z.members[at(&x)].lock, None);
    // Only x: y still holds the blocks.
    assert_eq!(group.evaluate(at(&z), &[at(&x)]).frees.bytes, 0);
    // Keeping x: y is locked (it shares x's blocks), z frees its own.
    let keep_x = group.evaluate(at(&x), &[at(&y), at(&z)]);
    assert_eq!(
        keep_x.members[at(&y)].lock,
        Some(Lock::SharesBlocksWithKept)
    );
    assert_eq!(keep_x.frees.bytes, one_copy);
}

#[test]
fn files_inside_bundles_libraries_work_trees_and_hidden_folders_are_never_members() {
    let home = Home::new();
    let kept = home.file("Documents/keep.bin", 64 * KB, 1);
    home.file("Applications/X.app/Contents/blob.bin", 64 * KB, 1);
    home.file("Pictures/Y.photoslibrary/originals/blob.bin", 64 * KB, 1);
    home.file("Code/repo/blob.bin", 64 * KB, 1);
    fs::create_dir_all(home.root.join("Code/repo/.git")).unwrap();
    home.file("Library/Caches/blob.bin", 64 * KB, 1);
    home.file(".secret/blob.bin", 64 * KB, 1);
    home.file("Code/project/node_modules/blob.bin", 64 * KB, 1);
    let only = home.file("Movies/other.bin", 64 * KB, 1);
    let scan = home.scan();
    assert_eq!(scan.groups.len(), 1);
    let mut expected = vec![kept, only];
    expected.sort();
    assert_eq!(paths(&scan.groups[0]), expected);
}

#[test]
fn a_model_in_a_hidden_folder_is_never_a_member() {
    // Large Files enters hidden folders for AI models; Duplicates does not.
    let home = Home::new();
    let a = home.file("Documents/llama.gguf", 64 * KB, 1);
    let b = home.file("Downloads/llama.gguf", 64 * KB, 1);
    home.file(".cache/models/llama.gguf", 64 * KB, 1);
    let scan = home.scan();
    assert_eq!(scan.groups.len(), 1);
    let mut expected = vec![a, b];
    expected.sort();
    assert_eq!(paths(&scan.groups[0]), expected);
}

#[test]
fn an_icloud_placeholder_flag_is_read_as_dataless() {
    // `SF_DATALESS` cannot be set without the kernel; the walk skips what
    // this reads as dataless (Large Files' NL1 tests cover the walk side).
    assert!(crate::clean::large_files::discovery::flags_are_dataless(
        0x4000_0000
    ));
    assert!(!crate::clean::large_files::discovery::flags_are_dataless(0));
}

#[test]
fn files_under_the_floor_are_not_listed() {
    let home = Home::new();
    home.file("Documents/small-a.bin", 4 * KB, 1);
    home.file("Documents/small-b.bin", 4 * KB, 1);
    home.file("Documents/big-a.bin", 64 * KB, 2);
    home.file("Documents/big-b.bin", 64 * KB, 2);
    let scan = home.scan_from(&home.root, &IgnoreRules::default(), 32 * KB as u64, None);
    assert_eq!(scan.groups.len(), 1);
    assert_eq!(scan.groups[0].bytes, 64 * KB as u64);
    assert_eq!(MIN_FILE_BYTES, 1_000_000);
}

#[test]
fn tinyignore_rules_leave_files_out() {
    let home = Home::new();
    home.file("Documents/a.bin", 64 * KB, 1);
    home.file("Scratch/a.bin", 64 * KB, 1);
    home.file("Documents/a.log", 64 * KB, 2);
    home.file("Pictures/a.log", 64 * KB, 2);
    fs::write(home.root.join(".tinyignore"), "Scratch\n*.log\n").unwrap();
    let rules = IgnoreRules::load(&[], Some(&home.root));
    let scan = home.scan_from(&home.root, &rules, 1, None);
    assert!(scan.groups.is_empty(), "{:?}", scan.groups);
}

#[test]
fn a_folder_scan_lists_only_groups_inside_it() {
    let home = Home::new();
    let a = home.file("Projects/a.bin", 64 * KB, 1);
    let b = home.file("Projects/sub/b.bin", 64 * KB, 1);
    home.file("Documents/c.bin", 64 * KB, 1);
    let scan = home.scan_from(
        &home.root.join("Projects"),
        &IgnoreRules::default(),
        1,
        None,
    );
    assert_eq!(scan.groups.len(), 1);
    assert_eq!(paths(&scan.groups[0]), vec![a, b]);
}

#[test]
fn a_cancelled_scan_returns_nothing() {
    let home = Home::new();
    home.file("Documents/a.bin", 64 * KB, 1);
    home.file("Documents/b.bin", 64 * KB, 1);
    let device = std::os::unix::fs::MetadataExt::dev(&fs::metadata(&home.root).unwrap());
    let cancel = AtomicBool::new(true);
    let scan = scan_duplicates_on(
        &DuplicatesWalk {
            left_out: &Default::default(),
            home: &home.root,
            start: &home.root,
            min_bytes: 1,
            min_photo_or_document_bytes: 1,
            ignore: &IgnoreRules::default(),
            folders: false,
            icloud: None,
            drives: &[],
        },
        device,
        Some(&cancel),
        None,
    );
    assert!(scan.is_none());
}

#[test]
fn the_keeper_is_outside_downloads_and_backup_folders() {
    let home = Home::new();
    home.file("Downloads/photo.jpg", 64 * KB, 1);
    let kept = home.file("Pictures/Trip/photo.jpg", 64 * KB, 1);
    home.file("Pictures/Backup 2024/photo.jpg", 64 * KB, 1);
    let scan = home.scan();
    let group = &scan.groups[0];
    assert_eq!(group.members[group.keeper].path, kept);
    assert_eq!(group.keep_reason, KeepReason::NotInDownloadsOrBackup);
    assert_eq!(group.kind, Kind::Photo);
}

#[test]
fn the_keeper_falls_back_to_the_shortest_path_then_path_order() {
    let home = Home::new();
    let short = home.file("Pictures/a.jpg", 64 * KB, 1);
    home.file("Pictures/Trip/a.jpg", 64 * KB, 1);
    let members = &home.scan().groups[0];
    let mut group = members.clone();
    // The same creation date for both, so the path decides.
    let created = group.members[0].created;
    for member in &mut group.members {
        member.created = created;
    }
    let (keeper, reason) = super::keeper::suggest(&group.members, &home.root);
    assert_eq!(group.members[keeper].path, short);
    assert_eq!(reason, KeepReason::ShortestPath);
    let mut same_length = group.clone();
    let long = same_length
        .members
        .iter()
        .position(|m| m.path != short)
        .unwrap();
    same_length.members[long].path = home.root.join("Pictures/b.jpg");
    let (keeper, reason) = super::keeper::suggest(&same_length.members, &home.root);
    assert_eq!(same_length.members[keeper].path, short);
    assert_eq!(reason, KeepReason::FirstByPath);
}

#[test]
fn the_oldest_copy_is_kept_when_places_are_alike() {
    let home = Home::new();
    home.file("Pictures/a.jpg", 64 * KB, 1);
    home.file("Pictures/b.jpg", 64 * KB, 1);
    let mut group = home.scan().groups[0].clone();
    let base = std::time::SystemTime::UNIX_EPOCH + std::time::Duration::from_secs(1_000_000);
    group.members[0].created = Some(base + std::time::Duration::from_secs(60));
    group.members[1].created = Some(base);
    let (keeper, reason) = super::keeper::suggest(&group.members, &home.root);
    assert_eq!(keeper, 1);
    assert_eq!(reason, KeepReason::OldestCopy);
}

#[test]
fn a_group_frees_its_copies_and_never_counts_the_keeper() {
    let home = Home::new();
    home.file("Documents/a.bin", 64 * KB, 1);
    home.file("Pictures/b.bin", 64 * KB, 1);
    home.file("Movies/c.bin", 64 * KB, 1);
    let group = &home.scan().groups[0];
    let one = group.members[0].allocated;
    let keeper = group.keeper;
    let all = group.evaluate(keeper, &group.all_copies(keeper));
    assert_eq!(all.frees.bytes, 2 * one);
    // The keeper, a repeat and an index past the end count nothing.
    let mut picked = group.all_copies(keeper);
    picked.extend([keeper, picked[0], 99]);
    assert_eq!(group.evaluate(keeper, &picked).frees.bytes, 2 * one);
}

#[test]
fn the_original_name_is_kept_over_a_name_that_marks_a_copy() {
    for copy in [
        "report (1).pdf",
        "report(1).pdf",
        "report 2.pdf",
        "report-1.pdf",
        "Report copy.pdf",
        "report copy 2.pdf",
        "Copy of report.pdf",
    ] {
        let home = Home::new();
        // The copy is the older file, so only its name speaks against it.
        home.file(&format!("Documents/{copy}"), 64 * KB, 1);
        let original = home.file("Documents/Work/2024/report.pdf", 64 * KB, 1);
        let scan = home.scan();
        let group = &scan.groups[0];
        assert_eq!(group.members[group.keeper].path, original, "{copy}");
        assert_eq!(group.keep_reason.id(), "original_name", "{copy}");
    }
}

#[test]
fn a_year_or_a_serial_number_marks_no_copy() {
    for name in ["Invoice 2024.pdf", "Invoice-2024.pdf", "Invoice (2024).pdf"] {
        let home = Home::new();
        home.file(&format!("Documents/{name}"), 64 * KB, 1);
        home.file("Documents/Taxes/Old invoices/Invoice.pdf", 64 * KB, 1);
        let scan = home.scan();
        assert_ne!(
            scan.groups[0].keep_reason,
            KeepReason::OriginalName,
            "{name}"
        );
    }
}

#[test]
fn a_copy_whose_original_is_in_downloads_is_not_ranked_down() {
    let home = Home::new();
    home.file("Downloads/a.pdf", 64 * KB, 1);
    let copy = home.file("Documents/a (1).pdf", 64 * KB, 1);
    home.file("Documents/Work/Scans/scan.pdf", 64 * KB, 1);
    let scan = home.scan();
    let group = &scan.groups[0];
    assert_eq!(group.members[group.keeper].path, copy);
    assert_ne!(group.keep_reason, KeepReason::OriginalName);
}

#[test]
fn small_photos_and_documents_are_listed_and_other_small_files_are_not() {
    let home = Home::new();
    for name in ["a.jpg", "b.pdf", "c.bin"] {
        let seed = name.as_bytes()[0];
        home.file(&format!("Documents/{name}"), 64 * KB, seed);
        home.file(&format!("Pictures/{name}"), 64 * KB, seed);
    }
    home.file("Documents/d.jpg", 8 * KB, 9);
    home.file("Pictures/d.jpg", 8 * KB, 9);
    let scan = scan_duplicates(
        &DuplicatesWalk {
            left_out: &Default::default(),
            home: &home.root,
            start: &home.root,
            min_bytes: 128 * KB as u64,
            min_photo_or_document_bytes: 32 * KB as u64,
            ignore: &IgnoreRules::default(),
            folders: false,
            icloud: None,
            drives: &[],
        },
        None,
        None,
    )
    .unwrap();
    let mut kinds: Vec<Kind> = scan.groups.iter().map(|g| g.kind).collect();
    kinds.sort_by_key(|k| k.id());
    assert_eq!(kinds, vec![Kind::Document, Kind::Photo]);
    assert_eq!(MIN_PHOTO_OR_DOCUMENT_BYTES, 100_000);
}

mod folder_groups {
    use super::*;
    use crate::clean::folder_listing::FolderListing;

    /// Files from this size are listed by themselves; smaller ones only
    /// count inside a folder.
    const FLOOR: usize = 10 * KB;

    impl Home {
        /// Two listed files and a small one in `folder`.
        fn album(&self, folder: &str) -> PathBuf {
            self.file(&format!("{folder}/one.jpg"), 64 * KB, 1);
            self.file(&format!("{folder}/sub/two.jpg"), 32 * KB, 2);
            self.file(&format!("{folder}/notes.txt"), 100, 3);
            self.root.join(folder)
        }

        fn scan_folders(&self) -> DuplicateScan {
            self.scan_folders_with(&IgnoreRules::default())
        }

        fn scan_folders_with(&self, ignore: &IgnoreRules) -> DuplicateScan {
            self.scan_places(ignore, None)
        }

        fn scan_places(&self, ignore: &IgnoreRules, icloud: Option<&Path>) -> DuplicateScan {
            let device = std::os::unix::fs::MetadataExt::dev(&fs::metadata(&self.root).unwrap());
            scan_duplicates_on(
                &DuplicatesWalk {
                    left_out: &Default::default(),
                    home: &self.root,
                    start: &self.root,
                    min_bytes: FLOOR as u64,
                    min_photo_or_document_bytes: FLOOR as u64,
                    ignore,
                    folders: true,
                    icloud,
                    drives: &[],
                },
                device,
                None,
                None,
            )
            .expect("not cancelled")
        }

        fn listing(&self, folder: &Path) -> Option<FolderListing> {
            let device = std::os::unix::fs::MetadataExt::dev(&fs::metadata(&self.root).unwrap());
            FolderListing::read(folder, &self.root, device, None)
        }
    }

    fn folder_paths(group: &FolderGroup) -> Vec<PathBuf> {
        group.members.iter().map(|m| m.path.clone()).collect()
    }

    #[test]
    fn two_identical_folders_are_one_group_in_place_of_their_files() {
        let home = Home::new();
        let kept = home.album("Pictures/Hue");
        let copy = home.album("Desktop/Hue copy");
        let scan = home.scan_folders();
        assert!(scan.groups.is_empty(), "{:?}", scan.groups);
        assert_eq!(scan.folder_groups.len(), 1);
        let group = &scan.folder_groups[0];
        assert_eq!(folder_paths(group), vec![copy.clone(), kept.clone()]);
        assert_eq!(group.files, 3);
        assert_eq!(group.bytes, (96 * KB + 100) as u64);
        assert_eq!(group.members[group.keeper].path, kept);
        assert_eq!(group.keep_reason, KeepReason::NotInDownloadsOrBackup);
        let frees = group.evaluate(group.keeper, &group.all_copies(group.keeper));
        assert!(frees.frees.bytes >= 96 * KB as u64);
        assert!(frees.members.iter().all(|m| m.lock.is_none()));
    }

    #[test]
    fn folders_are_left_out_unless_asked_for() {
        let home = Home::new();
        home.album("Pictures/Hue");
        home.album("Desktop/Hue copy");
        let scan = home.scan_from(&home.root, &IgnoreRules::default(), FLOOR as u64, None);
        assert!(scan.folder_groups.is_empty());
        assert_eq!(scan.groups.len(), 2);
    }

    /// Each change to one folder leaves its files as file groups.
    #[test]
    fn a_folder_that_differs_or_holds_something_unread_is_not_offered() {
        type Change = fn(&Path);
        let changes: [(&str, Change); 12] = [
            ("a small file with other bytes", |f| {
                fs::write(f.join("notes.txt"), [9u8; 100]).unwrap()
            }),
            ("an extra small file", |f| {
                fs::write(f.join("more.txt"), b"x").unwrap()
            }),
            ("an extra empty file", |f| {
                fs::write(f.join("more.txt"), b"").unwrap()
            }),
            ("a missing small file", |f| {
                fs::remove_file(f.join("notes.txt")).unwrap()
            }),
            ("a renamed file", |f| {
                fs::rename(f.join("notes.txt"), f.join("note.txt")).unwrap()
            }),
            ("an extra folder", |f| {
                fs::create_dir(f.join("new")).unwrap()
            }),
            ("a hidden file", |f| {
                fs::write(f.join(".hidden"), b"x").unwrap()
            }),
            ("a hidden folder", |f| {
                fs::create_dir(f.join(".cfg")).unwrap()
            }),
            ("a symlink", |f| {
                std::os::unix::fs::symlink("one.jpg", f.join("link")).unwrap()
            }),
            ("a package", |f| fs::create_dir(f.join("Tool.app")).unwrap()),
            ("build output", |f| {
                fs::create_dir(f.join("node_modules")).unwrap()
            }),
            ("a virtual machine", |f| {
                fs::write(f.join("m.vbox"), b"x").unwrap()
            }),
        ];
        for (what, change) in changes {
            // In one folder, then in both: a match alone is not enough for
            // what the walk passes over.
            for both in [false, true] {
                let home = Home::new();
                let a = home.album("Pictures/Hue");
                let b = home.album("Desktop/Hue copy");
                change(&b);
                if both {
                    change(&a);
                }
                let scan = home.scan_folders();
                let matches_again = both
                    && ["small", "extra", "renamed", "missing"]
                        .iter()
                        .any(|w| what.contains(w));
                assert_eq!(
                    scan.folder_groups.len(),
                    usize::from(matches_again),
                    "{what}, both: {both}"
                );
                if !matches_again && what != "a virtual machine" {
                    assert_eq!(scan.groups.len(), 2, "{what}, both: {both}");
                }
            }
        }
    }

    #[test]
    fn finder_settings_do_not_tell_folders_apart() {
        let home = Home::new();
        home.album("Pictures/Hue");
        let copy = home.album("Desktop/Hue copy");
        fs::write(copy.join(".DS_Store"), b"view").unwrap();
        assert_eq!(home.scan_folders().folder_groups.len(), 1);
    }

    #[test]
    fn a_listed_file_with_no_copy_leaves_only_the_folder_beside_it() {
        let home = Home::new();
        home.album("Pictures/2025/Hue");
        home.album("Archive/2025/Hue");
        home.file("Pictures/2025/only.jpg", 64 * KB, 7);
        let scan = home.scan_folders();
        assert_eq!(scan.folder_groups.len(), 1);
        assert_eq!(
            folder_paths(&scan.folder_groups[0]),
            vec![
                home.root.join("Archive/2025/Hue"),
                home.root.join("Pictures/2025/Hue")
            ]
        );
    }

    #[test]
    fn the_widest_folders_win_and_the_home_s_own_are_never_offered() {
        let home = Home::new();
        home.album("Documents/a");
        home.file("Documents/b/three.pdf", 64 * KB, 4);
        home.file("Documents/b/four.pdf", 64 * KB, 5);
        home.album("Copied/a");
        home.file("Copied/b/three.pdf", 64 * KB, 4);
        home.file("Copied/b/four.pdf", 64 * KB, 5);
        let scan = home.scan_folders();
        let mut names: Vec<Vec<PathBuf>> = scan.folder_groups.iter().map(folder_paths).collect();
        names.sort();
        assert_eq!(
            names,
            vec![
                vec![home.root.join("Copied/a"), home.root.join("Documents/a")],
                vec![home.root.join("Copied/b"), home.root.join("Documents/b")],
            ]
        );
        assert!(scan.groups.is_empty());
        // One level further in, the whole tree is one group.
        let home = Home::new();
        for top in ["Documents/x", "Copied"] {
            home.album(&format!("{top}/a"));
            home.album(&format!("{top}/c"));
        }
        let scan = home.scan_folders();
        assert_eq!(scan.folder_groups.len(), 1);
        assert_eq!(scan.folder_groups[0].files, 6);
    }

    #[test]
    fn a_folder_of_one_file_stays_a_file_group() {
        let home = Home::new();
        home.file("Pictures/one/a.jpg", 64 * KB, 1);
        home.file("Desktop/one/a.jpg", 64 * KB, 1);
        let scan = home.scan_folders();
        assert!(scan.folder_groups.is_empty());
        assert_eq!(scan.groups.len(), 1);
    }

    #[test]
    fn a_file_with_a_copy_elsewhere_can_go_but_not_the_one_in_the_folder() {
        let home = Home::new();
        let kept = home.album("Pictures/Hue");
        home.album("Desktop/Hue copy");
        let loose = home.file("Downloads/one.jpg", 64 * KB, 1);
        let scan = home.scan_folders();
        assert_eq!(scan.folder_groups.len(), 1);
        assert_eq!(scan.groups.len(), 1);
        let group = &scan.groups[0];
        assert_eq!(paths(group), vec![loose, kept.join("one.jpg")]);
        assert_eq!(group.members[group.keeper].path, kept.join("one.jpg"));
        // With the loose one staying, the other is locked and frees nothing.
        let other = group.evaluate(0, &[1]);
        assert_eq!(other.members[1].lock, Some(Lock::InFolderGroup));
        assert_eq!(other.frees.bytes, 0);
    }

    #[test]
    fn a_well_placed_file_never_goes_for_one_in_a_downloads_folder() {
        let home = Home::new();
        home.album("Downloads/Hue");
        home.album("Desktop/Hue");
        home.file("Pictures/one.jpg", 64 * KB, 1);
        let scan = home.scan_folders();
        assert_eq!(scan.folder_groups.len(), 1);
        assert!(scan.groups.is_empty(), "{:?}", scan.groups);
    }

    #[test]
    fn the_loose_file_s_older_date_still_lets_it_go() {
        let home = Home::new();
        let loose = home.file("Music/one.jpg", 64 * KB, 1);
        std::thread::sleep(std::time::Duration::from_millis(20));
        home.album("Pictures/Hue");
        home.album("Desktop/Hue");
        let scan = home.scan_folders();
        assert_eq!(scan.groups.len(), 1);
        let group = &scan.groups[0];
        assert_ne!(group.members[group.keeper].path, loose);
        assert_eq!(group.keep_reason, KeepReason::InIdenticalFolder);
    }

    #[test]
    fn files_the_user_ignores_keep_their_folder_out() {
        let home = Home::new();
        let a = home.album("Pictures/Hue");
        home.album("Desktop/Hue");
        fs::write(home.root.join(".tinyignore"), "*.txt\n").unwrap();
        let ignore = IgnoreRules::load(&[], Some(&home.root));
        assert!(home.scan_folders_with(&ignore).folder_groups.is_empty());
        assert!(home.listing(&a).is_some());
    }

    #[test]
    fn hard_links_between_the_folders_free_only_the_rest() {
        let home = Home::new();
        let a = home.album("Pictures/Hue");
        let b = home.album("Desktop/Hue");
        fs::remove_file(b.join("one.jpg")).unwrap();
        fs::hard_link(a.join("one.jpg"), b.join("one.jpg")).unwrap();
        // A third copy, so the linked file is in a group at all.
        home.file("Music/x.jpg", 64 * KB, 1);
        let scan = home.scan_folders();
        assert_eq!(scan.folder_groups.len(), 1);
        let group = &scan.folder_groups[0];
        let frees = group.evaluate(group.keeper, &group.all_copies(group.keeper));
        assert!(frees.frees.bytes >= 32 * KB as u64 && frees.frees.bytes < 64 * KB as u64);
    }

    #[test]
    fn a_cloned_folder_frees_nothing_and_is_not_offered() {
        let home = Home::new();
        let a = home.album("Pictures/Hue");
        let b = home.root.join("Desktop/Hue");
        fs::create_dir_all(b.join("sub")).unwrap();
        for file in ["one.jpg", "sub/two.jpg", "notes.txt"] {
            if !clone(&a.join(file), &b.join(file)) {
                eprintln!("skipped: the temp dir is not on APFS");
                return;
            }
        }
        let scan = home.scan_folders();
        assert!(scan.folder_groups.is_empty());
        assert!(scan.groups.is_empty());
        assert_eq!(scan.shared_groups, 2);
    }

    #[test]
    fn a_listing_notices_every_kind_of_change() {
        let home = Home::new();
        let a = home.album("Pictures/Hue");
        let before = home.listing(&a).unwrap();
        assert_eq!(home.listing(&a).as_ref(), Some(&before));
        fs::write(a.join(".DS_Store"), b"view").unwrap();
        assert_eq!(home.listing(&a).as_ref(), Some(&before));
        fs::write(a.join("sub/new.txt"), b"x").unwrap();
        assert_ne!(home.listing(&a).as_ref(), Some(&before));
        fs::remove_file(a.join("sub/new.txt")).unwrap();
        assert_eq!(home.listing(&a).as_ref(), Some(&before));
        // Same bytes in a new file: another inode.
        let bytes = fs::read(a.join("one.jpg")).unwrap();
        fs::write(a.join("tmp"), bytes).unwrap();
        fs::rename(a.join("tmp"), a.join("one.jpg")).unwrap();
        assert_ne!(home.listing(&a).as_ref(), Some(&before));
    }

    /// A folder's own name counts, as it does for each file in it.
    #[test]
    fn a_folder_named_as_a_backup_is_not_the_one_kept() {
        for (backup, real) in [
            ("Documents/Work backup", "Documents/Work"),
            ("Documents/Old", "Documents/Taxes 2024"),
            ("Backup", "Documents/Projects"),
        ] {
            let home = Home::new();
            home.album(backup);
            std::thread::sleep(std::time::Duration::from_millis(20));
            let real = home.album(real);
            let scan = home.scan_folders();
            let group = &scan.folder_groups[0];
            assert_eq!(group.members[group.keeper].path, real, "{backup}");
            assert_eq!(group.keep_reason, KeepReason::NotInDownloadsOrBackup);
        }
    }

    /// Old fonts and documents keep everything in the resource fork: two of
    /// them are empty files with the same name and different contents.
    #[cfg(target_os = "macos")]
    #[test]
    fn a_file_with_a_resource_fork_keeps_its_folder_out() {
        let home = Home::new();
        let a = home.album("Pictures/Hue");
        let b = home.album("Desktop/Hue copy");
        for (folder, fork) in [(&a, "one"), (&b, "two")] {
            fs::write(folder.join("Garamond"), b"").unwrap();
            fs::write(folder.join("Garamond/..namedfork/rsrc"), fork).unwrap();
        }
        let scan = home.scan_folders();
        assert!(scan.folder_groups.is_empty());
        assert_eq!(scan.groups.len(), 2);
    }

    #[test]
    fn the_file_kept_for_a_loose_copy_is_named_by_its_link_in_the_kept_folder() {
        let home = Home::new();
        let kept = home.album("Pictures/Hue");
        let copy = home.album("Desktop/Hue");
        fs::remove_file(copy.join("one.jpg")).unwrap();
        fs::hard_link(kept.join("one.jpg"), copy.join("one.jpg")).unwrap();
        home.file("Downloads/x.jpg", 64 * KB, 1);
        let scan = home.scan_folders();
        let group = &scan.groups[0];
        let keeper = &group.members[group.keeper];
        assert_eq!(keeper.path, kept.join("one.jpg"));
        assert_eq!(keeper.other_links, vec![copy.join("one.jpg")]);
    }

    /// Every copy's blocks are held by a link outside the scan, except one's:
    /// that one goes and another stays.
    #[test]
    fn a_folder_whose_blocks_stay_anyway_is_kept_when_only_that_frees() {
        let home = Home::new();
        let usual = home.album("Documents/Hue");
        std::thread::sleep(std::time::Duration::from_millis(20));
        let linked = home.album("Pictures/Hue");
        let outside = home._dir.path().join("outside");
        fs::create_dir(&outside).unwrap();
        for (n, file) in ["one.jpg", "sub/two.jpg", "notes.txt"].iter().enumerate() {
            fs::hard_link(linked.join(file), outside.join(n.to_string())).unwrap();
        }
        let scan = home.scan_folders();
        let group = &scan.folder_groups[0];
        assert_eq!(group.members[group.keeper].path, linked);
        assert_eq!(group.keep_reason, KeepReason::SharesSpaceOutside);
        let other = group.evaluate(0, &[1]);
        assert_eq!(group.members[0].path, usual);
        assert_eq!(other.members[1].lock, Some(Lock::SharesBlocksOutside));
        assert_eq!(other.frees.bytes, 0);
    }

    #[test]
    fn folders_linked_to_each_other_free_nothing_and_are_not_offered() {
        let home = Home::new();
        let a = home.album("Documents/Hue");
        for copy in ["Pictures/Hue", "Music/Hue"] {
            let copy = home.root.join(copy);
            fs::create_dir_all(copy.join("sub")).unwrap();
            for file in ["one.jpg", "sub/two.jpg", "notes.txt"] {
                fs::hard_link(a.join(file), copy.join(file)).unwrap();
            }
        }
        // So that the linked files are in groups at all.
        home.file("Documents/loose 1.jpg", 64 * KB, 1);
        home.file("Documents/loose 2.jpg", 32 * KB, 2);
        assert!(home.scan_folders().folder_groups.is_empty());
    }

    /// Many folders that share one file and nothing else took minutes when
    /// each was compared with every other.
    #[test]
    fn many_folders_sharing_one_file_are_compared_in_one_pass() {
        let home = Home::new();
        for i in 0..2_000 {
            home.write(&format!("Documents/{i}/logo.png"), &[7; FLOOR]);
            home.write(&format!("Documents/{i}/page {i}.txt"), b"x");
        }
        let started = std::time::Instant::now();
        let scan = home.scan_folders();
        assert!(scan.folder_groups.is_empty());
        assert_eq!(scan.groups.len(), 1);
        assert!(started.elapsed() < std::time::Duration::from_secs(20));
    }

    const DRIVE: &str = "Library/Mobile Documents/com~apple~CloudDocs";

    #[test]
    fn icloud_drive_is_looked_into_only_when_asked() {
        let home = Home::new();
        let local = home.file("Documents/contract.pdf", 64 * KB, 1);
        std::thread::sleep(std::time::Duration::from_millis(20));
        let synced = home.file(&format!("{DRIVE}/Work/contract.pdf"), 64 * KB, 1);
        // Another app's iCloud folder is that app's.
        home.file("Library/Mobile Documents/com~apple~Pages/c.pdf", 64 * KB, 1);
        assert!(home.scan_folders().groups.is_empty());
        let drive = icloud_drive(&home.root);
        assert_eq!(drive, home.root.join(DRIVE));
        let scan = home.scan_places(&IgnoreRules::default(), Some(&drive));
        assert_eq!(scan.groups.len(), 1);
        let group = &scan.groups[0];
        assert_eq!(paths(group), vec![local, synced]);
        assert_eq!(
            (group.keeper, group.keep_reason),
            (0, KeepReason::OldestCopy)
        );
    }

    #[test]
    fn folders_match_across_the_home_and_icloud_drive() {
        let home = Home::new();
        home.album("Documents/Hue");
        home.album(&format!("{DRIVE}/Documents/Hue"));
        // Its own top folders are never offered whole.
        home.album(&format!("{DRIVE}/Hue"));
        let drive = icloud_drive(&home.root);
        let scan = home.scan_places(&IgnoreRules::default(), Some(&drive));
        assert_eq!(scan.folder_groups.len(), 1);
        assert_eq!(scan.folder_groups[0].members.len(), 3);
        assert!(scan.groups.is_empty());
    }

    #[test]
    fn a_synced_downloads_folder_is_as_low_as_the_home_s() {
        let home = Home::new();
        home.file(&format!("{DRIVE}/Downloads/a.pdf"), 64 * KB, 1);
        std::thread::sleep(std::time::Duration::from_millis(20));
        let kept = home.file(&format!("{DRIVE}/Work/long name/a.pdf"), 64 * KB, 1);
        let drive = icloud_drive(&home.root);
        let group = &home
            .scan_places(&IgnoreRules::default(), Some(&drive))
            .groups[0];
        assert_eq!(group.members[group.keeper].path, kept);
        assert_eq!(group.keep_reason, KeepReason::NotInDownloadsOrBackup);
    }

    #[test]
    fn a_synced_documents_folder_is_in_icloud_drive() {
        let home = Home::new();
        home.file("Documents/a.pdf", 64 * KB, 1);
        home.file("Music/a.pdf", 64 * KB, 1);
        let drive = icloud_drive(&home.root);
        fs::create_dir_all(&drive).unwrap();
        let marks = || -> Vec<bool> {
            let scan = home.scan_places(&IgnoreRules::default(), Some(&drive));
            let members = scan.groups[0].members.iter();
            members.map(|m| m.in_icloud_drive).collect()
        };
        assert_eq!(marks(), [false, false]);
        std::os::unix::fs::symlink(home.root.join("Documents"), drive.join("Documents")).unwrap();
        assert_eq!(marks(), [true, false]);
        // A scan that was not asked says nothing and suggests as before.
        let plain = home.scan_folders();
        assert!(plain.groups[0].members.iter().all(|m| !m.in_icloud_drive));
    }

    #[test]
    fn an_icloud_drive_that_is_a_symlink_or_absent_is_not_followed() {
        let home = Home::new();
        home.file("Documents/a.pdf", 64 * KB, 1);
        let drive = icloud_drive(&home.root);
        let scan = home.scan_places(&IgnoreRules::default(), Some(&drive));
        assert!(scan.unreadable.is_empty());
        let outside = home._dir.path().join("outside");
        fs::create_dir(&outside).unwrap();
        fs::copy(home.root.join("Documents/a.pdf"), outside.join("a.pdf")).unwrap();
        fs::create_dir_all(drive.parent().unwrap()).unwrap();
        std::os::unix::fs::symlink(&outside, &drive).unwrap();
        let scan = home.scan_places(&IgnoreRules::default(), Some(&drive));
        assert!(scan.groups.is_empty());
        assert_eq!(scan.unreadable, vec![drive]);
    }
}

mod other_drives {
    use super::drives::{Drive, DriveFolder};
    use super::*;

    impl Home {
        /// A folder beside the home that stands in for another drive.
        fn drive(&self) -> DriveFolder {
            use std::os::unix::fs::MetadataExt;
            let mount = self.root.with_file_name("T7");
            fs::create_dir_all(&mount).unwrap();
            DriveFolder {
                path: mount.clone(),
                drive: Drive {
                    device: fs::metadata(&mount).unwrap().dev(),
                    name: "T7".into(),
                    total: 0,
                    used: None,
                    mount,
                },
            }
        }

        fn scan_with_drive(&self, drive: &DriveFolder) -> DuplicateScan {
            scan_duplicates(
                &DuplicatesWalk {
                    left_out: &Default::default(),
                    home: &self.root,
                    start: &self.root,
                    min_bytes: 1,
                    min_photo_or_document_bytes: 1,
                    ignore: &IgnoreRules::default(),
                    folders: true,
                    icloud: None,
                    drives: std::slice::from_ref(drive),
                },
                None,
                None,
            )
            .expect("not cancelled")
        }
    }

    #[test]
    fn a_copy_on_another_drive_is_shown_locked_and_the_home_s_stays() {
        let home = Home::new();
        let drive = home.drive();
        let far = home.file("../T7/Clips/w.mov", 64 * KB, 1);
        std::thread::sleep(std::time::Duration::from_millis(20));
        // Newer and in a low place, yet the drive can be unplugged.
        home.file("Downloads/w.mov", 64 * KB, 1);
        let scan = home.scan_with_drive(&drive);
        assert_eq!((scan.groups.len(), scan.shared_groups), (1, 0));
        let group = &scan.groups[0];
        assert_eq!(group.keep_reason, KeepReason::OnThisMac);
        let on_drive = 1 - group.keeper;
        assert!(group.members[on_drive].on_another_drive);
        assert_eq!(
            group.members[on_drive].path.canonicalize().unwrap(),
            far.canonicalize().unwrap()
        );
        let kept_here = group.evaluate(group.keeper, &[on_drive]);
        assert_eq!(kept_here.members[on_drive].lock, Some(Lock::OnAnotherDrive));
        assert_eq!(kept_here.frees.bytes, 0);
        // The user may still keep the drive's and move the home's.
        assert!(group.evaluate(on_drive, &[group.keeper]).frees.bytes > 0);
        // Nobody asked: the drive is not looked at.
        assert!(home.scan().groups.is_empty());
    }

    #[test]
    fn the_figure_counts_only_what_leaves_the_home_s_drive() {
        let home = Home::new();
        let drive = home.drive();
        home.file("Movies/w.mov", 64 * KB, 1);
        home.file("Downloads/w.mov", 64 * KB, 1);
        home.file("../T7/a/w.mov", 64 * KB, 1);
        home.file("../T7/b/w.mov", 64 * KB, 1);
        let scan = home.scan_with_drive(&drive);
        let group = &scan.groups[0];
        let all = group.evaluate(group.keeper, &group.all_copies(group.keeper));
        assert_eq!(all.frees.bytes, 64 * KB as u64);
        assert_eq!(all.members.iter().filter(|m| m.lock.is_some()).count(), 2);
    }

    #[test]
    fn folders_are_not_matched_on_another_drive() {
        let home = Home::new();
        let drive = home.drive();
        for file in ["one.jpg", "two.jpg"] {
            let seed = file.len() as u8 + file.as_bytes()[0];
            home.file(&format!("Pictures/Hue/{file}"), 64 * KB, seed);
            home.file(&format!("../T7/Hue/{file}"), 64 * KB, seed);
            home.file(&format!("../T7/Hue 2/{file}"), 64 * KB, seed);
        }
        let scan = home.scan_with_drive(&drive);
        assert!(scan.folder_groups.is_empty());
        assert_eq!(scan.groups.len(), 2);
        assert!(scan.groups.iter().all(|g| g.members.len() == 3));
    }

    #[test]
    fn a_copy_of_a_file_in_identical_folders_is_still_shown() {
        let home = Home::new();
        let drive = home.drive();
        for folder in ["Pictures/Hue", "Documents/Hue"] {
            home.file(&format!("{folder}/w.mov"), 64 * KB, 1);
            home.file(&format!("{folder}/x.mov"), 64 * KB, 2);
        }
        home.file("../T7/w.mov", 64 * KB, 1);
        let scan = home.scan_with_drive(&drive);
        assert_eq!((scan.folder_groups.len(), scan.groups.len()), (1, 1));
        let group = &scan.groups[0];
        assert_eq!(group.members.len(), 2);
        assert_eq!(group.keep_reason, KeepReason::OnThisMac);
        let figures = group.evaluate(group.keeper, &[]).members;
        assert_eq!(figures[1 - group.keeper].lock, Some(Lock::OnAnotherDrive));
    }

    #[test]
    fn a_drive_that_is_gone_or_replaced_is_not_read() {
        let home = Home::new();
        let mut drive = home.drive();
        home.file("Movies/w.mov", 64 * KB, 1);
        home.file("../T7/w.mov", 64 * KB, 1);
        drive.drive.device += 1;
        let scan = home.scan_with_drive(&drive);
        assert!(scan.groups.is_empty());
        assert_eq!(scan.unreadable, vec![drive.path.clone()]);
        drive.path = drive.path.join("absent");
        assert_eq!(home.scan_with_drive(&drive).unreadable, vec![drive.path]);
    }
}
