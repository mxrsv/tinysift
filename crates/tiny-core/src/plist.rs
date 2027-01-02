//! In-process property list key reading on macOS via Foundation `NSDictionary`.
//! Avoids spawning `/usr/bin/defaults` or `/usr/bin/plutil` per `.app` bundle.

use std::path::Path;

/// Reads a top-level string value for `key` from `plist_path` (XML, binary, or
/// OpenStep plist). Never follows a symlink at `plist_path`. Returns `None`
/// when missing, unreadable, non-string, empty, or on non-macOS platforms.
#[cfg(target_os = "macos")]
pub(crate) fn read_string(plist_path: &Path, key: &str) -> Option<String> {
    use objc2_foundation::NSString;

    with_dictionary(plist_path, |dict| {
        let value = dict.objectForKey(&NSString::from_str(key))?;
        let text = value.downcast::<NSString>().ok()?.to_string();
        let trimmed = text.trim();
        (!trimmed.is_empty()).then(|| trimmed.to_string())
    })
}

#[cfg(target_os = "macos")]
type PlistDictionary =
    objc2_foundation::NSDictionary<objc2_foundation::NSString, objc2::runtime::AnyObject>;

/// Runs `read` on the dictionary in `plist_path`, a regular file only.
#[cfg(target_os = "macos")]
fn with_dictionary<T>(
    plist_path: &Path,
    read: impl FnOnce(&PlistDictionary) -> Option<T>,
) -> Option<T> {
    use objc2::rc::autoreleasepool;
    use objc2_foundation::{NSString, NSURL};

    let meta = std::fs::symlink_metadata(plist_path).ok()?;
    if !meta.file_type().is_file() {
        return None;
    }
    let posix = plist_path.to_str()?;
    autoreleasepool(|_| {
        let url = NSURL::fileURLWithPath(&NSString::from_str(posix));
        // SAFETY: Foundation reads a local property list file into an immutable NSDictionary.
        let dict = unsafe { PlistDictionary::dictionaryWithContentsOfURL_error(&url) }.ok()?;
        read(&dict)
    })
}

/// What an app's Info.plist calls it, read in one pass.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub(crate) struct AppNames {
    /// `CFBundleDisplayName`, then `CFBundleName`.
    pub declared: Vec<String>,
    /// `CFBundleExecutable`.
    pub executable: Option<String>,
    /// `LSBackgroundOnly`.
    pub background_only: bool,
}

/// Reads [`AppNames`] from `plist_path`. Never follows a symlink there; an
/// unreadable file has no names.
#[cfg(target_os = "macos")]
pub(crate) fn read_app_names(plist_path: &Path) -> AppNames {
    use objc2_foundation::{NSNumber, NSString};

    with_dictionary(plist_path, |dict| {
        let text = |key: &str| {
            let value = dict.objectForKey(&NSString::from_str(key))?;
            let text = value.downcast::<NSString>().ok()?.to_string();
            let trimmed = text.trim();
            (!trimmed.is_empty()).then(|| trimmed.to_string())
        };
        // A plist holds the flag as a boolean, a number or a string.
        let background_only = dict
            .objectForKey(&NSString::from_str("LSBackgroundOnly"))
            .is_some_and(|value| match value.downcast::<NSNumber>() {
                Ok(number) => number.boolValue(),
                Err(value) => value.downcast::<NSString>().is_ok_and(|text| {
                    matches!(
                        text.to_string().trim().to_ascii_lowercase().as_str(),
                        "1" | "yes" | "true"
                    )
                }),
            });
        Some(AppNames {
            declared: ["CFBundleDisplayName", "CFBundleName"]
                .into_iter()
                .filter_map(text)
                .collect(),
            executable: text("CFBundleExecutable"),
            background_only,
        })
    })
    .unwrap_or_default()
}

/// `name` for comparing file names: composed (NFC) and in lower case. Narrower
/// than APFS, which also folds letters that change length ("ß" and "SS").
#[cfg(target_os = "macos")]
pub(crate) fn fold_name(name: &str) -> String {
    if name.is_ascii() {
        return name.to_ascii_lowercase();
    }
    objc2_foundation::NSString::from_str(name)
        .precomposedStringWithCanonicalMapping()
        .to_string()
        .to_lowercase()
}

/// What a device backup's `Info.plist` says of the device, read in one pass.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub(crate) struct BackupInfo {
    /// `Device Name`, then `Display Name`.
    pub device_name: Option<String>,
    /// `Product Type` ("iPhone14,2").
    pub product_type: Option<String>,
    /// `Last Backup Date`.
    pub last_backup: Option<std::time::SystemTime>,
}

/// Reads [`BackupInfo`] from `plist_path`. Never follows a symlink there; what
/// is missing or of another type is left out.
#[cfg(target_os = "macos")]
pub(crate) fn read_backup_info(plist_path: &Path) -> BackupInfo {
    use objc2_foundation::{NSDate, NSString};
    use std::time::{Duration, SystemTime};

    with_dictionary(plist_path, |dict| {
        let text = |key: &str| {
            let value = dict.objectForKey(&NSString::from_str(key))?;
            let text = value.downcast::<NSString>().ok()?.to_string();
            let trimmed = text.trim();
            (!trimmed.is_empty()).then(|| trimmed.to_string())
        };
        let last_backup = dict
            .objectForKey(&NSString::from_str("Last Backup Date"))
            .and_then(|value| value.downcast::<NSDate>().ok())
            .and_then(|date| Duration::try_from_secs_f64(date.timeIntervalSince1970()).ok())
            .and_then(|since| SystemTime::UNIX_EPOCH.checked_add(since));
        Some(BackupInfo {
            device_name: text("Device Name").or_else(|| text("Display Name")),
            product_type: text("Product Type"),
            last_backup,
        })
    })
    .unwrap_or_default()
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn read_backup_info(_plist_path: &Path) -> BackupInfo {
    BackupInfo::default()
}

/// Reads a top-level boolean (or number) for `key` from `plist_path`. Never
/// follows a symlink there; `None` when missing, unreadable or of another type.
#[cfg(target_os = "macos")]
pub(crate) fn read_flag(plist_path: &Path, key: &str) -> Option<bool> {
    use objc2_foundation::{NSNumber, NSString};

    with_dictionary(plist_path, |dict| {
        let value = dict.objectForKey(&NSString::from_str(key))?;
        Some(value.downcast::<NSNumber>().ok()?.boolValue())
    })
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn read_flag(_plist_path: &Path, _key: &str) -> Option<bool> {
    None
}

/// What a launch job runs.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum LaunchProgram {
    /// `Program`, or the first of `ProgramArguments`.
    Runs(std::path::PathBuf),
    /// The file could not be read, or names none.
    Unknown,
}

/// Reads what the launch job in `plist_path` runs. Never follows a symlink there.
#[cfg(target_os = "macos")]
pub(crate) fn read_launch_program(plist_path: &Path) -> LaunchProgram {
    use objc2_foundation::{NSArray, NSString};

    with_dictionary(plist_path, |dict| {
        let text = |value: objc2::rc::Retained<objc2::runtime::AnyObject>| {
            Some(value.downcast::<NSString>().ok()?.to_string())
        };
        let program = dict
            .objectForKey(&NSString::from_str("Program"))
            .and_then(text);
        program.or_else(|| {
            let arguments = dict.objectForKey(&NSString::from_str("ProgramArguments"))?;
            text(arguments.downcast::<NSArray>().ok()?.firstObject()?)
        })
    })
    .filter(|program| !program.is_empty())
    .map_or(LaunchProgram::Unknown, |program| {
        LaunchProgram::Runs(program.into())
    })
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn read_launch_program(_plist_path: &Path) -> LaunchProgram {
    LaunchProgram::Unknown
}

/// Every absolute path in the arguments of the launch job in `plist_path`: the
/// script a shell runs, say.
#[cfg(target_os = "macos")]
pub(crate) fn read_launch_argument_paths(plist_path: &Path) -> Vec<std::path::PathBuf> {
    use objc2_foundation::{NSArray, NSString};

    with_dictionary(plist_path, |dict| {
        let arguments = dict.objectForKey(&NSString::from_str("ProgramArguments"))?;
        let arguments = arguments.downcast::<NSArray>().ok()?;
        let texts = (0..arguments.count())
            .map(|index| arguments.objectAtIndex(index))
            .filter_map(|value| Some(value.downcast::<NSString>().ok()?.to_string().into()));
        Some(
            texts
                .filter(|path: &std::path::PathBuf| path.is_absolute())
                .collect(),
        )
    })
    .unwrap_or_default()
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn read_launch_argument_paths(_plist_path: &Path) -> Vec<std::path::PathBuf> {
    Vec::new()
}

/// The path of the app a sandbox container was made for, from the container's
/// own record (`.com.apple.containermanagerd.metadata.plist`).
#[cfg(target_os = "macos")]
pub(crate) fn read_container_app(record: &Path) -> Option<std::path::PathBuf> {
    use objc2::rc::Retained;
    use objc2_foundation::{NSDictionary, NSString};

    with_dictionary(record, |dict| {
        let mut value = dict.objectForKey(&NSString::from_str("MCMMetadataInfo"))?;
        for key in [
            "SandboxProfileDataValidationInfo",
            "Parameters",
            "application_bundle",
        ] {
            let inner = value.downcast::<NSDictionary>().ok()?;
            // SAFETY: a property list's dictionaries have string keys.
            let inner: Retained<PlistDictionary> = unsafe { Retained::cast_unchecked(inner) };
            value = inner.objectForKey(&NSString::from_str(key))?;
        }
        Some(value.downcast::<NSString>().ok()?.to_string().into())
    })
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn read_container_app(_record: &Path) -> Option<std::path::PathBuf> {
    None
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn fold_name(name: &str) -> String {
    name.to_lowercase()
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn read_app_names(_plist_path: &Path) -> AppNames {
    AppNames::default()
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn read_string(_plist_path: &Path, _key: &str) -> Option<String> {
    None
}
