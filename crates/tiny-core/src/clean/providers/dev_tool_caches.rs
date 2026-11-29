//! The long tail of developer caches.
//!
//! `dev-tool-caches` offers, per tool, only the folder a rule names as its
//! cache ([`TOOL_CACHES`]), never the folder around it: those also keep
//! state (`~/.pub-cache/bin` and `global_packages`, `~/.bundle/config`,
//! Composer's `auth.json`, Terraform's `credentials.tfrc.json`). None of
//! these tools can prune only what is unused, so each folder moves or goes
//! as a path; the tool downloads it again. Composer's and bazelisk's
//! `~/Library/Caches` folders are `user-caches`' (`KNOWN_TOOLS`).
//!
//! `conda-cache` is conda's package cache (`<base>/pkgs`), cleaned by
//! `conda clean --all --yes`, which keeps what an environment uses.

use std::path::{Path, PathBuf};
use std::sync::Arc;

use super::dev_caches::{prunable_cache, still_tool_path, tool_path};
use super::tool_command::{run_tool_command, DesktopTool};
use super::{execute_per_item, execute_tool_command, home, root_as_item, CleanProvider};
use crate::clean::fs_safe::is_dir_safe;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};
use crate::error::Result;
use crate::runner::CommandRunner;

pub(crate) const ID: &str = "dev-tool-caches";
const LABEL: &str = "Other developer caches";

/// One tool's cache folder: where it is (relative to the home folder, or
/// `{bazel}` for Bazel's output root), the tool, and its processes.
pub(crate) struct ToolCache {
    pub path: &'static str,
    pub owner: &'static str,
    pub processes: &'static [&'static str],
}

const DART: &[&str] = &["dart", "flutter"];
const NUGET: &[&str] = &["dotnet"];
/// Bazel's output root on macOS, `/private/var/tmp/_bazel_<user>`.
const BAZEL_ROOT: &str = "{bazel}";

pub(crate) const TOOL_CACHES: &[ToolCache] = &[
    ToolCache {
        path: ".pub-cache/hosted",
        owner: "Dart and Flutter",
        processes: DART,
    },
    ToolCache {
        path: ".pub-cache/git",
        owner: "Dart and Flutter",
        processes: DART,
    },
    ToolCache {
        path: ".bundle/cache",
        owner: "Bundler",
        processes: &["bundle"],
    },
    ToolCache {
        path: ".composer/cache",
        owner: "Composer",
        processes: &["composer"],
    },
    ToolCache {
        path: ".terraform.d/plugin-cache",
        owner: "Terraform",
        processes: &["terraform", "tofu"],
    },
    ToolCache {
        path: ".nuget/packages",
        owner: "NuGet",
        processes: NUGET,
    },
    ToolCache {
        path: ".local/share/NuGet/http-cache",
        owner: "NuGet",
        processes: NUGET,
    },
    ToolCache {
        path: ".local/share/NuGet/v3-cache",
        owner: "NuGet",
        processes: NUGET,
    },
    ToolCache {
        path: ".local/share/NuGet/plugins-cache",
        owner: "NuGet",
        processes: NUGET,
    },
    // The repository cache: downloads by checksum, beside output bases that are not offered.
    ToolCache {
        path: "{bazel}/cache/repos",
        owner: "Bazel",
        processes: &["bazel", "bazelisk"],
    },
];

/// Where Bazel keeps its output roots on macOS.
const BAZEL_TMP: &str = "/private/var/tmp";

/// Where `entry` is, and the folder its path is relative to: the home
/// folder, or `BAZEL_TMP` for Bazel's root, named after the user (the home
/// folder's name).
fn location_from(home: &Path, entry: &ToolCache) -> Option<(PathBuf, PathBuf)> {
    match entry.path.strip_prefix(BAZEL_ROOT) {
        Some(rest) => {
            let user = home.file_name()?.to_str()?;
            let base = PathBuf::from(BAZEL_TMP);
            Some((base.join(format!("_bazel_{user}{rest}")), base))
        }
        None => Some((home.join(entry.path), home.to_path_buf())),
    }
}

fn location(home: &Path, entry: &ToolCache) -> Option<PathBuf> {
    location_from(home, entry).map(|(path, _)| path)
}

/// `path` and every folder between `base` and it are real folders.
fn real_folder(base: &Path, path: &Path) -> bool {
    path.starts_with(base) && path.ancestors().take_while(|a| *a != base).all(is_dir_safe)
}

/// `entry`'s folder when it is real all the way from its base.
fn real_location(home: &Path, entry: &ToolCache) -> Option<PathBuf> {
    location_from(home, entry).and_then(|(path, base)| real_folder(&base, &path).then_some(path))
}

pub struct DevToolCaches;

impl DevToolCaches {
    fn entry_of(home: &Path, path: &Path) -> Option<&'static ToolCache> {
        TOOL_CACHES
            .iter()
            .find(|entry| location(home, entry).as_deref() == Some(path))
    }

    fn discover_in(&self, ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
        let mut out = Vec::new();
        for entry in TOOL_CACHES {
            let Some(path) = real_location(home, entry) else {
                continue;
            };
            if let Some(process) = entry.processes.iter().find(|p| ctx.known_running(p)) {
                ctx.note_refused(&path, format!("{process} is running"));
                continue;
            }
            for mut item in root_as_item(ctx, &path, ID, LABEL, RiskLevel::Review) {
                if item.size == 0 {
                    continue;
                }
                item.evidence.push(Evidence::OwningApp {
                    name: entry.owner.to_string(),
                });
                out.push(item);
            }
        }
        out
    }
}

impl CleanProvider for DevToolCaches {
    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Package and plugin caches of Dart and Flutter, Bundler, Composer, Terraform, NuGet and Bazel, which each tool downloads again".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn item_apps(&self, path: &Path) -> Vec<String> {
        home()
            .and_then(|h| Self::entry_of(&h, path))
            .map(|entry| entry.processes.iter().map(|p| p.to_string()).collect())
            .unwrap_or_default()
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home()
            .map(|h| self.discover_in(ctx, &h))
            .unwrap_or_default())
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, ID)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        match Self::entry_of(&home, path) {
            Some(entry) if real_location(&home, entry).is_some() => Ok(()),
            _ => Err("not a developer tool's cache folder".into()),
        }
    }
}

// ---------- conda ----------

pub(crate) const CONDA_ID: &str = "conda-cache";
const CONDA_LABEL: &str = "conda package cache";
const CONDA_CLEAN: &[&str] = &["clean", "--all", "--yes"];
const CONDA_BASE: &[&str] = &["info", "--base"];
const PKGS: &str = "pkgs";
/// Where installers put conda, relative to the home folder or absolute;
/// a Finder-launched app's `PATH` holds none of them.
const CONDA_BINS: &[&str] = &[
    "miniconda3/bin/conda",
    "miniforge3/bin/conda",
    "anaconda3/bin/conda",
    "mambaforge/bin/conda",
    "opt/miniconda3/bin/conda",
    "/opt/homebrew/Caskroom/miniconda/base/bin/conda",
    "/opt/homebrew/Caskroom/miniforge/base/bin/conda",
    "/opt/miniconda3/bin/conda",
    "/opt/anaconda3/bin/conda",
];

pub struct CondaCache {
    runner: Arc<dyn CommandRunner>,
}

impl CondaCache {
    pub fn with_runner(runner: Arc<dyn CommandRunner>) -> Self {
        Self { runner }
    }

    /// The first conda the runner finds, by absolute path.
    fn conda(&self) -> Option<String> {
        let home = home()?;
        CONDA_BINS
            .iter()
            .map(|bin| home.join(bin).to_string_lossy().into_owned())
            .find(|bin| self.runner.which(bin))
    }

    /// `<base>/pkgs` of the conda at `bin`, when it answers an absolute base.
    fn pkgs(&self, bin: &str) -> Result<Option<PathBuf>> {
        Ok(tool_path(self.runner.as_ref(), bin, CONDA_BASE)?
            .filter(|base| base.is_absolute())
            .map(|base| base.join(PKGS)))
    }
}

impl CleanProvider for CondaCache {
    fn id(&self) -> &'static str {
        CONDA_ID
    }
    fn label(&self) -> &'static str {
        CONDA_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "conda's downloaded packages and tarballs no environment uses; conda clean --all removes them".into()
    }
    /// Review: a prune is permanent whichever action is chosen.
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn quit_apps(&self) -> Vec<&'static str> {
        vec!["conda", "mamba"]
    }
    fn available(&self) -> bool {
        self.conda().is_some()
    }
    fn required_tool(&self) -> Option<&'static str> {
        Some("conda")
    }
    fn roots_from_tool_output(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let Some(bin) = self.conda() else {
            return Ok(Vec::new());
        };
        Ok(match self.pkgs(&bin)? {
            Some(pkgs) => prunable_cache(ctx, &pkgs, CONDA_ID, CONDA_LABEL, RiskLevel::Review),
            None => Vec::new(),
        })
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        let bin = self.conda().unwrap_or_else(|| "conda".into());
        execute_tool_command(
            self.runner.as_ref(),
            items,
            action,
            CONDA_ID,
            &bin,
            CONDA_CLEAN,
        )
    }
    fn desktop_tool(&self) -> Option<DesktopTool> {
        self.conda().map(|_| DesktopTool::Prune)
    }
    fn run_desktop_tool(&self, _item: &CleanItem) -> std::result::Result<(), String> {
        let bin = self.conda().ok_or("conda was not found")?;
        run_tool_command(self.runner.as_ref(), &bin, CONDA_CLEAN)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let bin = self.conda().ok_or("conda was not found")?;
        let base = path.parent().ok_or("not conda's package cache")?;
        if path.file_name() != Some(PKGS.as_ref()) {
            return Err("not conda's package cache".into());
        }
        still_tool_path(self.runner.as_ref(), &bin, CONDA_BASE, base)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::process::test_support::MockChecker;
    use std::fs;

    fn write(path: &Path) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, vec![1u8; 4096]).unwrap();
    }

    /// Every entry names a cache folder, never the folder of state around it.
    #[test]
    fn only_the_named_cache_folders_are_offered() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        for entry in TOOL_CACHES
            .iter()
            .filter(|e| !e.path.starts_with(BAZEL_ROOT))
        {
            write(&h.join(entry.path).join("blob"));
        }
        // What the tools keep beside their caches.
        for state in [
            ".pub-cache/bin/dart_frog",
            ".pub-cache/global_packages/dart_frog/pubspec.lock",
            ".pub-cache/credentials.json",
            ".bundle/config",
            ".composer/auth.json",
            ".composer/vendor/bin/phpunit",
            ".terraform.d/credentials.tfrc.json",
            ".nuget/NuGet/NuGet.Config",
            ".local/share/NuGet/Migrations/1",
        ] {
            write(&h.join(state));
        }
        let idle = MockChecker::none();
        let items = DevToolCaches.discover_in(&ScanContext::new(None, &idle), h);
        let mut paths: Vec<String> = items
            .iter()
            .map(|i| i.path.strip_prefix(h).unwrap().display().to_string())
            .collect();
        paths.sort();
        let mut expected: Vec<String> = TOOL_CACHES
            .iter()
            .filter(|e| !e.path.starts_with(BAZEL_ROOT))
            .map(|e| e.path.to_string())
            .collect();
        expected.sort();
        assert_eq!(paths, expected);
        let bundler = items
            .iter()
            .find(|i| i.path.ends_with(".bundle/cache"))
            .unwrap();
        assert_eq!(
            bundler.evidence,
            vec![Evidence::OwningApp {
                name: "Bundler".into()
            }]
        );
        assert!(items.iter().all(|i| i.risk == RiskLevel::Review));
    }

    #[test]
    fn a_running_tool_keeps_its_cache_and_a_symlinked_one_is_never_offered() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        write(&h.join(".pub-cache/hosted/pub.dev/a/lib.dart"));
        write(&h.join(".bundle/cache/compact_index/x"));
        let elsewhere = h.join("elsewhere");
        write(&elsewhere.join("pkg"));
        fs::create_dir_all(h.join(".nuget")).unwrap();
        std::os::unix::fs::symlink(&elsewhere, h.join(".nuget/packages")).unwrap();
        let flutter = MockChecker::with_running(["flutter"]);
        let ctx = ScanContext::new(None, &flutter);
        let items = DevToolCaches.discover_in(&ctx, h);
        let paths: Vec<_> = items.iter().map(|i| i.path.clone()).collect();
        assert_eq!(paths, [h.join(".bundle/cache")]);
        assert!(ctx.take_findings().refused[&h.join(".pub-cache/hosted")].contains("flutter"));
    }

    #[test]
    fn bazels_repository_cache_is_named_after_the_user() {
        let entry = TOOL_CACHES.iter().find(|e| e.owner == "Bazel").unwrap();
        assert_eq!(
            location(Path::new("/Users/sam"), entry),
            Some(PathBuf::from("/private/var/tmp/_bazel_sam/cache/repos"))
        );
    }

    fn conda_runner(home: &Path, base: &str) -> crate::runner::test_support::MockRunner {
        let bin = home
            .join("miniconda3/bin/conda")
            .to_string_lossy()
            .into_owned();
        crate::runner::test_support::MockRunner::new()
            .with_which(&bin)
            .with_exit(&bin, CONDA_BASE, 0, &format!("{base}\n"))
    }

    /// The runner finds no conda on `PATH`: only the absolute candidates.
    #[test]
    fn conda_prunes_its_package_cache_with_its_own_tool() {
        let Some(h) = home() else { return };
        let base = tempfile::tempdir().unwrap();
        write(&base.path().join("pkgs/numpy-2.0/info/index.json"));
        let runner = conda_runner(&h, &base.path().display().to_string());
        let conda = CondaCache::with_runner(Arc::new(runner));
        assert!(conda.available());
        assert_eq!(conda.desktop_tool(), Some(DesktopTool::Prune));
        let items = conda.discover(&ScanContext::unchecked()).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].path, base.path().join(PKGS));
        assert_eq!(conda.check_item(&base.path().join(PKGS)), Ok(()));
        assert!(conda.check_item(base.path()).is_err());
        // A conda that names a relative base lists nothing.
        let relative = CondaCache::with_runner(Arc::new(conda_runner(&h, "miniconda3")));
        assert!(relative
            .discover(&ScanContext::unchecked())
            .unwrap()
            .is_empty());
        // No conda: nothing, and no tool.
        let none =
            CondaCache::with_runner(Arc::new(crate::runner::test_support::MockRunner::new()));
        assert!(!none.available());
        assert_eq!(none.desktop_tool(), None);
    }
}
