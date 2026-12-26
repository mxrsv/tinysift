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
//! the folder of the manifest beside the output. A linked git worktree is still
//! a project but is flagged [`Project::linked_worktree`], so the app can hide it
//! while it shows that worktree's own row and show it otherwise.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use crate::clean::providers::build_folders::manifest_of;
use crate::clean::providers::project_activity::{full_activity, ActivitySource as Act};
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

/// Why core never ticks an output folder for the user, however long its
/// project slept.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UntickedReason {
    /// Its files were changed after the install that wrote them.
    EditedInside,
    /// Nothing brings it back quickly or exactly.
    HardToRestore,
    /// A background job or a linked command may need it.
    JobMayNeedIt,
}

/// What made an output folder.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub enum Source {
    /// A build folder beside its project's manifest (`node_modules`, `target`, ...).
    #[default]
    BuildFolder,
    /// A folder of Xcode's DerivedData, with the workspace its `info.plist`
    /// names (`None` when it names none). The project is the folder holding
    /// that workspace; a workspace that is gone leaves the folder on its own.
    DerivedData(Option<PathBuf>),
}

/// The workspace a DerivedData folder was built for: `WorkspacePath` in its `info.plist`.
pub fn derived_data_workspace(folder: &Path) -> Option<PathBuf> {
    crate::plist::read_string(&folder.join("info.plist"), "WorkspacePath").map(PathBuf::from)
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
    /// Core found a reason never to tick it for the user.
    pub unticked: Option<UntickedReason>,
    pub source: Source,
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
    /// Why it is not ticked for the user even while the project sleeps. `None`
    /// for a kept folder, which has nothing to tick.
    pub unticked: Option<UntickedReason>,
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
    /// The root is a linked git worktree (see [`is_linked_worktree`]).
    pub linked_worktree: bool,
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
    // Output folders by project root, each with the folder holding its project's manifest (`None`: no project).
    let mut by_root: BTreeMap<PathBuf, Vec<(ProjectOutput, Option<PathBuf>)>> = BTreeMap::new();
    let offered = outputs.into_iter().map(|o| (Some(o), None));
    let refused = kept
        .into_iter()
        .map(|(path, why)| (None, Some((path, why))));
    for (offered, refused) in offered.chain(refused) {
        let (path, source, output) = match (offered, refused) {
            (Some(o), _) => (
                o.path.clone(),
                o.source,
                ProjectOutput {
                    key: Some(o.key),
                    kind: String::new(),
                    path: o.path,
                    size: o.size,
                    kept: None,
                    in_use_by: o.in_use_by,
                    unticked: o.unticked,
                },
            ),
            (_, Some((path, why))) => (
                path.clone(),
                Source::BuildFolder,
                ProjectOutput {
                    key: None,
                    kind: String::new(),
                    path,
                    size: 0,
                    kept: Some(why),
                    in_use_by: None,
                    unticked: None,
                },
            ),
            _ => continue,
        };
        let mut output = output;
        let (root, manifest_dir) = match source {
            Source::BuildFolder => {
                // Output its tool proves may have no project manifest beside or
                // above it (a removed worktree's, a Unity project's).
                let Some(manifest_dir) = project_manifest_dir(&path)
                    .filter(|dir| inside_repository(dir, &path))
                    .or_else(|| {
                        // Loose scripts each have a cache, and are no project.
                        let own = output.key.is_some() && !path.ends_with("__pycache__");
                        path.parent().filter(|_| own).map(Path::to_path_buf)
                    })
                else {
                    continue;
                };
                output.kind = path
                    .strip_prefix(&manifest_dir)
                    .map_or_else(|_| String::new(), |rel| rel.display().to_string());
                (project_root(&manifest_dir), Some(manifest_dir))
            }
            Source::DerivedData(workspace) => {
                "DerivedData".clone_into(&mut output.kind);
                let dir = workspace.filter(|w| w.exists()).and_then(|w| {
                    project_manifest_dir(&w).or_else(|| w.parent().map(Path::to_path_buf))
                });
                match dir {
                    Some(dir) => (project_root(&dir), Some(dir)),
                    // The workspace is gone: its build data stands alone, with no activity to read.
                    None => (path, None),
                }
            }
        };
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
        let manifest = outs
            .iter()
            .filter_map(|(_, dir)| dir.as_deref())
            .find_map(project_manifest_in)
            .or_else(|| outs.iter().find_map(|(o, _)| manifest_of(&o.path)));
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
            linked_worktree: is_linked_worktree(&root),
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

/// Whether the manifest folder `dir` belongs to the same project as `output`
/// below it: not above the repository that holds the output, nor the home.
fn inside_repository(dir: &Path, output: &Path) -> bool {
    let home = crate::clean::providers::home();
    let project = output.parent().unwrap_or(output);
    home.is_none_or(|home| dir != home)
        && repository_root_of(project).is_none_or(|root| dir.starts_with(root))
}

fn source_of(source: Act) -> ActivitySource {
    match source {
        Act::Manifest => ActivitySource::Manifest,
        Act::Commit => ActivitySource::Commit,
        Act::Uncommitted => ActivitySource::Uncommitted,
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
    // A DerivedData folder on its own is `<Name>-<28 letters>`: show the name.
    if root
        .parent()
        .and_then(Path::file_name)
        .is_some_and(|n| n == "DerivedData")
    {
        return strip_derived_hash(&leaf).to_string();
    }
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

/// A linked git worktree: `.git` is a file whose `gitdir:` (absolute, or
/// relative to the root) names an admin folder holding a `commondir` file. A
/// submodule's `.git/modules/<x>` has none, so it is not flagged.
pub(crate) fn is_linked_worktree(root: &Path) -> bool {
    let git = root.join(".git");
    if !std::fs::symlink_metadata(&git).is_ok_and(|m| m.is_file()) {
        return false;
    }
    let Ok(text) = std::fs::read_to_string(&git) else {
        return false;
    };
    let Some(dir) = text.trim().strip_prefix("gitdir:").map(str::trim) else {
        return false;
    };
    if dir.is_empty() {
        return false;
    }
    // `join` keeps an absolute `dir` as is and resolves a relative one against the root.
    let admin = root.join(dir);
    std::fs::symlink_metadata(admin.join("commondir")).is_ok_and(|m| m.is_file())
}

/// `App-bnyswwcghtwwjofbfeqbdwvxkpgs` → `App`.
fn strip_derived_hash(folder: &str) -> &str {
    match folder.rsplit_once('-') {
        Some((name, hash)) if hash.len() == 28 && hash.bytes().all(|b| b.is_ascii_lowercase()) => {
            name
        }
        _ => folder,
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
    use crate::clean::providers::project_activity::test_support::{git_args, no_filters};
    use crate::clean::providers::project_activity::{GIT, STATUS};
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
            unticked: None,
            source: Source::BuildFolder,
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

    /// Writes the `.git` file of a linked worktree at `dir`, with the admin
    /// folder (and its `commondir`) a real `git worktree add` leaves in `common`.
    fn link_worktree(common: &Path, dir: &Path) {
        let admin = common.join("worktrees").join(dir.file_name().unwrap());
        fs::create_dir_all(&admin).unwrap();
        fs::write(admin.join("commondir"), "../..\n").unwrap();
        fs::write(dir.join(".git"), format!("gitdir: {}\n", admin.display())).unwrap();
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

    #[test]
    fn only_an_admin_folder_with_commondir_makes_a_linked_worktree() {
        let root = tempdir("linked");
        let main = root.join("storefront");
        let oslo = root.join("workspaces/storefront/oslo");
        fs::create_dir_all(&oslo).unwrap();
        link_worktree(&main.join(".git"), &oslo);
        assert!(is_linked_worktree(&oslo));
        assert!(!is_linked_worktree(&main));
        // A submodule's `.git` file points into `modules`, which has no `commondir`.
        let sub = root.join("sub");
        fs::create_dir_all(root.join(".git/modules/sub")).unwrap();
        fs::create_dir_all(&sub).unwrap();
        fs::write(sub.join(".git"), "gitdir: ../.git/modules/sub\n").unwrap();
        assert!(!is_linked_worktree(&sub));
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn a_relative_gitdir_resolves_against_the_root() {
        let root = tempdir("relative");
        let main = root.join("storefront");
        let oslo = root.join("oslo");
        let admin = main.join(".git/worktrees/oslo");
        fs::create_dir_all(&admin).unwrap();
        fs::create_dir_all(&oslo).unwrap();
        fs::write(admin.join("commondir"), "../..\n").unwrap();
        fs::write(
            oslo.join(".git"),
            "gitdir: ../storefront/.git/worktrees/oslo\n",
        )
        .unwrap();
        assert!(is_linked_worktree(&oslo));
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn a_linked_worktree_beside_its_main_checkout_is_its_own_flagged_project() {
        let root = tempdir("beside");
        // The main folder carries no `.git` here so no git call is needed to read its activity.
        let main = js_project(&root, "storefront");
        let oslo = js_project(&root, "workspaces/storefront/oslo");
        // The common git folder sits apart so the main folder stays outside git.
        link_worktree(&root.join("storefront.git"), &oslo);
        let outputs = vec![
            output(&main, "node_modules", 900),
            output(&oslo, "node_modules", 800),
            output(&oslo, ".next", 50),
        ];
        let kept = vec![(oslo.join("target"), "in use".to_string())];
        // The worktree is in git, so its activity is read through a mocked git.
        let log = git_args(&oslo, &["log", "-1", "--format=%ct", "--", "."]);
        let status = git_args(&oslo, &STATUS);
        let log: Vec<&str> = log.iter().map(String::as_str).collect();
        let status: Vec<&str> = status.iter().map(String::as_str).collect();
        let runner = no_filters(MockRunner::new(), &oslo)
            .with_exit(GIT, &log, 0, &format!("{}\n", now_secs()))
            .with_exit(GIT, &status, 0, "");
        let projects = build(outputs, kept, &runner, &ScanContext::unchecked()).unwrap();
        assert_eq!(projects.len(), 2);
        assert_eq!(projects[0].root, main);
        assert!(!projects[0].linked_worktree);
        assert_eq!(projects[0].total_bytes, 900);
        assert_eq!(projects[1].root, oslo);
        assert!(projects[1].linked_worktree);
        assert_eq!(projects[1].name, "storefront · oslo");
        assert_eq!(projects[1].total_bytes, 850);
        assert_eq!(projects[1].outputs.len(), 3);
        let _ = fs::remove_dir_all(&root);
    }

    fn derived(root: &Path, name: &str, workspace: Option<&Path>, size: u64) -> OutputInput {
        let path = root.join("DerivedData").join(name);
        fs::create_dir_all(&path).unwrap();
        OutputInput {
            key: format!("k-{name}"),
            path,
            size,
            in_use_by: None,
            unticked: None,
            source: Source::DerivedData(workspace.map(Path::to_path_buf)),
        }
    }

    #[test]
    fn a_projects_derived_data_joins_the_rest_of_its_output() {
        let root = tempdir("derived-join");
        let shop = js_project(&root, "mobile-shop");
        let workspace = shop.join("Shop.xcodeproj");
        fs::create_dir_all(&workspace).unwrap();
        let outputs = vec![
            output(&shop, "node_modules", 100),
            derived(
                &root,
                "Shop-abcdefghijklmnopqrstuvwxyzab",
                Some(&workspace),
                400,
            ),
        ];
        let projects = build(
            outputs,
            vec![],
            &MockRunner::new(),
            &ScanContext::unchecked(),
        )
        .unwrap();
        assert_eq!(projects.len(), 1);
        assert_eq!(projects[0].name, "mobile-shop");
        assert_eq!(projects[0].total_bytes, 500);
        let kinds: Vec<_> = projects[0]
            .outputs
            .iter()
            .map(|o| o.kind.as_str())
            .collect();
        assert_eq!(kinds, ["DerivedData", "node_modules"]);
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn derived_data_whose_workspace_is_gone_stands_alone_and_never_sleeps() {
        let root = tempdir("derived-orphan");
        let gone = root.join("deleted/Old.xcodeproj");
        let outputs = vec![
            derived(&root, "Old-abcdefghijklmnopqrstuvwxyzab", Some(&gone), 70),
            derived(&root, "ModuleCache.noindex", None, 5),
        ];
        let projects = build(
            outputs,
            vec![],
            &MockRunner::new(),
            &ScanContext::unchecked(),
        )
        .unwrap();
        let names: Vec<_> = projects.iter().map(|p| p.name.as_str()).collect();
        assert_eq!(names, ["Old", "ModuleCache.noindex"]);
        assert!(projects.iter().all(|p| !p.activity_proven && !p.sleeping));
        assert!(projects
            .iter()
            .all(|p| p.activity_source == ActivitySource::Unknown));
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn output_with_no_manifest_around_it_is_a_project_of_its_folder() {
        let root = tempdir("nomanifest");
        let gone = root.join("gone");
        let mut library = output(&gone, "Library", 7);
        library.unticked = Some(UntickedReason::HardToRestore);
        let kept = vec![(root.join("other/dist"), "why".to_string())];
        let runner = MockRunner::new();
        let loose = output(&root.join("scripts"), "__pycache__", 1);
        let projects = build(
            vec![library, loose],
            kept,
            &runner,
            &ScanContext::unchecked(),
        )
        .unwrap();
        assert_eq!(
            projects.len(),
            1,
            "a kept folder or a loose cache makes no project"
        );
        assert_eq!(
            (projects[0].root.as_path(), projects[0].total_bytes),
            (gone.as_path(), 7)
        );
        assert_eq!(projects[0].outputs[0].kind, "Library");
        assert_eq!(
            projects[0].outputs[0].unticked,
            Some(UntickedReason::HardToRestore)
        );
        assert!(!projects[0].sleeping);
        let _ = fs::remove_dir_all(&root);
    }
}
