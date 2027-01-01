//! The preview a Clean runs with nobody watching: the schedule's, to the
//! Trash, and the one for a disk that runs low, for good. Core picks the
//! items, so no list the app sends can widen it
//! (docs/specs/2026-12-22-scheduled-clean.md,
//! docs/specs/2026-12-27-low-space-clean.md).

use tiny_core::clean::providers::user_caches::in_vendor_folder;
use tiny_core::clean::providers::{category_section, comes_back, Section};
use tiny_core::clean::trash_plan::{removal_for, Removal};
use tiny_core::clean::types::{CleanItem, ComesBack, Evidence, RiskLevel};

use super::{CleanScope, DeleteMode, FfiDeleteMode, FfiDesktopAction, FfiPreview, StoredCandidate};
use crate::{FfiError, TinySession};

/// `~/Library/Caches`, the folders no other category lists.
const APP_CACHES: &str = "user-caches";
/// Old releases of agent tools: only installing that version brings one back.
const AGENT_RELEASES: &str = "agent-releases";
/// Xcode's preview builds: the app tells the person build output waits for
/// them, so these go to the Trash but never for good.
const XCODE_PREVIEWS: &str = "xcode-previews";

#[uniffi::export]
impl TinySession {
    /// A preview of what a Clean with nobody watching may take from the
    /// home's last scan, `None` when that is nothing. In `Trash` every item
    /// moves to the Trash; in `Permanent` every item is deleted for good, and
    /// one that would go to the Trash instead is left out: it frees nothing.
    /// Run it with `clean_remove`. `skipping` names categories the person
    /// turned off in Smart Clean: the last scan may still hold what it found
    /// there, for the sake of the folders around it.
    pub fn clean_preview_unattended(
        &self,
        mode: FfiDeleteMode,
        skipping: Vec<String>,
    ) -> Result<Option<FfiPreview>, FfiError> {
        let mode = DeleteMode::from(mode);
        let ids: Vec<_> = self
            .clean_state()
            .slot(CleanScope::Home)
            .discovery_ref()
            .ok_or_else(|| FfiError::PreviewInvalid {
                detail: "no current discovery; scan again".into(),
            })?
            .candidates
            .iter()
            .filter(|(_, candidate)| {
                may_go_unattended(candidate)
                    && !skipping.contains(&candidate.item.category_id)
                    && (mode == DeleteMode::Trash || is_deleted_for_good(candidate))
            })
            .map(|(id, _)| id.clone())
            .collect();
        if ids.is_empty() {
            return Ok(None);
        }
        let preview = self.preview_clean(ids, mode)?;
        // The preview plans each route itself; one planned route that is not a
        // deletion here means the filter above missed it, so nothing runs.
        if mode == DeleteMode::Permanent && preview.items.iter().any(|item| !item.permanent) {
            return Ok(None);
        }
        Ok(Some(preview).filter(|preview| !preview.items.is_empty()))
    }
}

/// Deny by default: a category without a section is never taken, nor one that
/// comes back only when the person runs something (Playwright's browsers) or
/// installs that version again. An item that was gone before the scan could
/// fingerprint it is left out, since one of those refuses the whole preview.
fn may_go_unattended(candidate: &StoredCandidate) -> bool {
    let item = &candidate.item;
    (item.risk == RiskLevel::Safe || is_owned_app_cache(item))
        && category_section(&item.category_id) == Some(Section::Rebuilt)
        && !matches!(
            comes_back(&item.category_id),
            Some(ComesBack::Rebuild { .. })
        )
        && item.category_id != AGENT_RELEASES
        && candidate.fingerprint.is_some()
        && candidate.desktop_action == FfiDesktopAction::MoveToTrash
        && !item.evidence.iter().any(is_doubt)
}

/// What `Permanent` deletes instead of moving to the Trash, by the same rule
/// a Clean by hand follows (`removal_for`). A category its tool prunes is no
/// deletion of ours, so it stays.
fn is_deleted_for_good(candidate: &StoredCandidate) -> bool {
    candidate.tool.is_none()
        && candidate.item.category_id != XCODE_PREVIEWS
        && removal_for(&candidate.item, &[], DeleteMode::Permanent, None) == Removal::Delete
}

/// An app cache is rated Review, and the owner lets the schedule take it when
/// its app or tool is known (2026-12-22, spec A8). A vendor's folder names its
/// owner without looking, so it does not count. No other Review item goes.
fn is_owned_app_cache(item: &CleanItem) -> bool {
    item.category_id == APP_CACHES
        && !in_vendor_folder(&item.path)
        && item
            .evidence
            .iter()
            .any(|fact| matches!(fact, Evidence::OwningApp { .. }))
}

/// A fact that asks for a person's eye, whatever the risk level says.
fn is_doubt(fact: &Evidence) -> bool {
    matches!(
        fact,
        Evidence::Sensitive { .. } | Evidence::OwningAppUnknown
    )
}
