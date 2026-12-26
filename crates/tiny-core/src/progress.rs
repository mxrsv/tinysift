use serde::{Deserialize, Serialize};

/// One category of a running scan.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScanPlace {
    pub category: String,
    /// What the category added to `Progress::found_bytes`; `None` until it is read.
    pub found_bytes: Option<u64>,
    /// The category holds, or may hold, something `found_bytes` leaves out: an
    /// item the figure does not count, a folder that could not be read or whose
    /// app is open, or a failed read. "Nothing found" is then not true of it.
    pub more: bool,
    /// Deleting may free less than `found_bytes`: the volume could not say which
    /// blocks an item shares.
    pub upper_bound: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Progress {
    pub operation: String,
    pub completed: u64,
    pub total: Option<u64>,
    pub message: String,
    /// Scan only: bytes found so far in this run, each path counted once.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub found_bytes: Option<u64>,
    /// Scan only: the category finished most recently before this event.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub category: Option<String>,
    /// Scan only: the ID of the category being scanned now; `None` once all are done.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub current_category: Option<String>,
    /// Scan only: every category this scan reads, in the order it reads them.
    /// Each event carries them all, so a client that misses one loses nothing.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub places: Vec<ScanPlace>,
}
pub type ProgressCallback<'a> = Option<&'a (dyn Fn(Progress) + Send + Sync)>;
pub fn report(
    callback: ProgressCallback<'_>,
    operation: &str,
    completed: u64,
    total: Option<u64>,
    message: &str,
) {
    if let Some(callback) = callback {
        callback(Progress {
            operation: operation.into(),
            completed,
            total,
            message: message.into(),
            found_bytes: None,
            category: None,
            current_category: None,
            places: Vec::new(),
        });
    }
}

/// `report` for a scan: adds what was found so far, the last finished category
/// and the category being scanned now, and where every category stands.
#[allow(clippy::too_many_arguments)]
pub fn report_scan(
    callback: ProgressCallback<'_>,
    completed: u64,
    total: u64,
    message: &str,
    found_bytes: u64,
    category: Option<&str>,
    current_category: Option<&str>,
    places: &[ScanPlace],
) {
    if let Some(callback) = callback {
        callback(Progress {
            operation: "scan".into(),
            completed,
            total: Some(total),
            message: message.into(),
            found_bytes: Some(found_bytes),
            category: category.map(Into::into),
            current_category: current_category.map(Into::into),
            places: places.to_vec(),
        });
    }
}
