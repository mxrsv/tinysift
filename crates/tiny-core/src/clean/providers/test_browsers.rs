//! Browsers and app binaries that test runners download into
//! `~/Library/Caches`, each offered only where the tool's own layout shows a
//! downloaded build.
//!
//! `playwright` offers `ms-playwright/<browser>-<revision>` once Playwright
//! wrote its `INSTALLATION_COMPLETE` marker, and nothing while an install
//! holds `__dirlock`; never the `b/` session records Playwright 1.66 writes
//! there, nor `.links`, which tells Playwright which installs still use a
//! build. `cypress` offers `Cypress/<version>` folders whose `Cypress.app`
//! holds the package file Cypress reads to call a version installed, and
//! nothing while `ditto` (its macOS unzip) runs. Both folders are on the
//! never-cache list, so `user-caches` never offers them (SF1).
//! A custom `PLAYWRIGHT_BROWSERS_PATH` or `CYPRESS_CACHE_FOLDER` is not read.

use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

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

/// The file Playwright writes into a build's folder once it is unpacked.
const PLAYWRIGHT_MARKER: &str = "INSTALLATION_COMPLETE";
/// The lock `npx playwright install` holds on `ms-playwright` while it runs.
const PLAYWRIGHT_LOCK: &str = "__dirlock";
/// Playwright's lock library touches the lock every 5 s and calls it
/// abandoned after 10 s; a minute leaves room for a slow disk.
const PLAYWRIGHT_LOCK_LIVE: Duration = Duration::from_secs(60);

/// True while an install holds the lock: it exists and was touched within
/// `PLAYWRIGHT_LOCK_LIVE`, or its age cannot be read.
fn playwright_installing(home: &Path) -> bool {
    let Ok(meta) = std::fs::symlink_metadata(playwright_root(home).join(PLAYWRIGHT_LOCK)) else {
        return false;
    };
    match meta.modified().map(|m| SystemTime::now().duration_since(m)) {
        Ok(Ok(age)) => age < PLAYWRIGHT_LOCK_LIVE,
        // Unreadable, or touched in the future: an install may hold it.
        _ => true,
    }
}

fn is_plain_file(path: &Path) -> bool {
    std::fs::symlink_metadata(path).is_ok_and(|m| m.file_type().is_file())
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

/// `~/Library/Caches/ms-playwright/<known build>-<revision>`, a real folder
/// Playwright finished unpacking.
fn is_playwright_build(home: &Path, path: &Path) -> bool {
    path.parent() == Some(playwright_root(home).as_path())
        && file_name(path).and_then(playwright_build_apps).is_some()
        && is_dir_safe(path)
        && is_plain_file(&path.join(PLAYWRIGHT_MARKER))
}

/// The guard re-checked right before a build moves: an install may have
/// started since the scan.
fn playwright_check(home: &Path, path: &Path) -> std::result::Result<(), String> {
    if playwright_installing(home) {
        Err("Playwright is installing browsers".into())
    } else if is_playwright_build(home, path) {
        Ok(())
    } else {
        Err("not a browser Playwright downloaded".into())
    }
}

/// Finished builds; one whose browser runs is held. None while an install
/// runs.
fn playwright_builds(ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
    if playwright_installing(home) {
        return Vec::new();
    }
    let mut items = Vec::new();
    for path in list_children(&playwright_root(home), ctx) {
        let Some(apps) = file_name(&path).and_then(playwright_build_apps) else {
            continue;
        };
        if !is_playwright_build(home, &path) {
            continue;
        }
        if let Some(app) = ctx.first_running(apps) {
            ctx.note_held(&path, app);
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
            Some(h) => playwright_check(&h, path),
            None => Err("not a browser Playwright downloaded".into()),
        }
    }
}

// ---------- Cypress ----------

const CYPRESS_ID: &str = "cypress";
const CYPRESS_LABEL: &str = "Cypress app versions";
const CYPRESS_DIR: &str = "Cypress";
const CYPRESS_APP: &str = "Cypress.app";
const CYPRESS_PROCESS: &str = "Cypress";
/// `npx cypress install` unpacks `Cypress.app` with `ditto` on macOS.
const CYPRESS_UNZIP: &str = "ditto";
/// The file Cypress reads to call a version installed.
const CYPRESS_PACKAGE: &str = "Contents/Resources/app/package.json";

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
/// `Cypress.app` with its package file.
fn is_cypress_version_folder(home: &Path, path: &Path) -> bool {
    path.parent() == Some(cypress_root(home).as_path())
        && file_name(path).is_some_and(is_cypress_version)
        && is_dir_safe(path)
        && is_dir_safe(&path.join(CYPRESS_APP))
        && is_plain_file(&path.join(CYPRESS_APP).join(CYPRESS_PACKAGE))
}

/// Installed versions, held while Cypress runs; none while an unzip may be
/// unpacking one.
fn cypress_versions(ctx: &ScanContext<'_>, home: &Path) -> Vec<CleanItem> {
    if ctx.known_running(CYPRESS_UNZIP) {
        return Vec::new();
    }
    let running = ctx.known_running(CYPRESS_PROCESS);
    let mut items = Vec::new();
    for path in list_children(&cypress_root(home), ctx) {
        if is_cypress_version_folder(home, &path) {
            if running {
                ctx.note_held(&path, CYPRESS_PROCESS);
                continue;
            }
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
        // Not `ditto`: the app would ask the user to quit a system tool.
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

    /// No app is running, whatever this machine is doing.
    fn idle() -> MockChecker {
        MockChecker::with_running(Vec::<String>::new())
    }

    fn dir(path: PathBuf) -> PathBuf {
        fs::create_dir_all(&path).unwrap();
        fs::write(path.join("file"), b"payload").unwrap();
        path
    }

    /// A Playwright build folder that finished unpacking.
    fn build(path: PathBuf) -> PathBuf {
        let path = dir(path);
        fs::write(path.join(PLAYWRIGHT_MARKER), b"").unwrap();
        path
    }

    /// A Cypress version folder whose `Cypress.app` is fully unpacked.
    fn version(path: PathBuf) -> PathBuf {
        let package = path.join(CYPRESS_APP).join(CYPRESS_PACKAGE);
        dir(package.parent().unwrap().to_path_buf());
        fs::write(package, b"{}").unwrap();
        path
    }

    #[test]
    fn playwright_offers_only_downloaded_builds() {
        let home = tempfile::tempdir().unwrap();
        let root = playwright_root(home.path());
        let chromium = build(root.join("chromium-1200"));
        let shell = build(root.join("chromium_headless_shell-1200"));
        let tip = build(root.join("chromium_tip_of_tree-1401"));
        let beta = build(root.join("firefox_beta-1504"));
        let firefox = build(root.join("firefox-1497"));
        let webkit = build(root.join("webkit-2227"));
        let ffmpeg = build(root.join("ffmpeg-1011"));
        // Session records, install links and anything else stay.
        dir(root.join("b"));
        fs::write(root.join("b/browser@02f77b3e"), b"{}").unwrap();
        dir(root.join(".links"));
        build(root.join("chromium-"));
        build(root.join("chromium-12a"));
        // The browser name with dashes is not a folder Playwright makes.
        build(root.join("chromium-tip-of-tree-1401"));
        build(root.join("opera-100"));
        dir(root.join("notes"));
        fs::write(root.join("webkit-1"), b"file").unwrap();
        std::os::unix::fs::symlink(&chromium, root.join("chromium-1199")).unwrap();
        // Still unpacking: no marker yet.
        dir(root.join("webkit-2228"));
        let items = playwright_builds(&ScanContext::new(None, &idle()), home.path());
        let mut want = vec![chromium, shell, tip, beta, firefox, webkit, ffmpeg];
        want.sort();
        assert_eq!(paths(&items), want);
        assert!(items.iter().all(|i| i.risk == RiskLevel::Safe));
        assert!(items.iter().all(|i| i.category_id == PLAYWRIGHT_ID));
        assert!(!is_playwright_build(home.path(), &root.join("b")));
        assert!(!is_playwright_build(home.path(), &root));
        assert!(!is_playwright_build(home.path(), &root.join("webkit-2228")));
        let outside = build(home.path().join("other/chromium-1200"));
        assert!(!is_playwright_build(home.path(), &outside));
    }

    #[test]
    fn playwright_skips_a_build_while_its_browser_runs() {
        let home = tempfile::tempdir().unwrap();
        let root = playwright_root(home.path());
        let chromium = build(root.join("chromium-1200"));
        let firefox = build(root.join("firefox-1497"));
        let checker = MockChecker::with_running(["firefox"]);
        let ctx = ScanContext::new(None, &checker);
        let items = playwright_builds(&ctx, home.path());
        assert_eq!(paths(&items), vec![chromium.clone()]);
        assert_eq!(ctx.take_findings().held[&firefox], "firefox");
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
    fn playwright_offers_nothing_while_an_install_holds_the_lock() {
        let home = tempfile::tempdir().unwrap();
        let root = playwright_root(home.path());
        let chromium = build(root.join("chromium-1200"));
        let lock = dir(root.join(PLAYWRIGHT_LOCK));
        assert!(playwright_builds(&ScanContext::new(None, &idle()), home.path()).is_empty());
        assert_eq!(
            playwright_check(home.path(), &chromium),
            Err("Playwright is installing browsers".into())
        );
        // A lock nobody touched for longer than an install would: abandoned.
        let old = SystemTime::now() - PLAYWRIGHT_LOCK_LIVE - Duration::from_secs(5);
        fs::File::open(&lock).unwrap().set_modified(old).unwrap();
        assert_eq!(playwright_check(home.path(), &chromium), Ok(()));
        assert_eq!(
            paths(&playwright_builds(
                &ScanContext::new(None, &idle()),
                home.path()
            )),
            vec![chromium]
        );
    }

    #[test]
    fn cypress_offers_only_version_folders_with_the_app() {
        let home = tempfile::tempdir().unwrap();
        let root = cypress_root(home.path());
        let v13 = version(root.join("13.6.0"));
        let beta = version(root.join("14.0.0-beta.1"));
        // No app inside, an app still unpacking, not a version, or a link:
        // stays.
        dir(root.join("12.0.0/other"));
        dir(root.join("12.1.0/Cypress.app/Contents/MacOS"));
        version(root.join("13.6"));
        version(root.join("latest"));
        let linked = version(home.path().join("elsewhere"));
        std::os::unix::fs::symlink(&linked, root.join("11.0.0")).unwrap();
        let items = cypress_versions(&ScanContext::new(None, &idle()), home.path());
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
    fn cypress_offers_nothing_while_it_runs_or_unzips() {
        let home = tempfile::tempdir().unwrap();
        version(cypress_root(home.path()).join("13.6.0"));
        for (running, held) in [("Cypress", 1), ("ditto", 0)] {
            let checker = MockChecker::with_running([running]);
            let ctx = ScanContext::new(None, &checker);
            assert!(cypress_versions(&ctx, home.path()).is_empty(), "{running}");
            // An unzip may leave half a version: nothing to offer later either.
            assert_eq!(ctx.take_findings().held.len(), held, "{running}");
        }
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
