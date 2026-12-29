//! UniFFI adapter that links `tiny-core` into the native macOS app.
//!
//! Swift sees only the records, objects and errors declared here; `tiny-core`
//! types never cross the boundary directly.

// UniFFI converts unwinding panics into a failed call. With `panic = "abort"`
// a Rust panic would terminate the whole app instead.
#[cfg(not(panic = "unwind"))]
compile_error!("tiny-ffi must be built with panic = \"unwind\"");

uniffi::setup_scaffolding!();

pub mod browsers;
pub mod cask;
pub mod clean;
pub mod disk_breakdown;
pub mod docker;
pub mod duplicates;
pub mod large_files;
mod left_out;
pub mod login_items;
pub mod processes;
pub mod project_folders;
pub mod session;
pub mod storage;
pub mod uninstall;
pub mod worktrees;

pub use session::{CancellationToken, TinySession};

/// A path as Swift receives it: lossy UTF-8.
pub(crate) fn lossy(path: &std::path::Path) -> String {
    path.to_string_lossy().into_owned()
}

/// The folder a scan of part of the home looks in, in the home's own
/// spelling (a walk's paths start with `home` as given): `root` absolute,
/// resolved, an existing folder, and `home` itself or inside it. Anything
/// else is `InvalidInput`, `outside` naming the tool when it is outside. Large
/// Files and Smart Clean both check a folder here (FS2), so neither ever
/// looks outside the home.
pub(crate) fn folder_in_home(
    home: &std::path::Path,
    root: &std::path::Path,
    outside: &str,
) -> Result<std::path::PathBuf, FfiError> {
    let invalid = |detail: &str| FfiError::InvalidInput {
        detail: detail.into(),
    };
    if !root.is_absolute() {
        return Err(invalid("the folder must be an absolute path"));
    }
    let real =
        std::fs::canonicalize(root).map_err(|_| invalid("that folder could not be found"))?;
    if !std::fs::metadata(&real).is_ok_and(|meta| meta.is_dir()) {
        return Err(invalid("that is not a folder"));
    }
    let real_home = std::fs::canonicalize(home).unwrap_or_else(|_| home.to_path_buf());
    let inside = real
        .strip_prefix(&real_home)
        .map_err(|_| invalid(outside))?;
    Ok(home.join(inside))
}

/// Whole seconds since the epoch; `i64::MAX` for a time before it or past
/// `i64`.
pub(crate) fn unix_seconds(time: std::time::SystemTime) -> i64 {
    time.duration_since(std::time::SystemTime::UNIX_EPOCH)
        .ok()
        .and_then(|since| i64::try_from(since.as_secs()).ok())
        .unwrap_or(i64::MAX)
}

/// Typed adapter error. Cases are stable; `detail` is diagnostic text, while
/// user-facing copy lives in Swift.
#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum FfiError {
    #[error("invalid input: {detail}")]
    InvalidInput { detail: String },
    #[error("operation failed: {detail}")]
    Operation { detail: String },
    #[error("unsupported: {detail}")]
    Unsupported { detail: String },
    #[error("i/o error: {detail}")]
    Io { detail: String },
    #[error("another operation is already running")]
    Busy,
    #[error("operation cancelled")]
    Cancelled,
    /// macOS denied Automation (Apple Events) access; never falls back to deletion.
    #[error("automation permission denied: {detail}")]
    AutomationDenied { detail: String },
    /// A cleanup preview is unknown, expired, consumed or no longer matches disk.
    #[error("preview is no longer valid: {detail}")]
    PreviewInvalid { detail: String },
    /// A Smart Clean folder scan was refused because the folder holds apps'
    /// or tools' own files, not projects: `Library`, a hidden folder of the
    /// home or a macOS package such as an `.app` (FS15). Nothing was scanned.
    #[error("not a project folder: {detail}")]
    NotProjectFolder { detail: String },
    /// `HOME` is unset, relative, `/` or differs from the account home, so
    /// cleanup neither scans nor moves anything.
    #[error("untrusted home folder: {detail}")]
    UntrustedHome { detail: String },
    /// The saved "always keep" rules cannot be read or trusted (unreadable,
    /// malformed, incomplete or unsafe storage). Scanning and inspecting stay
    /// possible; nothing may be previewed, kept or moved until they read again.
    #[error("clean protection is unavailable: {detail}")]
    ProtectionUnavailable { detail: String },
    /// The saved rules differ from what the caller last loaded or previewed
    /// (another session or process, or an edited file). Nothing was written;
    /// reload and decide again.
    #[error("the saved protection changed; reload it")]
    ProtectionChanged,
    /// A rule write failed before anything was committed; the previous rules
    /// are intact.
    #[error("the protection change was not saved: {detail}")]
    ProtectionNotSaved { detail: String },
    /// A rule write may or may not have been committed. Reload before
    /// trusting either state; never repeat the write automatically.
    #[error("the protection change may or may not have been saved: {detail}")]
    ProtectionSaveUncertain { detail: String },
    /// An uninstall run was refused after its preview was spent and before
    /// anything moved (a running app, an unknown process name, a second copy
    /// of the app...). Build a new preview. A bad selection is
    /// `InvalidInput` instead and leaves the preview usable.
    #[error("uninstall refused: {refusal:?}")]
    UninstallRefused {
        refusal: uninstall::FfiUninstallRefusal,
    },
    /// A browser Privacy clean or its Undo was refused before any browser
    /// file changed (the browser runs, the Undo expired...).
    #[error("browser privacy refused: {refusal:?}")]
    BrowserPrivacyRefused {
        refusal: browsers::FfiBrowserPrivacyRefusal,
    },
    /// A Privacy clean's edit failed after its backup reached the Trash.
    /// `undo_id` is set when some file did change; Undo puts it back.
    #[error("browser privacy clean failed: {detail}")]
    BrowserPrivacyFailed {
        detail: String,
        undo_id: Option<String>,
    },
}

impl From<tiny_core::error::Error> for FfiError {
    fn from(error: tiny_core::error::Error) -> Self {
        use tiny_core::error::Error;
        match error {
            Error::InvalidInput(detail) => Self::InvalidInput { detail },
            Error::Operation(detail) => Self::Operation { detail },
            Error::Unsupported(detail) => Self::Unsupported { detail },
            Error::AutomationDenied(detail) => Self::AutomationDenied { detail },
            Error::Io(error) => Self::Io {
                detail: error.to_string(),
            },
            Error::Json(error) => Self::Operation {
                detail: error.to_string(),
            },
        }
    }
}

/// One category of a running scan.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiScanPlace {
    pub category: String,
    /// What the category added to the scan's `found_bytes`; `None` until it is read.
    pub found_bytes: Option<u64>,
    /// The category holds, or may hold, something `found_bytes` leaves out.
    pub more: bool,
    /// Deleting may free less than `found_bytes`.
    pub upper_bound: bool,
}

impl From<tiny_core::progress::ScanPlace> for FfiScanPlace {
    fn from(place: tiny_core::progress::ScanPlace) -> Self {
        Self {
            category: place.category,
            found_bytes: place.found_bytes,
            more: place.more,
            upper_bound: place.upper_bound,
        }
    }
}

/// Progress update for the call that started the operation.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiProgress {
    pub operation: String,
    pub completed: u64,
    pub total: Option<u64>,
    pub message: String,
    /// Scan only: bytes found so far in this run, each path counted once.
    pub found_bytes: Option<u64>,
    /// Scan only: the category finished most recently before this event.
    pub category: Option<String>,
    /// Scan only: the ID of the category being scanned now; `None` once all are done.
    pub current_category: Option<String>,
    /// Scan only: every category this scan reads, in the order it reads them.
    /// Each event carries them all, so a client that misses one loses nothing.
    #[uniffi(default = [])]
    pub places: Vec<FfiScanPlace>,
}

impl From<tiny_core::progress::Progress> for FfiProgress {
    fn from(progress: tiny_core::progress::Progress) -> Self {
        Self {
            operation: progress.operation,
            completed: progress.completed,
            total: progress.total,
            message: progress.message,
            found_bytes: progress.found_bytes,
            category: progress.category,
            current_category: progress.current_category,
            places: progress.places.into_iter().map(Into::into).collect(),
        }
    }
}

/// Implemented in Swift. Called on a background thread; Swift hops to the
/// main actor before touching UI state.
#[uniffi::export(with_foreign)]
pub trait ProgressListener: Send + Sync {
    fn on_progress(&self, progress: FfiProgress);
}

#[cfg(test)]
mod tests {
    use super::*;
    use tiny_core::error::Error;

    #[test]
    fn core_errors_map_to_typed_cases() {
        let invalid: FfiError = Error::InvalidInput("idleDays must be > 0".into()).into();
        assert!(
            matches!(invalid, FfiError::InvalidInput { detail } if detail == "idleDays must be > 0")
        );

        let io: FfiError =
            Error::Io(std::io::Error::from(std::io::ErrorKind::PermissionDenied)).into();
        assert!(matches!(io, FfiError::Io { .. }));

        let unsupported: FfiError = Error::Unsupported("x".into()).into();
        assert!(matches!(unsupported, FfiError::Unsupported { .. }));
    }

    #[test]
    fn progress_converts_field_by_field() {
        let progress = tiny_core::progress::Progress {
            operation: "scan".into(),
            completed: 2,
            total: Some(4),
            message: "Xcode DerivedData".into(),
            found_bytes: Some(7),
            category: Some("xcode-derived".into()),
            current_category: Some("npm".into()),
            places: vec![tiny_core::progress::ScanPlace {
                category: "xcode-derived".into(),
                found_bytes: Some(7),
                more: true,
                upper_bound: true,
            }],
        };
        assert_eq!(
            FfiProgress::from(progress),
            FfiProgress {
                operation: "scan".into(),
                completed: 2,
                total: Some(4),
                message: "Xcode DerivedData".into(),
                found_bytes: Some(7),
                category: Some("xcode-derived".into()),
                current_category: Some("npm".into()),
                places: vec![FfiScanPlace {
                    category: "xcode-derived".into(),
                    found_bytes: Some(7),
                    more: true,
                    upper_bound: true,
                }],
            }
        );
    }
}
