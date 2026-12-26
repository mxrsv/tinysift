use std::path::{Path, PathBuf};
use std::sync::Arc;

use crate::error::Result;

use super::build_guards::{leave_to_user, size_and_guard};
use super::project_activity::{
    assess, assess_build_output, refuse_if_may_be_needed, refuse_if_used_since, refuse_needed,
    refuse_tracked, repository_root, tracked_pycache_dirs, SafeRule,
};
use super::project_quiet::{judge, refuse_if_in_use, refuse_if_worked_in, Project};
use super::project_walk::{project_walk, Walker};
use super::{dev_search_roots, execute_per_item, is_idle, search_roots, CleanProvider};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};
use crate::options::CleanOptions;
use crate::runner::{CommandRunner, RealRunner};

pub(crate) const ID: &str = "python-caches";
const LABEL: &str = "Python __pycache__ / venv (idle)";
/// The desktop lists every project, idle or not.
const ALL_PROJECTS_LABEL: &str = "Python __pycache__ / venv";

/// Marks a virtualenv, whatever its name.
pub(crate) const VENV_CONFIG: &str = "pyvenv.cfg";
const VENV_NAMES: &[&str] = &["venv", ".venv", "env"];

pub struct PythonCaches {
    pub idle_days: u64,
    /// List every project's virtualenvs and `__pycache__` (the desktop), not only idle
    /// ones: Safe once a project in git is idle for `safe_days`, Review otherwise.
    pub all_projects: bool,
    pub safe_days: u64,
    /// Judge a `__pycache__` by `project_quiet`, a main checkout Safe after
    /// `safe_days`; off, every one is Review. A virtualenv keeps the days
    /// and is Safe only when `project_quiet` agrees.
    pub quiet: bool,
    pub search_roots: Vec<PathBuf>,
    runner: Arc<dyn CommandRunner>,
}

impl PythonCaches {
    pub fn new(idle_days: u64) -> Self {
        Self::with_runner(idle_days, Arc::new(RealRunner))
    }

    pub fn with_runner(idle_days: u64, runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            idle_days,
            all_projects: false,
            safe_days: super::project_activity::BUILD_OUTPUT_SAFE_DAYS,
            quiet: false,
            search_roots: dev_search_roots(),
            runner,
        }
    }

    /// The provider `opts` asks for: its idle days, walking `opts.root` when
    /// it names a folder.
    pub fn with_options(opts: &CleanOptions, runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            idle_days: opts.idle_days,
            all_projects: opts.all_build_output,
            safe_days: opts.build_output_safe_days,
            quiet: opts.quiet_worktrees && opts.all_build_output,
            search_roots: search_roots(opts),
            runner,
        }
    }
}

impl CleanProvider for PythonCaches {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        if self.all_projects {
            ALL_PROJECTS_LABEL
        } else {
            LABEL
        }
    }
    fn inclusion_reason(&self) -> String {
        if self.all_projects {
            return format!("__pycache__ folders and virtualenvs in your projects; Python writes them again. {}", self.safe().sentence());
        }
        format!(
            "__pycache__ folders, and virtualenvs in projects with no edits, commits or uncommitted changes for {} days",
            self.idle_days
        )
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    /// A virtualenv was offered because its project was idle, and a Safe
    /// `__pycache__` because nobody worked in its project.
    fn recheck_idle(
        &self,
        item: &CleanItem,
        run: &ScanContext<'_>,
    ) -> std::result::Result<(), String> {
        if !item.evidence.contains(&Evidence::VenvMarker) {
            let Some(folder) = item.path.parent().filter(|_| item.risk == RiskLevel::Safe) else {
                return Ok(());
            };
            let project = Project::holding(folder);
            return refuse_if_in_use(&*self.runner, project, self.safe_days, run);
        }
        let folder = item.path.parent().unwrap_or(&item.path);
        let idle = item.offered_as_idle();
        let unlisted = item.evidence.contains(&Evidence::HardToRestore);
        if unlisted && !(idle && self.quiet) {
            // No manifest says when its project was last used: only its use
            // now counts, except under the rule that asks its own file.
            return refuse_if_worked_in(Project::holding(folder));
        }
        // Without a package list its own file stands in, as in the scan.
        let manifest = python_manifest(folder)
            .or_else(|| unlisted.then(|| item.path.join(VENV_CONFIG)))
            .ok_or("its project no longer has a Python manifest")?;
        if idle {
            refuse_if_may_be_needed(&item.path, run)?;
        }
        let project = Project::of_output(&item.path, &manifest).filter(|_| self.quiet);
        let Some(project) = project else {
            return refuse_if_used_since(&*self.runner, &manifest, self.idle_days, run);
        };
        if idle {
            refuse_if_in_use(&*self.runner, project, self.safe_days, run)?;
            return refuse_if_used_since(&*self.runner, &manifest, self.safe_days, run);
        }
        // One the person ticked while a process worked there may go.
        if item.evidence.contains(&Evidence::WorkedIn) {
            return Ok(());
        }
        refuse_if_worked_in(project)
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        !self.search_roots.is_empty()
    }
    /// Holding no file git tracks, as for the other project categories.
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        // A job's `__pycache__` is written again when it runs.
        if path.file_name() == Some("__pycache__".as_ref()) {
            return refuse_tracked(&*self.runner, path);
        }
        if !is_offered_venv(path) {
            return Err("it is no longer a virtualenv".into());
        }
        refuse_needed(&*self.runner, path)
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let mut candidates = Vec::new();
        let mut tracked_pyc: std::collections::HashMap<
            PathBuf,
            Option<std::collections::HashSet<PathBuf>>,
        > = std::collections::HashMap::new();
        for root in &self.search_roots {
            for found in find_pycache(ctx, root) {
                if self.all_projects && self.pycache_is_tracked(&found, ctx, &mut tracked_pyc)? {
                    continue;
                }
                if ctx.is_cancelled() {
                    return Ok(Vec::new());
                }
                let (risk, evidence) = match found.parent().filter(|_| self.quiet) {
                    Some(folder) => {
                        let project = Project::holding(folder);
                        judge(&*self.runner, project, self.safe_days, ctx)?
                    }
                    None => (RiskLevel::Review, Vec::new()),
                };
                candidates.push((found, risk, evidence));
            }
            let venvs = if self.all_projects {
                find_venvs(ctx, root)
            } else {
                find_orphan_venv(ctx, root, self.idle_days)
            };
            for found in venvs {
                if ctx.is_cancelled() {
                    return Ok(Vec::new());
                }
                let packages = found.parent().and_then(python_manifest);
                let listed = packages.is_some();
                let manifest = packages.unwrap_or_else(|| found.join(VENV_CONFIG));
                let offered = if self.all_projects {
                    assess_build_output(&*self.runner, &found, &manifest, None, self.safe(), ctx)?
                } else {
                    assess(&*self.runner, &manifest, self.idle_days, ctx)?
                        .map(|evidence| (RiskLevel::Review, evidence))
                };
                let Some((mut risk, mut evidence)) = offered else {
                    continue;
                };
                if let Some(project) = Project::of_output(&found, &manifest).filter(|_| self.quiet)
                {
                    // Both rules hold for it: another checkout may run on it.
                    let (quiet, facts) = judge(&*self.runner, project, self.safe_days, ctx)?;
                    if quiet != RiskLevel::Safe {
                        risk = RiskLevel::Review;
                    }
                    if facts.contains(&Evidence::WorkedIn) {
                        // In use wins over outside git, as in `judge`.
                        evidence.retain(|fact| *fact != Evidence::NotGitRepo);
                    }
                    evidence.extend(facts.into_iter().filter(|fact| {
                        matches!(fact, Evidence::WorkedIn | Evidence::LastActivity { .. })
                    }));
                }
                if !listed {
                    leave_to_user(&mut risk, &mut evidence, Evidence::HardToRestore);
                }
                evidence.push(Evidence::VenvMarker);
                candidates.push((found, risk, evidence));
            }
        }
        Ok(size_and_guard(candidates, ID, self.label(), ctx))
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, ID)
    }
}

impl PythonCaches {
    /// A build does not bring a virtualenv back, so it never takes the
    /// hours of `SafeRule::Quiet`.
    fn safe(&self) -> SafeRule {
        SafeRule::Untouched {
            days: self.safe_days,
        }
    }

    /// Whether git tracks the `__pycache__` folder `found`, from one listing
    /// per repository. A repository git cannot list counts as tracking it.
    fn pycache_is_tracked(
        &self,
        found: &Path,
        ctx: &ScanContext<'_>,
        listed: &mut std::collections::HashMap<PathBuf, Option<std::collections::HashSet<PathBuf>>>,
    ) -> Result<bool> {
        let Some(repo) = found.parent().and_then(repository_root) else {
            return Ok(false);
        };
        if !listed.contains_key(repo) {
            let dirs = tracked_pycache_dirs(&*self.runner, repo, ctx)?;
            listed.insert(repo.to_path_buf(), dirs);
        }
        Ok(listed[repo]
            .as_ref()
            .is_none_or(|dirs| dirs.contains(found)))
    }
}

/// Walks `root` symlink-safe and returns every `__pycache__` dir. Manifest
/// check NOT required — pycache is always safe to delete. Virtualenvs are
/// not descended: their caches go with the venv, not as separate items.
/// `node_modules` is skipped: it is most of the tree and is listed whole.
pub fn find_pycache(ctx: &ScanContext<'_>, root: &Path) -> Vec<PathBuf> {
    // The walk's rule lives in `project_walk`'s `Walker::Pycache`.
    project_walk(ctx, root, Walker::Pycache)
}

/// Walks `root` symlink-safe and returns every venv-style dir that holds a
/// `pyvenv.cfg` and whose parent has a python manifest (pyproject.toml /
/// setup.py / requirements.txt) AND the manifest is idle. The name alone is
/// not enough: a package folder called `env/` is source code. `node_modules`
/// is skipped: it is most of the tree and is listed whole.
pub fn find_orphan_venv(ctx: &ScanContext<'_>, root: &Path, idle_days: u64) -> Vec<PathBuf> {
    // The walk's rule lives in `project_walk`'s `Walker::Venvs`.
    project_walk(ctx, root, Walker::Venvs)
        .into_iter()
        .filter(|path| {
            let manifest = path.parent().and_then(python_manifest);
            manifest.is_some_and(|manifest| is_idle(&manifest, idle_days))
        })
        .collect()
}

/// Every virtualenv in `root`, idle or not, one beside no list of its
/// packages too: nothing says how to fill it again, so it is never Safe.
pub fn find_venvs(ctx: &ScanContext<'_>, root: &Path) -> Vec<PathBuf> {
    project_walk(ctx, root, Walker::Venvs)
}

/// True when `dir` has a venv name and is a virtualenv: `python -m venv`
/// and virtualenv both write `pyvenv.cfg` at its top level. The walk knows
/// one of another name by that file in its listing.
pub(crate) fn is_named_venv(dir: &Path) -> bool {
    let named =
        matches!(dir.file_name().and_then(|n| n.to_str()), Some(n) if VENV_NAMES.contains(&n));
    named
        && std::fs::symlink_metadata(dir.join(VENV_CONFIG))
            .map(|m| m.file_type().is_file())
            .unwrap_or(false)
}

/// What `python -m venv`, virtualenv, uv and the packages they install put at
/// a virtualenv's top.
const VENV_ENTRIES: [&str; 13] = [
    VENV_CONFIG,
    "bin",
    "lib",
    "lib64",
    "include",
    "share",
    "etc",
    "man",
    "CACHEDIR.TAG",
    ".gitignore",
    ".lock",
    ".DS_Store",
    "pip-selfcheck.json",
];

/// A virtualenv that may be listed: a usual one beside its project's package
/// list, or one that holds nothing else. People also start projects inside
/// one (`python -m venv env && cd env`).
pub(crate) fn is_offered_venv(dir: &Path) -> bool {
    (is_named_venv(dir) && dir.parent().and_then(python_manifest).is_some()) || is_virtualenv(dir)
}

/// True when `dir`, whatever its name, is a virtualenv and nothing else.
/// `python -m venv .` makes one of the project folder itself, beside its
/// sources, so any other entry at the top says no.
pub(crate) fn is_virtualenv(dir: &Path) -> bool {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return false;
    };
    let names: Vec<_> = entries.map(|e| e.map(|e| e.file_name())).collect();
    dir.join(VENV_CONFIG).is_file()
        && names.iter().all(|name| {
            name.as_ref()
                .is_ok_and(|name| VENV_ENTRIES.iter().any(|known| name == known))
        })
}

/// Returns the first existing python manifest (pyproject.toml / setup.py /
/// requirements.txt) under `dir`, or None.
pub fn python_manifest(dir: &Path) -> Option<PathBuf> {
    for name in ["pyproject.toml", "setup.py", "requirements.txt"] {
        let p = dir.join(name);
        if p.is_file() {
            return Some(p);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::providers::known_category_ids;
    use std::fs;

    fn tempdir(label: &str) -> PathBuf {
        let mut base = std::env::temp_dir();
        base.push(format!(
            "tiny-clean-py-{}-{}",
            label,
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&base).unwrap();
        base
    }

    #[test]
    fn python_caches_id_in_known_categories() {
        assert!(known_category_ids().contains(&ID));
    }

    #[test]
    fn pycache_found_anywhere_no_manifest_required() {
        let root = tempdir("pyc");
        let nested = root.join("a/b/__pycache__");
        fs::create_dir_all(&nested).unwrap();
        let found = find_pycache(&ScanContext::unchecked(), &root);
        assert_eq!(found.len(), 1);
        assert_eq!(found[0], nested);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    fn make_venv(dir: &Path) {
        fs::create_dir_all(dir).unwrap();
        fs::write(dir.join("pyvenv.cfg"), b"home = /usr/bin\n").unwrap();
    }

    #[test]
    fn source_folder_named_env_is_not_a_venv() {
        let root = tempdir("srcenv");
        let proj = root.join("app");
        fs::create_dir_all(proj.join("env")).unwrap();
        fs::write(proj.join("env/settings.py"), b"DEBUG = False\n").unwrap();
        let manifest = proj.join("requirements.txt");
        fs::write(&manifest, b"requests\n").unwrap();
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(90 * 86_400);
        std::fs::File::open(&manifest)
            .unwrap()
            .set_modified(old)
            .unwrap();
        assert!(find_orphan_venv(&ScanContext::unchecked(), &root, 30).is_empty());
        make_venv(&proj.join("venv"));
        let found = find_orphan_venv(&ScanContext::unchecked(), &root, 30);
        assert_eq!(found, vec![proj.join("venv")]);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn pycache_inside_a_venv_is_not_listed_separately() {
        let root = tempdir("venvpyc");
        let venv = root.join("p/.venv");
        make_venv(&venv);
        fs::create_dir_all(venv.join("lib/python3.12/site-packages/x/__pycache__")).unwrap();
        fs::create_dir_all(root.join("p/src/__pycache__")).unwrap();
        let found = find_pycache(&ScanContext::unchecked(), &root);
        assert_eq!(found, vec![root.join("p/src/__pycache__")]);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn node_modules_is_not_walked() {
        let root = tempdir("nodemods");
        let inside = root.join("web/node_modules/node-gyp");
        fs::create_dir_all(inside.join("gyp/__pycache__")).unwrap();
        make_venv(&inside.join("venv"));
        let manifest = inside.join("requirements.txt");
        fs::write(&manifest, b"requests\n").unwrap();
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(90 * 86_400);
        std::fs::File::open(&manifest)
            .unwrap()
            .set_modified(old)
            .unwrap();
        fs::create_dir_all(root.join("web/src/__pycache__")).unwrap();
        let ctx = ScanContext::unchecked();
        assert_eq!(
            find_pycache(&ctx, &root),
            vec![root.join("web/src/__pycache__")]
        );
        assert!(find_orphan_venv(&ctx, &root, 30).is_empty());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn venv_requires_python_manifest() {
        let root = tempdir("orphanvenv");
        let proj = root.join("ghost");
        make_venv(&proj.join("venv"));
        // No manifest → must not be flagged.
        let found = find_orphan_venv(&ScanContext::unchecked(), &root, 0);
        assert!(found.is_empty());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn venv_idle_threshold_applied() {
        let root = tempdir("freshvenv");
        let proj = root.join("alive");
        make_venv(&proj.join(".venv"));
        let manifest = proj.join("pyproject.toml");
        fs::write(&manifest, b"[project]\nname=\"x\"\n").unwrap();
        let fresh = find_orphan_venv(&ScanContext::unchecked(), &root, 30);
        assert!(fresh.is_empty(), "fresh manifest must not flag");
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(31 * 86_400);
        std::fs::File::open(&manifest)
            .unwrap()
            .set_modified(old)
            .unwrap();
        let stale = find_orphan_venv(&ScanContext::unchecked(), &root, 30);
        assert_eq!(stale.len(), 1);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    use crate::clean::providers::launch_agents::LaunchAgents;
    use crate::clean::providers::project_activity::JOB_MAY_NEED_IT;
    use crate::runner::test_support::MockRunner;

    fn provider(root: &Path, runner: MockRunner) -> PythonCaches {
        let mut p = PythonCaches::with_runner(30, Arc::new(runner));
        p.search_roots = vec![root.to_path_buf()];
        p
    }

    #[test]
    fn a_safe_virtualenv_a_job_came_to_need_is_refused_before_acting() {
        let root = tempdir("job");
        let venv = root.join("app/.venv");
        make_venv(&venv);
        fs::write(root.join("app/requirements.txt"), "x").unwrap();
        fs::create_dir_all(root.join("Library/LaunchAgents")).unwrap();
        let item = |risk| CleanItem {
            category_id: String::new(),
            category_label: String::new(),
            path: venv.clone(),
            size: 0,
            risk,
            evidence: vec![Evidence::VenvMarker],
        };
        for quiet in [true, false] {
            let mut provider = provider(&root, MockRunner::new());
            provider.quiet = quiet;
            let refused = |job: &str, risk| {
                let plist = root.join("Library/LaunchAgents/com.example.job.plist");
                fs::write(plist, root.join(job).display().to_string()).unwrap();
                let agents = LaunchAgents::read(Some(root.clone()), &[]);
                let run = ScanContext::unchecked().with_launch_agents(agents);
                provider.recheck_idle(&item(risk), &run) == Err(JOB_MAY_NEED_IT.to_string())
            };
            assert!(refused("app/run.sh", RiskLevel::Safe), "{quiet}");
            assert!(!refused("other/run.sh", RiskLevel::Safe), "{quiet}");
            assert!(!refused("app/run.sh", RiskLevel::Review), "{quiet}");
        }
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn discover_marks_venv_and_leaves_pycache_without_evidence() {
        let root = tempdir("discover");
        let proj = root.join("p");
        make_venv(&proj.join(".venv"));
        fs::create_dir_all(proj.join("src/__pycache__")).unwrap();
        let manifest = proj.join("pyproject.toml");
        fs::write(&manifest, b"[project]\nname=\"x\"\n").unwrap();
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(90 * 86_400);
        std::fs::File::open(&manifest)
            .unwrap()
            .set_modified(old)
            .unwrap();
        let items = provider(&root, MockRunner::new())
            .discover(&ScanContext::unchecked())
            .unwrap();
        assert_eq!(items.len(), 2);
        let venv = items.iter().find(|i| i.path.ends_with(".venv")).unwrap();
        assert_eq!(venv.evidence.last(), Some(&Evidence::VenvMarker));
        assert!(venv.evidence.contains(&Evidence::NotGitRepo));
        let pyc = items
            .iter()
            .find(|i| i.path.ends_with("__pycache__"))
            .unwrap();
        assert!(pyc.evidence.is_empty());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn a_virtualenv_without_a_package_list_is_listed_but_never_safe() {
        let root = tempdir("nolist");
        make_venv(&root.join("tool/.venv"));
        make_venv(&root.join("tool/py312"));
        fs::create_dir_all(root.join("tool/py312/lib/x/__pycache__")).unwrap();
        let mut desktop = provider(&root, MockRunner::new());
        desktop.all_projects = true;
        let ctx = ScanContext::unchecked();
        let mut items = desktop.discover(&ctx).unwrap();
        items.sort_by(|a, b| a.path.cmp(&b.path));
        let paths: Vec<_> = items.iter().map(|item| item.path.clone()).collect();
        assert_eq!(paths, [root.join("tool/.venv"), root.join("tool/py312")]);
        for item in &items {
            assert_eq!(item.risk, RiskLevel::Review);
            assert!(item.evidence.contains(&Evidence::HardToRestore));
            assert_eq!(desktop.check_item(&item.path), Ok(()));
        }
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn a_project_started_inside_a_virtualenv_is_never_offered() {
        let root = tempdir("inside-venv");
        make_venv(&root.join("env"));
        fs::create_dir_all(root.join("env/mysite")).unwrap();
        fs::write(root.join("env/mysite/manage.py"), "x").unwrap();
        let ctx = ScanContext::unchecked();
        assert!(find_venvs(&ctx, &root).is_empty());
        let provider = provider(&root, MockRunner::new());
        assert!(provider.check_item(&root.join("env")).is_err());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    /// `python -m venv .` makes the project folder itself a virtualenv.
    #[test]
    fn a_project_that_is_its_own_virtualenv_is_never_offered() {
        let root = tempdir("venvdot");
        let project = root.join("app");
        make_venv(&project);
        fs::create_dir_all(project.join("bin")).unwrap();
        assert!(is_virtualenv(&project));
        fs::write(project.join("main.py"), "print()").unwrap();
        assert!(!is_virtualenv(&project));
        assert!(find_venvs(&ScanContext::unchecked(), &root).is_empty());
        assert!(provider(&root, MockRunner::new())
            .check_item(&project)
            .is_err());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }
}
