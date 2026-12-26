use super::home;
use std::path::Path;

use crate::error::Result;

use super::{execute_per_item, root_as_item, CleanProvider};
use crate::clean::fs_safe::is_dir_safe;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};

const ID: &str = "streaming-caches";
const LABEL: &str = "Streaming app caches";

/// (rel_path_under_home, app_name_locking_it). Skip path when its app is
/// running. Spotify is not here on purpose: `Caches/com.spotify.client` and
/// `Application Support/Spotify/PersistentCache` may hold the songs a user
/// downloaded for offline listening, beside its cache, and nothing on disk
/// tells the two apart.
pub(super) const STREAMING_PATHS: &[(&str, &str)] = &[
    (
        "Library/Containers/com.netflix.Netflix/Data/Library/Caches",
        "Netflix",
    ),
    (
        "Library/Containers/com.apple.Music/Data/Library/Caches",
        "Music",
    ),
];

pub struct StreamingCaches;

impl StreamingCaches {
    pub fn new() -> Self {
        Self
    }
}

impl Default for StreamingCaches {
    fn default() -> Self {
        Self::new()
    }
}

/// The folders of `STREAMING_PATHS` under `home`; a running app's are noted as held.
fn discover_in(ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
    let mut items = Vec::new();
    for (rel, app) in STREAMING_PATHS {
        let path = home.join(rel);
        if !is_dir_safe(&path) {
            continue;
        }
        if ctx.known_running(app) {
            ctx.note_held(&path, app);
            continue;
        }
        items.extend(root_as_item(ctx, &path, ID, LABEL, RiskLevel::Review));
    }
    items
}

impl CleanProvider for StreamingCaches {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Streaming app caches the app downloads again when needed".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn item_apps(&self, path: &Path) -> Vec<String> {
        let owner = home().and_then(|h| {
            STREAMING_PATHS
                .iter()
                .find(|(rel, _)| path == h.join(rel))
                .map(|(_, app)| *app)
        });
        // An unrecognised path is gated on every streaming app rather than none.
        owner.map(|app| vec![app.to_string()]).unwrap_or_else(|| {
            STREAMING_PATHS
                .iter()
                .map(|(_, app)| app.to_string())
                .collect()
        })
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home().map(|h| discover_in(ctx, &h)).unwrap_or_default())
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, ID)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::process::test_support::MockChecker;
    use crate::clean::providers::known_category_ids;

    #[test]
    fn streaming_id_in_known_categories() {
        assert!(known_category_ids().contains(&ID));
    }

    /// Spotify keeps songs saved for offline listening beside its cache.
    #[test]
    fn spotify_folders_are_never_listed() {
        for (rel, app) in STREAMING_PATHS {
            assert!(!rel.to_lowercase().contains("spotify"), "{rel}");
            assert_ne!(*app, "Spotify");
        }
    }

    #[test]
    fn a_running_apps_cache_is_held_and_the_others_are_listed() {
        let home = tempfile::tempdir().unwrap();
        for (rel, _) in STREAMING_PATHS {
            std::fs::create_dir_all(home.path().join(rel)).unwrap();
        }
        let idle = MockChecker::none();
        let ctx = ScanContext::new(None, &idle);
        assert_eq!(discover_in(&ctx, home.path()).len(), STREAMING_PATHS.len());
        assert!(ctx.take_findings().held.is_empty());
        let running = MockChecker::with_running(["Music"]);
        let ctx = ScanContext::new(None, &running);
        let left = discover_in(&ctx, home.path());
        assert_eq!(left.len(), STREAMING_PATHS.len() - 1);
        let music = home
            .path()
            .join("Library/Containers/com.apple.Music/Data/Library/Caches");
        assert!(left.iter().all(|item| item.path != music));
        assert_eq!(ctx.take_findings().held[&music], "Music");
    }
}
