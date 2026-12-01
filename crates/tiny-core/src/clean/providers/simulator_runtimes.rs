//! Simulator runtimes no simulator has ever run on, when `simctl` exists.
//! `xcrun simctl runtime list -j` (keyed by image UUID) is joined with
//! `xcrun simctl list devices -j` (keyed by runtime identifier) on
//! `runtimeIdentifier`, never on display names: `runtime list` names an
//! image by its full version ("iOS 26.4.1") while devices group under the
//! short one ("iOS 26.4").
//!
//! An image is offered only when it is Ready, deletable, the only image for
//! its runtime identifier (devices cannot say which of two they use) and
//! unused. Xcode creates a default device for every runtime it installs, so
//! "has a device" does not mean used: a runtime is used when the image
//! records a use (`lastUsedAt`), when a device of the default set was ever
//! booted, or when the Xcode Previews
//! or parallel-testing set holds a device of it (those sets only gain devices
//! by being used). When either of those two sets cannot be read, the stricter
//! rule applies: any default device keeps the runtime.
//!
//! An unused image installed more than [`TICK_AFTER`] ago is Safe (ticked
//! ahead); a younger one, or one whose disk image has no readable date, is
//! Review, so someone who just installed Xcode is not told to remove it.
//! Removal is `xcrun simctl runtime delete <image UUID>`, which simctl
//! finishes in the background, so it is reported as requested; Xcode
//! downloads a runtime again when it is needed. Without `simctl`,
//! `simulator-runtime-images` reports the runtimes instead.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, SystemTime};

use crate::engine_error;
use crate::error::Result;

use super::ios_simulators::SIMULATOR_APPS;
use super::simulator_devices::{is_udid, simctl_found, LIST_ARGS, XCRUN};
use super::tool_command::run_tool_command;
use super::{run_tool, CleanProvider, DesktopTool};
use crate::clean::fs_safe::is_dir_safe;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};
use crate::runner::CommandRunner;

const ID: &str = "simulator-runtimes";
const LABEL: &str = "Unused simulator runtimes";
const RUNTIME_ARGS: &[&str] = &["simctl", "runtime", "list", "-j"];
/// Xcode Previews' own device set.
const PREVIEWS_ARGS: &[&str] = &["simctl", "--set", "previews", "list", "devices", "-j"];
/// The clones parallel testing makes (`~/Library/Developer/XCTestDevices`).
const TESTING_ARGS: &[&str] = &["simctl", "--set", "testing", "list", "devices", "-j"];
/// How long an unused runtime must have been installed before its removal is
/// ticked ahead.
pub(super) const TICK_AFTER: Duration = Duration::from_secs(90 * 24 * 60 * 60);
/// System-wide CoreSimulator data; without it no runtime is installed and
/// `xcrun` is never spawned.
pub(super) const CORESIMULATOR: &str = "/Library/Developer/CoreSimulator";

const NOT_A_RUNTIME: &str = "not a simulator runtime";

const PLACEHOLDER_PREFIX: &str = "<simulator-runtime:";
const PLACEHOLDER_SUFFIX: &str = ">";

/// A runtime image has no path TinySift may act on, so its item path names
/// the image UUID: `<simulator-runtime:UUID>`.
pub(super) fn placeholder(uuid: &str) -> PathBuf {
    PathBuf::from(format!("{PLACEHOLDER_PREFIX}{uuid}{PLACEHOLDER_SUFFIX}"))
}

/// The image UUID of a placeholder, only when it is a well-formed UUID.
pub(super) fn placeholder_uuid(path: &Path) -> Option<&str> {
    path.to_str()?
        .strip_prefix(PLACEHOLDER_PREFIX)?
        .strip_suffix(PLACEHOLDER_SUFFIX)
        .filter(|uuid| is_udid(uuid))
}

/// One image of `simctl runtime list -j`. Optional fields that are missing
/// keep the image from being offered.
#[derive(Debug, Clone, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct RuntimeImage {
    runtime_identifier: String,
    version: Option<String>,
    build: Option<String>,
    size_bytes: Option<u64>,
    deletable: Option<bool>,
    state: Option<String>,
    /// The disk image; its creation or status-change time, whichever is
    /// later, is when the runtime was installed.
    path: Option<String>,
    /// Any value means a device of the image booted: on Xcode 27.2
    /// (2026-12-01) booting a throwaway tvOS device wrote it, and it stayed
    /// after that device was deleted, so it also covers devices a CI tool or
    /// a cleaned Previews set no longer lists.
    last_used_at: Option<serde_json::Value>,
}

/// `simctl list devices -j`: runtime identifier -> devices.
#[derive(Default, serde::Deserialize)]
struct DeviceList {
    devices: BTreeMap<String, Vec<DeviceEntry>>,
}

impl DeviceList {
    fn of(&self, runtime: &str) -> &[DeviceEntry] {
        self.devices.get(runtime).map_or(&[], Vec::as_slice)
    }
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct DeviceEntry {
    #[allow(dead_code)]
    udid: String,
    /// Written when the device boots: seen on Xcode 27.2 (2026-12-01, a
    /// throwaway tvOS device booted headless had it; Xcode's never-booted
    /// default devices do not).
    last_used_at: Option<serde_json::Value>,
    /// The same fact under the name earlier Xcode releases are documented to
    /// use; not seen on Xcode 27.2, kept so either name counts.
    last_booted_at: Option<serde_json::Value>,
    state: Option<String>,
    data_path_size: Option<u64>,
}

/// A device that never booted holds only what Xcode seeds it with (4 KB to
/// 18 MB on Xcode 27); one that booted holds far more.
const SEEDED_DATA_MAX: u64 = 64 * 1024 * 1024;

impl DeviceEntry {
    /// Fails closed: a missing state, a state other than Shutdown, a boot
    /// date or more data than a fresh device holds all count as used.
    fn ever_used(&self) -> bool {
        self.last_used_at.is_some()
            || self.last_booted_at.is_some()
            || self.state.as_deref() != Some("Shutdown")
            || self
                .data_path_size
                .is_none_or(|size| size > SEEDED_DATA_MAX)
    }
}

/// The device sets that say whether a runtime is used.
struct DeviceSets {
    default: DeviceList,
    /// Previews and parallel-testing devices; `None` when either set could
    /// not be read, which falls back to "any default device keeps it".
    in_use: Option<Vec<DeviceList>>,
}

impl DeviceSets {
    fn uses(&self, runtime: &str) -> bool {
        let default = self.default.of(runtime);
        match &self.in_use {
            None => !default.is_empty(),
            Some(sets) => {
                default.iter().any(DeviceEntry::ever_used)
                    || sets.iter().any(|set| !set.of(runtime).is_empty())
            }
        }
    }
}

/// Images (by UUID) that are Ready, deletable, the only image for their
/// runtime identifier and used by no device set.
fn orphans(
    runtimes: BTreeMap<String, RuntimeImage>,
    devices: &DeviceSets,
) -> Vec<(String, RuntimeImage)> {
    let mut images_per_runtime: BTreeMap<String, usize> = BTreeMap::new();
    for image in runtimes.values() {
        *images_per_runtime
            .entry(image.runtime_identifier.clone())
            .or_default() += 1;
    }
    let unused = |image: &RuntimeImage| {
        images_per_runtime.get(&image.runtime_identifier) == Some(&1)
            && image.last_used_at.is_none()
            && !devices.uses(&image.runtime_identifier)
    };
    runtimes
        .into_iter()
        .filter(|(uuid, image)| {
            is_udid(uuid)
                && image.state.as_deref() == Some("Ready")
                && image.deletable == Some(true)
                && unused(image)
        })
        .collect()
}

/// Safe once the image is older than [`TICK_AFTER`]; Review when younger or
/// when its date cannot be read.
fn risk_by_age(installed: Option<SystemTime>, now: SystemTime) -> RiskLevel {
    match installed.and_then(|at| now.duration_since(at).ok()) {
        Some(age) if age > TICK_AFTER => RiskLevel::Safe,
        _ => RiskLevel::Review,
    }
}

/// The later of the disk image's creation and status-change times: a file
/// moved or cloned into place keeps an older creation time, but its
/// status-change time is when it arrived.
fn installed(path: &Path) -> Option<SystemTime> {
    use std::os::unix::fs::MetadataExt;
    let meta = std::fs::symlink_metadata(path).ok()?;
    let changed = u64::try_from(meta.ctime())
        .ok()
        .map(|secs| SystemTime::UNIX_EPOCH + Duration::from_secs(secs));
    meta.created().ok().max(changed)
}

pub struct SimulatorRuntimes {
    runner: Arc<dyn CommandRunner>,
    coresimulator: PathBuf,
    installed_at: fn(&Path) -> Option<SystemTime>,
    now: fn() -> SystemTime,
}

impl SimulatorRuntimes {
    pub fn with_runner(runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            runner,
            coresimulator: PathBuf::from(CORESIMULATOR),
            installed_at: installed,
            now: SystemTime::now,
        }
    }

    fn device_sets(&self) -> Result<DeviceSets> {
        let default = self.simctl_json(LIST_ARGS)?;
        let in_use = [PREVIEWS_ARGS, TESTING_ARGS]
            .iter()
            .map(|args| self.simctl_json::<DeviceList>(args).ok())
            .collect();
        Ok(DeviceSets { default, in_use })
    }

    fn simctl_json<T: serde::de::DeserializeOwned>(&self, args: &[&str]) -> Result<T> {
        let out = run_tool(self.runner.as_ref(), XCRUN, args)?;
        if !out.success() {
            return Err(engine_error!(
                "xcrun {} failed: {}",
                args.join(" "),
                out.stderr.trim()
            ));
        }
        serde_json::from_str(&out.stdout)
            .map_err(|e| engine_error!("unexpected xcrun {} output: {e}", args.join(" ")))
    }

    /// The unused images, and whether every device set was read; without
    /// that the stricter rule picked them, and none is ticked ahead.
    fn unused_runtimes(&self) -> Result<(Vec<(String, RuntimeImage)>, bool)> {
        let runtimes = self.simctl_json(RUNTIME_ARGS)?;
        let sets = self.device_sets()?;
        Ok((orphans(runtimes, &sets), sets.in_use.is_some()))
    }
}

impl CleanProvider for SimulatorRuntimes {
    fn owns_tool_id(&self, path: &std::path::Path) -> bool {
        placeholder_uuid(path).is_some()
    }

    fn id(&self) -> &'static str {
        ID
    }
    fn label(&self) -> &'static str {
        LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Simulator runtimes no simulator was ever started on and no Xcode Previews or test device uses, per xcrun simctl; Xcode downloads them again when needed"
            .into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn quit_apps(&self) -> Vec<&'static str> {
        SIMULATOR_APPS.to_vec()
    }
    /// Only with `simctl`; without it `simulator-runtime-images` reports
    /// the runtimes, so this category is left out rather than unavailable.
    fn available(&self) -> bool {
        is_dir_safe(&self.coresimulator) && simctl_found(self.runner.as_ref())
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let mut items = Vec::new();
        let now = (self.now)();
        let (unused, every_set_read) = self.unused_runtimes()?;
        for (uuid, image) in unused {
            let path = placeholder(&uuid);
            // simctl's figure, not the blocks deleting would free.
            ctx.note_size_upper_bound(&path);
            let installed = image
                .path
                .as_deref()
                .and_then(|p| (self.installed_at)(Path::new(p)));
            items.push(CleanItem {
                category_id: ID.to_string(),
                category_label: LABEL.to_string(),
                path,
                size: image.size_bytes.unwrap_or(0),
                risk: if every_set_read {
                    risk_by_age(installed, now)
                } else {
                    RiskLevel::Review
                },
                evidence: vec![Evidence::SimulatorRuntime {
                    identifier: image.runtime_identifier,
                    version: image.version.unwrap_or_default(),
                    build: image.build.unwrap_or_default(),
                }],
            });
        }
        Ok(items)
    }
    /// The join again, right before the delete: a device created since the
    /// scan keeps its runtime.
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let uuid = placeholder_uuid(path).ok_or(NOT_A_RUNTIME)?;
        let (unused, _) = self
            .unused_runtimes()
            .map_err(|e| format!("could not check simulator runtimes again: {e}"))?;
        if unused.iter().any(|(image, _)| image == uuid) {
            Ok(())
        } else {
            Err("no longer an unused simulator runtime".into())
        }
    }
    /// The category exists only where `simctl` was found.
    fn desktop_tool(&self) -> Option<DesktopTool> {
        Some(DesktopTool::Request)
    }
    fn run_desktop_tool(&self, item: &CleanItem) -> std::result::Result<(), String> {
        let uuid = placeholder_uuid(&item.path).ok_or(NOT_A_RUNTIME)?;
        run_tool_command(
            self.runner.as_ref(),
            XCRUN,
            &["simctl", "runtime", "delete", uuid],
        )
    }
    /// Trash and HardDelete both run `simctl runtime delete`: a runtime
    /// has no Trash semantics.
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        if matches!(action, ExecAction::EmptyTrash) {
            return Err(engine_error!("{} provider does not accept EmptyTrash", ID));
        }
        let mut report = ExecReport::default();
        for item in items {
            let Some(uuid) = placeholder_uuid(&item.path) else {
                report
                    .failed
                    .push((item.path.clone(), NOT_A_RUNTIME.to_string()));
                continue;
            };
            let delete = ["simctl", "runtime", "delete", uuid];
            if self.runner.run(XCRUN, &delete).success {
                report.removal_requested.push(item.path.clone());
            } else {
                let reason = format!("xcrun simctl runtime delete {uuid} failed");
                report.failed.push((item.path.clone(), reason));
            }
        }
        Ok(report)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::providers::simulator_devices::FIND_ARGS;
    use crate::clean::providers::{desktop_report_only, known_category_ids, ReportOnly};
    use crate::runner::test_support::MockRunner;

    const ORPHAN: &str = "0A8C5D2E-1111-4A1B-8C2D-3E4F5A6B7C8D";
    const WITH_DEVICES: &str = "0A8C5D2E-2222-4A1B-8C2D-3E4F5A6B7C8D";
    const TWIN_A: &str = "0A8C5D2E-3333-4A1B-8C2D-3E4F5A6B7C8D";
    const TWIN_B: &str = "0A8C5D2E-4444-4A1B-8C2D-3E4F5A6B7C8D";
    const NOT_DELETABLE: &str = "0A8C5D2E-5555-4A1B-8C2D-3E4F5A6B7C8D";
    const DELETING: &str = "0A8C5D2E-6666-4A1B-8C2D-3E4F5A6B7C8D";
    const POINT_RELEASE: &str = "0A8C5D2E-7777-4A1B-8C2D-3E4F5A6B7C8D";
    const RT: &str = "com.apple.CoreSimulator.SimRuntime";

    fn image(uuid: &str, runtime: &str, version: &str, deletable: bool, state: &str) -> String {
        format!(
            r#""{uuid}": {{
    "build": "B-{version}", "deletable": {deletable}, "identifier": "{uuid}",
    "kind": "Disk Image", "path": "/System/Library/AssetsV2/x/{uuid}.dmg",
    "platformIdentifier": "com.apple.platform.iphonesimulator",
    "runtimeIdentifier": "{RT}.{runtime}", "signatureState": "Verified",
    "sizeBytes": 8000000000, "state": "{state}", "version": "{version}"
  }}"#
        )
    }

    fn runtime_json() -> String {
        let images = [
            image(ORPHAN, "iOS-17-0", "17.0", true, "Ready"),
            image(WITH_DEVICES, "iOS-18-0", "18.0", true, "Ready"),
            image(TWIN_A, "watchOS-10-0", "10.0", true, "Ready"),
            image(TWIN_B, "watchOS-10-0", "10.0.1", true, "Ready"),
            image(NOT_DELETABLE, "tvOS-17-0", "17.0", false, "Ready"),
            image(DELETING, "xrOS-1-0", "1.0", true, "Deleting"),
            // Devices group under "iOS 26.4"; a name join would miss them.
            image(POINT_RELEASE, "iOS-26-4", "26.4.1", true, "Ready"),
            image("../../Documents", "iOS-15-0", "15.0", true, "Ready"),
        ];
        format!("{{{}}}", images.join(",\n"))
    }

    fn devices_json() -> String {
        format!(
            r#"{{"devices": {{
  "{RT}.iOS-17-0": [],
  "{RT}.iOS-18-0": [{{"udid": "6F1C0E52-7A0B-4C1D-9E2F-3A4B5C6D7E8F", "name": "iPhone 16", "isAvailable": true}}],
  "{RT}.iOS-26-4": [{{"udid": "6F1C0E52-7A0B-4C1D-9E2F-3A4B5C6D7E90", "name": "iPhone 17", "isAvailable": true}}]
}}}}"#
        )
    }

    fn listing() -> MockRunner {
        MockRunner::new()
            .with_exit(XCRUN, RUNTIME_ARGS, 0, &runtime_json())
            .with_exit(XCRUN, LIST_ARGS, 0, &devices_json())
    }

    fn provider(runner: MockRunner) -> (SimulatorRuntimes, Arc<MockRunner>) {
        let runner = Arc::new(runner);
        (SimulatorRuntimes::with_runner(runner.clone()), runner)
    }

    fn item(path: PathBuf) -> CleanItem {
        CleanItem {
            category_id: ID.into(),
            category_label: LABEL.into(),
            path,
            size: 0,
            risk: RiskLevel::Review,
            evidence: Vec::new(),
        }
    }

    #[test]
    fn only_unused_ready_deletable_sole_images_are_offered() {
        let (p, _) = provider(listing());
        let ctx = ScanContext::unchecked();
        let items = p.discover(&ctx).unwrap();
        let paths: Vec<_> = items.iter().map(|i| i.path.clone()).collect();
        assert_eq!(paths, vec![placeholder(ORPHAN)]);
        assert_eq!(items[0].size, 8_000_000_000);
        assert_eq!(items[0].risk, RiskLevel::Review);
        assert_eq!(
            items[0].evidence,
            vec![Evidence::SimulatorRuntime {
                identifier: format!("{RT}.iOS-17-0"),
                version: "17.0".into(),
                build: "B-17.0".into(),
            }]
        );
        assert!(ctx
            .take_findings()
            .size_upper_bound
            .contains(&placeholder(ORPHAN)));
    }

    #[test]
    fn devices_are_matched_on_the_runtime_identifier_not_the_version_name() {
        let runtimes: BTreeMap<String, RuntimeImage> =
            serde_json::from_str(&runtime_json()).unwrap();
        let devices = DeviceSets {
            default: serde_json::from_str(&devices_json()).unwrap(),
            in_use: None,
        };
        let unused: Vec<String> = orphans(runtimes, &devices)
            .into_iter()
            .map(|(uuid, _)| uuid)
            .collect();
        assert!(!unused.contains(&POINT_RELEASE.to_string()));
        assert!(!unused.contains(&WITH_DEVICES.to_string()));
        assert!(!unused.contains(&TWIN_A.to_string()), "two images, one id");
        assert!(!unused.contains(&TWIN_B.to_string()));
        assert!(!unused.contains(&NOT_DELETABLE.to_string()));
        assert!(!unused.contains(&DELETING.to_string()));
        assert_eq!(unused, vec![ORPHAN.to_string()]);
    }

    #[test]
    fn a_failed_or_unparsable_listing_fails_discovery() {
        let ctx = ScanContext::unchecked();
        let runners = [
            MockRunner::new()
                .with_exit(XCRUN, RUNTIME_ARGS, 1, "")
                .with_exit(XCRUN, LIST_ARGS, 0, &devices_json()),
            MockRunner::new()
                .with_exit(XCRUN, RUNTIME_ARGS, 0, "== Runtimes ==")
                .with_exit(XCRUN, LIST_ARGS, 0, &devices_json()),
            MockRunner::new()
                .with_exit(XCRUN, RUNTIME_ARGS, 0, &runtime_json())
                .with_exit(XCRUN, LIST_ARGS, 1, ""),
            MockRunner::new()
                .with_exit(XCRUN, RUNTIME_ARGS, 0, &runtime_json())
                .with_exit(
                    XCRUN,
                    LIST_ARGS,
                    0,
                    r#"{"devices": {"x": [{"name": "no udid"}]}}"#,
                ),
        ];
        for runner in runners {
            assert!(provider(runner).0.discover(&ctx).is_err());
        }
    }

    #[test]
    fn available_only_with_simctl_and_never_spawns_without_coresimulator() {
        let dir = tempfile::tempdir().unwrap();
        let with = |runner: MockRunner, root: PathBuf| {
            let runner = Arc::new(runner);
            let p = SimulatorRuntimes {
                coresimulator: root,
                ..SimulatorRuntimes::with_runner(runner.clone())
            };
            (p.available(), runner)
        };
        let (found, runner) = with(listing(), dir.path().join("missing"));
        assert!(!found);
        assert!(runner.output_calls.lock().unwrap().is_empty());
        let no_simctl = MockRunner::new().with_exit(XCRUN, FIND_ARGS, 72, "");
        assert!(!with(no_simctl, dir.path().to_path_buf()).0);
        let simctl = MockRunner::new().with_exit(XCRUN, FIND_ARGS, 0, "/usr/bin/simctl\n");
        assert!(with(simctl, dir.path().to_path_buf()).0);
        let (p, _) = provider(MockRunner::new());
        assert_eq!(p.required_tool(), None, "left out, not unavailable");
    }

    #[test]
    fn execute_requests_removal_through_simctl_per_image() {
        let delete = ["simctl", "runtime", "delete", ORPHAN];
        let (p, runner) = provider(MockRunner::new().with_response(XCRUN, &delete, true, ""));
        for action in [ExecAction::Trash, ExecAction::HardDelete] {
            let report = p.execute(&[item(placeholder(ORPHAN))], action).unwrap();
            assert_eq!(report.removal_requested, vec![placeholder(ORPHAN)]);
            assert!(report.removed_paths.is_empty(), "not freed yet");
            assert!(report.failed.is_empty());
        }
        let expected = format!("{XCRUN} simctl runtime delete {ORPHAN}");
        assert_eq!(
            runner.run_calls.lock().unwrap().clone(),
            vec![expected.clone(), expected]
        );
    }

    #[test]
    fn the_desktop_requests_removal_through_simctl_with_the_identifier_only() {
        let runner = listing().with_exit(XCRUN, &["simctl", "runtime", "delete", ORPHAN], 0, "");
        let (runtimes, runner) = provider(runner);
        assert_eq!(runtimes.desktop_tool(), Some(DesktopTool::Request));
        assert_eq!(
            runtimes.run_desktop_tool(&item(placeholder(ORPHAN))),
            Ok(())
        );
        assert_eq!(
            runtimes.run_desktop_tool(&item(PathBuf::from("/System/Library/AssetsV2/x.dmg"))),
            Err(NOT_A_RUNTIME.into())
        );
        let calls = runner.output_calls.lock().unwrap().clone();
        assert_eq!(calls, [format!("{XCRUN} simctl runtime delete {ORPHAN}")]);
        assert!(
            runner.run_calls.lock().unwrap().is_empty(),
            "never the CLI's unbounded run"
        );
    }

    #[test]
    fn a_failed_delete_is_reported() {
        let (p, _) = provider(MockRunner::new());
        let report = p
            .execute(&[item(placeholder(ORPHAN))], ExecAction::HardDelete)
            .unwrap();
        assert!(report.removal_requested.is_empty());
        assert_eq!(
            report.failed,
            vec![(
                placeholder(ORPHAN),
                format!("xcrun simctl runtime delete {ORPHAN} failed")
            )]
        );
    }

    #[test]
    fn execute_refuses_anything_but_a_runtime_placeholder() {
        let (p, runner) = provider(MockRunner::new());
        let paths = [
            PathBuf::from("/System/Library/AssetsV2/x/0A8C5D2E-1111-4A1B-8C2D-3E4F5A6B7C8D.dmg"),
            PathBuf::from("<simulator-runtime:../../Documents>"),
            PathBuf::from(format!("/tmp/{ORPHAN}")),
        ];
        let items: Vec<_> = paths.iter().cloned().map(item).collect();
        let report = p.execute(&items, ExecAction::HardDelete).unwrap();
        assert_eq!(report.failed.len(), paths.len());
        assert!(report.removal_requested.is_empty());
        assert!(runner.run_calls.lock().unwrap().is_empty());
        assert!(p.execute(&items, ExecAction::EmptyTrash).is_err());
    }

    #[test]
    fn the_guard_repeats_the_join_before_each_delete() {
        let (p, _) = provider(listing());
        assert!(p.check_item(&placeholder(ORPHAN)).is_ok());
        assert!(p.check_item(&placeholder(WITH_DEVICES)).is_err());
        assert!(p.check_item(Path::new("/System/Library/AssetsV2")).is_err());
        let (failing, _) = provider(MockRunner::new());
        assert!(failing.check_item(&placeholder(ORPHAN)).is_err());
    }

    #[test]
    fn placeholders_carry_only_well_formed_uuids() {
        assert_eq!(placeholder_uuid(&placeholder(ORPHAN)), Some(ORPHAN));
        for bad in [
            "<simulator-runtime:../../x>",
            "<simulator-runtime:>",
            "/System/Library/AssetsV2",
            "<tmutil:com.apple.TimeMachine.2026-10-22-120000.local>",
        ] {
            assert_eq!(placeholder_uuid(Path::new(bad)), None, "{bad}");
        }
    }

    #[test]
    fn registered_review_and_report_only_on_the_desktop() {
        let (p, _) = provider(MockRunner::new());
        assert!(known_category_ids().contains(&ID));
        assert_eq!(p.risk(), RiskLevel::Review);
        assert!(!p.needs_admin(), "simctl runtime delete runs without sudo");
        assert_eq!(desktop_report_only(&p), Some(ReportOnly::NotPerPathTrash));
        assert_eq!(p.quit_apps(), vec!["Xcode", "Simulator", "xcodebuild"]);
    }

    const EMPTY_SET: &str = r#"{"devices": {}}"#;

    /// iOS 18 has a default device that never booted; iOS 26.4 one that did.
    fn never_booted_devices_json() -> String {
        format!(
            r#"{{"devices": {{
  "{RT}.iOS-18-0": [{{"udid": "6F1C0E52-7A0B-4C1D-9E2F-3A4B5C6D7E8F", "name": "iPhone 16", "isAvailable": true,
                      "state": "Shutdown", "dataPathSize": 18337792}}],
  "{RT}.iOS-26-4": [{{"udid": "6F1C0E52-7A0B-4C1D-9E2F-3A4B5C6D7E90", "name": "iPhone 17", "isAvailable": true,
                      "state": "Shutdown", "dataPathSize": 393863168, "lastUsedAt": "2026-10-01T09:00:00Z"}}]
}}}}"#
        )
    }

    fn with_sets(previews: Option<&str>, testing: Option<&str>) -> MockRunner {
        let set = |runner: MockRunner, args: &[&str], json: Option<&str>| match json {
            Some(json) => runner.with_exit(XCRUN, args, 0, json),
            None => runner.with_exit(XCRUN, args, 1, ""),
        };
        let runner = MockRunner::new()
            .with_exit(XCRUN, RUNTIME_ARGS, 0, &runtime_json())
            .with_exit(XCRUN, LIST_ARGS, 0, &never_booted_devices_json());
        set(set(runner, PREVIEWS_ARGS, previews), TESTING_ARGS, testing)
    }

    fn offered(runner: MockRunner) -> Vec<PathBuf> {
        let (p, _) = provider(runner);
        let items = p.discover(&ScanContext::unchecked()).unwrap();
        items.into_iter().map(|i| i.path).collect()
    }

    #[test]
    fn a_runtime_whose_default_devices_never_booted_is_offered() {
        let paths = offered(with_sets(Some(EMPTY_SET), Some(EMPTY_SET)));
        assert!(paths.contains(&placeholder(WITH_DEVICES)), "never booted");
        assert!(paths.contains(&placeholder(ORPHAN)), "no device at all");
        assert!(!paths.contains(&placeholder(POINT_RELEASE)), "booted once");
    }

    #[test]
    fn a_previews_or_testing_device_keeps_its_runtime() {
        let one = format!(
            r#"{{"devices": {{"{RT}.iOS-18-0": [{{"udid": "6F1C0E52-7A0B-4C1D-9E2F-3A4B5C6D7E91", "name": "iPhone 16"}}]}}}}"#
        );
        for runner in [
            with_sets(Some(&one), Some(EMPTY_SET)),
            with_sets(Some(EMPTY_SET), Some(&one)),
        ] {
            let paths = offered(runner);
            assert!(!paths.contains(&placeholder(WITH_DEVICES)));
            assert!(paths.contains(&placeholder(ORPHAN)));
        }
    }

    #[test]
    fn an_unreadable_previews_or_testing_set_falls_back_to_any_device_keeps_it() {
        for runner in [
            with_sets(None, Some(EMPTY_SET)),
            with_sets(Some(EMPTY_SET), None),
            with_sets(Some("not json"), Some(EMPTY_SET)),
        ] {
            let paths = offered(runner);
            assert!(!paths.contains(&placeholder(WITH_DEVICES)), "stricter rule");
            assert_eq!(paths, vec![placeholder(ORPHAN)]);
        }
    }

    #[test]
    fn a_device_booted_after_the_scan_refuses_the_delete() {
        let (p, _) = provider(with_sets(Some(EMPTY_SET), Some(EMPTY_SET)));
        assert!(p.check_item(&placeholder(WITH_DEVICES)).is_ok());
        let booted = never_booted_devices_json().replace(
            r#""dataPathSize": 18337792}],"#,
            r#""dataPathSize": 18337792, "lastUsedAt": "2026-12-01T08:00:00Z"}],"#,
        );
        let runner = MockRunner::new()
            .with_exit(XCRUN, RUNTIME_ARGS, 0, &runtime_json())
            .with_exit(XCRUN, LIST_ARGS, 0, &booted)
            .with_exit(XCRUN, PREVIEWS_ARGS, 0, EMPTY_SET)
            .with_exit(XCRUN, TESTING_ARGS, 0, EMPTY_SET);
        let (p, _) = provider(runner);
        assert!(p.check_item(&placeholder(WITH_DEVICES)).is_err());
    }

    #[test]
    fn an_image_installed_more_than_90_days_ago_is_safe_else_review() {
        const DAY: Duration = Duration::from_secs(24 * 60 * 60);
        let now = SystemTime::UNIX_EPOCH + 1000 * DAY;
        assert_eq!(risk_by_age(Some(now - 91 * DAY), now), RiskLevel::Safe);
        assert_eq!(risk_by_age(Some(now - 90 * DAY), now), RiskLevel::Review);
        assert_eq!(risk_by_age(Some(now - DAY), now), RiskLevel::Review);
        assert_eq!(risk_by_age(None, now), RiskLevel::Review, "no date");
        assert_eq!(
            risk_by_age(Some(now + DAY), now),
            RiskLevel::Review,
            "future"
        );
    }

    #[test]
    fn discovery_dates_each_image_by_its_disk_image() {
        fn installed(path: &Path) -> Option<SystemTime> {
            let old = SystemTime::UNIX_EPOCH;
            path.to_str()?.contains(ORPHAN).then_some(old)
        }
        let (mut p, _) = provider(with_sets(Some(EMPTY_SET), Some(EMPTY_SET)));
        p.installed_at = installed;
        let items = p.discover(&ScanContext::unchecked()).unwrap();
        let risk = |uuid: &str| {
            items
                .iter()
                .find(|i| i.path == placeholder(uuid))
                .map(|i| i.risk)
        };
        assert_eq!(risk(ORPHAN), Some(RiskLevel::Safe));
        assert_eq!(risk(WITH_DEVICES), Some(RiskLevel::Review), "no date");
    }

    #[test]
    fn any_sign_of_use_on_a_default_device_keeps_its_runtime() {
        let base = never_booted_devices_json();
        let seeded = r#""state": "Shutdown", "dataPathSize": 18337792}],"#;
        for used in [
            r#""state": "Booted", "dataPathSize": 18337792}],"#,
            r#""state": "Shutdown", "dataPathSize": 900000000}],"#,
            r#""dataPathSize": 18337792}],"#,
            r#""state": "Shutdown"}],"#,
            r#""state": "Shutdown", "dataPathSize": 18337792, "lastUsedAt": "2026-12-01T10:04:42Z"}],"#,
            r#""state": "Shutdown", "dataPathSize": 18337792, "lastBootedAt": "2026-12-01T10:04:42Z"}],"#,
        ] {
            let devices = base.replacen(seeded, used, 1);
            assert_ne!(devices, base);
            let runner = MockRunner::new()
                .with_exit(XCRUN, RUNTIME_ARGS, 0, &runtime_json())
                .with_exit(XCRUN, LIST_ARGS, 0, &devices)
                .with_exit(XCRUN, PREVIEWS_ARGS, 0, EMPTY_SET)
                .with_exit(XCRUN, TESTING_ARGS, 0, EMPTY_SET);
            assert!(
                !offered(runner).contains(&placeholder(WITH_DEVICES)),
                "{used}"
            );
        }
    }

    #[test]
    fn an_image_with_a_recorded_use_is_kept() {
        let used = runtime_json().replacen(
            r#""sizeBytes": 8000000000"#,
            r#""lastUsedAt": "2026-11-01T10:00:00Z", "sizeBytes": 8000000000"#,
            1,
        );
        let runner = MockRunner::new()
            .with_exit(XCRUN, RUNTIME_ARGS, 0, &used)
            .with_exit(XCRUN, LIST_ARGS, 0, &never_booted_devices_json())
            .with_exit(XCRUN, PREVIEWS_ARGS, 0, EMPTY_SET)
            .with_exit(XCRUN, TESTING_ARGS, 0, EMPTY_SET);
        // The first image in the listing is ORPHAN.
        assert!(!offered(runner).contains(&placeholder(ORPHAN)));
    }

    #[test]
    fn nothing_is_ticked_ahead_when_a_device_set_was_not_read() {
        fn old(_: &Path) -> Option<SystemTime> {
            Some(SystemTime::UNIX_EPOCH)
        }
        let (mut p, _) = provider(with_sets(None, Some(EMPTY_SET)));
        p.installed_at = old;
        let items = p.discover(&ScanContext::unchecked()).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].risk, RiskLevel::Review);
        let (mut p, _) = provider(with_sets(Some(EMPTY_SET), Some(EMPTY_SET)));
        p.installed_at = old;
        let items = p.discover(&ScanContext::unchecked()).unwrap();
        assert!(items.iter().all(|i| i.risk == RiskLevel::Safe));
    }

    #[test]
    fn a_disk_image_moved_into_place_dates_from_its_arrival() {
        let dir = tempfile::tempdir().unwrap();
        let image = dir.path().join("runtime.dmg");
        std::fs::write(&image, b"").unwrap();
        let before = SystemTime::now() - Duration::from_secs(5);
        let at = installed(&image).unwrap();
        assert!(at >= before, "status change counts, not only creation");
        assert!(installed(&dir.path().join("missing.dmg")).is_none());
    }
}
