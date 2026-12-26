use crate::engine_error;
use crate::error::Result;
use std::collections::{HashMap, HashSet};
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::process::Command;

use super::CleanProvider;
use crate::clean::freed_size::FreedBytes;
use crate::clean::fs_safe::{finish_freed, walk_files};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};

const ID: &str = "trash";
const LABEL: &str = "User Trash";
/// How many of the Trash's largest top-level items the candidate names; the
/// rest are one `TrashRest`. Far more than a dialog shows: a clean's own large
/// items must not hide the older ones, which the confirmation names apart.
const LISTED: usize = 1000;
/// Finder's folder settings, never something the user put in the Trash.
const FINDER_FILES: [&str; 2] = [".DS_Store", ".localized"];

pub struct TrashProvider;

impl CleanProvider for TrashProvider {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Items already in the Trash; emptying it is permanent".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Destructive
    }
    fn desktop_empties_trash(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let h = match std::env::var_os("HOME").map(PathBuf::from) {
            Some(h) => h,
            None => return Ok(Vec::new()),
        };
        let root = h.join(".Trash");
        if !root.exists() {
            return Ok(Vec::new());
        }
        // The desktop empties only when discovery listed this Trash, but Finder
        // empties every volume's Trash and whatever arrived since the listing.
        ctx.add_root(&root);
        Ok(vec![trash_item(root, ctx)])
    }

    /// Trash provider rejects every action except `EmptyTrash`. The
    /// orchestrator (`execute.rs`) is responsible for producing this
    /// mapping; tests here pin the rejection behaviour.
    fn execute(&self, _items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        match action {
            ExecAction::EmptyTrash => empty_trash(),
            ExecAction::Trash => Err(engine_error!(
                "trash provider rejects ExecAction::Trash — empty Trash via Hard delete only"
            )),
            ExecAction::HardDelete => Err(engine_error!(
                "trash provider rejects ExecAction::HardDelete — execute.rs must map UI HardDelete → ExecAction::EmptyTrash for trash"
            )),
        }
    }
}

/// What a home's Trash holds now, read without scanning anything else.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TrashReading {
    /// `items` counts the top-level entries, Finder's own files left out.
    Holds {
        bytes: u64,
        items: u64,
        /// Emptying may free less: some blocks could not be shown as unshared.
        upper_bound: bool,
        /// Something inside could not be read, so `bytes` may miss some.
        incomplete: bool,
    },
    /// macOS refused the folder: the app has no Full Disk Access.
    NeedsAccess,
    /// Any other failure, or a `.Trash` that is not a folder.
    Unreadable,
}

/// Measures `home`'s Trash as the cleanup scan would. Read-only.
pub fn read_trash(home: &Path) -> TrashReading {
    let root = home.join(".Trash");
    match std::fs::symlink_metadata(&root) {
        Ok(meta) if meta.is_dir() => {}
        Ok(_) => return TrashReading::Unreadable,
        // Finder makes the folder on the first move to the Trash.
        Err(e) if e.kind() == ErrorKind::NotFound => {
            return TrashReading::Holds {
                bytes: 0,
                items: 0,
                upper_bound: false,
                incomplete: false,
            }
        }
        Err(e) => return refused(&e),
    }
    let listing = match std::fs::read_dir(&root) {
        Ok(listing) => listing,
        Err(e) => return refused(&e),
    };
    let mut items = 0;
    let mut unlisted = false;
    for entry in listing {
        match entry {
            Ok(entry) if is_finder_file(&entry.file_name().to_string_lossy()) => {}
            Ok(_) => items += 1,
            Err(_) => unlisted = true,
        }
    }
    let ctx = ScanContext::unchecked();
    let bytes = if items == 0 {
        0
    } else {
        size_by_entry(&root, &ctx).0
    };
    let findings = ctx.take_findings();
    TrashReading::Holds {
        bytes,
        items,
        upper_bound: !findings.size_upper_bound.is_empty(),
        incomplete: unlisted || !findings.unreadable.is_empty(),
    }
}

fn refused(error: &std::io::Error) -> TrashReading {
    if error.kind() == ErrorKind::PermissionDenied {
        TrashReading::NeedsAccess
    } else {
        TrashReading::Unreadable
    }
}

fn is_finder_file(name: &str) -> bool {
    FINDER_FILES.contains(&name)
}

/// What the Trash already held at a moment, by the date each item arrived.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrashOlder {
    /// Top-level items that arrived before it.
    pub items: u64,
    /// What deleting them alone frees, clones and hard links counted once.
    pub bytes: u64,
    /// An item has no date, something could not be read, or blocks are shared
    /// with a file that is not one of these: there may be more.
    pub incomplete: bool,
}

/// What `home`'s Trash holds that arrived before `before` (Unix seconds), or
/// `None` when the Trash cannot be read. Read-only.
pub fn older_in_trash(home: &Path, before: i64) -> Option<TrashOlder> {
    older_in(&home.join(".Trash"), before, added_at)
}

fn older_in(root: &Path, before: i64, added: impl Fn(&Path) -> Option<i64>) -> Option<TrashOlder> {
    match std::fs::symlink_metadata(root) {
        Ok(meta) if meta.is_dir() => {}
        // Finder makes the folder on the first move to the Trash.
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
            return Some(TrashOlder {
                items: 0,
                bytes: 0,
                incomplete: false,
            });
        }
        // A `.Trash` that is a link is not the user's Trash.
        _ => return None,
    }
    let listing = std::fs::read_dir(root).ok()?;
    let mut older = TrashOlder {
        items: 0,
        bytes: 0,
        incomplete: false,
    };
    let mut paths = HashSet::new();
    for entry in listing {
        let Ok(entry) = entry else {
            older.incomplete = true;
            continue;
        };
        if is_finder_file(&entry.file_name().to_string_lossy()) {
            continue;
        }
        let path = entry.path();
        match added(&path) {
            Some(at) if at < before => {
                paths.insert(path);
            }
            Some(_) => {}
            None => older.incomplete = true,
        }
    }
    let ctx = ScanContext::unchecked();
    let mut freed = FreedBytes::default();
    for path in &paths {
        walk_files(path, &ctx, &mut |file, meta| freed.add_file(file, meta));
    }
    let (bytes, _, shared) = freed.finish_shared();
    older.items = paths.len() as u64;
    older.bytes = bytes;
    older.incomplete |= !shared.is_empty() || !ctx.take_findings().unreadable.is_empty();
    Some(older)
}

/// The one Trash candidate: its freed size, and as evidence what it holds,
/// so the user can see what emptying deletes. One walk measures both.
fn trash_item(root: PathBuf, ctx: &ScanContext<'_>) -> CleanItem {
    let (size, sizes) = size_by_entry(&root, ctx);
    CleanItem {
        category_id: ID.to_string(),
        category_label: LABEL.to_string(),
        evidence: contents(&root, &sizes, LISTED),
        path: root,
        size,
        risk: RiskLevel::Destructive,
    }
}

/// The freed bytes of `root` (the cleanup rule) and the allocated bytes of
/// each top-level entry, from the same walk. An entry with no regular file
/// under it is absent.
fn size_by_entry(root: &Path, ctx: &ScanContext<'_>) -> (u64, HashMap<PathBuf, u64>) {
    let mut entries: HashMap<PathBuf, u64> = HashMap::new();
    let mut freed = FreedBytes::default();
    walk_files(root, ctx, &mut |path, meta| {
        freed.add_file(path, meta);
        let first = path
            .strip_prefix(root)
            .ok()
            .and_then(|rest| rest.components().next());
        if let Some(first) = first {
            let bytes = entries.entry(root.join(first)).or_default();
            *bytes = bytes.saturating_add(crate::space_lens::allocated(meta));
        }
    });
    (finish_freed(root, ctx, freed), entries)
}

/// The `listed` largest top-level entries, largest first (then by name),
/// and one `TrashRest` for the others. Finder's own files are left out.
fn contents(root: &Path, sizes: &HashMap<PathBuf, u64>, listed: usize) -> Vec<Evidence> {
    let Ok(listing) = std::fs::read_dir(root) else {
        return Vec::new();
    };
    let mut entries: Vec<(String, u64, PathBuf)> = listing
        .filter_map(|entry| entry.ok().map(|e| e.path()))
        .filter_map(|path| {
            let name = path.file_name()?.to_string_lossy().into_owned();
            (!is_finder_file(&name)).then(|| (name, sizes.get(&path).copied().unwrap_or(0), path))
        })
        .collect();
    entries.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    let rest = entries.split_off(entries.len().min(listed));
    let mut evidence: Vec<Evidence> = entries
        .into_iter()
        .map(|(name, bytes, path)| Evidence::TrashEntry {
            name,
            bytes,
            added_at: added_at(&path),
        })
        .collect();
    if !rest.is_empty() {
        evidence.push(Evidence::TrashRest {
            count: rest.len() as u64,
            bytes: rest.iter().map(|e| e.1).fold(0, u64::saturating_add),
        });
    }
    evidence
}

/// When the item arrived in its folder (APFS's date added), in Unix
/// seconds; `None` when the volume does not record it. Spotlight's
/// `kMDItemDateAdded` is null inside the Trash, so the attribute is read
/// directly.
#[cfg(target_os = "macos")]
fn added_at(path: &Path) -> Option<i64> {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;

    #[repr(C, align(8))]
    struct Reply([u8; 48]);
    // A `u32` length, the returned `attribute_set_t` (five `u32`, common
    // first), then the date as a `timespec`.
    const RETURNED_COMMON: usize = 4;
    const VALUE: usize = 24;

    let path = CString::new(path.as_os_str().as_bytes()).ok()?;
    let mut request = libc::attrlist {
        bitmapcount: libc::ATTR_BIT_MAP_COUNT,
        reserved: 0,
        commonattr: libc::ATTR_CMN_RETURNED_ATTRS | libc::ATTR_CMN_ADDEDTIME,
        volattr: 0,
        dirattr: 0,
        fileattr: 0,
        forkattr: 0,
    };
    let mut reply = Reply([0; 48]);
    // SAFETY: `path` is NUL-terminated and both buffers outlive the call,
    // which writes at most `reply.0.len()` bytes. `FSOPT_NOFOLLOW` reads a
    // final symlink itself, never its target.
    let rc = unsafe {
        libc::getattrlist(
            path.as_ptr(),
            (&mut request as *mut libc::attrlist).cast(),
            reply.0.as_mut_ptr().cast(),
            reply.0.len(),
            libc::FSOPT_NOFOLLOW,
        )
    };
    if rc != 0 {
        return None;
    }
    let returned = u32::from_ne_bytes(
        reply.0[RETURNED_COMMON..RETURNED_COMMON + 4]
            .try_into()
            .ok()?,
    );
    if returned & libc::ATTR_CMN_ADDEDTIME == 0 {
        return None;
    }
    let seconds = i64::from_ne_bytes(reply.0[VALUE..VALUE + 8].try_into().ok()?);
    (seconds > 0).then_some(seconds)
}

#[cfg(not(target_os = "macos"))]
fn added_at(_: &Path) -> Option<i64> {
    None
}

fn empty_trash() -> Result<ExecReport> {
    let script = "tell application \"Finder\" to empty trash";
    let output = Command::new("osascript")
        .arg("-e")
        .arg(script)
        .output()
        .map_err(|e| engine_error!("failed to spawn osascript: {}", e))?;
    let mut report = ExecReport::default();
    if output.status.success() {
        if let Some(home) = std::env::var_os("HOME").map(PathBuf::from) {
            report.removed_paths.push(home.join(".Trash"));
        }
        Ok(report)
    } else {
        let err = String::from_utf8_lossy(&output.stderr).trim().to_string();
        Err(engine_error!("Finder empty trash failed: {}", err))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_trash_action() {
        let p = TrashProvider;
        let err = p.execute(&[], ExecAction::Trash).unwrap_err();
        assert!(err.to_string().contains("rejects ExecAction::Trash"));
    }

    #[test]
    fn rejects_hard_delete() {
        let p = TrashProvider;
        let err = p.execute(&[], ExecAction::HardDelete).unwrap_err();
        assert!(err.to_string().contains("rejects ExecAction::HardDelete"));
    }

    fn write(path: &Path, bytes: usize) {
        std::fs::write(path, vec![0xA5; bytes]).unwrap();
    }

    fn listed(item: &CleanItem) -> Vec<(&str, u64)> {
        item.evidence
            .iter()
            .filter_map(|e| match e {
                Evidence::TrashEntry { name, bytes, .. } => Some((name.as_str(), *bytes)),
                _ => None,
            })
            .collect()
    }

    #[test]
    fn names_the_largest_items_and_sums_the_rest() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().join(".Trash");
        std::fs::create_dir(&root).unwrap();
        for (i, kb) in [64, 512, 8, 256, 128, 32, 16].iter().enumerate() {
            write(&root.join(format!("file-{i}")), kb * 1024);
        }
        std::fs::create_dir(root.join("folder")).unwrap();
        write(&root.join("folder").join("inside"), 1024 * 1024);
        write(&root.join(".DS_Store"), 6 * 1024);

        let ctx = ScanContext::unchecked();
        let mut item = trash_item(root.clone(), &ctx);
        assert_eq!(listed(&item).len(), 8, "a short Trash is named in full");
        item.evidence = contents(&root, &size_by_entry(&root, &ctx).1, 5);
        let names: Vec<&str> = listed(&item).iter().map(|(n, _)| *n).collect();
        assert_eq!(names, ["folder", "file-1", "file-3", "file-4", "file-0"]);
        let bytes: Vec<u64> = listed(&item).iter().map(|(_, b)| *b).collect();
        assert!(
            bytes.windows(2).all(|w| w[0] >= w[1]),
            "largest first: {bytes:?}"
        );
        let rest = item.evidence.iter().find_map(|e| match e {
            Evidence::TrashRest { count, bytes } => Some((*count, *bytes)),
            _ => None,
        });
        let small: u64 = ["file-5", "file-6", "file-2"]
            .iter()
            .map(|n| {
                crate::space_lens::allocated(&std::fs::symlink_metadata(root.join(n)).unwrap())
            })
            .sum();
        assert_eq!(rest, Some((3, small)));
        // The figure stays the whole folder's, Finder's own file included.
        assert_eq!(
            item.size,
            crate::clean::fs_safe::dir_size_checked(&root, &ScanContext::unchecked())
        );
    }

    #[test]
    fn a_short_trash_has_no_rest() {
        let dir = tempfile::tempdir().unwrap();
        write(&dir.path().join("only"), 4096);
        let item = trash_item(dir.path().to_path_buf(), &ScanContext::unchecked());
        assert_eq!(listed(&item).len(), 1);
        assert!(!item
            .evidence
            .iter()
            .any(|e| matches!(e, Evidence::TrashRest { .. })));
    }

    fn holds(home: &Path) -> (u64, u64, bool) {
        match read_trash(home) {
            TrashReading::Holds {
                bytes,
                items,
                incomplete,
                ..
            } => (bytes, items, incomplete),
            other => panic!("expected contents, got {other:?}"),
        }
    }

    #[test]
    fn reads_what_the_trash_holds() {
        let home = tempfile::tempdir().unwrap();
        assert_eq!(holds(home.path()), (0, 0, false), "no Trash folder yet");
        let root = home.path().join(".Trash");
        std::fs::create_dir(&root).unwrap();
        write(&root.join(".DS_Store"), 6 * 1024);
        assert_eq!(holds(home.path()), (0, 0, false), "Finder's file alone");
        write(&root.join("a.dmg"), 64 * 1024);
        std::fs::create_dir(root.join("folder")).unwrap();
        write(&root.join("folder").join("inside"), 128 * 1024);
        let (bytes, items, incomplete) = holds(home.path());
        assert_eq!((items, incomplete), (2, false));
        // The figure is the cleanup scan's own, so the tile and the
        // confirmation agree.
        assert_eq!(bytes, trash_item(root, &ScanContext::unchecked()).size);
    }

    #[test]
    fn a_trash_it_cannot_read_is_never_empty() {
        use std::os::unix::fs::PermissionsExt;

        let home = tempfile::tempdir().unwrap();
        let root = home.path().join(".Trash");
        std::fs::create_dir(&root).unwrap();
        write(&root.join("kept"), 4096);
        std::fs::set_permissions(&root, std::fs::Permissions::from_mode(0o000)).unwrap();
        // Root reads any folder, so only an ordinary account sees the refusal.
        let refuses = std::fs::read_dir(&root).is_err();
        let reading = read_trash(home.path());
        std::fs::set_permissions(&root, std::fs::Permissions::from_mode(0o700)).unwrap();
        if refuses {
            assert_eq!(reading, TrashReading::NeedsAccess);
        }

        let linked = tempfile::tempdir().unwrap();
        std::os::unix::fs::symlink(&root, linked.path().join(".Trash")).unwrap();
        assert_eq!(read_trash(linked.path()), TrashReading::Unreadable);
    }

    #[test]
    fn older_items_are_told_from_what_a_clean_moved() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().join(".Trash");
        let none = older_in(&root, 100, |_| Some(1)).map(|o| (o.items, o.bytes, o.incomplete));
        assert_eq!(none, Some((0, 0, false)), "no Trash folder");
        std::fs::create_dir(&root).unwrap();
        write(&root.join("old.mov"), 256 * 1024);
        std::fs::create_dir(root.join("old-folder")).unwrap();
        write(&root.join("old-folder").join("inside"), 64 * 1024);
        write(&root.join("same-second"), 32 * 1024);
        write(&root.join("new"), 512 * 1024);
        write(&root.join(".DS_Store"), 6 * 1024);
        let date = |path: &Path| match path.file_name().unwrap().to_str().unwrap() {
            "new" => Some(101),
            "same-second" => Some(100),
            _ => Some(99),
        };
        let bytes: u64 = ["old.mov", "old-folder/inside"]
            .iter()
            .map(|n| {
                crate::space_lens::allocated(&std::fs::symlink_metadata(root.join(n)).unwrap())
            })
            .sum();
        assert_eq!(
            older_in(&root, 100, date),
            Some(TrashOlder {
                items: 2,
                bytes,
                incomplete: false
            })
        );
        std::fs::hard_link(root.join("old.mov"), root.join("old-link.mov")).unwrap();
        let linked = older_in(&root, 100, date).unwrap();
        assert_eq!((linked.items, linked.bytes), (3, bytes), "links free once");
        std::fs::remove_file(root.join("old-link.mov")).unwrap();
        let undated = older_in(&root, 100, |p: &Path| date(p).filter(|at| *at != 101)).unwrap();
        assert_eq!((undated.items, undated.incomplete), (2, true));

        let linked = dir.path().join("linked");
        std::os::unix::fs::symlink(&root, &linked).unwrap();
        assert_eq!(older_in(&linked, 100, date), None);
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn reads_when_an_item_was_added_to_its_folder() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("moved-in");
        write(&file, 4096);
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs() as i64;
        let added = added_at(&file).expect("APFS records the date added");
        assert!((now - added).abs() < 120, "added {added}, now {now}");
        assert_eq!(added_at(&dir.path().join("missing")), None);
    }
}
