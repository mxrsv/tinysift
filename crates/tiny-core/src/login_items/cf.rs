//! The few CoreFoundation and Launch Services calls Login Items needs,
//! declared by hand: property list parsing (so a launchd plist is read from
//! bytes this module opened itself, never through a symlink) and the
//! deprecated `LSSharedFileList` for Open at Login apps. No new crate:
//! both frameworks ship with macOS.

use std::collections::BTreeMap;
use std::ffi::c_void;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};

use super::launch_plist::Value;

type CFTypeRef = *const c_void;
type CFIndex = isize;
type Boolean = u8;

const UTF8: u32 = 0x0800_0100;
const NUMBER_SINT64: CFIndex = 4;
const NUMBER_FLOAT64: CFIndex = 6;
/// `kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes`.
const RESOLVE_QUIETLY: u32 = 1 | 2;

#[link(name = "CoreFoundation", kind = "framework")]
extern "C" {
    fn CFRelease(cf: CFTypeRef);
    fn CFGetTypeID(cf: CFTypeRef) -> usize;
    fn CFStringGetTypeID() -> usize;
    fn CFArrayGetTypeID() -> usize;
    fn CFDictionaryGetTypeID() -> usize;
    fn CFBooleanGetTypeID() -> usize;
    fn CFNumberGetTypeID() -> usize;
    fn CFDataCreate(alloc: CFTypeRef, bytes: *const u8, len: CFIndex) -> CFTypeRef;
    fn CFPropertyListCreateWithData(
        alloc: CFTypeRef,
        data: CFTypeRef,
        options: usize,
        format: *mut CFIndex,
        error: *mut CFTypeRef,
    ) -> CFTypeRef;
    fn CFStringGetLength(s: CFTypeRef) -> CFIndex;
    fn CFStringGetMaximumSizeForEncoding(len: CFIndex, encoding: u32) -> CFIndex;
    fn CFStringGetCString(s: CFTypeRef, buf: *mut u8, size: CFIndex, encoding: u32) -> Boolean;
    fn CFArrayGetCount(a: CFTypeRef) -> CFIndex;
    fn CFArrayGetValueAtIndex(a: CFTypeRef, i: CFIndex) -> CFTypeRef;
    fn CFDictionaryGetCount(d: CFTypeRef) -> CFIndex;
    fn CFDictionaryGetKeysAndValues(d: CFTypeRef, keys: *mut CFTypeRef, values: *mut CFTypeRef);
    fn CFBooleanGetValue(b: CFTypeRef) -> Boolean;
    fn CFNumberIsFloatType(n: CFTypeRef) -> Boolean;
    fn CFNumberGetValue(n: CFTypeRef, kind: CFIndex, out: *mut c_void) -> Boolean;
    fn CFURLGetFileSystemRepresentation(
        url: CFTypeRef,
        resolve: Boolean,
        buf: *mut u8,
        len: CFIndex,
    ) -> Boolean;
    fn CFURLCreateFromFileSystemRepresentation(
        alloc: CFTypeRef,
        buf: *const u8,
        len: CFIndex,
        is_dir: Boolean,
    ) -> CFTypeRef;
}

#[link(name = "CoreServices", kind = "framework")]
extern "C" {
    static kLSSharedFileListSessionLoginItems: CFTypeRef;
    static kLSSharedFileListItemBeforeFirst: CFTypeRef;
    fn LSSharedFileListCreate(alloc: CFTypeRef, kind: CFTypeRef, options: CFTypeRef) -> CFTypeRef;
    fn LSSharedFileListCopySnapshot(list: CFTypeRef, seed: *mut u32) -> CFTypeRef;
    fn LSSharedFileListItemCopyResolvedURL(
        item: CFTypeRef,
        flags: u32,
        error: *mut CFTypeRef,
    ) -> CFTypeRef;
    fn LSSharedFileListItemCopyDisplayName(item: CFTypeRef) -> CFTypeRef;
    fn LSSharedFileListItemRemove(list: CFTypeRef, item: CFTypeRef) -> i32;
    fn LSSharedFileListInsertItemURL(
        list: CFTypeRef,
        after: CFTypeRef,
        name: CFTypeRef,
        icon: CFTypeRef,
        url: CFTypeRef,
        set: CFTypeRef,
        clear: CFTypeRef,
    ) -> CFTypeRef;
}

/// An owned CoreFoundation reference, released on drop.
struct Owned(CFTypeRef);

impl Owned {
    /// `None` for a null "Create" or "Copy" result.
    fn new(raw: CFTypeRef) -> Option<Self> {
        (!raw.is_null()).then(|| Self(raw))
    }
}

impl Drop for Owned {
    fn drop(&mut self) {
        // SAFETY: `self.0` came from a Create/Copy call and is released once.
        unsafe { CFRelease(self.0) }
    }
}

/// Parses a property list (XML, binary or OpenStep) into a [`Value`].
pub(super) fn parse_plist(bytes: &[u8]) -> Result<Value, String> {
    let len = CFIndex::try_from(bytes.len()).map_err(|_| "the file is too large".to_string())?;
    // SAFETY: `bytes` is valid for `len` bytes; CFDataCreate copies them.
    let data = Owned::new(unsafe { CFDataCreate(std::ptr::null(), bytes.as_ptr(), len) })
        .ok_or("could not copy the file")?;
    // SAFETY: `data` is a live CFData; options 0 is immutable; no error object is asked for.
    let list = unsafe {
        CFPropertyListCreateWithData(
            std::ptr::null(),
            data.0,
            0,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
        )
    };
    let list = Owned::new(list).ok_or("not a property list")?;
    Ok(convert(list.0, 0))
}

/// Deep enough for any launchd plist; deeper levels read as `Other`.
const MAX_DEPTH: usize = 16;

fn convert(value: CFTypeRef, depth: usize) -> Value {
    if value.is_null() || depth > MAX_DEPTH {
        return Value::Other;
    }
    // SAFETY (whole function): `value` is a live CF object owned by the
    // caller's property list; each accessor matches the checked type id.
    unsafe {
        let kind = CFGetTypeID(value);
        if kind == CFStringGetTypeID() {
            cf_string(value).map_or(Value::Other, Value::String)
        } else if kind == CFBooleanGetTypeID() {
            Value::Bool(CFBooleanGetValue(value) != 0)
        } else if kind == CFNumberGetTypeID() {
            if CFNumberIsFloatType(value) != 0 {
                let mut out = 0f64;
                CFNumberGetValue(value, NUMBER_FLOAT64, (&mut out as *mut f64).cast());
                Value::Real(out)
            } else {
                let mut out = 0i64;
                CFNumberGetValue(value, NUMBER_SINT64, (&mut out as *mut i64).cast());
                Value::Integer(out)
            }
        } else if kind == CFArrayGetTypeID() {
            let count = CFArrayGetCount(value).max(0);
            Value::Array(
                (0..count)
                    .map(|i| convert(CFArrayGetValueAtIndex(value, i), depth + 1))
                    .collect(),
            )
        } else if kind == CFDictionaryGetTypeID() {
            let count = CFDictionaryGetCount(value).max(0) as usize;
            let mut keys = vec![std::ptr::null(); count];
            let mut values = vec![std::ptr::null(); count];
            CFDictionaryGetKeysAndValues(value, keys.as_mut_ptr(), values.as_mut_ptr());
            let mut map = BTreeMap::new();
            for (key, value) in keys.into_iter().zip(values) {
                if !key.is_null() && CFGetTypeID(key) == CFStringGetTypeID() {
                    if let Some(key) = cf_string(key) {
                        map.insert(key, convert(value, depth + 1));
                    }
                }
            }
            Value::Dict(map)
        } else {
            Value::Other
        }
    }
}

/// # Safety
/// `s` must be a live CFString.
unsafe fn cf_string(s: CFTypeRef) -> Option<String> {
    let max = CFStringGetMaximumSizeForEncoding(CFStringGetLength(s), UTF8) + 1;
    let mut buf = vec![0u8; usize::try_from(max).ok()?];
    if CFStringGetCString(s, buf.as_mut_ptr(), max, UTF8) == 0 {
        return None;
    }
    let end = buf.iter().position(|b| *b == 0).unwrap_or(buf.len());
    buf.truncate(end);
    String::from_utf8(buf).ok()
}

/// # Safety
/// `url` must be a live CFURL.
unsafe fn url_path(url: CFTypeRef) -> Option<PathBuf> {
    let mut buf = vec![0u8; 4096];
    if CFURLGetFileSystemRepresentation(url, 1, buf.as_mut_ptr(), buf.len() as CFIndex) == 0 {
        return None;
    }
    let end = buf.iter().position(|b| *b == 0)?;
    buf.truncate(end);
    Some(PathBuf::from(std::ffi::OsStr::from_bytes(&buf)))
}

/// One entry of the session login items list.
pub(super) struct ListEntry {
    pub path: Option<PathBuf>,
    pub name: Option<String>,
}

/// The session login items list (`kLSSharedFileListSessionLoginItems`).
pub(super) struct SessionLoginItems {
    list: Owned,
}

impl SessionLoginItems {
    pub fn open() -> Result<Self, String> {
        // SAFETY: the list type constant is a framework global.
        let list = unsafe {
            LSSharedFileListCreate(
                std::ptr::null(),
                kLSSharedFileListSessionLoginItems,
                std::ptr::null(),
            )
        };
        Owned::new(list)
            .map(|list| Self { list })
            .ok_or_else(|| "macOS did not open the login items list".into())
    }

    /// The snapshot array plus each entry, in list order.
    fn snapshot_raw(&self) -> Result<(Owned, Vec<(CFTypeRef, ListEntry)>), String> {
        let mut seed = 0u32;
        // SAFETY: `self.list` is live.
        let snapshot = Owned::new(unsafe { LSSharedFileListCopySnapshot(self.list.0, &mut seed) })
            .ok_or("macOS returned no login items snapshot")?;
        let mut entries = Vec::new();
        // SAFETY: `snapshot` is a CFArray of LSSharedFileListItem kept alive by `snapshot`.
        unsafe {
            for i in 0..CFArrayGetCount(snapshot.0).max(0) {
                let item = CFArrayGetValueAtIndex(snapshot.0, i);
                if item.is_null() {
                    continue;
                }
                let url = Owned::new(LSSharedFileListItemCopyResolvedURL(
                    item,
                    RESOLVE_QUIETLY,
                    std::ptr::null_mut(),
                ));
                let path = url.as_ref().and_then(|url| url_path(url.0));
                let name = Owned::new(LSSharedFileListItemCopyDisplayName(item))
                    .and_then(|name| cf_string(name.0));
                entries.push((item, ListEntry { path, name }));
            }
        }
        Ok((snapshot, entries))
    }

    pub fn entries(&self) -> Result<Vec<ListEntry>, String> {
        let (_snapshot, entries) = self.snapshot_raw()?;
        Ok(entries.into_iter().map(|(_, entry)| entry).collect())
    }

    /// Removes every entry `matches` accepts; the count removed.
    pub fn remove(&self, matches: &dyn Fn(&ListEntry) -> bool) -> Result<usize, String> {
        let (_snapshot, entries) = self.snapshot_raw()?;
        let mut removed = 0;
        for (item, entry) in &entries {
            if matches(entry) {
                // SAFETY: `item` is kept alive by `_snapshot`.
                let status = unsafe { LSSharedFileListItemRemove(self.list.0, *item) };
                if status != 0 {
                    return Err(format!("macOS refused to remove it (status {status})"));
                }
                removed += 1;
            }
        }
        Ok(removed)
    }

    /// Adds `app` after the list's last real item (the "last" constant
    /// crashes some callers), or before the first when the list is empty.
    pub fn insert(&self, app: &Path) -> Result<(), String> {
        let (_snapshot, entries) = self.snapshot_raw()?;
        let bytes = app.as_os_str().as_bytes();
        let is_dir = u8::from(app.is_dir());
        // SAFETY: `bytes` is valid for its length; the URL is released by `Owned`.
        let url = Owned::new(unsafe {
            CFURLCreateFromFileSystemRepresentation(
                std::ptr::null(),
                bytes.as_ptr(),
                bytes.len() as CFIndex,
                is_dir,
            )
        })
        .ok_or("could not make a URL for the app")?;
        let after = match entries.last() {
            Some((item, _)) => *item,
            // SAFETY: a framework global.
            None => unsafe { kLSSharedFileListItemBeforeFirst },
        };
        // SAFETY: every reference is live for the call; the returned item is released.
        let item = Owned::new(unsafe {
            LSSharedFileListInsertItemURL(
                self.list.0,
                after,
                std::ptr::null(),
                std::ptr::null(),
                url.0,
                std::ptr::null(),
                std::ptr::null(),
            )
        });
        item.map(|_| ())
            .ok_or_else(|| "macOS refused to add it".into())
    }
}
