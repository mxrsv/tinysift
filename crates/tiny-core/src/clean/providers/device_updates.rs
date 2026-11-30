//! Large downloads Apple's tools fetch again when they need them:
//!
//! - `device-updates`: device firmware (`*.ipsw`) Finder or iTunes keeps in
//!   `~/Library/iTunes/<device> Software Updates`. A file changed in the last
//!   day may still be downloading and is left.
//! - `macos-installers`: `Install macOS <name>.app` in `/Applications`,
//!   proven by the `startosinstall` tool inside. One the user does not own
//!   needs an administrator to remove and is only reported (refused with
//!   why), like the CLI's `needs_admin` categories.

use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

use super::{execute_per_item, home, root_as_item, CleanProvider};
use crate::clean::fs_safe::{is_dir_safe, list_children};
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};
use crate::error::Result;

pub(crate) const UPDATES_ID: &str = "device-updates";
const UPDATES_LABEL: &str = "iPhone and iPad updates";
pub(crate) const INSTALLERS_ID: &str = "macos-installers";
const INSTALLERS_LABEL: &str = "macOS installers";

const ITUNES: &str = "Library/iTunes";
const UPDATES_SUFFIX: &str = " Software Updates";
const IPSW: &str = "ipsw";
/// A firmware file changed this recently may still be downloading.
const SETTLED: Duration = Duration::from_secs(86_400);

const APPLICATIONS: &str = "/Applications";
const INSTALLER_PREFIX: &str = "Install macOS ";
/// The tool every full macOS installer carries.
const STARTOSINSTALL: &str = "Contents/Resources/startosinstall";
/// The installer's own processes.
const INSTALLER_APPS: &[&str] = &[
    "InstallAssistant",
    "InstallAssistant_springboard",
    "startosinstall",
];
const NEEDS_ADMIN: &str = "it belongs to another user, so removing it needs an administrator";
/// Why the CLI never deletes an installer for good.
const INSTALLER_TRASH_ONLY: &str = "a macOS installer only goes to the Trash: choose Move to Trash";

pub struct DeviceUpdates;

impl DeviceUpdates {
    fn firmware(ctx: &ScanContext<'_>, home: &Path) -> Vec<PathBuf> {
        let mut out = Vec::new();
        for folder in list_children(&home.join(ITUNES), ctx) {
            let named = folder
                .file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.ends_with(UPDATES_SUFFIX));
            if !named || !is_dir_safe(&folder) {
                continue;
            }
            out.extend(
                list_children(&folder, ctx)
                    .into_iter()
                    .filter(|path| is_settled_firmware(path)),
            );
        }
        out
    }
}

/// A regular `.ipsw` file not changed for `SETTLED`.
fn is_settled_firmware(path: &Path) -> bool {
    let named = path
        .extension()
        .is_some_and(|e| e.eq_ignore_ascii_case(IPSW));
    let Ok(meta) = std::fs::symlink_metadata(path) else {
        return false;
    };
    named
        && meta.file_type().is_file()
        && meta
            .modified()
            .ok()
            .and_then(|m| SystemTime::now().duration_since(m).ok())
            .is_some_and(|age| age > SETTLED)
}

impl CleanProvider for DeviceUpdates {
    fn id(&self) -> &'static str {
        UPDATES_ID
    }
    fn label(&self) -> &'static str {
        UPDATES_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "iPhone, iPad and other device updates Finder downloaded; it downloads them again when a device needs one".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let Some(home) = home() else {
            return Ok(Vec::new());
        };
        Ok(Self::firmware(ctx, &home)
            .iter()
            .flat_map(|path| root_as_item(ctx, path, UPDATES_ID, UPDATES_LABEL, RiskLevel::Review))
            .collect())
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_per_item(items, action, UPDATES_ID)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let home = home().ok_or("HOME is not set")?;
        let in_updates = path.parent().is_some_and(|folder| {
            folder.parent() == Some(home.join(ITUNES).as_path())
                && is_dir_safe(folder)
                && folder
                    .file_name()
                    .and_then(|n| n.to_str())
                    .is_some_and(|n| n.ends_with(UPDATES_SUFFIX))
        });
        if in_updates && is_settled_firmware(path) {
            Ok(())
        } else {
            Err("not a settled device update".into())
        }
    }
}

pub struct MacosInstallers {
    applications: PathBuf,
}

impl MacosInstallers {
    pub fn new() -> Self {
        Self::in_folder(PathBuf::from(APPLICATIONS))
    }

    pub fn in_folder(applications: PathBuf) -> Self {
        Self { applications }
    }

    /// `path` when it is a macOS installer of `applications`.
    fn is_installer(&self, path: &Path) -> bool {
        path.parent() == Some(self.applications.as_path())
            && path
                .file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.starts_with(INSTALLER_PREFIX) && n.ends_with(".app"))
            && is_dir_safe(path)
            && std::fs::symlink_metadata(path.join(STARTOSINSTALL)).is_ok_and(|m| m.is_file())
    }

    fn discover_in(&self, ctx: &ScanContext<'_>) -> Vec<CleanItem> {
        let mut out = Vec::new();
        for path in list_children(&self.applications, ctx) {
            if !self.is_installer(&path) {
                continue;
            }
            if let Err(why) = owned_by_user(&path) {
                ctx.note_refused(&path, why);
                continue;
            }
            out.extend(root_as_item(
                ctx,
                &path,
                INSTALLERS_ID,
                INSTALLERS_LABEL,
                RiskLevel::Review,
            ));
        }
        out
    }
}

impl Default for MacosInstallers {
    fn default() -> Self {
        Self::new()
    }
}

/// `Err` when the bundle or its `Contents` belongs to another user (root,
/// for an installer `softwareupdate` fetched): only an administrator could
/// remove it.
fn owned_by_user(bundle: &Path) -> std::result::Result<(), String> {
    // SAFETY: getuid has no preconditions.
    let me = unsafe { libc::getuid() };
    for path in [bundle.to_path_buf(), bundle.join("Contents")] {
        let meta = std::fs::symlink_metadata(&path).map_err(|e| e.to_string())?;
        if meta.uid() != me {
            return Err(NEEDS_ADMIN.into());
        }
    }
    Ok(())
}

impl CleanProvider for MacosInstallers {
    fn id(&self) -> &'static str {
        INSTALLERS_ID
    }
    fn label(&self) -> &'static str {
        INSTALLERS_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Full macOS installers in Applications; the App Store downloads one again when it is needed"
            .into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn quit_apps(&self) -> Vec<&'static str> {
        INSTALLER_APPS.to_vec()
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(self.discover_in(ctx))
    }
    /// An installer only ever goes to the Trash, from the CLI too
    /// (`trash_in_every_mode` covers the desktop).
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        if action == ExecAction::HardDelete {
            return super::refuse_every_item(items, action, INSTALLERS_ID, INSTALLER_TRASH_ONLY);
        }
        execute_per_item(items, action, INSTALLERS_ID)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        if !self.is_installer(path) {
            return Err("not a macOS installer in Applications".into());
        }
        owned_by_user(path)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    fn write(path: &Path, days: u64) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, vec![1u8; 4096]).unwrap();
        let when = SystemTime::now() - Duration::from_secs(days * 86_400);
        fs::File::open(path).unwrap().set_modified(when).unwrap();
    }

    #[test]
    fn settled_firmware_in_a_software_updates_folder_is_offered() {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let iphone =
            h.join("Library/iTunes/iPhone Software Updates/iPhone17,1_26.1_23B85_Restore.ipsw");
        let ipad = h.join("Library/iTunes/iPad Software Updates/iPad16,3_26.0_Restore.IPSW");
        write(&iphone, 10);
        write(&ipad, 40);
        write(
            &h.join("Library/iTunes/iPhone Software Updates/iPhone_new.ipsw"),
            0,
        );
        write(
            &h.join("Library/iTunes/iPhone Software Updates/notes.txt"),
            10,
        );
        write(&h.join("Library/iTunes/Mobile Applications/old.ipsw"), 10);
        let mut found = DeviceUpdates::firmware(&ScanContext::unchecked(), h);
        found.sort();
        assert_eq!(found, [ipad, iphone]);
    }

    fn installer(apps: &Path, name: &str, tool: bool) -> PathBuf {
        let app = apps.join(name);
        write(&app.join("Contents/SharedSupport/SharedSupport.dmg"), 0);
        write(&app.join("Contents/Info.plist"), 0);
        if tool {
            write(&app.join(STARTOSINSTALL), 0);
        }
        app
    }

    #[test]
    fn a_macos_installer_is_proven_by_its_tool() {
        let apps = tempfile::tempdir().unwrap();
        let a = apps.path();
        let sequoia = installer(a, "Install macOS Sequoia.app", true);
        installer(a, "Install macOS Look-alike.app", false);
        installer(a, "Xcode.app", true);
        fs::create_dir_all(a.join("Install macOS Folder")).unwrap();
        let p = MacosInstallers::in_folder(a.to_path_buf());
        let items = p.discover_in(&ScanContext::unchecked());
        let paths: Vec<_> = items.iter().map(|i| i.path.clone()).collect();
        assert_eq!(paths, std::slice::from_ref(&sequoia));
        assert!(items[0].size > 0);
        assert_eq!(p.check_item(&sequoia), Ok(()));
        assert!(p.check_item(&a.join("Xcode.app")).is_err());
        assert_eq!(p.quit_apps(), INSTALLER_APPS);
    }

    /// A multi-GB installer is never deleted for good: the desktop moves
    /// it to the Trash in either mode, and the CLI refuses `--hard`.
    #[test]
    fn an_installer_goes_to_the_trash_in_every_mode() {
        use crate::clean::trash_plan::{removal_for, DeleteMode, Removal};
        let apps = tempfile::tempdir().unwrap();
        let sequoia = installer(apps.path(), "Install macOS Sequoia.app", true);
        let item = CleanItem {
            category_id: INSTALLERS_ID.into(),
            category_label: INSTALLERS_LABEL.into(),
            path: sequoia.clone(),
            size: 1,
            risk: RiskLevel::Review,
            evidence: Vec::new(),
        };
        for mode in [DeleteMode::Trash, DeleteMode::Permanent] {
            assert_eq!(
                removal_for(&item, &[], mode, None),
                Removal::MoveToTrash,
                "{mode:?}"
            );
        }
        let p = MacosInstallers::in_folder(apps.path().to_path_buf());
        let report = p.execute(&[item], ExecAction::HardDelete).unwrap();
        assert!(report.removed_paths.is_empty());
        assert_eq!(report.failed[0].1, INSTALLER_TRASH_ONLY);
        assert!(sequoia.join(STARTOSINSTALL).exists());
    }

    /// A root-owned installer (`softwareupdate --fetch-full-installer`)
    /// is refused with why, not offered.
    #[test]
    fn an_installer_another_user_owns_needs_an_administrator() {
        if unsafe { libc::getuid() } == 0 {
            return;
        }
        // The file-system root belongs to root on every Mac.
        assert_eq!(owned_by_user(Path::new("/")), Err(NEEDS_ADMIN.into()));
        let mine = tempfile::tempdir().unwrap();
        fs::create_dir_all(mine.path().join("Contents")).unwrap();
        assert_eq!(owned_by_user(mine.path()), Ok(()));
    }
}
