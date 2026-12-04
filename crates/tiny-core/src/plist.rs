//! In-process property list key reading on macOS via Foundation `NSDictionary`.
//! Avoids spawning `/usr/bin/defaults` or `/usr/bin/plutil` per `.app` bundle.

use std::path::Path;

/// Reads a top-level string value for `key` from `plist_path` (XML, binary, or
/// OpenStep plist). Never follows a symlink at `plist_path`. Returns `None`
/// when missing, unreadable, non-string, empty, or on non-macOS platforms.
#[cfg(target_os = "macos")]
pub(crate) fn read_string(plist_path: &Path, key: &str) -> Option<String> {
    use objc2::rc::autoreleasepool;
    use objc2::runtime::AnyObject;
    use objc2_foundation::{NSDictionary, NSString, NSURL};

    let meta = std::fs::symlink_metadata(plist_path).ok()?;
    if !meta.file_type().is_file() {
        return None;
    }
    let posix = plist_path.to_str()?;
    autoreleasepool(|_| {
        let url = NSURL::fileURLWithPath(&NSString::from_str(posix));
        // SAFETY: Foundation reads a local property list file into an immutable NSDictionary.
        let dict =
            unsafe { NSDictionary::<NSString, AnyObject>::dictionaryWithContentsOfURL_error(&url) }
                .ok()?;
        let key_ns = NSString::from_str(key);
        let value = dict.objectForKey(&key_ns)?;
        let text = value.downcast::<NSString>().ok()?.to_string();
        let trimmed = text.trim();
        (!trimmed.is_empty()).then(|| trimmed.to_string())
    })
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn read_string(_plist_path: &Path, _key: &str) -> Option<String> {
    None
}
