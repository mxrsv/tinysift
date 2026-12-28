use std::path::{Path, PathBuf};
use std::sync::Arc;

use crate::error::Result;

use super::build_guards::size_and_guard;
use super::project_activity::{
    around_program_keypair, assess_build_output, refuse_needed, repository_root, SafeRule,
    BUILD_OUTPUT_SAFE_DAYS,
};
use super::project_walk::{project_walk, Walker};
use super::{cache_tag, dev_search_roots, execute_per_item, is_idle, search_roots, CleanProvider};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};
use crate::options::CleanOptions;
use crate::runner::{CommandRunner, RealRunner};

pub(crate) const ID: &str = "rust-targets";
const LABEL: &str = "Rust target/ (idle)";
/// The desktop lists every project, idle or not.
const ALL_PROJECTS_LABEL: &str = "Rust target/";

pub struct RustTargets {
    pub idle_days: u64,
    /// List every project's `target/` (the desktop), not only idle ones.
    pub all_projects: bool,
    /// With `all_projects`, when a project's folder is Safe.
    pub safe: SafeRule,
    pub search_roots: Vec<PathBuf>,
    runner: Arc<dyn CommandRunner>,
}

impl RustTargets {
    pub fn new(idle_days: u64) -> Self {
        Self::with_runner(idle_days, Arc::new(RealRunner))
    }

    pub fn with_runner(idle_days: u64, runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            idle_days,
            all_projects: false,
            safe: SafeRule::Untouched {
                days: BUILD_OUTPUT_SAFE_DAYS,
            },
            search_roots: dev_search_roots(),
            runner,
        }
    }

    /// The provider `opts` asks for: every project when `all_build_output`.
    pub fn with_options(opts: &CleanOptions, runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            all_projects: opts.all_build_output,
            safe: SafeRule::of(opts),
            search_roots: search_roots(opts),
            ..Self::with_runner(opts.idle_days, runner)
        }
    }

    /// `None` lists every project.
    fn idle_filter(&self) -> Option<u64> {
        (!self.all_projects).then_some(self.idle_days)
    }
}

impl CleanProvider for RustTargets {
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
            return format!(
                "Rust target/ folders in your projects; cargo build restores them. {}",
                self.safe.sentence()
            );
        }
        format!("Rust target/ folders in projects with no edits, commits or uncommitted changes for {} days; cargo build restores them", self.idle_days)
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        !self.search_roots.is_empty()
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let target = target_of(path);
        if target.file_name() != Some(TARGET.as_ref()) && !is_cargo_written(target) {
            return Err("it no longer holds what cargo writes".into());
        }
        refuse_needed(&*self.runner, path)
    }
    fn recheck_idle(
        &self,
        item: &CleanItem,
        run: &ScanContext<'_>,
    ) -> std::result::Result<(), String> {
        if item.risk != RiskLevel::Safe {
            return Ok(());
        }
        self.safe
            .recheck(&*self.runner, &item.path, &manifest_of(&item.path), run)
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let mut candidates = Vec::new();
        for root in &self.search_roots {
            for found in find_rust_targets(ctx, root, self.idle_filter()) {
                if ctx.is_cancelled() {
                    return Ok(Vec::new());
                }
                let manifest = target_manifest(&found);
                // A program keypair in `target/deploy` keeps `deploy/`; the rest goes.
                let parts = around_program_keypair(&found, ctx).unwrap_or_else(|| vec![found]);
                for part in parts {
                    let Some((risk, evidence)) = assess_build_output(
                        &*self.runner,
                        &part,
                        &manifest,
                        self.idle_filter(),
                        self.safe,
                        ctx,
                    )?
                    else {
                        continue;
                    };
                    candidates.push((part, risk, evidence));
                }
            }
        }
        Ok(size_and_guard(candidates, ID, self.label(), ctx))
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, ID)
    }
}

const MANIFEST: &str = "Cargo.toml";

const TARGET: &str = "target";
/// Written by cargo at the top of a target folder, whatever its name.
const RUSTC_INFO: &str = ".rustc_info.json";
const CARGO_TAG: &str = "created by cargo";

/// Whether cargo wrote `folder`, by the tag and the compiler record it leaves
/// at the top: a target folder of any name (`CARGO_TARGET_DIR`, `--target-dir`).
pub(crate) fn is_cargo_written(folder: &Path) -> bool {
    folder.join(RUSTC_INFO).is_file() && cache_tag(folder).is_some_and(|t| t.contains(CARGO_TAG))
}

/// The target folder an item is, or is part of (`around_program_keypair`).
fn target_of(item: &Path) -> &Path {
    if item.file_name() == Some(TARGET.as_ref()) || is_cargo_written(item) {
        return item;
    }
    item.parent()
        .filter(|dir| dir.file_name() == Some(TARGET.as_ref()) || is_cargo_written(dir))
        .unwrap_or(item)
}

/// The manifest a target folder is judged by: beside it, else the nearest one
/// above it in the same repository, else cargo's own record inside it.
fn target_manifest(target: &Path) -> PathBuf {
    let beside = target.with_file_name(MANIFEST);
    if beside.is_file() || !is_cargo_written(target) {
        return beside;
    }
    let project = target.parent().unwrap_or(target);
    let top = repository_root(project).unwrap_or(project);
    project
        .ancestors()
        .take_while(|dir| dir.starts_with(top))
        .map(|dir| dir.join(MANIFEST))
        .find(|manifest| manifest.is_file())
        .unwrap_or_else(|| target.join(RUSTC_INFO))
}

fn manifest_of(item: &Path) -> PathBuf {
    target_manifest(target_of(item))
}

/// Walks `root` symlink-safe and returns every `target` dir whose parent
/// has a `Cargo.toml` and every folder cargo marked as its own, the manifest
/// modified more than `idle_days` ago unless that is `None`. Does NOT descend
/// into one once found. `node_modules` is
/// skipped: it is most of the tree and is listed whole.
pub fn find_rust_targets(
    ctx: &ScanContext<'_>,
    root: &Path,
    idle_days: Option<u64>,
) -> Vec<PathBuf> {
    // The walk's rule lives in `project_walk`'s `Walker::RustTargets`.
    project_walk(ctx, root, Walker::RustTargets)
        .into_iter()
        .filter(|path| {
            let manifest = target_manifest(path);
            // Cargo's own record does not say when it last built.
            idle_days.is_none_or(|days| !manifest.starts_with(path) && is_idle(&manifest, days))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::providers::known_category_ids;
    use std::fs;

    fn tempdir(label: &str) -> PathBuf {
        let mut base = std::env::temp_dir();
        base.push(format!(
            "tiny-clean-rust-{}-{}",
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
    fn rust_targets_id_in_known_categories() {
        assert!(known_category_ids().contains(&ID));
    }

    #[test]
    fn refuses_target_without_cargo_toml() {
        let root = tempdir("orphan");
        let proj = root.join("ghost");
        fs::create_dir_all(proj.join("target")).unwrap();
        let found = find_rust_targets(&ScanContext::unchecked(), &root, Some(0));
        assert!(found.is_empty());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    fn backdate(p: &Path, days: u64) {
        let old = std::time::SystemTime::now() - std::time::Duration::from_secs(days * 86_400);
        std::fs::File::open(p).unwrap().set_modified(old).unwrap();
    }

    #[test]
    fn idle_threshold_filters_recently_modified() {
        let root = tempdir("idle");
        let proj = root.join("alive");
        fs::create_dir_all(proj.join("target")).unwrap();
        let manifest = proj.join("Cargo.toml");
        fs::write(&manifest, b"[package]\nname = \"x\"\n").unwrap();
        let fresh = find_rust_targets(&ScanContext::unchecked(), &root, Some(30));
        assert!(fresh.is_empty(), "fresh Cargo.toml must not flag");
        backdate(&manifest, 31);
        let stale = find_rust_targets(&ScanContext::unchecked(), &root, Some(30));
        assert_eq!(stale.len(), 1);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn does_not_descend_into_target() {
        let root = tempdir("nested");
        let proj = root.join("p");
        let outer = proj.join("target");
        fs::create_dir_all(outer.join("target")).unwrap();
        let manifest = proj.join("Cargo.toml");
        fs::write(&manifest, b"[package]\nname = \"x\"\n").unwrap();
        backdate(&manifest, 40);
        let found = find_rust_targets(&ScanContext::unchecked(), &root, Some(30));
        assert_eq!(found.len(), 1);
        assert_eq!(found[0], outer);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn does_not_descend_into_node_modules() {
        let root = tempdir("nodemods");
        let inside = root.join("web/node_modules/native");
        fs::create_dir_all(inside.join("target")).unwrap();
        let manifest = inside.join("Cargo.toml");
        fs::write(&manifest, b"[package]\nname = \"x\"\n").unwrap();
        backdate(&manifest, 40);
        let found = find_rust_targets(&ScanContext::unchecked(), &root, Some(30));
        assert!(found.is_empty());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    use crate::clean::types::Evidence;
    use crate::runner::test_support::MockRunner;

    fn provider(root: &Path, runner: MockRunner) -> RustTargets {
        let mut p = RustTargets::with_runner(30, Arc::new(runner));
        p.search_roots = vec![root.to_path_buf()];
        p
    }

    fn idle_project(root: &Path) -> PathBuf {
        let proj = root.join("p");
        fs::create_dir_all(proj.join("target")).unwrap();
        let manifest = proj.join("Cargo.toml");
        fs::write(&manifest, b"[package]\nname = \"x\"\n").unwrap();
        backdate(&manifest, 90);
        proj
    }

    #[test]
    fn discover_offers_idle_project_outside_git_with_evidence() {
        let root = tempdir("discover-nogit");
        idle_project(&root);
        let items = provider(&root, MockRunner::new())
            .discover(&ScanContext::unchecked())
            .unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].evidence.last(), Some(&Evidence::NotGitRepo));
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn discover_fails_when_git_is_unavailable_for_a_repo_project() {
        let root = tempdir("discover-nogit-bin");
        fs::create_dir_all(root.join(".git")).unwrap();
        idle_project(&root);
        let err = provider(&root, MockRunner::new())
            .discover(&ScanContext::unchecked())
            .unwrap_err();
        assert!(err.to_string().contains("git is unavailable"), "{err}");
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    /// `<root>/<name>/Cargo.toml`, `days` old, beside `target/`. Returns `target/`.
    fn project(root: &Path, name: &str, days: u64) -> PathBuf {
        let proj = root.join(name);
        fs::create_dir_all(proj.join("target")).unwrap();
        let manifest = proj.join("Cargo.toml");
        fs::write(&manifest, b"[package]\nname = \"x\"\n").unwrap();
        backdate(&manifest, days);
        proj.join("target")
    }

    /// `target/` as `anchor build` leaves it: `deploy/` with the program's
    /// keypair beside generated folders and loose files.
    fn anchor_target(target: &Path, keypair: bool) {
        for dir in [
            "debug",
            "release",
            "sbf-solana-solana/release",
            "idl",
            "types",
            "deploy",
        ] {
            fs::create_dir_all(target.join(dir)).unwrap();
        }
        fs::write(target.join("debug/build.bin"), [1u8; 4096]).unwrap();
        fs::write(target.join("deploy/my_program.so"), b"elf").unwrap();
        fs::write(target.join(".rustc_info.json"), b"{}").unwrap();
        if keypair {
            fs::write(target.join("deploy/my_program-keypair.json"), b"[1,2]").unwrap();
        }
    }

    /// F1: a program keypair in `target/deploy` keeps `deploy/` only; the
    /// other folders of `target/` are offered one by one, each guarded as
    /// build output and judged by the project's manifest. Without a keypair
    /// `target/` is one item, as before.
    #[test]
    fn a_program_keypair_keeps_deploy_and_offers_its_siblings() {
        let root = tempdir("keypair-split");
        let target = project(&root, "anchor", 40);
        anchor_target(&target, true);
        let plain = project(&root, "plain", 40);
        anchor_target(&plain, false);
        let provider = provider(&root, MockRunner::new());
        let ctx = ScanContext::unchecked();
        let items = provider.discover(&ctx).unwrap();
        let mut paths: Vec<_> = items.iter().map(|i| i.path.clone()).collect();
        paths.sort();
        let parts = ["debug", "idl", "release", "sbf-solana-solana", "types"];
        let mut expected: Vec<_> = parts.iter().map(|p| target.join(p)).collect();
        expected.push(plain.clone());
        expected.sort();
        assert_eq!(paths, expected);
        assert!(items.iter().all(|i| !i.path.ends_with("deploy")));
        let debug = items.iter().find(|i| i.path.ends_with("debug")).unwrap();
        assert!(debug.size > 0, "each part is sized");
        assert_eq!(debug.evidence.last(), Some(&Evidence::NotGitRepo));
        let refused = ctx.take_findings().refused;
        assert!(refused[&target.join("deploy")].contains("program keypair"));
        // The guard before removal: `deploy/` itself is refused, its siblings pass.
        assert!(provider.check_item(&target.join("deploy")).is_err());
        assert!(provider.check_item(&target).is_err());
        assert_eq!(provider.check_item(&target.join("debug")), Ok(()));
        // A part is judged again by the project's manifest, not `target/Cargo.toml`.
        assert_eq!(
            manifest_of(&target.join("debug")),
            root.join("anchor/Cargo.toml")
        );
        assert_eq!(manifest_of(&plain), root.join("plain/Cargo.toml"));
        assert!(target.join("deploy/my_program-keypair.json").exists());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    /// Fail closed: a `deploy/` that cannot be listed is not split around;
    /// `target/` is refused whole, as before.
    #[test]
    fn an_unreadable_deploy_refuses_target_whole() {
        use std::os::unix::fs::PermissionsExt;
        if unsafe { libc::geteuid() } == 0 {
            return;
        }
        let root = tempdir("keypair-unreadable");
        let target = project(&root, "anchor", 40);
        anchor_target(&target, true);
        let deploy = target.join("deploy");
        fs::set_permissions(&deploy, fs::Permissions::from_mode(0o000)).unwrap();
        let ctx = ScanContext::unchecked();
        let items = provider(&root, MockRunner::new()).discover(&ctx).unwrap();
        fs::set_permissions(&deploy, fs::Permissions::from_mode(0o755)).unwrap();
        assert!(items.is_empty(), "{items:?}");
        assert!(ctx.take_findings().refused[&target].contains("could not be read"));
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn desktop_lists_every_project_and_none_outside_git_is_safe() {
        let root = tempdir("desktop");
        let old = project(&root, "old", 40);
        let idle = project(&root, "idle", 8);
        let active = project(&root, "active", 2);
        let desktop = RustTargets::with_options(
            &crate::options::CleanOptions {
                all_build_output: true,
                ..Default::default()
            },
            Arc::new(MockRunner::new()),
        );
        let desktop = RustTargets {
            search_roots: vec![root.clone()],
            ..desktop
        };
        assert_eq!(desktop.label(), "Rust target/");
        assert!(desktop.inclusion_reason().contains("7 days"));
        let items = desktop.discover(&ScanContext::unchecked()).unwrap();
        let risk = |path: &Path| items.iter().find(|i| i.path == path).map(|i| i.risk);
        // Outside git a manifest's age alone never makes a project Safe.
        assert_eq!(risk(&old), Some(RiskLevel::Review));
        assert_eq!(risk(&idle), Some(RiskLevel::Review));
        assert_eq!(risk(&active), Some(RiskLevel::Review));
        let old_item = items.iter().find(|i| i.path == old).unwrap();
        assert_eq!(old_item.evidence.last(), Some(&Evidence::NotGitRepo));
        assert!(items.iter().all(|i| i.category_label == "Rust target/"));
        // The CLI's scope on the same fixture: idle for 30 days, Review.
        let cli = provider(&root, MockRunner::new())
            .discover(&ScanContext::unchecked())
            .unwrap();
        let listed: Vec<_> = cli.iter().map(|i| (&i.path, i.risk)).collect();
        assert_eq!(listed, vec![(&old, RiskLevel::Review)]);
        assert_eq!(cli[0].category_label, LABEL);
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    fn cargo_wrote(folder: &Path) {
        fs::create_dir_all(folder.join("debug")).unwrap();
        fs::write(folder.join(RUSTC_INFO), "{}").unwrap();
        let tag = "Signature: 8a477f597d28d172789f06886806bc55\n\
                   # This file is a cache directory tag created by cargo.\n";
        fs::write(folder.join("CACHEDIR.TAG"), tag).unwrap();
    }

    #[test]
    fn a_target_of_any_name_is_known_by_what_cargo_wrote() {
        let root = tempdir("any-name");
        let app = project(&root, "app", 40).parent().unwrap().to_path_buf();
        cargo_wrote(&app.join("target-ci"));
        cargo_wrote(&root.join("gone/target"));
        cargo_wrote(&root.join("shared"));
        // Half of what cargo writes, and a project cargo was told to build into.
        fs::create_dir_all(root.join("half")).unwrap();
        fs::write(root.join("half").join(RUSTC_INFO), "{}").unwrap();
        cargo_wrote(&root.join("own"));
        fs::write(root.join("own/Cargo.toml"), "").unwrap();
        let mut found = find_rust_targets(&ScanContext::unchecked(), &root, None);
        found.sort();
        let expected = ["app/target", "app/target-ci", "gone/target", "shared"];
        assert_eq!(found, expected.map(|rel| root.join(rel)));

        assert_eq!(manifest_of(&app.join("target-ci")), app.join(MANIFEST));
        assert_eq!(
            manifest_of(&app.join("target-ci/debug")),
            app.join(MANIFEST)
        );
        let gone = root.join("gone/target");
        assert_eq!(manifest_of(&gone), gone.join(RUSTC_INFO));
        backdate(&root.join("shared").join(RUSTC_INFO), 40);
        let idle = find_rust_targets(&ScanContext::unchecked(), &root, Some(30));
        let expected = ["app/target", "app/target-ci"].map(|rel| root.join(rel));
        assert_eq!(idle.len(), 2, "one of no project is never called idle");
        assert!(expected.iter().all(|path| idle.contains(path)));
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }

    #[test]
    fn the_guard_refuses_a_folder_cargo_no_longer_marks() {
        let root = tempdir("any-name-guard");
        let shared = root.join("shared");
        cargo_wrote(&shared);
        let provider = provider(&root, MockRunner::new());
        assert_eq!(provider.check_item(&shared), Ok(()));
        fs::remove_file(shared.join(RUSTC_INFO)).unwrap();
        assert!(provider.check_item(&shared).is_err());
        let _ = crate::clean::fs_safe::remove_recursive_safe(&root);
    }
}
