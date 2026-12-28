//! Where the installed-app inventory comes from. Production reads
//! `/Applications` through core (`defaults`, `mdls`); tests inject fixtures so
//! they never depend on what is installed or on macOS tools. Uninstall lists
//! only the top level of `/Applications`; its duplicate-bundle-id check (O5)
//! looks wider (`twin_inventory`).

use std::path::Path;

use tiny_core::cask::{
    app_folders_readable, list_apps_in, list_apps_one_level_in, Caskrooms, HOMEBREW_PREFIXES,
};
use tiny_core::uninstall::{
    list_app_identities, list_applications, list_system_app_identities, read_app_arch,
    read_app_details, read_bundle_executable, AppArch, AppDetails, AppEntry, APPLICATIONS_DIR,
    SYSTEM_APP_DIRS,
};

use crate::clean::app_runner;
use crate::FfiError;

pub(crate) trait AppCatalog {
    /// The folder an app bundle must sit directly inside.
    fn applications_root(&self) -> &Path;
    /// Every installed app with size and last use.
    fn list(&self) -> Result<Vec<AppEntry>, FfiError>;
    /// Every app `list` shows with only its name, path and bundle identifier.
    fn identities(&self) -> Result<Vec<AppEntry>, FfiError>;
    /// The app's process name (`CFBundleExecutable`), if it can be read.
    fn executable(&self, app: &Path) -> Option<String>;
    /// The app's size and last use (`uninstall_app_details`). Inventories
    /// that never back a names-first listing read nothing.
    fn details(&self, _app: &Path) -> AppDetails {
        AppDetails {
            size: 0,
            last_used_unix: None,
        }
    }
    /// The architectures the app's executable runs on, for the names-first
    /// listing's kind.
    fn arch(&self, _app: &Path) -> AppArch {
        AppArch::Other
    }
    /// The apps directly inside `~/Applications`, for the cask code, which asks
    /// whether an app is on the Mac wherever the user keeps it, and for O5
    /// (`twin_inventory`). The Uninstall listing never shows them.
    fn user_identities(&self, _home: &Path) -> Vec<AppEntry> {
        Vec::new()
    }
    /// The apps one level inside the folders of `/Applications` that are not
    /// bundles (`Utilities`, a vendor's suite), for O5 only.
    fn nested_identities(&self) -> Vec<AppEntry> {
        Vec::new()
    }
    /// The apps that come with macOS (`/System/Applications`), which can claim
    /// a folder's name. The Uninstall listing never shows them.
    fn system_identities(&self) -> Vec<AppEntry> {
        Vec::new()
    }
    /// Whether every folder `twin_inventory` reads could be read. An app in one
    /// that could not may use any name, so a folder found by name is then held.
    fn claims_known(&self, home: &Path) -> bool;
    /// Every copy that could share a bundle id with an app being removed,
    /// for the duplicate-bundle-id check (O5): `identities`, then
    /// `nested_identities`, `user_identities` and `system_identities`. Wider
    /// than the listing on purpose: a second copy in any of them keeps the
    /// leftovers it shares, and an app in any of them can claim a folder's
    /// name (`name_claimant`). `Err` only when `identities` fails; the others
    /// have no apps when their folder cannot be read.
    fn twin_inventory(&self, home: &Path) -> Result<Vec<AppEntry>, FfiError> {
        let mut apps = self.identities()?;
        apps.extend(self.nested_identities());
        apps.extend(self.user_identities(home));
        apps.extend(self.system_identities());
        Ok(apps)
    }
    /// Homebrew's records of the apps it installed.
    fn caskrooms(&self, _home: Option<&Path>) -> Caskrooms {
        Caskrooms::default()
    }
}

/// The real inventory.
pub(crate) struct SystemCatalog;

impl AppCatalog for SystemCatalog {
    fn applications_root(&self) -> &Path {
        Path::new(APPLICATIONS_DIR)
    }

    fn list(&self) -> Result<Vec<AppEntry>, FfiError> {
        Ok(list_applications()?)
    }

    fn identities(&self) -> Result<Vec<AppEntry>, FfiError> {
        Ok(list_app_identities()?)
    }

    fn executable(&self, app: &Path) -> Option<String> {
        read_bundle_executable(app)
    }

    fn details(&self, app: &Path) -> AppDetails {
        read_app_details(app)
    }

    fn arch(&self, app: &Path) -> AppArch {
        read_app_arch(app)
    }

    fn user_identities(&self, home: &Path) -> Vec<AppEntry> {
        list_apps_in(&home.join("Applications"), app_runner().as_ref())
    }

    fn nested_identities(&self) -> Vec<AppEntry> {
        list_apps_one_level_in(Path::new(APPLICATIONS_DIR), app_runner().as_ref())
    }

    fn system_identities(&self) -> Vec<AppEntry> {
        list_system_app_identities()
    }

    fn caskrooms(&self, home: Option<&Path>) -> Caskrooms {
        Caskrooms::read(HOMEBREW_PREFIXES, home)
    }

    fn claims_known(&self, home: &Path) -> bool {
        let user = home.join("Applications");
        let [system, utilities] = SYSTEM_APP_DIRS.map(Path::new);
        app_folders_readable(Path::new(APPLICATIONS_DIR), &[&user, system, utilities])
    }
}
