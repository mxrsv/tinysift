//! The slow step: signatures. `codesign` on every item's program (or the
//! script an interpreter runs), in parallel and cached, then Apple's own
//! items leave the list and owners are found by team id.

use std::collections::HashMap;
use std::path::PathBuf;

use super::discover::{discover, is_app_executable, is_tinysift, sort_items};
use super::{deny, Env, ItemKind, LoginItem, LoginItemsReport, Owner, OwnerState, SignatureCache};
use crate::runner::CommandRunner;
/// What the signature check found for one item.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ItemCheck {
    pub id: String,
    /// False when nothing was judged ([`deny`]): the item stays unchecked, and
    /// only what [`open_deferred`] read is told.
    pub checked: bool,
    /// Signed by Apple: the item is dropped from the list.
    pub apple: bool,
    pub not_apple_signed: bool,
    pub team_id: Option<String>,
    /// A better owner found through the team id, when the item had none.
    /// Or the owner read from an item [`open_deferred`] opened.
    pub owner: Option<Owner>,
    /// The process of an Open at Login app [`open_deferred`] opened, when it
    /// runs. A launch item's is known from the first paint.
    pub pid: Option<u32>,
}

/// Opens what the first paint left alone (`deferred`), for a person who asked:
/// macOS may put its folder question now. The signature step then checks these
/// items too. Read-only.
pub fn open_deferred(report: &mut LoginItemsReport) {
    for item in report.items.iter_mut().filter(|item| item.deferred) {
        item.deferred = false;
        item.opened = true;
        // Here the question is waited for; `codesign` below has a time limit.
        if let Some(path) = &item.check_path {
            let _ = deny::refused(path);
        }
        item.runs_app_executable = is_app_executable(item.program.as_deref());
        if item.owner.bundle_id.is_none() {
            if let Some(app) = item.owner.app_path.clone() {
                item.owner = Owner::opened(&app);
                item.is_tinysift = is_tinysift(&item.owner);
            }
        }
        if item.kind == ItemKind::OpenAtLogin {
            if let Some(name) = &item.owner.name {
                item.name = name.clone();
            }
            item.pid = item
                .owner
                .bundle_id
                .as_ref()
                .and_then(|id| report.running_apps.get(id).copied());
        }
    }
}

/// The slow step: `codesign` on every item's program (or script), in
/// parallel, cached. Read-only. A `deferred` item gets no check, and
/// one macOS kept `codesign` from judging gets no verdict: unchecked, neither
/// cleared nor suspicious.
pub fn check_signatures(
    report: &LoginItemsReport,
    runner: &dyn CommandRunner,
    cache: &SignatureCache,
) -> Vec<ItemCheck> {
    let mut paths: Vec<PathBuf> = report
        .items
        .iter()
        .filter(|i| !i.deferred)
        .filter_map(|i| i.check_path.clone())
        .collect();
    paths.sort();
    paths.dedup();
    let signatures = deny::check_all(&paths, runner, cache);
    let signature = |item: &LoginItem| {
        item.check_path
            .as_ref()
            .and_then(|path| signatures.get(path))
    };

    // A team signs one installed owner: unknown owners signed by that
    // team are its items too. A team behind two owners decides nothing.
    let mut teams: HashMap<String, Option<Owner>> = HashMap::new();
    for item in &report.items {
        if item.deferred || item.owner.state != OwnerState::Installed {
            continue;
        }
        if let Some(team) = signature(item).and_then(|s| s.team_id.clone()) {
            teams
                .entry(team)
                .and_modify(|seen| {
                    if seen.as_ref().map(|o| &o.app_path) != Some(&item.owner.app_path) {
                        *seen = None;
                    }
                })
                .or_insert_with(|| Some(item.owner.clone()));
        }
    }

    report
        .items
        .iter()
        .filter(|item| !item.deferred)
        .map(|item| {
            let found = signature(item);
            let checked = item.check_path.is_none() || found.is_some();
            let apple = found.is_some_and(|s| s.apple);
            let team_id = found.and_then(|s| s.team_id.clone());
            let is_apple_label = item
                .label
                .as_deref()
                .is_some_and(|l| l.starts_with("com.apple."));
            let owner = (item.owner.state == OwnerState::Unknown)
                .then(|| {
                    team_id
                        .as_ref()
                        .and_then(|t| teams.get(t).cloned().flatten())
                })
                .flatten()
                .or_else(|| {
                    (item.opened && item.owner.state == OwnerState::Installed)
                        .then(|| item.owner.clone())
                });
            ItemCheck {
                id: item.id.clone(),
                apple,
                checked,
                not_apple_signed: is_apple_label && checked && !apple,
                team_id,
                owner,
                pid: item
                    .pid
                    .filter(|_| item.opened && item.kind == ItemKind::OpenAtLogin),
            }
        })
        .collect()
}

/// Folds checks into the report: Apple-signed items leave the list.
pub fn apply_checks(report: &mut LoginItemsReport, checks: &[ItemCheck]) {
    let by_id: HashMap<&str, &ItemCheck> = checks.iter().map(|c| (c.id.as_str(), c)).collect();
    report
        .items
        .retain(|item| by_id.get(item.id.as_str()).is_none_or(|check| !check.apple));
    for item in &mut report.items {
        if let Some(check) = by_id.get(item.id.as_str()) {
            item.signature_checked = check.checked;
            item.not_apple_signed = item.not_apple_signed || check.not_apple_signed;
            if let Some(owner) = &check.owner {
                item.owner = owner.clone();
                item.is_tinysift = is_tinysift(owner);
            }
        }
    }
    sort_items(&mut report.items);
}

/// Both steps, for the CLI: the full list with Apple's items gone.
pub fn list(env: &Env, cache: &SignatureCache) -> LoginItemsReport {
    let mut report = discover(env);
    let checks = check_signatures(&report, env.runner, cache);
    apply_checks(&mut report, &checks);
    report
}
