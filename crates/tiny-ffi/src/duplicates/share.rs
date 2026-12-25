//! Duplicates' Share Space for the native app: every picked copy keeps its
//! place and becomes an APFS clone of its group's keeper. The consent
//! contract is the move's, with a preview of its own: one built for a move
//! never shares, and one built for sharing never moves. What a run replaced
//! has no Undo, and needs none for its contents: they were compared first.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use tiny_core::clean::duplicates::share::{
    share_space, startup_free_bytes, PlannedShare, ShareContext, ShareJournal, ShareOutcome,
    ShareReport, ShareSkip, ShareVolume, SystemVolume,
};
use tiny_core::clean::duplicates::Member;
use tiny_core::clean::open_files::{OpenFiles, ProcessOpenFiles};

use super::records::*;
use super::{Action, PlannedLink, Scope};
use crate::clean::{protection_error, skip_reason};
use crate::session::CancellationToken;
use crate::{lossy, FfiError, ProgressListener, TinySession};

#[uniffi::export]
impl TinySession {
    /// `duplicates_preview` for Share Space: the copies that will use their
    /// keeper's space, with the same refusals. A copy with another hard link
    /// is left out too (`hard_linked_ids`). Replaces any earlier preview.
    pub fn duplicates_share_preview(
        &self,
        selections: Vec<FfiDuplicatesSelection>,
    ) -> Result<FfiDuplicatesSharePreview, FfiError> {
        self.preview_duplicates(&selections, Action::ShareSpace)
            .map(|p| FfiDuplicatesSharePreview {
                preview_id: p.id,
                items: p.items,
                keepers: p.keepers,
                held_ids: p.held,
                hard_linked_ids: p.hard_linked,
                shares_bytes: p.frees.bytes,
                shares_is_exact: p.frees.exact,
                expires_in_seconds: p.expires_in_seconds,
            })
    }

    /// Replaces the preview's copies with clones of their keepers, each after
    /// the checks a move makes and a comparison of every byte. The preview is
    /// spent before the first one. A cancellation stops before the next copy,
    /// or gives up the one being compared; a copy is never left half done.
    pub fn duplicates_share(
        &self,
        preview_id: String,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiDuplicatesShareReport, FfiError> {
        self.share_duplicates_holding(
            &preview_id,
            &SystemVolume,
            &ProcessOpenFiles::new(),
            &startup_free_bytes,
            &token,
            progress.as_ref(),
        )
    }

    /// The files a Share Space run left beside the user's own, while they are
    /// still there. Reads only, replays and deletes nothing. A record that
    /// cannot be read answers with none.
    pub fn duplicates_interrupted_shares(&self) -> Result<Vec<FfiInterruptedShare>, FfiError> {
        let home = self.clean_home()?;
        Ok(self
            .share_journal(&home)
            .interrupted()
            .unwrap_or_default()
            .iter()
            .map(|left| FfiInterruptedShare {
                path: lossy(&left.path),
                left_path: lossy(&left.temporary),
                safe_to_delete: left.safe_to_delete,
            })
            .collect())
    }
}

impl TinySession {
    /// Beside the saved rules, in the app's own support folder.
    fn share_journal(&self, home: &Path) -> ShareJournal {
        let store = self.protection_store(home);
        ShareJournal::in_folder(store.dir().parent().unwrap_or(store.dir()))
    }

    /// `duplicates_share` with an injected volume, open-files probe and free
    /// space (the test seam). Locking is the move's.
    pub(super) fn share_duplicates_holding(
        &self,
        preview_id: &str,
        volume: &dyn ShareVolume,
        open_files: &dyn OpenFiles,
        free_bytes: &dyn Fn() -> Option<u64>,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiDuplicatesShareReport, FfiError> {
        let home = self.clean_home()?;
        let _gate = self.begin()?;
        let store = self.protection_store(&home);
        let policy = store.lease().map_err(protection_error)?;
        self.remember_policy(policy.snapshot())
            .map_err(protection_error)?;
        let scope = self
            .duplicates_state()
            .scope_where(|slot| slot.preview.as_ref().is_some_and(|p| p.id == preview_id));
        let (items, scan_id, roots) = self.consume_duplicates_preview(
            scope,
            preview_id,
            Action::ShareSpace,
            policy.snapshot(),
        )?;
        let plan = items
            .iter()
            .map(|link| {
                let (keeper, keeper_fingerprint) =
                    link.plan
                        .must_remain
                        .clone()
                        .ok_or_else(|| FfiError::PreviewInvalid {
                            detail: "a copy has no file to share with; scan again".into(),
                        })?;
                Ok(PlannedShare {
                    path: link.plan.path.clone(),
                    fingerprint: link.plan.fingerprint.clone(),
                    keeper,
                    keeper_fingerprint,
                })
            })
            .collect::<Result<Vec<_>, FfiError>>()?;
        let on_progress = |p: tiny_core::progress::Progress| progress.on_progress(p.into());
        let report = share_space(
            &plan,
            &ShareContext {
                home: &home,
                roots: &roots,
                volume,
                journal: &self.share_journal(&home),
                open_files,
                free_bytes,
                cancel: Some(token.flag()),
                progress: Some(&on_progress),
                policy: &policy,
            },
        );
        Ok(self.record_duplicates_share(scope, scan_id, &items, report))
    }

    /// The report, with every replaced copy off its group's list: its inode
    /// is new, and it frees nothing any more.
    fn record_duplicates_share(
        &self,
        scope: Scope,
        scan_id: u64,
        items: &[PlannedLink],
        report: ShareReport,
    ) -> FfiDuplicatesShareReport {
        let mut state = self.duplicates_state();
        let replaced: HashSet<&PathBuf> = items
            .iter()
            .zip(&report.results)
            .filter(|(_, result)| result.replaced)
            .flat_map(|(link, _)| {
                let keeper = link.plan.must_remain.as_ref().map(|(path, _)| path);
                std::iter::once(&link.plan.path).chain(keeper)
            })
            .collect();
        let scan = state.slot_mut(scope).scan.as_mut();
        if let Some(scan) = scan.filter(|s| s.id == scan_id) {
            for (link, result) in items.iter().zip(&report.results) {
                if let Some(stored) = scan.groups.get_mut(&link.group_id) {
                    stored.gone[link.member] |= result.replaced;
                }
            }
        }
        // The kept file shares its blocks now: moving it later would free
        // nothing, and its figure must say so, in the home's list and in a
        // folder's, whichever of the two ran.
        for scope in [Scope::Home, Scope::Folder] {
            let Some(scan) = state.slot_mut(scope).scan.as_mut() else {
                continue;
            };
            for stored in scan.groups.values_mut() {
                let touched = |m: &Member| m.links().any(|link| replaced.contains(link));
                if !stored.group.members.iter().any(touched) {
                    continue;
                }
                for member in 0..stored.group.members.len() {
                    if !stored.gone[member] {
                        stored.group.refresh_sharing(member);
                    }
                }
            }
        }
        drop(state);
        let count = |of: fn(&ShareOutcome) -> bool| {
            report.results.iter().filter(|r| of(&r.outcome)).count() as u64
        };
        FfiDuplicatesShareReport {
            bytes_shared: report.bytes_shared(),
            bytes_freed_now: report.bytes_freed_now,
            shared_count: count(|o| matches!(o, ShareOutcome::Shared)),
            failed_count: count(|o| matches!(o, ShareOutcome::Failed { .. })),
            skipped_count: count(|o| matches!(o, ShareOutcome::Skipped(_))),
            not_attempted_count: count(|o| matches!(o, ShareOutcome::NotAttempted)),
            stopped: report.stopped.map(Into::into),
            results: items
                .iter()
                .zip(report.results)
                .map(|(link, result)| FfiDuplicateShareResult {
                    group_id: link.group_id.clone(),
                    member_id: link.member_id.clone(),
                    path: lossy(&result.path),
                    outcome: result.outcome.into(),
                    replaced: result.replaced,
                    bytes_shared: result.bytes_shared,
                })
                .collect(),
        }
    }
}

impl From<ShareOutcome> for FfiShareOutcome {
    fn from(outcome: ShareOutcome) -> Self {
        match outcome {
            ShareOutcome::Shared => Self::Shared,
            ShareOutcome::Skipped(reason) => Self::Skipped {
                keeper: matches!(reason, ShareSkip::Keeper(_)),
                reason: reason.into(),
            },
            ShareOutcome::Failed { error, left } => Self::Failed {
                detail: error,
                left: left.map(|left| FfiShareLeft {
                    path: lossy(&left.path),
                    safe_to_delete: left.safe_to_delete,
                }),
            },
            ShareOutcome::NotAttempted => Self::NotAttempted,
        }
    }
}

impl From<ShareSkip> for FfiShareSkip {
    fn from(skip: ShareSkip) -> Self {
        match skip {
            ShareSkip::Check(reason) => {
                let (reason, detail) = skip_reason(reason);
                Self::Check { reason, detail }
            }
            ShareSkip::Differs => Self::Differs,
            ShareSkip::HardLinked => Self::HardLinked,
            ShareSkip::Locked => Self::Locked,
            ShareSkip::NotOwned => Self::NotOwned,
            ShareSkip::Cloud => Self::Cloud,
            ShareSkip::SpecialStorage => Self::SpecialStorage,
            ShareSkip::NotSupported => Self::NotSupported,
            ShareSkip::MetadataNotKept(detail) => Self::MetadataNotKept { detail },
            ShareSkip::Keeper(reason) => (*reason).into(),
        }
    }
}
