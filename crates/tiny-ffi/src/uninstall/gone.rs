//! The Leftovers listing and its move to Trash: what apps no longer on this
//! Mac left behind.
//!
//! A scan stores its apps, frozen by core, under a single-use listing ID that
//! expires like an uninstall preview. Swift names that ID and app IDs, never a
//! path. A run scans again under the operation gate and moves an app only when
//! the new scan finds exactly what was listed.

use std::cell::RefCell;
use std::collections::BTreeSet;
use std::path::Path;
use std::rc::Rc;
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime};

use tiny_core::clean::finder_trash::FinderTrash;
use tiny_core::clean::open_files::ProcessOpenFiles;
use tiny_core::clean::protection::{Matcher, PolicySnapshot};
use tiny_core::runner::CommandRunner;
use tiny_core::uninstall::{
    execute_checked_leftovers, find_gone_apps, present_apps, CheckedLeftovers, GoneApp, GoneApps,
    LeftoversContext, PresentApps, StillGone, StopReason, UnsureLeftovers, UnsureWhy,
};

use super::catalog::{AppCatalog, SystemCatalog};
use super::{exec_report, held_by, records, refused, FfiUninstallRefusal, FfiUninstallReport};
use crate::clean::{app_runner, protection_error, FfiProtectionGuard, PREVIEW_TTL};
use crate::session::{CancellationToken, ScanSlot};
use crate::{lossy, unix_seconds, FfiError, ProgressListener, TinySession};

/// One app that is gone and what it left in `~/Library`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiGoneApp {
    /// Opaque; valid only for the listing that returned it.
    pub app_id: String,
    pub bundle_id: String,
    /// What it was called, when something it left says so.
    pub name: Option<String>,
    /// Largest first, for display and Show in Finder; never accepted back.
    pub paths: Vec<String>,
    pub size_bytes: u64,
    /// When any of its files last changed, in seconds since 1970.
    pub last_changed_at: i64,
    /// The saved "always keep" rule that holds one of its items, if any. Such
    /// an app cannot be selected.
    pub held_by: Option<FfiProtectionGuard>,
}

/// Why something is only shown.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiUnsureWhy {
    /// Something else of the vendor named here is on this Mac: `adobe`.
    VendorPresent { vendor: String },
    /// A folder nothing on this Mac goes by, with nothing that proves an app.
    NameOnly,
    /// The app is gone, and its container may hold documents the person made.
    HoldsDocuments,
}

/// What may be left over, for looking only: it has no ID, so no call can name it.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiUnsureLeftovers {
    /// What it was called, or its identifier.
    pub name: String,
    /// `None` for a folder known only by its name.
    pub bundle_id: Option<String>,
    /// Largest first.
    pub paths: Vec<String>,
    pub size_bytes: u64,
    /// In seconds since 1970.
    pub last_changed_at: i64,
    pub why: FfiUnsureWhy,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiGoneApps {
    pub listing_id: String,
    /// Largest first.
    pub apps: Vec<FfiGoneApp>,
    /// Largest first; never moved.
    pub unsure: Vec<FfiUnsureLeftovers>,
    /// Folders that could not be read in full, so apps may be missing.
    pub unread_places: Vec<String>,
    /// The names of apps on this Mac whose identifier, or a helper's, could not be read: what
    /// they keep may be listed.
    pub unidentified_apps: Vec<String>,
    /// Whether anything listed may be moved: other apps' containers were read,
    /// every place could be listed and every app on this Mac identified.
    pub movable: bool,
    /// How long the listing can be acted on.
    pub expires_in_seconds: u64,
}

/// How old a run's scan may be before the next item asks for a new one. The
/// scan takes seconds, and Finder can hold one item for minutes.
const RESCAN_AFTER: Duration = Duration::from_secs(10);

/// A listing the session holds for one run.
pub(crate) struct StoredGone {
    id: String,
    /// The app IDs, by place in `plan`.
    app_ids: Vec<String>,
    selectable: Vec<bool>,
    plan: CheckedLeftovers,
    movable: bool,
    /// Both clocks, as for an uninstall preview.
    expires_at: Instant,
    expires_at_wall: SystemTime,
    consumed: bool,
    policy: PolicySnapshot,
}

#[uniffi::export]
impl TinySession {
    /// Lists the apps no longer on this Mac that left files in `~/Library`.
    /// Holds the `GoneApps` scan slot and replaces the previous listing.
    /// `with_containers` also reads other apps' containers: pass it only with
    /// Full Disk Access, or macOS asks the person. Without it the listing is
    /// for looking only. Fails when it cannot tell which apps are installed,
    /// or cannot read the saved "always keep" rules.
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

    /// Moves everything the selected apps of a listing left to Trash through
    /// Finder. An unknown, held or empty selection and a listing that is only
    /// for looking are `InvalidInput` and spend nothing; a changed rule set
    /// drops the listing. The listing is then spent and the scan is made
    /// again, or the run is refused: `ClaimsUnknown` when it cannot tell what
    /// is installed, `Cancelled` when stopped by then. An app it no longer finds
    /// just as listed keeps all its files, and the scan is repeated during a
    /// long run. Every outcome after that is in the report.
    pub fn uninstall_move_leftovers(
        &self,
        listing_id: String,
        app_ids: Vec<String>,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiUninstallReport, FfiError> {
        let runner = app_runner();
        let seams = LeftoverSeams {
            catalog: &SystemCatalog,
            runner: runner.as_ref(),
            trash: &FinderTrash,
            open_files: &ProcessOpenFiles::new(),
            rescan_after: RESCAN_AFTER,
        };
        self.move_leftovers(&listing_id, &app_ids, &seams, &token, progress.as_ref())
    }
}

/// What a run touches besides the session: injected in tests.
pub(crate) struct LeftoverSeams<'a> {
    pub(crate) catalog: &'a dyn AppCatalog,
    pub(crate) runner: &'a dyn CommandRunner,
    pub(crate) trash: &'a dyn tiny_core::clean::finder_trash::Trash,
    pub(crate) open_files: &'a dyn tiny_core::clean::open_files::OpenFiles,
    pub(crate) rescan_after: Duration,
}

/// Whether a scan says enough to move anything it lists.
fn tells_enough(found: &GoneApps, present: &PresentApps) -> bool {
    !found.unlisted && present.unidentified.is_empty()
}

/// The scan itself, for the listing and again for a run. The caller holds the gate.
fn scan(
    home: &Path,
    with_containers: bool,
    token: &CancellationToken,
    catalog: &dyn AppCatalog,
    runner: &dyn CommandRunner,
) -> Result<(GoneApps, PresentApps), FfiError> {
    if !catalog.claims_known(home) {
        return Err(FfiError::Io {
            detail: "a folder of apps cannot be read, so what is installed is unknown".into(),
        });
    }
    let inventory = catalog.twin_inventory(home)?;
    token.check()?;
    let present = present_apps(
        home,
        &inventory,
        runner,
        with_containers,
        Some(token.flag()),
    )?;
    token.check()?;
    let now = unix_seconds(SystemTime::now());
    let found = find_gone_apps(home, &present, with_containers, now, Some(token.flag()));
    token.check()?;
    Ok((found, present))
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
        self.uninstall_state().gone = None;
        let home = self.clean_home()?;
        let (found, present) = scan(&home, with_containers, token, catalog, runner)?;
        let plan = CheckedLeftovers::freeze(&found.apps, &home);
        // Rules are read without the state lock (lock order).
        let policy = self.load_policy()?;
        let matcher = Matcher::new();
        let held: Vec<Option<FfiProtectionGuard>> = (0..found.apps.len())
            .map(|index| {
                let items = plan.items_of(index).unwrap_or_default();
                items
                    .iter()
                    .find_map(|item| held_by(&policy, &matcher, item.path()))
            })
            .collect();
        let movable = with_containers && tells_enough(&found, &present);
        let mut state = self.uninstall_state();
        let ttl = state.ttl.unwrap_or(PREVIEW_TTL);
        let listing_id = format!("g{}", state.next_id());
        let app_ids: Vec<String> = (0..found.apps.len())
            .map(|index| format!("{listing_id}-{index}"))
            .collect();
        state.gone = Some(StoredGone {
            id: listing_id.clone(),
            app_ids: app_ids.clone(),
            selectable: held.iter().map(Option::is_none).collect(),
            plan,
            movable,
            expires_at: Instant::now() + ttl,
            expires_at_wall: SystemTime::now() + ttl,
            consumed: false,
            policy,
        });
        Ok(FfiGoneApps {
            listing_id,
            apps: found
                .apps
                .into_iter()
                .zip(app_ids)
                .zip(held)
                .map(|((app, app_id), held_by)| record(app, app_id, held_by))
                .collect(),
            unsure: found.unsure.into_iter().map(unsure).collect(),
            unread_places: found.unread_places.iter().map(|p| lossy(p)).collect(),
            unidentified_apps: present
                .unidentified
                .iter()
                .filter_map(|app| app.file_stem())
                .map(|name| name.to_string_lossy().into_owned())
                .collect(),
            movable,
            expires_in_seconds: ttl.as_secs(),
        })
    }

    /// `uninstall_move_leftovers` with injected seams (the test seam). The
    /// saved rules stay locked until the report is built, and the lease is
    /// taken before the listing is spent.
    pub(crate) fn move_leftovers(
        &self,
        listing_id: &str,
        app_ids: &[String],
        seams: &LeftoverSeams<'_>,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiUninstallReport, FfiError> {
        let home = self.clean_home()?;
        let _gate = self.begin()?;
        let store = self.protection_store(&home);
        let policy = store.lease().map_err(protection_error)?;
        self.remember_policy(policy.snapshot())
            .map_err(protection_error)?;
        let (plan, selection) = self.consume_gone(listing_id, app_ids, policy.snapshot())?;
        // Age counts from the end of a scan, or a slow one would be made for every item.
        let look = || {
            let (found, present) = scan(&home, true, token, seams.catalog, seams.runner)?;
            if !tells_enough(&found, &present) {
                return Err(refused(FfiUninstallRefusal::ClaimsUnknown));
            }
            let apps = found.apps;
            Ok((Instant::now(), Rc::new(StillGone { apps, present })))
        };
        let latest = RefCell::new(look()?);
        let still_gone = || {
            if latest.borrow().0.elapsed() >= seams.rescan_after {
                let fresh = look().map_err(|error| match error {
                    FfiError::Cancelled => StopReason::Cancelled,
                    FfiError::UninstallRefused { .. } => {
                        StopReason::AppCheckFailed("an app or a folder could not be read".into())
                    }
                    other => StopReason::AppCheckFailed(other.to_string()),
                })?;
                latest.replace(fresh);
            }
            Ok(latest.borrow().1.clone())
        };
        let report = |p: tiny_core::progress::Progress| progress.on_progress(p.into());
        let ctx = LeftoversContext {
            home: &home,
            trash: seams.trash,
            still_gone: &still_gone,
            open_files: seams.open_files,
            cancel: Some(token.flag()),
            progress: Some(&report),
            policy: &policy,
        };
        let executed = execute_checked_leftovers(&plan, &selection, &ctx)
            .map_err(|r| refused(records::refusal(r, |index| index.to_string())))?;
        let item_ids: Vec<String> = (0..plan.items().len())
            .map(|index| format!("{listing_id}-item-{index}"))
            .collect();
        Ok(exec_report(&item_ids, executed))
    }

    /// Resolves the selection, then marks the listing spent under the lock.
    fn consume_gone(
        &self,
        listing_id: &str,
        app_ids: &[String],
        policy: &PolicySnapshot,
    ) -> Result<(CheckedLeftovers, BTreeSet<usize>), FfiError> {
        let invalid = |detail: &str| FfiError::PreviewInvalid {
            detail: detail.into(),
        };
        let mut state = self.uninstall_state();
        let listing = state
            .gone
            .as_mut()
            .filter(|listing| listing.id == listing_id)
            .ok_or_else(|| invalid("unknown or replaced list"))?;
        if listing.consumed {
            return Err(invalid("list already used"));
        }
        if Instant::now() >= listing.expires_at || SystemTime::now() >= listing.expires_at_wall {
            return Err(invalid("list expired"));
        }
        let selection = resolve(listing, app_ids)?;
        if listing.policy != *policy {
            state.gone = None;
            return Err(FfiError::ProtectionChanged);
        }
        listing.consumed = true;
        Ok((listing.plan.clone(), selection))
    }
}

/// App IDs to places in the listing; anything a caller can get wrong is
/// `InvalidInput`.
fn resolve(listing: &StoredGone, app_ids: &[String]) -> Result<BTreeSet<usize>, FfiError> {
    let invalid = |detail: String| FfiError::InvalidInput { detail };
    if !listing.movable {
        return Err(invalid("this list is only for looking".into()));
    }
    if app_ids.is_empty() {
        return Err(invalid("nothing is selected".into()));
    }
    app_ids
        .iter()
        .map(|id| {
            let index = listing
                .app_ids
                .iter()
                .position(|known| known == id)
                .ok_or_else(|| invalid(format!("unknown app {id}")))?;
            match listing.selectable[index] {
                true => Ok(index),
                false => Err(invalid(format!("app {id} is held by a saved rule"))),
            }
        })
        .collect()
}

fn record(app: GoneApp, app_id: String, held_by: Option<FfiProtectionGuard>) -> FfiGoneApp {
    FfiGoneApp {
        app_id,
        bundle_id: app.bundle_id,
        name: app.name,
        paths: app.items.iter().map(|item| lossy(&item.path)).collect(),
        size_bytes: app.size,
        last_changed_at: app.last_changed,
        held_by,
    }
}

fn unsure(found: UnsureLeftovers) -> FfiUnsureLeftovers {
    let name = found.name.or_else(|| found.bundle_id.clone());
    FfiUnsureLeftovers {
        name: name.unwrap_or_default(),
        bundle_id: found.bundle_id,
        paths: found.items.iter().map(|item| lossy(&item.path)).collect(),
        size_bytes: found.size,
        last_changed_at: found.last_changed,
        why: match found.why {
            UnsureWhy::VendorPresent(vendor) => FfiUnsureWhy::VendorPresent { vendor },
            UnsureWhy::NameOnly => FfiUnsureWhy::NameOnly,
            UnsureWhy::HoldsDocuments => FfiUnsureWhy::HoldsDocuments,
        },
    }
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::Ordering;

    use tiny_core::runner::{CommandError, CommandOutcome, CommandOutput};

    use super::super::test_support::{app_entry, declare, FakeTrash, World};
    use super::*;
    use crate::clean::FfiItemOutcome;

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

    /// Writes `file`, unchanged for a month.
    fn old_file(file: &Path, bytes: &[u8]) {
        std::fs::create_dir_all(file.parent().unwrap()).unwrap();
        std::fs::write(file, bytes).unwrap();
        let month_ago = SystemTime::now() - Duration::from_secs(30 * 86_400);
        let file = std::fs::File::options().write(true).open(file).unwrap();
        file.set_modified(month_ago).unwrap();
    }

    const KNOWN: &str = "/Applications/Kept.app   kMDItemCFBundleIdentifier = zz.kept.App\n";

    /// A home with the containers of a gone app, one Spotlight knows and one
    /// only `~/Applications` holds, all unchanged for a month.
    fn world() -> World {
        let world = World::new();
        for id in ["zz.gone.App", "zz.kept.App", "zz.home.App"] {
            old_file(
                &world.lib("Containers").join(id).join("Data/Library/blob"),
                b"1234",
            );
        }
        let user = app_entry(&world.home, "Home", Some("zz.home.App"));
        declare(&user.path, "Home");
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

    /// What may still be in use is told with its reason and has no ID to name it by.
    #[test]
    fn a_gone_app_of_a_vendor_still_here_is_only_shown() {
        let world = world();
        old_file(
            &world.lib("Containers/zz.kept.Other/Data/Library/blob"),
            b"1234",
        );
        old_file(
            &world.lib("Application Support/TinySift Test Folder/blob"),
            &[1; 10_000_001],
        );
        let found = list(&world, true, KNOWN).unwrap();
        assert_eq!(found.apps.len(), 1);
        let shown: Vec<_> = found
            .unsure
            .iter()
            .map(|one| (one.name.as_str(), one.bundle_id.as_deref(), one.why.clone()))
            .collect();
        let vendor = "kept".to_string();
        assert_eq!(
            shown,
            [
                ("TinySift Test Folder", None, FfiUnsureWhy::NameOnly),
                (
                    "zz.kept.Other",
                    Some("zz.kept.Other"),
                    FfiUnsureWhy::VendorPresent { vendor }
                ),
            ]
        );
        let trash = FakeTrash::default();
        for id in ["zz.kept.Other", "TinySift Test Folder", "g1-1"] {
            let refused = move_apps(&world, &trash, &found.listing_id, &[id], KNOWN);
            assert!(matches!(refused, Err(FfiError::InvalidInput { .. })));
        }
        assert!(trash.moved_names().is_empty());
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

    fn move_apps(
        world: &World,
        trash: &FakeTrash<'_>,
        listing: &str,
        apps: &[&str],
        spotlight: &'static str,
    ) -> Result<FfiUninstallReport, FfiError> {
        let seams = LeftoverSeams {
            catalog: &world.catalog,
            runner: &Spotlight(spotlight),
            trash,
            open_files: &world.open_files,
            rescan_after: Duration::ZERO,
        };
        let ids: Vec<String> = apps.iter().map(|id| id.to_string()).collect();
        let token = CancellationToken::new();
        world
            .session
            .move_leftovers(listing, &ids, &seams, &token, &world.listener)
    }

    #[test]
    fn a_listed_app_moves_once() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        assert!(found.movable && found.apps[0].held_by.is_none());
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        let report = move_apps(&world, &trash, &found.listing_id, &[app], KNOWN).unwrap();
        assert_eq!((report.moved_count, report.failed_count), (1, 0));
        assert_eq!(
            *trash.moved.lock().unwrap(),
            [world.lib("Containers/zz.gone.App")]
        );
        let again = move_apps(&world, &trash, &found.listing_id, &[app], KNOWN);
        assert!(matches!(again, Err(FfiError::PreviewInvalid { .. })));
        assert_eq!(trash.moved_names().len(), 1);
        assert!(!world.session.is_busy());
    }

    #[test]
    fn a_wrong_selection_moves_nothing_and_spends_nothing() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        for wrong in [&[][..], &["nope"], &[app, "nope"]] {
            let refused = move_apps(&world, &trash, &found.listing_id, wrong, KNOWN);
            assert!(matches!(refused, Err(FfiError::InvalidInput { .. })));
        }
        assert!(matches!(
            move_apps(&world, &trash, "other", &[app], KNOWN),
            Err(FfiError::PreviewInvalid { .. })
        ));
        assert!(trash.moved_names().is_empty());
        assert!(move_apps(&world, &trash, &found.listing_id, &[app], KNOWN).is_ok());
    }

    #[test]
    fn a_list_made_without_containers_is_only_for_looking() {
        let world = world();
        // Settings and data prove the app without its container.
        for below in ["Preferences/zz.gone.App.plist", "Caches/zz.gone.App/a"] {
            old_file(&world.lib(below), b"1");
        }
        let found = list(&world, false, KNOWN).unwrap();
        assert!(!found.movable && found.apps.len() == 1);
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        let refused = move_apps(&world, &trash, &found.listing_id, &[app], KNOWN);
        assert!(matches!(refused, Err(FfiError::InvalidInput { .. })));
        assert!(trash.moved_names().is_empty());
    }

    #[test]
    fn an_app_that_cannot_be_identified_locks_the_list() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        let odd = world.home.join("Applications/Odd.app");
        world
            .catalog
            .user
            .lock()
            .unwrap()
            .push(app_entry(odd.parent().unwrap(), "Odd", None));
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        let refused = move_apps(&world, &trash, &found.listing_id, &[app], KNOWN);
        assert!(matches!(
            refused,
            Err(FfiError::UninstallRefused {
                refusal: FfiUninstallRefusal::ClaimsUnknown
            })
        ));
        assert!(!list(&world, true, KNOWN).unwrap().movable);
        assert!(trash.moved_names().is_empty());
    }

    /// The app is back by the time the run scans again.
    #[test]
    fn an_app_installed_since_keeps_its_files() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        let back = "/Applications/Gone.app   kMDItemCFBundleIdentifier = zz.gone.App\n";
        let report = move_apps(&world, &trash, &found.listing_id, &[app], back).unwrap();
        assert_eq!((report.moved_count, report.skipped_count), (0, 1));
        assert!(matches!(
            report.results[0].outcome,
            FfiItemOutcome::Skipped { .. }
        ));
        assert!(trash.moved_names().is_empty());
    }

    /// Something inside the listed folder changed, which its own identity
    /// does not show.
    #[test]
    fn an_app_used_since_keeps_its_files() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        std::fs::write(
            world.lib("Containers/zz.gone.App/Data/Library/blob"),
            b"5678",
        )
        .unwrap();
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        let report = move_apps(&world, &trash, &found.listing_id, &[app], KNOWN).unwrap();
        assert_eq!((report.moved_count, report.skipped_count), (0, 1));
        assert!(trash.moved_names().is_empty());
    }

    /// Files added with their old dates: only the size tells.
    #[test]
    fn an_app_with_more_in_it_since_keeps_its_files() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        old_file(
            &world.lib("Containers/zz.gone.App/Data/Library/restored"),
            &[1; 9_000],
        );
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        let report = move_apps(&world, &trash, &found.listing_id, &[app], KNOWN).unwrap();
        assert_eq!((report.moved_count, report.skipped_count), (0, 1));
        assert!(trash.moved_names().is_empty());
    }

    /// Finder holds the first app; the second is installed again meanwhile.
    #[test]
    fn an_app_installed_during_the_run_keeps_its_files() {
        let world = world();
        old_file(&world.lib("Containers/yy.late.App/Data/Library/blob"), b"1");
        let found = list(&world, true, KNOWN).unwrap();
        assert_eq!(found.apps.len(), 2);
        let ids: Vec<&str> = found.apps.iter().map(|a| a.app_id.as_str()).collect();
        let trash = FakeTrash {
            on_move: Some(Box::new(|moved| {
                let back = match moved.ends_with("yy.late.App") {
                    true => "zz.gone.App",
                    false => "yy.late.App",
                };
                let app = app_entry(&world.home, "Back", Some(back));
                declare(&app.path, "Back");
                world.catalog.user.lock().unwrap().push(app);
            })),
            ..FakeTrash::default()
        };
        let report = move_apps(&world, &trash, &found.listing_id, &ids, KNOWN).unwrap();
        assert_eq!((report.moved_count, report.skipped_count), (1, 1));
        assert_eq!(trash.moved_names().len(), 1);
    }

    #[test]
    fn a_place_that_cannot_be_listed_locks_the_list() {
        use std::os::unix::fs::PermissionsExt;
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        assert!(found.movable);
        let logs = world.lib("Logs");
        std::fs::create_dir_all(&logs).unwrap();
        let mode = |bits| {
            std::fs::set_permissions(&logs, std::fs::Permissions::from_mode(bits)).unwrap();
        };
        mode(0o000);
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        let refused = move_apps(&world, &trash, &found.listing_id, &[app], KNOWN);
        let again = list(&world, true, KNOWN);
        mode(0o755);
        assert!(matches!(refused, Err(FfiError::UninstallRefused { .. })));
        assert!(!again.unwrap().movable);
        assert!(trash.moved_names().is_empty());
    }

    #[test]
    fn stop_during_the_new_scan_moves_nothing() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        let trash = FakeTrash::default();
        let seams = LeftoverSeams {
            catalog: &world.catalog,
            runner: &Spotlight(KNOWN),
            trash: &trash,
            open_files: &world.open_files,
            rescan_after: Duration::ZERO,
        };
        let token = CancellationToken::new();
        token.cancel();
        let ids = [found.apps[0].app_id.clone()];
        let ended =
            world
                .session
                .move_leftovers(&found.listing_id, &ids, &seams, &token, &world.listener);
        assert!(matches!(ended, Err(FfiError::Cancelled)));
        assert!(trash.moved_names().is_empty() && !world.session.is_busy());
    }

    #[test]
    fn a_new_scan_that_cannot_tell_moves_nothing() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        assert!(found.movable);
        assert!(matches!(
            move_apps(&world, &trash, &found.listing_id, &[app], ""),
            Err(FfiError::Operation { .. })
        ));
        assert!(trash.moved_names().is_empty());
        assert!(!world.session.is_busy());
    }

    #[test]
    fn a_kept_path_cannot_be_selected_and_a_rule_added_later_drops_the_list() {
        let world = world();
        let found = list(&world, true, KNOWN).unwrap();
        world.save_rule(&world.lib("Containers/zz.gone.App/Data"));
        let trash = FakeTrash::default();
        let app = found.apps[0].app_id.as_str();
        assert!(matches!(
            move_apps(&world, &trash, &found.listing_id, &[app], KNOWN),
            Err(FfiError::ProtectionChanged)
        ));
        let found = list(&world, true, KNOWN).unwrap();
        assert!(found.apps[0].held_by.is_some());
        let app = found.apps[0].app_id.as_str();
        assert!(matches!(
            move_apps(&world, &trash, &found.listing_id, &[app], KNOWN),
            Err(FfiError::InvalidInput { .. })
        ));
        assert!(trash.moved_names().is_empty());
    }

    #[test]
    fn an_expired_or_replaced_list_moves_nothing() {
        let world = world();
        let trash = FakeTrash::default();
        let old = list(&world, true, KNOWN).unwrap();
        world.session.uninstall_state().ttl = Some(Duration::ZERO);
        let found = list(&world, true, KNOWN).unwrap();
        for listing in [&old, &found] {
            let app = listing.apps[0].app_id.as_str();
            assert!(matches!(
                move_apps(&world, &trash, &listing.listing_id, &[app], KNOWN),
                Err(FfiError::PreviewInvalid { .. })
            ));
        }
        assert!(trash.moved_names().is_empty());
    }
}
