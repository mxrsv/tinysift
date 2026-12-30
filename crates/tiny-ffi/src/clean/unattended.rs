//! The preview a scheduled Clean runs with nobody watching. Core picks the
//! items, so no list the app sends can widen it
//! (docs/specs/2026-12-22-scheduled-clean.md).

use tiny_core::clean::providers::user_caches::in_vendor_folder;
use tiny_core::clean::providers::{category_section, comes_back, Section};
use tiny_core::clean::types::{CleanItem, ComesBack, Evidence, RiskLevel};

use super::{CleanScope, DeleteMode, FfiDesktopAction, FfiPreview, StoredCandidate};
use crate::{FfiError, TinySession};

/// `~/Library/Caches`, the folders no other category lists.
const APP_CACHES: &str = "user-caches";
/// Old releases of agent tools: only installing that version brings one back.
const AGENT_RELEASES: &str = "agent-releases";

#[uniffi::export]
impl TinySession {
    /// A preview of what a scheduled Clean may take from the home's last
    /// scan, `None` when that is nothing. Every item moves to the Trash. Run
    /// it with `clean_remove`. `skipping` names categories the person turned
    /// off in Smart Clean: the last scan may still hold what it found there,
    /// for the sake of the folders around it.
    pub fn clean_preview_unattended(
        &self,
        skipping: Vec<String>,
    ) -> Result<Option<FfiPreview>, FfiError> {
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
                may_go_unattended(candidate) && !skipping.contains(&candidate.item.category_id)
            })
            .map(|(id, _)| id.clone())
            .collect();
        if ids.is_empty() {
            return Ok(None);
        }
        let preview = self.preview_clean(ids, DeleteMode::Trash)?;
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
