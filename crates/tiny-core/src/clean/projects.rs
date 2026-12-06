//! Projects: the build output a scan found, grouped by the project that made it.
//!
//! The Projects page lists one row per project: how much build output it holds,
//! when it was last touched and whether it sleeps (untouched for
//! [`PROJECT_SLEEP_DAYS`]). Nothing here finds or removes a folder: the output
//! folders are ordinary clean candidates (`node-modules`, `rust-targets`,
//! `build-folders`, `python-caches`), so preview, consent and the busy gate are
//! unchanged. This module groups what those categories offered and refused,
//! and reads each project's activity in full ([`full_activity`]), without the
//! early exits the idle rule takes.
//!
//! A project is the git work tree holding the output (an agent worktree is its
//! own project), or, outside git or when the work tree is not inside the home,
//! the folder of the manifest beside the output.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use crate::clean::providers::project_activity::{full_activity, ActivitySource as Source};
use crate::clean::providers::{project_manifest_dir, project_manifest_in, repository_root_of};
use crate::clean::scan_context::ScanContext;
use crate::error::Result;
use crate::runner::CommandRunner;

/// A project is sleeping when nothing touched it for this many days: no
/// manifest edit, no commit and no uncommitted change. Independent of the idle
/// setting the rest of Clean uses.
pub const PROJECT_SLEEP_DAYS: u64 = 90;
const SECS_PER_DAY: i64 = 86_400;

/// Where a project's last activity came from.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ActivitySource {
    /// The manifest edit is the newest fact, or the only one (outside git).
    Manifest,
    /// The last commit of the work tree.
    Commit,
    /// The work tree holds uncommitted changes: active now.
    Uncommitted,
    /// Nothing could be read.
    Unknown,
}

/// One output folder a category offered.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OutputInput {
    /// Caller's key for the clean candidate (the FFI's candidate ID).
    pub key: String,
    pub path: PathBuf,
    pub size: u64,
    /// The process that held the folder at the scan, if any.
    pub in_use_by: Option<String>,
}

/// One output folder of a project: offered (cleanable) or kept.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProjectOutput {
    /// `Some` for an offered folder; `None` for a kept one (no candidate).
    pub key: Option<String>,
    pub path: PathBuf,
    /// The folder's name, relative to its manifest folder (`node_modules`, `ios/Pods`).
    pub kind: String,
    /// Zero for a kept folder: nothing sized it.
    pub size: u64,
    /// Why core will not move it, for a kept folder.
    pub kept: Option<String>,
    pub in_use_by: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Project {
    pub root: PathBuf,
    pub name: String,
    pub git_root: Option<PathBuf>,
    /// Largest first; kept folders last.
    pub outputs: Vec<ProjectOutput>,
    /// The offered folders' sizes added up.
    pub total_bytes: u64,
    /// Unix seconds of the newest activity; `None` when nothing could be read.
    pub last_activity_at: Option<i64>,
    pub activity_source: ActivitySource,
    /// No activity for [`PROJECT_SLEEP_DAYS`], and git answered.
    pub sleeping: bool,
    /// Git answered, so a sleeping flag can be trusted: false outside git, or
    /// when git timed out or could not be asked.
    pub activity_proven: bool,
}

/// Groups `outputs` (offered) and `kept` (refused with a reason) by project and
/// reads each project's activity. Projects come back largest build output
/// first. `Err` only when git cannot run at all for a project in a work tree.
pub fn build(
    outputs: Vec<OutputInput>,
    kept: Vec<(PathBuf, String)>,
    runner: &dyn CommandRunner,
    ctx: &ScanContext<'_>,
) -> Result<Vec<Project>> {
    build_at(outputs, kept, runner, ctx, now_secs())
}

fn build_at(
    outputs: Vec<OutputInput>,
    kept: Vec<(PathBuf, String)>,
    runner: &dyn CommandRunner,
    ctx: &ScanContext<'_>,
    now: i64,
) -> Result<Vec<Project>> {
    let mut by_root: BTreeMap<PathBuf, Vec<(ProjectOutput, PathBuf)>> = BTreeMap::new();
    let offered = outputs.into_iter().map(|o| (Some(o), None));
    let refused = kept
        .into_iter()
        .map(|(path, why)| (None, Some((path, why))));
    for (offered, refused) in offered.chain(refused) {
        let (path, output) = match (offered, refused) {
            (Some(o), _) => (
                o.path.clone(),
                ProjectOutput {
                    key: Some(o.key),
                    kind: String::new(),
                    path: o.path,
                    size: o.size,
                    kept: None,
                    in_use_by: o.in_use_by,
                },
            ),
            (_, Some((path, why))) => (
                path.clone(),
                ProjectOutput {
                    key: None,
                    kind: String::new(),
                    path,
                    size: 0,
                    kept: Some(why),
                    in_use_by: None,
                },
            ),
            _ => continue,
        };
        let Some(manifest_dir) = project_manifest_dir(&path) else {
            continue;
        };
        let root = project_root(&manifest_dir);
        let mut output = output;
        output.kind = path
            .strip_prefix(&manifest_dir)
            .map_or_else(|_| String::new(), |rel| rel.display().to_string());
        by_root
            .entry(root)
            .or_default()
            .push((output, manifest_dir));
    }
    let mut projects = Vec::with_capacity(by_root.len());
    for (root, mut outs) in by_root {
        if ctx.is_cancelled() {
            return Ok(Vec::new());
        }
        outs.sort_by(|a, b| {
            a.0.kept
                .is_some()
                .cmp(&b.0.kept.is_some())
                .then(b.0.size.cmp(&a.0.size))
                .then(a.0.path.cmp(&b.0.path))
        });
        let manifest = project_manifest_in(&outs[0].1);
        let activity = match &manifest {
            Some(manifest) => Some(full_activity(runner, manifest, ctx)?),
            None => None,
        };
        let (last, source, proven) = match activity {
            Some(a) => (a.last_at, source_of(a.source), a.proven),
            None => (None, ActivitySource::Unknown, false),
        };
        let git_root = repository_root_of(&root).map(Path::to_path_buf);
        projects.push(Project {
            name: name_of(&root),
            total_bytes: outs.iter().map(|o| o.0.size).sum(),
            outputs: outs.into_iter().map(|o| o.0).collect(),
            last_activity_at: last,
            activity_source: source,
            sleeping: is_sleeping(last, source, proven, now),
            activity_proven: proven,
            git_root,
            root,
        });
    }
    projects.sort_by(|a, b| {
        b.total_bytes
            .cmp(&a.total_bytes)
            .then(a.name.cmp(&b.name))
            .then(a.root.cmp(&b.root))
    });
    Ok(projects)
}

fn source_of(source: Source) -> ActivitySource {
    match source {
        Source::Manifest => ActivitySource::Manifest,
        Source::Commit => ActivitySource::Commit,
        Source::Uncommitted => ActivitySource::Uncommitted,
    }
}

/// Sleeping: git answered, nothing is uncommitted and the last fact is more
/// than [`PROJECT_SLEEP_DAYS`] old.
pub fn is_sleeping(last: Option<i64>, source: ActivitySource, proven: bool, now: i64) -> bool {
    let Some(last) = last else { return false };
    proven
        && source != ActivitySource::Uncommitted
        && now - last > i64::try_from(PROJECT_SLEEP_DAYS).unwrap_or(i64::MAX) * SECS_PER_DAY
}

/// The project a manifest folder belongs to: its git work tree, unless that
/// reaches up to the home or above, in which case the manifest folder itself.
fn project_root(manifest_dir: &Path) -> PathBuf {
    match repository_root_of(manifest_dir) {
        // `/Users/<name>/<folder>` and deeper; a repository at the home or
        // above (a dotfiles repository) would swallow every project.
        Some(root) if root.components().count() >= 4 => root.to_path_buf(),
        _ => manifest_dir.to_path_buf(),
    }
}

/// The root's folder name; an agent worktree (`.git` is a file, under a
/// `workspaces` folder) reads `<project> · <worktree>`.
fn name_of(root: &Path) -> String {
    let leaf = root
        .file_name()
        .map_or_else(String::new, |n| n.to_string_lossy().into_owned());
    let linked = std::fs::symlink_metadata(root.join(".git")).is_ok_and(|m| m.is_file());
    let parent = root.parent();
    let under_workspaces = parent
        .and_then(Path::parent)
        .and_then(Path::file_name)
        .is_some_and(|n| n == "workspaces");
    match (linked, under_workspaces, parent.and_then(Path::file_name)) {
        (true, true, Some(project)) => format!("{} · {leaf}", project.to_string_lossy()),
        _ => leaf,
    }
}

fn now_secs() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| i64::try_from(d.as_secs()).unwrap_or(i64::MAX))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runner::test_support::MockRunner;
    use std::fs;

    fn tempdir(label: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "tiny-projects-{label}-{}",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn output(project: &Path, folder: &str, size: u64) -> OutputInput {
        let path = project.join(folder);
        fs::create_dir_all(&path).unwrap();
        OutputInput {
            key: format!("k-{folder}"),
            path,
            size,
            in_use_by: None,
        }
    }

    fn js_project(root: &Path, name: &str) -> PathBuf {
        let dir = root.join(name);
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("package.json"), "{}").unwrap();
        dir
    }

    #[test]
    fn two_outputs_of_one_manifest_folder_make_one_project() {
        let root = tempdir("group");
        let shop = js_project(&root, "storefront");
        let blog = js_project(&root, "blog");
        let outputs = vec![
            output(&shop, "node_modules", 900),
            output(&shop, ".next", 100),
            output(&blog, "node_modules", 300),
        ];
        let runner = MockRunner::new();
        let projects = build(outputs, vec![], &runner, &ScanContext::unchecked()).unwrap();
        assert_eq!(projects.len(), 2);
        assert_eq!(projects[0].name, "storefront");
        assert_eq!(projects[0].total_bytes, 1000);
        let kinds: Vec<_> = projects[0]
            .outputs
            .iter()
            .map(|o| o.kind.as_str())
            .collect();
        assert_eq!(kinds, ["node_modules", ".next"]);
        assert_eq!(projects[1].name, "blog");
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn a_project_outside_git_is_not_proven_and_never_sleeps() {
        let root = tempdir("nogit");
        let app = js_project(&root, "app");
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(400 * 86_400);
        fs::File::open(app.join("package.json"))
            .unwrap()
            .set_modified(old)
            .unwrap();
        let projects = build(
            vec![output(&app, "node_modules", 5)],
            vec![],
            &MockRunner::new(),
            &ScanContext::unchecked(),
        )
        .unwrap();
        let project = &projects[0];
        assert!(!project.activity_proven);
        assert!(!project.sleeping);
        assert_eq!(project.activity_source, ActivitySource::Manifest);
        assert!(project.last_activity_at.is_some());
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn tracked_output_is_listed_kept_with_its_reason() {
        let root = tempdir("kept");
        let app = js_project(&root, "app");
        let cleanable = output(&app, "node_modules", 50);
        let tracked = app.join("dist");
        fs::create_dir_all(&tracked).unwrap();
        let projects = build(
            vec![cleanable],
            vec![(tracked.clone(), "git tracks files inside it".to_string())],
            &MockRunner::new(),
            &ScanContext::unchecked(),
        )
        .unwrap();
        assert_eq!(projects.len(), 1);
        let outputs = &projects[0].outputs;
        assert_eq!(outputs.len(), 2);
        assert!(outputs[0].kept.is_none() && outputs[0].key.is_some());
        assert_eq!(outputs[1].path, tracked);
        assert_eq!(
            outputs[1].kept.as_deref(),
            Some("git tracks files inside it")
        );
        assert_eq!(outputs[1].key, None);
        // Kept output is not counted as cleanable.
        assert_eq!(projects[0].total_bytes, 50);
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn the_sleep_rule_flips_between_89_and_91_days_and_ignores_uncommitted_work() {
        let now = 1_900_000_000;
        let ago = |days: i64| Some(now - days * 86_400);
        let sleeps = |last, source, proven| is_sleeping(last, source, proven, now);
        assert!(!sleeps(ago(89), ActivitySource::Commit, true));
        assert!(!sleeps(ago(90), ActivitySource::Commit, true));
        assert!(sleeps(ago(91), ActivitySource::Commit, true));
        // Active work, unproven activity or no date never sleeps.
        assert!(!sleeps(ago(400), ActivitySource::Uncommitted, true));
        assert!(!sleeps(ago(400), ActivitySource::Manifest, false));
        assert!(!sleeps(None, ActivitySource::Unknown, false));
    }

    #[test]
    fn an_agent_worktree_reads_project_and_worktree() {
        let root = tempdir("worktree");
        let oslo = root.join("workspaces/storefront/oslo");
        fs::create_dir_all(&oslo).unwrap();
        fs::write(oslo.join(".git"), "gitdir: /elsewhere\n").unwrap();
        assert_eq!(name_of(&oslo), "storefront · oslo");
        let plain = root.join("workspaces/plain");
        fs::create_dir_all(&plain).unwrap();
        assert_eq!(name_of(&plain), "plain");
        let _ = fs::remove_dir_all(&root);
    }
}
