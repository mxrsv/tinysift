use super::*;
use std::os::unix::fs::PermissionsExt;

fn temp() -> tempfile::TempDir {
    let root = std::fs::canonicalize(std::env::temp_dir()).unwrap();
    tempfile::tempdir_in(root).unwrap()
}

/// What `files` take on disk together, as `stat` reports their blocks.
fn on_disk(files: &[PathBuf]) -> u64 {
    let blocks = |file: &PathBuf| allocated(&fs::symlink_metadata(file).unwrap());
    files.iter().map(blocks).sum()
}

#[test]
fn a_sparse_file_counts_the_space_it_takes_not_its_length() {
    let dir = temp();
    let image = dir.path().join("disk.raw");
    let length = 64 * 1024 * 1024;
    fs::File::create(&image).unwrap().set_len(length).unwrap();
    fs::write(dir.path().join("held"), vec![1u8; 100_000]).unwrap();
    let result = scan(dir.path(), None, None).unwrap();
    assert_eq!(
        result.root.bytes,
        on_disk(&[image.clone(), dir.path().join("held")])
    );
    assert!(result.root.bytes < length, "{}", result.root.bytes);
    // The file that holds data ranks above the empty image, however long that claims to be.
    assert_eq!(result.root.children[0].name, "held");
}

fn find<'a>(node: &'a SpaceNode, name: &str) -> &'a SpaceNode {
    node.children.iter().find(|c| c.name == name).unwrap()
}

#[test]
fn lens_counts_nested_files_without_following_symlinks() {
    let dir = temp();
    let outside = temp();
    fs::write(dir.path().join("a"), b"abc").unwrap();
    fs::write(outside.path().join("b"), b"secret").unwrap();
    std::os::unix::fs::symlink(outside.path(), dir.path().join("link")).unwrap();
    let result = scan(dir.path(), None, None).unwrap();
    assert_eq!(result.root.bytes, on_disk(&[dir.path().join("a")]));
    assert_eq!(result.files_scanned, 1);
    assert!(!result.incomplete && !result.cancelled);
    assert!(scan(&dir.path().join("link"), None, None).is_err());
    assert!(validate_path(&dir.path().join("link/b")).is_err());
}

#[test]
fn omitted_children_keep_totals_and_are_summarized() {
    let dir = temp();
    let big = dir.path().join("big");
    fs::create_dir(&big).unwrap();
    // More than twice the cap, so the streaming trim runs as well as the final one.
    let count = MAX_CHILDREN * 2 + 50;
    let files: Vec<PathBuf> = (0..count).map(|i| big.join(format!("f{i:03}"))).collect();
    // One file takes more blocks than the rest, wherever the walk meets it.
    let largest = &files[count / 2];
    for file in &files {
        let length = if file == largest { 100_000 } else { 1 };
        fs::write(file, vec![1u8; length]).unwrap();
    }
    let result = scan(dir.path(), None, None).unwrap();
    let node = find(&result.root, "big");
    assert_eq!(node.bytes, on_disk(&files));
    assert_eq!(node.children.len(), MAX_CHILDREN);
    assert_eq!(node.omitted_count, (count - MAX_CHILDREN) as u64);
    let retained: u64 = node.children.iter().map(|c| c.bytes).sum();
    assert_eq!(retained + node.omitted_bytes, node.bytes);
    assert_eq!(
        (node.children[0].path.as_str(), node.children[0].bytes),
        (
            largest.to_str().unwrap(),
            on_disk(std::slice::from_ref(largest))
        ),
        "largest entries are kept"
    );
    assert!(node.children[0].bytes > node.children[1].bytes);
    assert!(!result.incomplete && result.depth_limited_count == 0);
}

#[test]
fn root_children_beyond_the_cap_are_summarized() {
    let dir = temp();
    for i in 0..MAX_CHILDREN + 5 {
        fs::write(dir.path().join(format!("f{i}")), b"x").unwrap();
    }
    let result = scan(dir.path(), None, None).unwrap();
    let each = on_disk(&[dir.path().join("f0")]);
    assert_eq!(result.root.bytes, (MAX_CHILDREN + 5) as u64 * each);
    assert_eq!(result.root.children.len(), MAX_CHILDREN);
    assert_eq!(result.root.omitted_count, 5);
    assert_eq!(result.root.omitted_bytes, 5 * each);
}

#[test]
fn every_entry_of_the_root_is_kept_when_asked() {
    let dir = temp();
    for index in 0..MAX_CHILDREN + 20 {
        fs::write(dir.path().join(format!("f{index}")), vec![1; 8192]).unwrap();
    }
    fs::create_dir(dir.path().join("small")).unwrap();
    fs::write(dir.path().join("small/f"), b"x").unwrap();
    let capped = scan(dir.path(), None, None).unwrap();
    let every = scan_every_entry(dir.path(), None).unwrap();
    assert!(capped.root.children.iter().all(|node| node.name != "small"));
    assert_eq!(every.root.children.len(), MAX_CHILDREN + 21);
    assert_eq!(every.root.children.last().unwrap().name, "small");
    assert_eq!(every.root.omitted_count, 0);
    assert_eq!(every.root.bytes, capped.root.bytes);
}

#[test]
fn depth_limited_folder_reports_what_it_hides() {
    let dir = temp();
    let deep = dir.path().join("a/b/c");
    fs::create_dir_all(&deep).unwrap();
    fs::write(deep.join("file"), b"12345").unwrap();
    let result = scan(dir.path(), None, None).unwrap();
    let b = find(find(&result.root, "a"), "b");
    let file = on_disk(&[deep.join("file")]);
    assert_eq!(b.bytes, file);
    assert!(b.children.is_empty());
    assert_eq!((b.omitted_count, b.omitted_bytes), (1, file));
    assert!(!result.incomplete && result.depth_limited_count == 0);
    let drilled = scan(&dir.path().join("a/b"), None, None).unwrap();
    assert_eq!(find(&drilled.root, "c").bytes, file);
}

struct Restore(Vec<PathBuf>);
impl Drop for Restore {
    fn drop(&mut self) {
        for path in &self.0 {
            let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o755));
        }
    }
}

fn lock(path: &Path) {
    fs::create_dir(path).unwrap();
    fs::set_permissions(path, fs::Permissions::from_mode(0o000)).unwrap();
}

#[test]
fn unreadable_folder_is_a_lower_bound_not_zero() {
    let dir = temp();
    fs::write(dir.path().join("ok"), b"abc").unwrap();
    let locked = dir.path().join("locked");
    fs::create_dir(&locked).unwrap();
    fs::write(locked.join("hidden"), b"secret").unwrap();
    let _restore = Restore(vec![locked.clone()]);
    fs::set_permissions(&locked, fs::Permissions::from_mode(0o000)).unwrap();
    let result = scan(dir.path(), None, None).unwrap();
    let node = find(&result.root, "locked");
    assert!(node.unreadable && result.root.unreadable && result.incomplete);
    assert_eq!(result.skipped_count, 1);
    assert_eq!(result.skipped_paths, vec![locked.display().to_string()]);
    assert_eq!(result.root.bytes, on_disk(&[dir.path().join("ok")]));
}

#[test]
fn folders_deeper_than_the_walk_limit_are_marked_not_empty() {
    let dir = temp();
    let mut deep = dir.path().to_path_buf();
    for _ in 0..MAX_DEPTH + 3 {
        deep.push("d");
    }
    fs::create_dir_all(&deep).unwrap();
    fs::write(deep.join("file"), b"x").unwrap();
    let result = scan(dir.path(), None, None).unwrap();
    assert!(result.incomplete && result.root.depth_limited);
    assert_eq!(result.depth_limited_count, 1);
    assert_eq!(result.files_scanned, 0);
}

#[test]
fn depth_stop_has_its_own_reason_and_stays_a_lower_bound() {
    let dir = temp();
    fs::write(dir.path().join("ok"), b"abc").unwrap();
    let deep = dir.path().join("a/b/c");
    fs::create_dir_all(&deep).unwrap();
    fs::write(deep.join("file"), b"12345").unwrap();
    let result = scan_with(dir.path(), None, None, 2, WALK_THREADS).unwrap();
    let b = find(find(&result.root, "a"), "b");
    assert!(b.depth_limited && result.root.depth_limited);
    assert!(!b.unreadable && !result.root.unreadable);
    assert_eq!(result.depth_limited_count, 1);
    assert_eq!(
        result.skipped_count, 0,
        "not walked is not the same as skipped"
    );
    assert!(result.skipped_paths.is_empty());
    assert!(result.incomplete);
    assert_eq!(
        result.root.bytes,
        on_disk(&[dir.path().join("ok")]),
        "the hidden file is not counted"
    );
}

#[test]
fn hard_links_count_once_inside_one_branch() {
    let dir = temp();
    let sub = dir.path().join("sub");
    fs::create_dir(&sub).unwrap();
    fs::write(sub.join("orig"), vec![0u8; 5000]).unwrap();
    fs::hard_link(sub.join("orig"), sub.join("link")).unwrap();
    fs::write(sub.join("solo"), b"abc").unwrap();
    let result = scan(dir.path(), None, None).unwrap();
    assert_eq!(
        result.root.bytes,
        on_disk(&[sub.join("orig"), sub.join("solo")])
    );
    assert_eq!(result.files_scanned, 2);
}

#[test]
fn hard_links_count_once_across_parallel_branches() {
    let dir = temp();
    for branch in ["a", "b", "c"] {
        fs::create_dir(dir.path().join(branch)).unwrap();
    }
    fs::write(dir.path().join("a/orig"), vec![0u8; 5000]).unwrap();
    fs::hard_link(dir.path().join("a/orig"), dir.path().join("b/l1")).unwrap();
    fs::hard_link(dir.path().join("a/orig"), dir.path().join("c/l2")).unwrap();
    fs::hard_link(dir.path().join("a/orig"), dir.path().join("top")).unwrap();
    // Which branch gets the bytes is not deterministic, so only the root total is asserted.
    for _ in 0..20 {
        let result = scan(dir.path(), None, None).unwrap();
        assert_eq!(result.root.bytes, on_disk(&[dir.path().join("a/orig")]));
        assert_eq!(result.files_scanned, 1);
    }
}

#[test]
fn single_link_files_are_never_deduplicated() {
    let dir = temp();
    fs::write(dir.path().join("x"), b"same").unwrap();
    fs::write(dir.path().join("y"), b"same").unwrap();
    let each = on_disk(&[dir.path().join("x")]);
    assert!(each > 0);
    assert_eq!(scan(dir.path(), None, None).unwrap().root.bytes, 2 * each);
}

fn shared_for<'a>(
    root: &'a Path,
    root_dev: u64,
    counter: &'a AtomicU64,
    links: &'a Mutex<HashSet<(u64, u64)>>,
    families: &'a Mutex<HashSet<(u64, u64)>>,
) -> Shared<'a> {
    Shared {
        counter,
        cancel: None,
        links,
        families,
        sharing: sharing_of,
        root,
        root_dev,
        max_depth: MAX_DEPTH,
    }
}

#[test]
fn vanished_entries_are_ignored_but_other_errors_are_lower_bounds() {
    let dir = temp();
    let counter = AtomicU64::new(0);
    let (links, families) = (Mutex::new(HashSet::new()), Mutex::new(HashSet::new()));
    let mut walker = Walker::new(shared_for(dir.path(), 0, &counter, &links, &families));
    let gone = dir.path().join("gone");
    assert!(
        matches!(walker.walk(&gone, 0), Visit::Ignored),
        "real missing path"
    );
    let not_found = io::Error::from(io::ErrorKind::NotFound);
    assert!(matches!(
        walker.stat_failed(&gone, &not_found),
        Visit::Ignored
    ));
    assert_eq!((walker.skipped_count, walker.incomplete), (0, false));
    let denied = io::Error::from(io::ErrorKind::PermissionDenied);
    assert!(matches!(walker.stat_failed(&gone, &denied), Visit::Failed));
    assert_eq!((walker.skipped_count, walker.incomplete), (1, true));
}

#[test]
fn volume_rule_skips_the_data_volume_from_any_ancestor() {
    let (root, data) = (Path::new("/"), Path::new(DATA_VOLUME));
    assert!(
        is_other_volume(root, 7, data, 7),
        "same device, still skipped"
    );
    assert!(is_other_volume(root, 7, Path::new("/Volumes/Backup"), 8));
    assert!(!is_other_volume(root, 7, Path::new("/Users"), 7));
    assert!(
        !is_other_volume(data, 7, data, 7),
        "scanning the data volume itself"
    );
    for ancestor in ["/System", "/System/Volumes"] {
        assert!(
            is_other_volume(Path::new(ancestor), 7, data, 7),
            "drill-down into {ancestor}"
        );
    }
    let users = Path::new("/Users");
    assert!(!is_other_volume(users, 7, &users.join("me"), 7));
    assert!(is_other_volume(users, 7, &users.join("mnt"), 9));
}

#[test]
fn other_volume_directories_are_counted_not_entered_or_unreadable() {
    let dir = temp();
    fs::create_dir(dir.path().join("mnt")).unwrap();
    fs::write(dir.path().join("mnt/f"), b"abc").unwrap();
    let real_dev = device(&fs::symlink_metadata(dir.path()).unwrap());
    let counter = AtomicU64::new(0);
    let (links, families) = (Mutex::new(HashSet::new()), Mutex::new(HashSet::new()));
    // A different root device makes every directory look like a foreign mount.
    let mut walker = Walker::new(shared_for(
        dir.path(),
        real_dev ^ 1,
        &counter,
        &links,
        &families,
    ));
    assert!(matches!(
        walker.walk(&dir.path().join("mnt"), 0),
        Visit::Ignored
    ));
    assert_eq!(walker.other_volume_count, 1);
    assert_eq!((walker.skipped_count, walker.incomplete), (0, false));
    assert_eq!(counter.load(Ordering::Relaxed), 0);
    let result = scan(dir.path(), None, None).unwrap();
    assert_eq!(
        (result.other_volume_count, result.root.bytes),
        (0, on_disk(&[dir.path().join("mnt/f")]))
    );
}

#[test]
fn a_preset_flag_scans_nothing_and_flags_the_report() {
    let dir = temp();
    let sub = dir.path().join("sub");
    fs::create_dir(&sub).unwrap();
    for i in 0..20 {
        fs::write(sub.join(format!("f{i}")), b"x").unwrap();
    }
    let full = scan(dir.path(), None, None).unwrap();
    assert_eq!(full.files_scanned, 20);
    let flag = AtomicBool::new(true);
    let updates = Mutex::new(Vec::new());
    let progress = |update: crate::progress::Progress| {
        updates
            .lock()
            .unwrap()
            .push((update.completed, update.total));
    };
    let stopped = scan(dir.path(), Some(&flag), Some(&progress)).unwrap();
    assert!(stopped.cancelled);
    assert_eq!(stopped.files_scanned, 0);
    assert_eq!(
        *updates.lock().unwrap(),
        vec![(0, Some(0))],
        "a cancelled scan must not queue branches or announce completed work"
    );
}

#[test]
fn cancelling_while_scanning_stops_the_remaining_branches() {
    let dir = temp();
    for branch in 0..8 {
        let sub = dir.path().join(format!("b{branch}"));
        fs::create_dir(&sub).unwrap();
        for i in 0..5 {
            fs::write(sub.join(format!("f{i}")), b"x").unwrap();
        }
    }
    let flag = AtomicBool::new(false);
    let completed_updates = AtomicU64::new(0);
    // One thread makes the branch order sequential: the flag flips after the first branch ends.
    let cancel_after_first_branch = |progress: crate::progress::Progress| {
        if progress.completed >= 1 {
            completed_updates.fetch_add(1, Ordering::Relaxed);
            flag.store(true, Ordering::Release);
        }
    };
    let report = scan_with(
        dir.path(),
        Some(&flag),
        Some(&cancel_after_first_branch),
        MAX_DEPTH,
        1,
    )
    .unwrap();
    assert!(report.cancelled);
    assert_eq!(
        report.files_scanned, 5,
        "only the branch that was running finished"
    );
    assert_eq!(
        completed_updates.load(Ordering::Relaxed),
        1,
        "cancelled branches must not flood the progress listener"
    );
}

#[test]
fn cancelled_directory_iterator_is_not_drained() {
    let dir = temp();
    for i in 0..20 {
        fs::write(dir.path().join(format!("f{i}")), b"x").unwrap();
    }
    let meta = fs::symlink_metadata(dir.path()).unwrap();
    let counter = AtomicU64::new(0);
    let (links, families) = (Mutex::new(HashSet::new()), Mutex::new(HashSet::new()));
    let flag = AtomicBool::new(false);
    let mut walker = Walker::new(Shared {
        cancel: Some(&flag),
        ..shared_for(dir.path(), device(&meta), &counter, &links, &families)
    });
    let consumed = AtomicU64::new(0);
    let entries = fs::read_dir(dir.path()).unwrap().inspect(|_| {
        consumed.fetch_add(1, Ordering::Relaxed);
        flag.store(true, Ordering::Release);
    });
    let mut node = new_node(dir.path(), &meta);
    walker.walk_entries(&mut node, dir.path(), entries, 0);
    assert_eq!(counter.load(Ordering::Relaxed), 0);
    assert_eq!(
        consumed.load(Ordering::Relaxed),
        1,
        "cancellation during enumeration must leave the remaining entries unread"
    );
}

#[test]
fn skipped_paths_are_capped_but_counted_in_full_across_branches() {
    let dir = temp();
    let many = dir.path().join("many");
    fs::create_dir(&many).unwrap();
    let mut locked = Vec::new();
    // One branch alone exceeds the cap, and the top-level ones push the merged total past it.
    for i in 0..MAX_SKIPPED + 5 {
        let path = many.join(format!("l{i}"));
        lock(&path);
        locked.push(path);
    }
    for i in 0..10 {
        let path = dir.path().join(format!("t{i}"));
        lock(&path);
        locked.push(path);
    }
    let _restore = Restore(locked);
    let report = scan(dir.path(), None, None).unwrap();
    assert_eq!(report.skipped_paths.len(), MAX_SKIPPED);
    assert_eq!(report.skipped_count, (MAX_SKIPPED + 5 + 10) as u64);
    assert!(report.incomplete);
}

/// Every field of a report that must not depend on the pool, with paths in a stable order.
fn comparable(report: &SpaceReport) -> (String, Vec<String>) {
    let mut skipped = report.skipped_paths.clone();
    skipped.sort();
    let mut shape = report.clone();
    shape.skipped_paths.clear();
    // Every node's age is read against the clock when the scan reaches it, so two scans of one tree can differ by a second
    // on any node, not only the root.
    fn ageless(node: &mut SpaceNode) {
        node.age_seconds = 0;
        node.children.iter_mut().for_each(ageless);
    }
    ageless(&mut shape.root);
    (serde_json::to_string(&shape).unwrap(), skipped)
}

#[test]
fn pool_width_does_not_change_the_report() {
    let dir = temp();
    let mut locked = Vec::new();
    for branch in 0..6 {
        let sub = dir.path().join(format!("b{branch}"));
        fs::create_dir(&sub).unwrap();
        for i in 0..4 {
            fs::write(sub.join(format!("f{i}")), vec![0u8; branch * 10 + i + 1]).unwrap();
            let inner = sub.join(format!("d{i}/e/f"));
            fs::create_dir_all(&inner).unwrap();
            fs::write(inner.join("leaf"), vec![0u8; 100 * (i + 1)]).unwrap();
        }
        let path = sub.join("locked");
        lock(&path);
        locked.push(path);
    }
    // Both links sit in one directory, so which of them is counted does not depend on timing.
    fs::write(dir.path().join("b0/orig"), vec![0u8; 5000]).unwrap();
    fs::hard_link(dir.path().join("b0/orig"), dir.path().join("b0/link")).unwrap();
    let _restore = Restore(locked);
    // A depth limit of 3 stops each `bN/dI/e/f` from being entered.
    for max_depth in [MAX_DEPTH, 3] {
        let single = scan_with(dir.path(), None, None, max_depth, 1).unwrap();
        assert_eq!(single.skipped_count, 6);
        assert_eq!(single.depth_limited_count > 0, max_depth < MAX_DEPTH);
        for threads in [2, WALK_THREADS, 12] {
            let wide = scan_with(dir.path(), None, None, max_depth, threads).unwrap();
            assert_eq!(comparable(&wide), comparable(&single), "{threads} threads");
        }
    }
}

/// How the files the clone tests make share their blocks, told by name as an APFS volume would.
fn sharing_by_name(path: &Path) -> Sharing {
    match path.file_name().unwrap().to_str().unwrap() {
        name if name.starts_with("clone") => Sharing::Clone { id: 7, members: 9 },
        name if name.starts_with("other") => Sharing::Clone { id: 8, members: 2 },
        name if name.starts_with("edited") => Sharing::Partial { private: 4096 },
        name if name.starts_with("alone") => Sharing::Unshared,
        _ => Sharing::Unknown,
    }
}

#[test]
fn a_clone_family_counts_once_across_parallel_branches() {
    let dir = temp();
    // `x/y` is deep enough for the walk that keeps no nodes.
    for branch in ["a", "b", "c/x/y"] {
        fs::create_dir_all(dir.path().join(branch)).unwrap();
        fs::write(dir.path().join(branch).join("clone"), vec![1u8; 100_000]).unwrap();
    }
    fs::write(dir.path().join("a/other"), vec![1u8; 50_000]).unwrap();
    fs::write(dir.path().join("b/alone"), vec![1u8; 20_000]).unwrap();
    fs::write(dir.path().join("b/unknown"), vec![1u8; 20_000]).unwrap();
    let counted =
        on_disk(&["a/clone", "a/other", "b/alone", "b/unknown"].map(|f| dir.path().join(f)));
    // Which branch gets the family's bytes is not deterministic, so only the root total is asserted.
    for _ in 0..20 {
        let result = scan_sharing(
            dir.path(),
            None,
            None,
            MAX_DEPTH,
            WALK_THREADS,
            sharing_by_name,
        )
        .unwrap();
        assert_eq!(result.root.bytes, counted);
        assert_eq!(result.files_scanned, 6, "a clone is a file of its own");
        assert!(!result.incomplete);
    }
}

#[test]
fn a_counted_clone_stays_listed_at_zero() {
    let dir = temp();
    for name in ["clone1", "clone2"] {
        fs::write(dir.path().join(name), vec![1u8; 100_000]).unwrap();
    }
    let result = scan_sharing(dir.path(), None, None, MAX_DEPTH, 1, sharing_by_name).unwrap();
    let sizes: Vec<u64> = result.root.children.iter().map(|c| c.bytes).collect();
    assert_eq!(sizes, [on_disk(&[dir.path().join("clone1")]), 0]);
}

#[test]
fn a_partly_shared_file_counts_what_is_its_own() {
    let dir = temp();
    let deep = dir.path().join("a/b/c");
    fs::create_dir_all(&deep).unwrap();
    for folder in [dir.path(), &deep] {
        fs::write(folder.join("edited"), vec![1u8; 100_000]).unwrap();
    }
    let result = scan_sharing(dir.path(), None, None, MAX_DEPTH, 1, sharing_by_name).unwrap();
    assert_eq!(result.root.bytes, 2 * 4096);
}

#[test]
fn a_hard_linked_clone_counts_once_with_its_family() {
    let dir = temp();
    fs::write(dir.path().join("clone1"), vec![1u8; 100_000]).unwrap();
    fs::hard_link(dir.path().join("clone1"), dir.path().join("clone-link")).unwrap();
    fs::write(dir.path().join("clone2"), vec![1u8; 100_000]).unwrap();
    let result = scan_sharing(dir.path(), None, None, MAX_DEPTH, 1, sharing_by_name).unwrap();
    assert_eq!(result.root.bytes, on_disk(&[dir.path().join("clone1")]));
}

/// The bug as it was seen: Chrome keeps clones of its own app under `/private/var/folders`, and opening that folder counted each.
#[cfg(target_os = "macos")]
#[test]
fn real_apfs_clones_count_once() {
    use std::{ffi::CString, os::unix::ffi::OsStrExt};
    let dir = temp();
    let original = dir.path().join("original");
    fs::write(&original, vec![7u8; 1_000_000]).unwrap();
    let c = |path: &Path| CString::new(path.as_os_str().as_bytes()).unwrap();
    for name in ["copy1", "copy2"] {
        // SAFETY: both paths are NUL-terminated.
        if unsafe { libc::clonefile(c(&original).as_ptr(), c(&dir.path().join(name)).as_ptr(), 0) }
            != 0
        {
            return; // Not APFS: files share nothing there.
        }
    }
    let result = scan(dir.path(), None, None).unwrap();
    assert_eq!(result.root.bytes, on_disk(&[original]));
    assert_eq!(result.files_scanned, 3);
}
