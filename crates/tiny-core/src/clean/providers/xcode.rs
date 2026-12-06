use super::home;
use crate::error::Result;

use super::{execute_per_item, root_as_item, CleanProvider};
use crate::clean::fs_safe::size_all_checked;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};

const APP: &str = "Xcode";
/// Builds from a terminal, a script or an agent write DerivedData too.
const DERIVED_TOOLS: &[&str] = &[APP, "xcodebuild"];

pub struct XcodeDerivedData;

const DERIVED_ID: &str = "xcode-derived";
const DERIVED_LABEL: &str = "Xcode DerivedData";

impl CleanProvider for XcodeDerivedData {
    fn id(&self) -> &'static str {
        DERIVED_ID
    }
    fn label(&self) -> &'static str {
        DERIVED_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Build output Xcode regenerates on the next build".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Safe
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn quit_apps(&self) -> Vec<&'static str> {
        DERIVED_TOOLS.to_vec()
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let h = match home() {
            Some(h) => h,
            None => return Ok(Vec::new()),
        };
        Ok(derived_items(
            ctx,
            &h.join("Library/Developer/Xcode/DerivedData"),
        ))
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, DERIVED_ID)
    }
}

/// One item per folder directly under `root`: each project's own build data
/// (`<Name>-<hash>`, its `info.plist` names the workspace) and Xcode's shared
/// folders. The Projects page files each under the project that made it, so a
/// project's DerivedData is cleaned with the rest of its output; the category's
/// total is the root's, as it was when `root` was one item. A link is never
/// followed or offered, and files at the top are Xcode's own bookkeeping.
fn derived_items(ctx: &ScanContext<'_>, root: &std::path::Path) -> Vec<CleanItem> {
    let Ok(entries) = std::fs::read_dir(root) else {
        return Vec::new();
    };
    ctx.add_root(root);
    let mut folders: Vec<std::path::PathBuf> = entries
        .filter_map(std::result::Result::ok)
        .filter(|e| e.file_type().is_ok_and(|t| t.is_dir()))
        .map(|e| e.path())
        .collect();
    folders.sort();
    let paths: Vec<&std::path::Path> = folders.iter().map(std::path::PathBuf::as_path).collect();
    let sizes = size_all_checked(&paths, ctx);
    folders
        .iter()
        .zip(sizes)
        .map(|(path, size)| CleanItem {
            category_id: DERIVED_ID.to_string(),
            category_label: DERIVED_LABEL.to_string(),
            path: path.clone(),
            size,
            risk: RiskLevel::Safe,
            evidence: Vec::new(),
        })
        .collect()
}

pub struct XcodeArchives;

const ARCHIVES_ID: &str = "xcode-archives";
const ARCHIVES_LABEL: &str = "Xcode Archives";

impl CleanProvider for XcodeArchives {
    fn id(&self) -> &'static str {
        ARCHIVES_ID
    }
    fn label(&self) -> &'static str {
        ARCHIVES_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "App archives from past Xcode builds; needed only to re-export or symbolicate those builds"
            .into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn requires_app_quit(&self) -> Option<&'static str> {
        Some(APP)
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let h = match home() {
            Some(h) => h,
            None => return Ok(Vec::new()),
        };
        let root = h.join("Library/Developer/Xcode/Archives");
        Ok(root_as_item(
            ctx,
            &root,
            ARCHIVES_ID,
            ARCHIVES_LABEL,
            RiskLevel::Review,
        ))
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, ARCHIVES_ID)
    }
}

pub struct XcodeDeviceSupport;

const DS_ID: &str = "xcode-devicesupport";
const DS_LABEL: &str = "Xcode DeviceSupport";
/// Where Xcode keeps the symbols it copies from each OS version a device
/// ran, one folder per OS (`xrOS` is visionOS's early name).
const DEVICE_SUPPORT_ROOTS: &[&str] = &[
    "Library/Developer/Xcode/iOS DeviceSupport",
    "Library/Developer/Xcode/watchOS DeviceSupport",
    "Library/Developer/Xcode/tvOS DeviceSupport",
    "Library/Developer/Xcode/visionOS DeviceSupport",
    "Library/Developer/Xcode/xrOS DeviceSupport",
];

impl CleanProvider for XcodeDeviceSupport {
    fn id(&self) -> &'static str {
        DS_ID
    }
    fn label(&self) -> &'static str {
        DS_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Device support files for older OS versions, which Xcode copies again when such a device connects; the newest per OS is kept".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn requires_app_quit(&self) -> Option<&'static str> {
        Some(APP)
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let h = match home() {
            Some(h) => h,
            None => return Ok(Vec::new()),
        };
        Ok(device_support(ctx, &h)
            .iter()
            .flat_map(|path| root_as_item(ctx, path, DS_ID, DS_LABEL, RiskLevel::Review))
            .collect())
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, DS_ID)
    }
    fn check_item(&self, path: &std::path::Path) -> std::result::Result<(), String> {
        let h = home().ok_or("HOME is not set")?;
        if device_support(&ScanContext::unchecked(), &h)
            .iter()
            .any(|p| p == path)
        {
            Ok(())
        } else {
            Err("it is the newest device support of its OS, or no longer there".into())
        }
    }
}

/// Every device support folder of `home` except, per OS, those of its
/// newest version. A folder whose name holds no version is kept.
fn device_support(ctx: &ScanContext<'_>, home: &std::path::Path) -> Vec<std::path::PathBuf> {
    let mut out = Vec::new();
    for root in DEVICE_SUPPORT_ROOTS {
        let versions: Vec<(std::path::PathBuf, Vec<u64>)> =
            crate::clean::fs_safe::list_children(&home.join(root), ctx)
                .into_iter()
                .filter(|p| crate::clean::fs_safe::is_dir_safe(p))
                .filter_map(|p| {
                    let key = os_version(p.file_name()?.to_str()?)?;
                    Some((p, key))
                })
                .collect();
        let Some(newest) = versions.iter().map(|(_, key)| key).max().cloned() else {
            continue;
        };
        out.extend(
            versions
                .into_iter()
                .filter(|(_, key)| *key != newest)
                .map(|(path, _)| path),
        );
    }
    out
}

/// The OS version a device support folder is named for: its first word
/// made of digits and dots (`17.0` in `iPhone15,2 17.0 (21A329)` or
/// `17.0 (21A329) arm64e`), as numbers.
fn os_version(name: &str) -> Option<Vec<u64>> {
    name.split_whitespace()
        .find(|word| {
            word.starts_with(|c: char| c.is_ascii_digit())
                && word.chars().all(|c| c.is_ascii_digit() || c == '.')
        })
        .map(|word| word.split('.').filter_map(|n| n.parse().ok()).collect())
}

pub struct XcodeCaches;

const CACHES_ID: &str = "xcode-caches";
const CACHES_LABEL: &str = "Xcode documentation and test devices";
/// Xcode's downloaded documentation index, and the simulator clones
/// `xcodebuild` makes to run tests in parallel and leaves behind.
const XCODE_CACHES: &[&str] = &[
    "Library/Developer/Xcode/DocumentationCache",
    "Library/Developer/XCTestDevices",
];
const CACHES_TOOLS: &[&str] = &[APP, "xcodebuild", "Simulator", "simctl"];

impl CleanProvider for XcodeCaches {
    fn id(&self) -> &'static str {
        CACHES_ID
    }
    fn label(&self) -> &'static str {
        CACHES_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Xcode's documentation cache and the test simulators xcodebuild leaves behind; Xcode makes them again".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn quit_apps(&self) -> Vec<&'static str> {
        CACHES_TOOLS.to_vec()
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let Some(h) = home() else {
            return Ok(Vec::new());
        };
        Ok(xcode_caches(ctx, &h))
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, CACHES_ID)
    }
}

/// Each of `XCODE_CACHES` that is a real folder holding something.
fn xcode_caches(ctx: &ScanContext<'_>, home: &std::path::Path) -> Vec<CleanItem> {
    XCODE_CACHES
        .iter()
        .map(|rel| home.join(rel))
        .filter(|root| crate::clean::fs_safe::is_dir_safe(root))
        .flat_map(|root| root_as_item(ctx, &root, CACHES_ID, CACHES_LABEL, RiskLevel::Review))
        .filter(|item| item.size > 0)
        .collect()
}

pub struct XcodePreviews;

const PREVIEWS_ID: &str = "xcode-previews";
const PREVIEWS_LABEL: &str = "Xcode Previews";
/// Previews' build products and the simulator devices that render them.
const PREVIEWS_DIR: &str = "Library/Developer/Xcode/UserData/Previews";

impl CleanProvider for XcodePreviews {
    fn id(&self) -> &'static str {
        PREVIEWS_ID
    }
    fn label(&self) -> &'static str {
        PREVIEWS_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "SwiftUI preview builds and their simulators; Xcode makes them again the next time a \
         preview runs"
            .into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Safe
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    /// Xcode runs the previews, so it holds them open while it runs.
    fn requires_app_quit(&self) -> Option<&'static str> {
        Some(APP)
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let Some(h) = home() else {
            return Ok(Vec::new());
        };
        Ok(previews(ctx, &h))
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, PREVIEWS_ID)
    }
}

/// `home`'s Previews folder as one item, when it is a real folder.
fn previews(ctx: &ScanContext<'_>, home: &std::path::Path) -> Vec<CleanItem> {
    let root = home.join(PREVIEWS_DIR);
    if !crate::clean::fs_safe::is_dir_safe(&root) {
        return Vec::new();
    }
    root_as_item(ctx, &root, PREVIEWS_ID, PREVIEWS_LABEL, RiskLevel::Safe)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::discover::{discover_checked, CategoryOutcome};
    use crate::clean::process::test_support::MockChecker;

    #[test]
    fn previews_are_one_item_moved_like_any_path() {
        let home = tempfile::tempdir().unwrap();
        assert!(previews(&ScanContext::unchecked(), home.path()).is_empty());
        let root = home.path().join(PREVIEWS_DIR);
        std::fs::create_dir_all(root.join("Simulator Devices")).unwrap();
        std::fs::write(root.join("Simulator Devices/x"), vec![1u8; 8192]).unwrap();
        let items = previews(&ScanContext::unchecked(), home.path());
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].path, root);
        assert!(items[0].size >= 8192);
        assert_eq!(items[0].risk, RiskLevel::Safe);
        assert!(XcodePreviews.desktop_trash_paths());
        assert_eq!(XcodePreviews.desktop_tool(), None);
    }

    fn support(home: &std::path::Path, os: &str, names: &[&str]) {
        for name in names {
            let dir = home
                .join(format!("Library/Developer/Xcode/{os} DeviceSupport"))
                .join(name);
            std::fs::create_dir_all(dir.join("Symbols")).unwrap();
            std::fs::write(dir.join("Symbols/dyld"), vec![1u8; 4096]).unwrap();
        }
    }

    #[test]
    fn device_support_keeps_the_newest_version_of_each_os() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        support(
            h,
            "iOS",
            &[
                "16.4 (20E247)",
                "iPhone15,2 17.0 (21A329)",
                "iPhone16,1 17.10.1 (21H1)",
                "17.2 (21C62) arm64e",
                "iPad14,1 17.10.1 (21H1)",
            ],
        );
        support(
            h,
            "watchOS",
            &["Watch6,1 10.0 (21R356)", "Watch7,1 11.1 (22R1)"],
        );
        support(h, "tvOS", &["18.0 (22J357)"]);
        support(h, "visionOS", &["1.0 (21N305)", "2.1 (22N1)"]);
        support(h, "iOS", &["unknown-device"]);
        let mut names: Vec<String> = device_support(&ScanContext::unchecked(), h)
            .iter()
            .map(|p| {
                p.strip_prefix(h.join("Library/Developer/Xcode"))
                    .unwrap()
                    .display()
                    .to_string()
            })
            .collect();
        names.sort();
        assert_eq!(
            names,
            [
                "iOS DeviceSupport/16.4 (20E247)",
                "iOS DeviceSupport/17.2 (21C62) arm64e",
                "iOS DeviceSupport/iPhone15,2 17.0 (21A329)",
                "visionOS DeviceSupport/1.0 (21N305)",
                "watchOS DeviceSupport/Watch6,1 10.0 (21R356)",
            ]
        );
        assert_eq!(
            os_version("iPhone16,1 17.10.1 (21H1)"),
            Some(vec![17, 10, 1])
        );
        assert_eq!(os_version("unknown-device"), None);
    }

    #[test]
    fn documentation_cache_and_test_devices_are_offered_when_they_hold_something() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        assert!(xcode_caches(&ScanContext::unchecked(), h).is_empty());
        let docs = h.join("Library/Developer/Xcode/DocumentationCache/v257");
        std::fs::create_dir_all(&docs).unwrap();
        std::fs::write(docs.join("index"), vec![1u8; 4096]).unwrap();
        std::fs::create_dir_all(h.join("Library/Developer/XCTestDevices")).unwrap();
        let items = xcode_caches(&ScanContext::unchecked(), h);
        assert_eq!(items.len(), 1, "an empty XCTestDevices is not a row");
        assert!(items[0].path.ends_with("DocumentationCache"));
        assert_eq!(XcodeCaches.quit_apps(), CACHES_TOOLS);
    }

    /// RP-06: a build outside Xcode writes DerivedData too.
    #[test]
    fn derived_data_is_offered_one_folder_per_project_and_never_a_link_or_a_file() {
        let root = tempfile::tempdir().unwrap();
        let root = root.path();
        for name in ["App-abcdefghijklmnopqrstuvwxyzab", "ModuleCache.noindex"] {
            std::fs::create_dir_all(root.join(name)).unwrap();
            std::fs::write(root.join(name).join("blob"), vec![1u8; 8192]).unwrap();
        }
        std::fs::write(root.join("info.plist"), b"x").unwrap();
        std::os::unix::fs::symlink(root.join("ModuleCache.noindex"), root.join("link")).unwrap();
        let items = derived_items(&ScanContext::unchecked(), root);
        let names: Vec<_> = items
            .iter()
            .map(|i| i.path.file_name().unwrap().to_str().unwrap().to_string())
            .collect();
        assert_eq!(
            names,
            ["App-abcdefghijklmnopqrstuvwxyzab", "ModuleCache.noindex"]
        );
        assert!(items
            .iter()
            .all(|i| i.category_id == DERIVED_ID && i.size > 0));
        assert!(derived_items(&ScanContext::unchecked(), &root.join("missing")).is_empty());
    }

    #[test]
    fn derived_data_is_skipped_while_xcodebuild_runs() {
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(XcodeDerivedData)];
        let checker = MockChecker::with_running(["xcodebuild"]);
        let found = discover_checked(&providers, &ScanContext::new(None, &checker), None);
        assert!(matches!(
            &found.categories[0].outcome,
            CategoryOutcome::AppRunning { app } if app == "xcodebuild"
        ));
        assert_eq!(
            XcodeDerivedData.item_apps(std::path::Path::new("/x")),
            ["Xcode", "xcodebuild"]
        );
    }

    #[test]
    fn previews_are_skipped_while_xcode_runs() {
        let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(XcodePreviews)];
        let checker = MockChecker::with_running(["Xcode"]);
        let found = discover_checked(&providers, &ScanContext::new(None, &checker), None);
        assert!(matches!(
            &found.categories[0].outcome,
            CategoryOutcome::AppRunning { app } if app == "Xcode"
        ));
        assert_eq!(
            XcodePreviews.item_apps(std::path::Path::new("/x")),
            ["Xcode"]
        );
    }
}
