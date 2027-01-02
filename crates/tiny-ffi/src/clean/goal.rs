//! The space goal for the app: the candidates of the last Clean scan go to
//! core's `select_for_goal`, and the keys it returns are what Swift ticks.
//! Swift never sorts or picks. Read-only like `clean_projects`: it takes no
//! slot of the operation gate and changes no scan result.

use std::collections::{HashMap, HashSet};

use tiny_core::clean::goal::{select_for_goal, GoalCandidate};
use tiny_core::clean::protection::Matcher;
use tiny_core::clean::types::Evidence;

use super::projects::PROJECT_CATEGORIES;
use super::protection::guards;
use super::{CleanScope, FfiDeleteMode, FfiDesktopAction, FfiProject};
use crate::{FfiError, TinySession};

/// What the goal decided, for the page to stage and explain.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiGoalSelection {
    /// Candidate IDs to tick, in price order.
    pub candidate_ids: Vec<String>,
    /// The sizes of those candidates added up: bytes deleted for good in the
    /// run. The preview's `bytes_to_free` is the figure to trust once staged.
    pub sure_bytes: u64,
    /// The gap that was asked for.
    pub gap_bytes: u64,
    /// Bytes still missing; zero when reached.
    pub shortfall_bytes: u64,
    /// Category IDs taken beyond what starts ticked, for the confirmation.
    pub beyond_default_categories: Vec<String>,
    /// Bytes that free space only after the Trash is emptied.
    pub after_trash_bytes: u64,
    /// The delete mode is Trash, so nothing counts.
    pub trash_mode: bool,
    /// No Projects result was given, so none of it counts.
    pub projects_missing: bool,
    /// The gap is zero: enough free space already.
    pub already_enough: bool,
}

/// Newest dated fact among a candidate's evidence, Unix seconds.
fn last_used(evidence: &[Evidence]) -> Option<i64> {
    evidence
        .iter()
        .filter_map(|e| match e {
            Evidence::Modified { at }
            | Evidence::LastOpened { at }
            | Evidence::LastCommit { at }
            | Evidence::ManifestModified { at, .. } => Some(*at),
            _ => None,
        })
        .max()
}

/// Candidates whose path is, holds or sits inside another candidate's path.
/// Their sizes would count twice or carry along unselected items, so the goal
/// leaves them out.
fn overlapping(paths: &HashMap<&str, &std::path::Path>) -> HashSet<String> {
    let mut sorted: Vec<(&str, &std::path::Path)> = paths.iter().map(|(k, v)| (*k, *v)).collect();
    sorted.sort_by(|a, b| a.1.cmp(b.1));
    let mut out = HashSet::new();
    let mut root: Option<(&str, &std::path::Path)> = None;
    for (key, path) in sorted {
        match root {
            Some((root_key, root_path)) if path.starts_with(root_path) => {
                out.insert(root_key.to_string());
                out.insert(key.to_string());
            }
            _ => root = Some((key, path)),
        }
    }
    out
}

#[uniffi::export]
impl TinySession {
    /// Picks the removals of the last home scan that reach `gap_bytes` of
    /// free space at the lowest price (`docs/internals/clean.md#the-space-goal`).
    /// `starts_ticked` is taken first: the page's selection, or what it would
    /// rather suggest beyond it. `among` comes after, and only for what
    /// downloads again. Nothing outside both is ever picked, so a suggestion
    /// never names an item its page would not tick. `projects` is the
    /// Projects page's result, or `None` when it has none this session, in
    /// which case no build output counts. Nothing held by a process, kept by
    /// a rule, private-looking, report-only, administrator-only, bound for
    /// the Trash or overlapping another candidate is ever picked.
    pub fn clean_goal(
        &self,
        gap_bytes: u64,
        starts_ticked: Vec<String>,
        among: Vec<String>,
        mode: FfiDeleteMode,
        projects: Option<Vec<FfiProject>>,
    ) -> Result<FfiGoalSelection, FfiError> {
        // Rules read before the state lock (lock order).
        let policy = self.load_policy()?;
        let matcher = Matcher::new();
        let ticked: HashSet<String> = starts_ticked.into_iter().collect();
        let offered: HashSet<String> = among.into_iter().collect();
        // By path: the Projects result comes from that page's own scan (`clean_projects`), whose
        // candidate IDs are not the home's.
        let mut project_of: HashMap<String, (bool, Option<i64>)> = HashMap::new();
        for project in projects.iter().flatten() {
            for output in &project.outputs {
                project_of.insert(
                    output.path.clone(),
                    (project.sleeping, project.last_activity_at),
                );
            }
        }
        let state = self.clean_state();
        let discovery = state
            .slot(CleanScope::Home)
            .discovery_ref()
            .ok_or_else(|| FfiError::PreviewInvalid {
                detail: "no current discovery; scan again".into(),
            })?;
        let paths: HashMap<&str, &std::path::Path> = discovery
            .candidates
            .iter()
            .map(|(id, c)| (id.as_str(), c.item.path.as_path()))
            .collect();
        let overlap = overlapping(&paths);
        let mut list = Vec::new();
        for category in discovery.categories() {
            let is_project = PROJECT_CATEGORIES.contains(&category.id.as_str());
            // A project's build output needs the Projects result; a tool that
            // only prunes frees "up to", never a sure byte.
            if (is_project && projects.is_none()) || category.prunes {
                continue;
            }
            for found in &category.candidates {
                let Some(stored) = discovery.candidates.get(&found.id) else {
                    continue;
                };
                let named = ticked.contains(&found.id) || offered.contains(&found.id);
                if !named || overlap.contains(&found.id) {
                    continue;
                }
                let kept = stored.item.path.is_absolute()
                    && !guards(&policy, &policy.evaluate(&matcher, &stored.item.path)).is_empty();
                let (sleeping_project, project_last) = project_of
                    .get(stored.item.path.to_string_lossy().as_ref())
                    .copied()
                    .unwrap_or((false, None));
                list.push(GoalCandidate {
                    key: found.id.clone(),
                    item: stored.item.clone(),
                    tool: stored.tool,
                    preselected: ticked.contains(&found.id),
                    held: found.in_use_by.is_some(),
                    kept,
                    report_only: matches!(
                        stored.desktop_action,
                        FfiDesktopAction::ReportOnly { .. } | FfiDesktopAction::EmptyTrash
                    ),
                    needs_admin: category.needs_admin
                        || stored.desktop_action == FfiDesktopAction::DeleteAsAdministrator,
                    sleeping_project,
                    last_used: project_last.or_else(|| last_used(&stored.item.evidence)),
                });
            }
        }
        drop(state);
        let picked = select_for_goal(&list, gap_bytes, mode.into(), projects.is_some());
        Ok(FfiGoalSelection {
            candidate_ids: picked.keys,
            sure_bytes: picked.sure_bytes,
            gap_bytes: picked.gap,
            shortfall_bytes: picked.shortfall,
            beyond_default_categories: picked.beyond_default,
            after_trash_bytes: picked.after_trash_bytes,
            trash_mode: picked.trash_mode,
            projects_missing: picked.projects_missing,
            already_enough: picked.already_enough,
        })
    }
}

#[cfg(test)]
mod tests;
