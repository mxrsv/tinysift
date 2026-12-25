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
    hashes: HashCache,
}

impl Home {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().canonicalize().unwrap().join("home");
        fs::create_dir_all(&root).unwrap();
        Self {
            _dir: dir,
            root,
            hashes: HashCache::default(),
        }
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
                home: &self.root,
                start,
                min_bytes,
                min_photo_or_document_bytes: min_bytes,
                ignore,
                hashes: &self.hashes,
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
            home: &home.root,
            start: &home.root,
            min_bytes: 1,
            min_photo_or_document_bytes: 1,
            ignore: &IgnoreRules::default(),
            hashes: &home.hashes,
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
fn a_number_in_a_name_marks_no_copy_without_its_original() {
    let home = Home::new();
    home.file("Pictures/trip 2024.jpg", 64 * KB, 1);
    home.file("Pictures/Albums/holiday.jpg", 64 * KB, 1);
    let scan = home.scan();
    assert_ne!(scan.groups[0].keep_reason, KeepReason::OriginalName);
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
            home: &home.root,
            start: &home.root,
            min_bytes: 128 * KB as u64,
            min_photo_or_document_bytes: 32 * KB as u64,
            ignore: &IgnoreRules::default(),
            hashes: &home.hashes,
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

#[test]
fn a_second_scan_reads_nothing_and_a_changed_file_is_read_again() {
    let home = Home::new();
    home.file("Documents/a.bin", 64 * KB, 1);
    let b = home.file("Pictures/b.bin", 64 * KB, 1);
    // Just written: not remembered yet.
    assert!(home.scan().bytes_read > 0);
    assert!(home.scan().bytes_read > 0);
    std::thread::sleep(std::time::Duration::from_millis(3_100));
    home.scan();
    let again = home.scan();
    assert_eq!(again.bytes_read, 0);
    assert_eq!(again.groups.len(), 1);
    // Other bytes in the middle, the same length and modification time.
    let modified = fs::metadata(&b).unwrap().modified().unwrap();
    let mut bytes = fs::read(&b).unwrap();
    bytes[32 * KB] ^= 0xff;
    fs::write(&b, &bytes).unwrap();
    let file = fs::File::options().write(true).open(&b).unwrap();
    file.set_modified(modified).unwrap();
    let changed = home.scan();
    assert!(changed.bytes_read > 0);
    assert!(changed.groups.is_empty(), "{:?}", changed.groups);
}
