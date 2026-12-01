//! Browsers and app binaries that test runners download into
//! `~/Library/Caches`, each offered only where the tool's own layout shows a
//! downloaded build.
//!
//! `playwright` offers `ms-playwright/<browser>-<revision>`; never the
//! `b/` session records Playwright 1.66 writes there, nor `.links`, which
//! tells Playwright which installs still use a build. `cypress` offers
//! `Cypress/<version>` folders that hold `Cypress.app`. Both folders are on
//! the never-cache list, so `user-caches` never offers them (SF1).
//! A custom `PLAYWRIGHT_BROWSERS_PATH` or `CYPRESS_CACHE_FOLDER` is not read.

use std::path::{Path, PathBuf};

use super::{execute_per_item, home, root_as_item, CleanProvider};
use crate::clean::fs_safe::{is_dir_safe, list_children};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};
use crate::error::Result;

const CACHES: &str = "Library/Caches";

fn file_name(path: &Path) -> Option<&str> {
    path.file_name().and_then(|name| name.to_str())
}

// ---------- Playwright ----------

const PLAYWRIGHT_ID: &str = "playwright";
const PLAYWRIGHT_LABEL: &str = "Playwright browsers";
const PLAYWRIGHT_DIR: &str = "ms-playwright";

/// Chromium builds run as Chrome for Testing, older ones as Chromium.
const CHROMIUM: &[&str] = &["Google Chrome for Testing", "Chromium"];
/// Playwright 1.49–1.56 builds ran as `headless_shell`.
const HEADLESS_SHELL: &[&str] = &["chrome-headless-shell", "headless_shell"];
/// Playwright's Firefox runs as `firefox`, like Firefox itself, so its
/// builds wait while either runs.
const FIREFOX: &[&str] = &["firefox"];

/// The builds Playwright downloads, `<name>-<revision>`, with the processes
/// each runs as. Playwright writes a browser's dashes as underscores in the
/// folder name (`chromium-tip-of-tree` → `chromium_tip_of_tree-1401`).
const PLAYWRIGHT_BUILDS: &[(&str, &[&str])] = &[
    ("chromium", CHROMIUM),
    ("chromium_tip_of_tree", CHROMIUM),
    ("chromium_headless_shell", HEADLESS_SHELL),
    ("chromium_tip_of_tree_headless_shell", HEADLESS_SHELL),
    ("firefox", FIREFOX),
    ("firefox_beta", FIREFOX),
    ("webkit", &["Playwright"]),
    ("ffmpeg", &["ffmpeg-mac"]),
];

fn playwright_root(home: &Path) -> PathBuf {
    home.join(CACHES).join(PLAYWRIGHT_DIR)
}

/// The processes of the build `name` names, if it is `<known>-<revision>`.
fn playwright_build_apps(name: &str) -> Option<&'static [&'static str]> {
    let (build, revision) = name.rsplit_once('-')?;
    if revision.is_empty() || !revision.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    PLAYWRIGHT_BUILDS
        .iter()
        .find(|(known, _)| *known == build)
        .map(|(_, apps)| *apps)
}

/// `~/Library/Caches/ms-playwright/<known build>-<revision>`, a real folder.
fn is_playwright_build(home: &Path, path: &Path) -> bool {
    path.parent() == Some(playwright_root(home).as_path())
        && file_name(path).and_then(playwright_build_apps).is_some()
        && is_dir_safe(path)
}

/// Downloaded builds, except one whose browser runs.
fn playwright_builds(ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
    let mut items = Vec::new();
    for path in list_children(&playwright_root(home), ctx) {
        let Some(apps) = file_name(&path).and_then(playwright_build_apps) else {
            continue;
        };
        if !is_playwright_build(home, &path) || apps.iter().any(|a| ctx.known_running(a)) {
            continue;
        }
        items.extend(root_as_item(
            ctx,
            &path,
            PLAYWRIGHT_ID,
            PLAYWRIGHT_LABEL,
            RiskLevel::Safe,
        ));
    }
    items
}

pub struct Playwright;

impl CleanProvider for Playwright {
    fn id(&self) -> &'static str {
        PLAYWRIGHT_ID
    }
    fn label(&self) -> &'static str {
        PLAYWRIGHT_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Browsers Playwright downloaded for testing; npx playwright install fetches them again"
            .into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Safe
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        home().is_some_and(|h| is_dir_safe(&playwright_root(&h)))
    }
    fn item_apps(&self, path: &Path) -> Vec<String> {
        let apps: Vec<&str> = match file_name(path).and_then(playwright_build_apps) {
            Some(apps) => apps.to_vec(),
            // An unrecognised path is gated on every build's processes.
            None => PLAYWRIGHT_BUILDS
                .iter()
                .flat_map(|(_, apps)| apps.iter().copied())
                .collect(),
        };
        let mut out: Vec<String> = Vec::new();
        for app in apps {
            if !out.iter().any(|a| a == app) {
                out.push(app.to_string());
            }
        }
        out
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home()
            .map(|h| playwright_builds(ctx, &h))
            .unwrap_or_default())
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, PLAYWRIGHT_ID)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        match home() {
            Some(h) if is_playwright_build(&h, path) => Ok(()),
            _ => Err("not a browser Playwright downloaded".into()),
        }
    }
}

// ---------- Cypress ----------

const CYPRESS_ID: &str = "cypress";
const CYPRESS_LABEL: &str = "Cypress app versions";
const CYPRESS_DIR: &str = "Cypress";
const CYPRESS_APP: &str = "Cypress.app";
const CYPRESS_PROCESS: &str = "Cypress";

fn cypress_root(home: &Path) -> PathBuf {
    home.join(CACHES).join(CYPRESS_DIR)
}

/// `13.6.0`, or `13.6.0-beta.1`: three numbers before any `-`.
fn is_cypress_version(name: &str) -> bool {
    let release = name.split_once('-').map_or(name, |(release, _)| release);
    let parts: Vec<&str> = release.split('.').collect();
    parts.len() == 3
        && parts
            .iter()
            .all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()))
}

/// `~/Library/Caches/Cypress/<version>`, a real folder holding a real
/// `Cypress.app`.
fn is_cypress_version_folder(home: &Path, path: &Path) -> bool {
    path.parent() == Some(cypress_root(home).as_path())
        && file_name(path).is_some_and(is_cypress_version)
        && is_dir_safe(path)
        && is_dir_safe(&path.join(CYPRESS_APP))
}

/// Downloaded versions, none while Cypress runs.
fn cypress_versions(ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
    if ctx.known_running(CYPRESS_PROCESS) {
        return Vec::new();
    }
    let mut items = Vec::new();
    for path in list_children(&cypress_root(home), ctx) {
        if is_cypress_version_folder(home, &path) {
            items.extend(root_as_item(
                ctx,
                &path,
                CYPRESS_ID,
                CYPRESS_LABEL,
                RiskLevel::Safe,
            ));
        }
    }
    items
}

pub struct Cypress;

impl CleanProvider for Cypress {
    fn id(&self) -> &'static str {
        CYPRESS_ID
    }
    fn label(&self) -> &'static str {
        CYPRESS_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Cypress app versions downloaded for testing; npx cypress install fetches the one a \
         project uses again"
            .into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Safe
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        home().is_some_and(|h| is_dir_safe(&cypress_root(&h)))
    }
    fn item_apps(&self, _path: &Path) -> Vec<String> {
        vec![CYPRESS_PROCESS.to_string()]
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(home()
            .map(|h| cypress_versions(ctx, &h))
            .unwrap_or_default())
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, CYPRESS_ID)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        match home() {
            Some(h) if is_cypress_version_folder(&h, path) => Ok(()),
            _ => Err("not a Cypress version Cypress downloaded".into()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::process::test_support::MockChecker;
    use std::fs;

    fn paths(items: &[CleanItem]) -> Vec<PathBuf> {
        let mut out: Vec<PathBuf> = items.iter().map(|i| i.path.clone()).collect();
        out.sort();
        out
    }

    fn dir(path: PathBuf) -> PathBuf {
        fs::create_dir_all(&path).unwrap();
        fs::write(path.join("file"), b"payload").unwrap();
        path
    }

    #[test]
    fn playwright_offers_only_downloaded_builds() {
        let home = tempfile::tempdir().unwrap();
        let root = playwright_root(home.path());
        let chromium = dir(root.join("chromium-1200"));
        let shell = dir(root.join("chromium_headless_shell-1200"));
        let tip = dir(root.join("chromium_tip_of_tree-1401"));
        let beta = dir(root.join("firefox_beta-1504"));
        let firefox = dir(root.join("firefox-1497"));
        let webkit = dir(root.join("webkit-2227"));
        let ffmpeg = dir(root.join("ffmpeg-1011"));
        // Session records, install links and anything else stay.
        dir(root.join("b"));
        fs::write(root.join("b/browser@02f77b3e"), b"{}").unwrap();
        dir(root.join(".links"));
        dir(root.join("chromium-"));
        dir(root.join("chromium-12a"));
        // The browser name with dashes is not a folder Playwright makes.
        dir(root.join("chromium-tip-of-tree-1401"));
        dir(root.join("opera-100"));
        dir(root.join("notes"));
        fs::write(root.join("webkit-1"), b"file").unwrap();
        std::os::unix::fs::symlink(&chromium, root.join("chromium-1199")).unwrap();
        let items = playwright_builds(&ScanContext::unchecked(), home.path());
        let mut want = vec![chromium, shell, tip, beta, firefox, webkit, ffmpeg];
        want.sort();
        assert_eq!(paths(&items), want);
        assert!(items.iter().all(|i| i.risk == RiskLevel::Safe));
        assert!(items.iter().all(|i| i.category_id == PLAYWRIGHT_ID));
        assert!(!is_playwright_build(home.path(), &root.join("b")));
        assert!(!is_playwright_build(home.path(), &root));
        let outside = dir(home.path().join("other/chromium-1200"));
        assert!(!is_playwright_build(home.path(), &outside));
    }

    #[test]
    fn playwright_skips_a_build_while_its_browser_runs() {
        let home = tempfile::tempdir().unwrap();
        let root = playwright_root(home.path());
        let chromium = dir(root.join("chromium-1200"));
        let firefox = dir(root.join("firefox-1497"));
        let checker = MockChecker::with_running(["firefox"]);
        let items = playwright_builds(&ScanContext::new(None, &checker), home.path());
        assert_eq!(paths(&items), vec![chromium.clone()]);
        assert_eq!(
            Playwright.item_apps(&chromium),
            ["Google Chrome for Testing", "Chromium"]
        );
        assert_eq!(Playwright.item_apps(&firefox), ["firefox"]);
        assert_eq!(
            Playwright.item_apps(&root.join("chromium_headless_shell-1200")),
            ["chrome-headless-shell", "headless_shell"]
        );
        // Unknown: every build's processes, each once.
        let all = Playwright.item_apps(Path::new("/x/y"));
        assert_eq!(all.len(), 7);
        assert!(all.contains(&"Playwright".to_string()));
    }

    #[test]
    fn cypress_offers_only_version_folders_with_the_app() {
        let home = tempfile::tempdir().unwrap();
        let root = cypress_root(home.path());
        let v13 = dir(root.join("13.6.0/Cypress.app/Contents"));
        let v13 = v13.parent().unwrap().parent().unwrap().to_path_buf();
        let beta = dir(root.join("14.0.0-beta.1/Cypress.app"));
        let beta = beta.parent().unwrap().to_path_buf();
        // No app inside, not a version, or a link: stays.
        dir(root.join("12.0.0/other"));
        dir(root.join("13.6/Cypress.app"));
        dir(root.join("latest/Cypress.app"));
        let linked = dir(home.path().join("elsewhere/Cypress.app"));
        std::os::unix::fs::symlink(linked.parent().unwrap(), root.join("11.0.0")).unwrap();
        let items = cypress_versions(&ScanContext::unchecked(), home.path());
        let mut want = vec![v13.clone(), beta];
        want.sort();
        assert_eq!(paths(&items), want);
        assert!(items.iter().all(|i| i.risk == RiskLevel::Safe));
        assert!(!is_cypress_version_folder(home.path(), &root));
        assert!(!is_cypress_version_folder(
            home.path(),
            &v13.join(CYPRESS_APP)
        ));
    }

    #[test]
    fn cypress_offers_nothing_while_it_runs() {
        let home = tempfile::tempdir().unwrap();
        dir(cypress_root(home.path()).join("13.6.0/Cypress.app"));
        let checker = MockChecker::with_running(["Cypress"]);
        assert!(cypress_versions(&ScanContext::new(None, &checker), home.path()).is_empty());
        assert_eq!(Cypress.item_apps(Path::new("/x")), ["Cypress"]);
    }

    #[test]
    fn version_names() {
        for ok in ["13.6.0", "0.0.1", "14.0.0-beta.1"] {
            assert!(is_cypress_version(ok), "{ok}");
        }
        for bad in ["13.6", "13.6.0.1", "v13.6.0", "13..0", "", "latest"] {
            assert!(!is_cypress_version(bad), "{bad}");
        }
    }

    #[test]
    fn guards_refuse_paths_outside_each_pinned_shape() {
        // HOME is the real one here; none of these paths has the pinned shape.
        for path in ["/", "/tmp/chromium-1200", "/tmp/Cypress/13.6.0"] {
            let path = Path::new(path);
            assert!(Playwright.check_item(path).is_err());
            assert!(Cypress.check_item(path).is_err());
        }
        let h = home().unwrap();
        assert!(Playwright
            .check_item(&playwright_root(&h).join("b"))
            .is_err());
        assert!(Playwright
            .check_item(&playwright_root(&h).join(".links"))
            .is_err());
    }
}
