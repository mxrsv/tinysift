//! The Leftovers listing: what apps no longer on this Mac left behind.
//! Read-only. It returns display text, no item ID, and stores nothing, so no
//! call that moves files can be fed from it.

use std::sync::Arc;
use std::time::SystemTime;

use tiny_core::runner::CommandRunner;
use tiny_core::uninstall::{find_gone_apps, present_apps, GoneApp};

use super::catalog::{AppCatalog, SystemCatalog};
use crate::clean::app_runner;
use crate::session::{CancellationToken, ScanSlot};
use crate::{lossy, unix_seconds, FfiError, TinySession};

/// One app that is gone and what it left in `~/Library`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiGoneApp {
    pub bundle_id: String,
    /// Largest first, for display and Show in Finder; never accepted back.
    pub paths: Vec<String>,
    pub size_bytes: u64,
    /// When any of its files last changed, in seconds since 1970.
    pub last_changed_at: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiGoneApps {
    /// Largest first.
    pub apps: Vec<FfiGoneApp>,
    /// Folders that could not be read in full, so apps may be missing.
    pub unread_places: Vec<String>,
    /// The names of apps on this Mac whose identifier, or a helper's, could not be read: what
    /// they keep may be listed.
    pub unidentified_apps: Vec<String>,
}

#[uniffi::export]
impl TinySession {
    /// Lists the apps no longer on this Mac that left files in `~/Library`.
    /// Holds the `GoneApps` scan slot. `with_containers` also reads other apps'
    /// containers: pass it only with Full Disk Access, or macOS asks the
    /// person. Fails when it cannot tell which apps are installed.
    pub fn uninstall_gone_apps(
        &self,
        with_containers: bool,
        token: Arc<CancellationToken>,
    ) -> Result<FfiGoneApps, FfiError> {
        self.list_gone_apps(
            with_containers,
            &token,
            &SystemCatalog,
            app_runner().as_ref(),
        )
    }
}

impl TinySession {
    /// `uninstall_gone_apps` with an injected inventory and runner (the test
    /// seam).
    pub(crate) fn list_gone_apps(
        &self,
        with_containers: bool,
        token: &CancellationToken,
        catalog: &dyn AppCatalog,
        runner: &dyn CommandRunner,
    ) -> Result<FfiGoneApps, FfiError> {
        let _gate = self.begin_scan(ScanSlot::GoneApps)?;
        let home = self.clean_home()?;
        if !catalog.claims_known(&home) {
            return Err(FfiError::Io {
                detail: "a folder of apps cannot be read, so what is installed is unknown".into(),
            });
        }
        let inventory = catalog.twin_inventory(&home)?;
        token.check()?;
        let present = present_apps(&home, &inventory, runner, Some(token.flag()))?;
        token.check()?;
        let now = unix_seconds(SystemTime::now());
        let found = find_gone_apps(&home, &present, with_containers, now, Some(token.flag()));
        token.check()?;
        Ok(FfiGoneApps {
            apps: found.apps.into_iter().map(record).collect(),
            unread_places: found.unread_places.iter().map(|p| lossy(p)).collect(),
            unidentified_apps: present
                .unidentified
                .iter()
                .filter_map(|app| app.file_stem())
                .map(|name| name.to_string_lossy().into_owned())
                .collect(),
        })
    }
}

fn record(app: GoneApp) -> FfiGoneApp {
    FfiGoneApp {
        bundle_id: app.bundle_id,
        paths: app.paths.iter().map(|path| lossy(path)).collect(),
        size_bytes: app.size,
        last_changed_at: app.last_changed,
    }
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::Ordering;
    use std::time::Duration;

    use tiny_core::runner::{CommandError, CommandOutcome, CommandOutput};

    use super::super::test_support::{app_entry, World};
    use super::*;

    /// Spotlight answering with `0` as its output.
    struct Spotlight(&'static str);

    impl CommandRunner for Spotlight {
        fn which(&self, bin: &str) -> bool {
            panic!("{bin} must not be looked up")
        }
        fn run(&self, bin: &str, _: &[&str]) -> CommandOutput {
            panic!("{bin} must not run")
        }
        fn output(
            &self,
            bin: &str,
            _: &[&str],
            _: Duration,
        ) -> Result<CommandOutcome, CommandError> {
            assert_eq!(bin, "mdfind");
            Ok(CommandOutcome {
                status: Some(0),
                stdout: self.0.into(),
                stderr: String::new(),
            })
        }
    }

    const KNOWN: &str = "/Applications/Kept.app   kMDItemCFBundleIdentifier = zz.kept.App\n";

    /// A home with the containers of a gone app, one Spotlight knows and one
    /// only `~/Applications` holds, all unchanged for a month.
    fn world() -> World {
        let world = World::new();
        for id in ["zz.gone.App", "zz.kept.App", "zz.home.App"] {
            let file = world.lib("Containers").join(id).join("Data/blob");
            std::fs::create_dir_all(file.parent().unwrap()).unwrap();
            std::fs::write(&file, b"1234").unwrap();
            let month_ago = SystemTime::now() - Duration::from_secs(30 * 86_400);
            let file = std::fs::File::options().write(true).open(&file).unwrap();
            file.set_modified(month_ago).unwrap();
        }
        let user = app_entry(&world.home, "Home", Some("zz.home.App"));
        world.catalog.user.lock().unwrap().push(user);
        world
    }

    fn list(
        world: &World,
        containers: bool,
        spotlight: &'static str,
    ) -> Result<FfiGoneApps, FfiError> {
        let token = CancellationToken::new();
        world
            .session
            .list_gone_apps(containers, &token, &world.catalog, &Spotlight(spotlight))
    }

    #[test]
    fn only_the_app_nothing_on_the_mac_claims_is_listed() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        let ids: Vec<&str> = found.apps.iter().map(|a| a.bundle_id.as_str()).collect();
        assert_eq!(ids, ["zz.gone.App"]);
        assert_eq!(
            found.apps[0].paths,
            [lossy(&world.lib("Containers/zz.gone.App"))]
        );
        assert!(found.unread_places.is_empty());
        assert!(!world.session.is_busy());
        assert!(list(&world, false, KNOWN).unwrap().apps.is_empty());
    }

    #[test]
    fn an_unknown_inventory_fails_instead_of_listing_everything() {
        let world = world();
        assert!(list(&world, true, "").is_err());
        world.catalog.unread_folder.store(true, Ordering::SeqCst);
        assert!(matches!(
            list(&world, true, KNOWN),
            Err(FfiError::Io { .. })
        ));
        world.catalog.unread_folder.store(false, Ordering::SeqCst);
        world.catalog.unreadable.store(true, Ordering::SeqCst);
        assert!(list(&world, true, KNOWN).is_err());
        assert!(!world.session.is_busy());
    }

    #[test]
    fn a_write_refuses_it_and_a_cancelled_token_ends_it() {
        let world = world();
        let write = world.session.begin().unwrap();
        assert!(matches!(list(&world, true, KNOWN), Err(FfiError::Busy)));
        drop(write);
        let token = CancellationToken::new();
        token.cancel();
        let ended = world
            .session
            .list_gone_apps(true, &token, &world.catalog, &Spotlight(KNOWN));
        assert!(matches!(ended, Err(FfiError::Cancelled)));
    }
}
