//! A checked run's outcomes in the words `sift clean` prints.

use super::super::checked_execute::{
    CheckedExecReport, ItemOutcome, RemovalExtent, SkipReason, StopReason,
};
use super::super::types::ExecReport;

/// The CLI's report of a checked run: what it kept starts with `kept: `, and
/// what it never reached says why the run stopped.
pub(super) fn exec_report(ran: CheckedExecReport) -> ExecReport {
    let stopped = ran.stopped;
    let mut report = ExecReport::default();
    for result in ran.results {
        let path = result.item.path;
        let partly = result.extent == RemovalExtent::PartlyRemoved;
        if partly {
            report
                .partly_removed
                .push((path.clone(), result.bytes_freed));
        }
        let reason = match result.outcome {
            ItemOutcome::MovedToTrash
            | ItemOutcome::Deleted
            | ItemOutcome::TrashEmptied
            | ItemOutcome::Pruned { .. } => {
                report.removed_paths.push(path);
                continue;
            }
            ItemOutcome::RemovalRequested => {
                report.removal_requested.push(path);
                continue;
            }
            ItemOutcome::Failed { error, .. } => error.to_string(),
            ItemOutcome::DeleteFailed { detail, .. } | ItemOutcome::ToolFailed { detail } => detail,
            ItemOutcome::Skipped(reason) => format!("kept: {}", kept_because(&reason)),
            ItemOutcome::NotAttempted => {
                format!("not attempted: {}", stopped_because(stopped.as_ref()))
            }
        };
        let reason = match partly {
            true => format!("partly deleted, the rest stays: {reason}"),
            false => reason,
        };
        report.failed.push((path, reason));
    }
    report
}

fn kept_because(reason: &SkipReason) -> String {
    match reason {
        SkipReason::ReportOnly => "TinySift only reports this category".into(),
        SkipReason::UnknownCategory => "unknown category".into(),
        SkipReason::Missing => "no longer there".into(),
        SkipReason::Symlink => "it is a symlink now".into(),
        SkipReason::Changed => "it changed since the scan".into(),
        SkipReason::KeeperChanged => "what stays for it changed since the scan".into(),
        SkipReason::OutsideRoots => {
            "outside the scanned folders, or reached through a symlink".into()
        }
        SkipReason::ProtectedPath(what) => format!("protected: {what}"),
        SkipReason::NotOnHomeVolume => "on another volume than your home folder".into(),
        SkipReason::ProviderGuard(why) => why.clone(),
        SkipReason::AppRunning(app) => format!("{app} is running"),
        SkipReason::InUse { holder } => format!("in use by {holder}"),
        SkipReason::SafetyCheckFailed(why) => why.clone(),
        SkipReason::Kept { .. } | SkipReason::HoldsKept { .. } => {
            "an Always keep rule in the TinySift app covers it".into()
        }
        SkipReason::KeepUncertain(_) => "cannot confirm that no Always keep rule covers it".into(),
    }
}

fn stopped_because(reason: Option<&StopReason>) -> String {
    match reason {
        Some(StopReason::AutomationDenied) => {
            "macOS does not let your terminal control Finder (System Settings > Privacy & Security > Automation)".into()
        }
        Some(StopReason::ProtectionChanged) => "the kept paths changed during the run".into(),
        Some(StopReason::ProtectionUnavailable(why)) => {
            format!("the kept paths could not be read again: {why}")
        }
        Some(StopReason::Cancelled | StopReason::AuthenticationCancelled) | None => {
            "the run stopped".into()
        }
    }
}
