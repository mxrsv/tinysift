//! The Projects page's records: the build output of the last scan, grouped by
//! project with each project's activity read in full. Read-only like the
//! worktree queries, so it takes no slot of the operation gate; every output
//! folder stays an ordinary clean candidate, so preview, consent and the busy
//! gate are the ones Smart Clean uses.

use std::path::PathBuf;
use std::sync::Arc;

use tiny_core::clean::projects::{
    self, derived_data_workspace, ActivitySource, OutputInput, Project, Source, UntickedReason,
};
use tiny_core::clean::scan_context::ScanContext;

use super::{app_runner, CleanScope, FfiCleanCategory, FfiEvidence};
use crate::session::CancellationToken;
use crate::{FfiError, TinySession};

/// The categories whose folders a project owns.
pub(super) const PROJECT_CATEGORIES: [&str; 5] = [
    "node-modules",
    "rust-targets",
    "build-folders",
    "python-caches",
    "xcode-derived",
];

/// Where a project's last activity came from.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiActivitySource {
    Manifest,
    Commit,
    Uncommitted,
    Unknown,
}

/// Why an output folder is never ticked for the user, however long its project
/// slept.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiUntickedReason {
    /// Its files were changed after the install that wrote them.
    EditedInside,
    /// Nothing brings it back quickly or exactly.
    HardToRestore,
    /// A background job or a linked command may need it.
    JobMayNeedIt,
}

impl From<UntickedReason> for FfiUntickedReason {
    fn from(reason: UntickedReason) -> Self {
        match reason {
            UntickedReason::EditedInside => Self::EditedInside,
            UntickedReason::HardToRestore => Self::HardToRestore,
            UntickedReason::JobMayNeedIt => Self::JobMayNeedIt,
        }
    }
}

/// The one reason a folder's row has room for: the loss that is hardest to
/// undo first.
fn unticked_reason(evidence: &[FfiEvidence]) -> Option<UntickedReason> {
    [
        (FfiEvidence::EditedInside, UntickedReason::EditedInside),
        (FfiEvidence::HardToRestore, UntickedReason::HardToRestore),
        (FfiEvidence::JobMayNeedIt, UntickedReason::JobMayNeedIt),
    ]
    .into_iter()
    .find(|(fact, _)| evidence.contains(fact))
    .map(|(_, reason)| reason)
}

/// One output folder of a project: cleanable (`candidate_id` set) or kept
/// (`kept_reason` set, no candidate, nothing to tick).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiProjectOutput {
    pub candidate_id: Option<String>,
    pub path: String,
    /// The folder relative to its manifest folder (`node_modules`, `ios/Pods`).
    pub kind: String,
    pub size_bytes: u64,
    pub kept_reason: Option<String>,
    pub in_use_by: Option<String>,
    /// Set when it is never ticked for the user, however long the project slept.
    #[uniffi(default = None)]
    pub unticked: Option<FfiUntickedReason>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiProject {
    pub root: String,
    pub name: String,
    pub git_root: Option<String>,
    /// Largest first; kept folders last.
    pub outputs: Vec<FfiProjectOutput>,
    /// The cleanable folders' sizes added up.
    pub total_bytes: u64,
    /// Unix seconds of the newest activity; `None` when none could be read.
    pub last_activity_at: Option<i64>,
    pub activity_source: FfiActivitySource,
    /// No activity for 90 days and git answered.
    pub sleeping: bool,
    /// Git answered: false outside git or when git timed out.
    pub activity_proven: bool,
    /// The root is a linked git worktree; the app hides it only while it shows that worktree's own row.
    pub linked_worktree: bool,
}

impl From<ActivitySource> for FfiActivitySource {
    fn from(source: ActivitySource) -> Self {
        match source {
            ActivitySource::Manifest => Self::Manifest,
            ActivitySource::Commit => Self::Commit,
            ActivitySource::Uncommitted => Self::Uncommitted,
            ActivitySource::Unknown => Self::Unknown,
        }
    }
}

impl From<Project> for FfiProject {
    fn from(project: Project) -> Self {
        let text = |path: PathBuf| path.to_string_lossy().into_owned();
        Self {
            root: text(project.root),
            name: project.name,
            git_root: project.git_root.map(text),
            outputs: project
                .outputs
                .into_iter()
                .map(|o| FfiProjectOutput {
                    candidate_id: o.key,
                    path: text(o.path),
                    kind: o.kind,
                    size_bytes: o.size,
                    kept_reason: o.kept,
                    in_use_by: o.in_use_by,
                    unticked: o.unticked.map(Into::into),
                })
                .collect(),
            total_bytes: project.total_bytes,
            last_activity_at: project.last_activity_at,
            activity_source: project.activity_source.into(),
            sleeping: project.sleeping,
            activity_proven: project.activity_proven,
            linked_worktree: project.linked_worktree,
        }
    }
}

/// The project categories' candidates and refusals in `categories`.
fn inputs(categories: &[FfiCleanCategory]) -> (Vec<OutputInput>, Vec<(PathBuf, String)>) {
    let mut outputs = Vec::new();
    let mut kept = Vec::new();
    for category in categories
        .iter()
        .filter(|c| PROJECT_CATEGORIES.contains(&c.id.as_str()))
    {
        let derived = category.id == "xcode-derived";
        outputs.extend(category.candidates.iter().map(|c| {
            let path = PathBuf::from(&c.path);
            OutputInput {
                key: c.id.clone(),
                size: c.size_bytes,
                in_use_by: c.in_use_by.clone(),
                unticked: unticked_reason(&c.evidence),
                source: if derived {
                    Source::DerivedData(derived_data_workspace(&path))
                } else {
                    Source::BuildFolder
                },
                path,
            }
        }));
        // Only a folder git tracks files in, or one core will not move, is kept
        // output; the refusals that name no project folder are dropped there.
        kept.extend(
            category
                .refused
                .iter()
                .map(|r| (PathBuf::from(&r.path), r.reason.clone())),
        );
    }
    (outputs, kept)
}

#[uniffi::export]
impl TinySession {
    /// The Projects page's last scan (`clean_discover_page`) of build output
    /// (`node-modules`, `rust-targets`, `build-folders`, `python-caches`)
    /// grouped by project, largest first, with each project's last activity
    /// and whether it sleeps (untouched for 90 days). Returns nothing before
    /// that page has scanned; Smart Clean's scans never feed it. Reads git, so it can take a
    /// while on a Mac with many repositories: pass a token to cancel it
    /// (`Cancelled`). Takes no operation gate; scans and removal are
    /// unaffected.
    pub fn clean_projects(
        &self,
        token: Arc<CancellationToken>,
    ) -> Result<Vec<FfiProject>, FfiError> {
        let (outputs, kept) = {
            let state = self.clean_state();
            match state.slot(CleanScope::Projects).discovery_ref() {
                Some(discovery) => inputs(discovery.categories()),
                None => return Ok(Vec::new()),
            }
        };
        let runner = app_runner();
        let ctx = ScanContext::worker(Some(token.flag()));
        let projects =
            projects::build(outputs, kept, runner.as_ref(), &ctx).map_err(FfiError::from)?;
        token.check()?;
        Ok(projects.into_iter().map(Into::into).collect())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::{FfiCleanCandidate, FfiRefusedPath, FfiRisk};

    fn category(
        id: &str,
        candidates: &[(&str, &str)],
        refused: &[(&str, &str)],
    ) -> FfiCleanCategory {
        let mut c = FfiCleanCategory {
            id: id.into(),
            label: id.into(),
            inclusion_reason: String::new(),
            family: None,
            risk: FfiRisk::Review,
            status: crate::clean::FfiCategoryStatus::Found,
            desktop_action: crate::clean::FfiDesktopAction::MoveToTrash,
            candidates: Vec::new(),
            total_bytes: 0,
            unreadable: Vec::new(),
            refused: Vec::new(),
            comes_back: None,
            section: None,
            needs_admin: false,
            prunes: false,
            held: Vec::new(),
            locked: Vec::new(),
        };
        c.candidates = candidates
            .iter()
            .map(|(cid, path)| FfiCleanCandidate {
                id: (*cid).into(),
                path: (*path).into(),
                size_bytes: 10,
                unreadable_entries: 0,
                risk: FfiRisk::Review,
                evidence: Vec::new(),
                size_is_upper_bound: false,
                in_use_by: None,
            })
            .collect();
        c.refused = refused
            .iter()
            .map(|(path, reason)| FfiRefusedPath {
                path: (*path).into(),
                reason: (*reason).into(),
                needs_access: false,
            })
            .collect();
        c
    }

    #[test]
    fn only_the_project_categories_feed_the_projects_page() {
        let categories = [
            category(
                "node-modules",
                &[("d1-0", "/p/a/node_modules")],
                &[("/p/a/dist", "git tracks files inside it")],
            ),
            category("python-caches", &[("d1-1", "/p/a/.venv")], &[]),
            category("user-caches", &[("d1-2", "/Users/x/Library/Caches/y")], &[]),
        ];
        let (outputs, kept) = inputs(&categories);
        let keys: Vec<_> = outputs.iter().map(|o| o.key.as_str()).collect();
        assert_eq!(keys, ["d1-0", "d1-1"]);
        assert_eq!(
            kept,
            [(
                PathBuf::from("/p/a/dist"),
                "git tracks files inside it".to_string()
            )]
        );
    }

    #[test]
    fn output_core_never_ticks_says_why() {
        let mut found = category(
            "build-folders",
            &[
                ("d1-0", "/p/a/.next"),
                ("d1-1", "/p/a/vendor"),
                ("d1-2", "/p/a/deps"),
                ("d1-3", "/p/a/dist"),
            ],
            &[],
        );
        found.candidates[0].evidence = vec![FfiEvidence::NotGitRepo];
        found.candidates[1].evidence = vec![FfiEvidence::HardToRestore];
        found.candidates[2].evidence = vec![FfiEvidence::HardToRestore, FfiEvidence::EditedInside];
        found.candidates[3].evidence = vec![FfiEvidence::JobMayNeedIt];
        let (outputs, _) = inputs(&[found]);
        let unticked: Vec<_> = outputs.iter().map(|o| o.unticked).collect();
        assert_eq!(
            unticked,
            [
                None,
                Some(UntickedReason::HardToRestore),
                Some(UntickedReason::EditedInside),
                Some(UntickedReason::JobMayNeedIt)
            ]
        );
    }

    #[test]
    fn a_project_reaches_swift_with_its_candidate_ids_and_kept_folders() {
        let project = Project {
            root: "/p/a".into(),
            name: "a".into(),
            git_root: Some("/p/a".into()),
            outputs: vec![
                tiny_core::clean::projects::ProjectOutput {
                    key: Some("d1-0".into()),
                    path: "/p/a/node_modules".into(),
                    kind: "node_modules".into(),
                    size: 10,
                    kept: None,
                    in_use_by: None,
                    unticked: Some(UntickedReason::JobMayNeedIt),
                },
                tiny_core::clean::projects::ProjectOutput {
                    key: None,
                    path: "/p/a/dist".into(),
                    kind: "dist".into(),
                    size: 0,
                    kept: Some("git tracks files inside it".into()),
                    in_use_by: None,
                    unticked: None,
                },
            ],
            total_bytes: 10,
            last_activity_at: Some(1),
            activity_source: ActivitySource::Commit,
            sleeping: true,
            activity_proven: true,
            linked_worktree: false,
        };
        let ffi = FfiProject::from(project);
        assert_eq!(ffi.outputs[0].candidate_id.as_deref(), Some("d1-0"));
        assert_eq!(
            ffi.outputs[0].unticked,
            Some(FfiUntickedReason::JobMayNeedIt)
        );
        assert_eq!(ffi.outputs[1].candidate_id, None);
        assert_eq!(
            ffi.outputs[1].kept_reason.as_deref(),
            Some("git tracks files inside it")
        );
        assert_eq!(ffi.activity_source, FfiActivitySource::Commit);
        assert!(ffi.sleeping && ffi.activity_proven);
    }
}
