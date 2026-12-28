//! Uninstall adapter tests; fixtures are in `test_support`.

use std::path::Path;
use std::sync::atomic::Ordering;

use tiny_core::clean::finder_trash::TrashError;
use tiny_core::clean::protection_store::ProtectionStore;

use super::test_support::*;
use super::*;
use crate::clean::{FfiItemOutcome, FfiTrashFailure};

#[test]
fn list_reports_apps_with_opaque_ids_and_blocked_reasons() {
    let world = World::new();
    let apps = world.list();
    assert_eq!(apps.len(), 2);
    assert_eq!(apps[0].name, APP);
    assert_eq!(apps[0].bundle_id.as_deref(), Some(ID));
    assert_eq!(apps[0].size_bytes, 4);
    assert_eq!(apps[0].last_used_days, Some(3));
    assert_eq!(apps[0].blocked_reason, None);
    assert!(apps[0].path.ends_with(BUNDLE));
    assert!(!apps[0].app_id.contains(BUNDLE), "the ID is not the path");
    assert_ne!(apps[0].app_id, apps[1].app_id);
    assert!(apps[1]
        .blocked_reason
        .as_deref()
        .unwrap()
        .contains("system app"));
    assert!(!world.session.is_busy());
}

#[test]
fn preview_classifies_every_item() {
    let world = World::new();
    let preview = world.preview();
    assert_eq!(preview.items.len(), 6);
    let class = |name| {
        (
            &item(&preview, name).ownership,
            item(&preview, name).selectable,
        )
    };
    assert_eq!(class(BUNDLE), (&FfiUninstallOwnership::App, true));
    assert_eq!(
        class("Caches/com.example.Fixture"),
        (&FfiUninstallOwnership::Cache, true)
    );
    assert_eq!(
        class("Application Support/com.example.Fixture"),
        (&FfiUninstallOwnership::Data, true)
    );
    assert_eq!(class(PREFS), (&FfiUninstallOwnership::Data, true));
    let (group, selectable) = class(GROUP);
    assert!(matches!(group, FfiUninstallOwnership::ReportOnly { .. }) && !selectable);
    let (storage, selectable) = class("HTTPStorages/com.example.Fixture");
    assert!(matches!(storage, FfiUninstallOwnership::Uncertain { .. }) && !selectable);
    assert_eq!(item(&preview, BUNDLE).kind, FfiUninstallItemKind::AppBundle);
    assert_eq!(item(&preview, PREFS).kind, FfiUninstallItemKind::Leftover);
    assert_eq!(preview.run_state, FfiAppRunState::NotRunning);
    assert_eq!(preview.expires_in_seconds, PREVIEW_TTL.as_secs());
    assert!(preview.expires_at > 0);
    let selectable_sum: u64 = preview
        .items
        .iter()
        .filter(|i| i.selectable)
        .map(|i| i.size_bytes)
        .sum();
    assert_eq!(preview.selectable_bytes, selectable_sum);
    assert!(preview
        .items
        .iter()
        .all(|i| i.item_id.starts_with(&preview.preview_id)));
    assert!(preview.items.iter().all(|i| i.held_by.is_none()));
}

#[test]
fn preview_refuses_unknown_and_blocked_apps() {
    let world = World::new();
    let early =
        world
            .session
            .preview_uninstall("a1-0", BY_NAME, &world.catalog, &world.probe, &world.brew);
    assert!(
        matches!(early, Err(FfiError::PreviewInvalid { .. })),
        "no listing yet"
    );
    let apps = world.list();
    let forged = world.session.preview_uninstall(
        "a99-0",
        BY_NAME,
        &world.catalog,
        &world.probe,
        &world.brew,
    );
    assert!(matches!(forged, Err(FfiError::PreviewInvalid { .. })));
    let system = apps.iter().find(|a| a.blocked_reason.is_some()).unwrap();
    let blocked = world.session.preview_uninstall(
        &system.app_id,
        BY_NAME,
        &world.catalog,
        &world.probe,
        &world.brew,
    );
    assert!(matches!(
        expect_refusal(blocked.unwrap_err()),
        FfiUninstallRefusal::Blocked { .. }
    ));
    // A new listing retires the old IDs.
    let old = apps[0].app_id.clone();
    world.list();
    let stale =
        world
            .session
            .preview_uninstall(&old, BY_NAME, &world.catalog, &world.probe, &world.brew);
    assert!(matches!(stale, Err(FfiError::PreviewInvalid { .. })));
}

#[test]
fn preview_reports_a_running_or_unknown_app() {
    let world = World::new();
    world.probe.running.store(true, Ordering::SeqCst);
    assert_eq!(world.preview().run_state, FfiAppRunState::Running);
    world.probe.fails.store(true, Ordering::SeqCst);
    assert!(matches!(
        world.preview().run_state,
        FfiAppRunState::Unknown { .. }
    ));
}

#[test]
fn forged_unknown_and_replaced_previews_move_nothing() {
    let world = World::new();
    let trash = FakeTrash::default();
    let first = world.preview();
    let second = world.preview();
    let token = CancellationToken::default();
    for id in ["u999", "", &first.preview_id] {
        let run = world.execute(&trash, id, &[&item(&second, BUNDLE).item_id], &token);
        assert!(
            matches!(run, Err(FfiError::PreviewInvalid { .. })),
            "{id:?}"
        );
    }
    assert!(trash.moved_names().is_empty());
    assert!(!world.session.is_busy());
}

#[test]
fn consumed_preview_cannot_run_again() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    world.run(&trash, &preview, &[BUNDLE]).unwrap();
    let again = world.run(&trash, &preview, &[BUNDLE]);
    assert!(
        matches!(again, Err(FfiError::PreviewInvalid { detail }) if detail.contains("already used"))
    );
    assert_eq!(trash.moved_names(), [BUNDLE]);
}

#[test]
fn expired_preview_is_refused() {
    let world = World::new();
    world.session.uninstall_state().ttl = Some(Duration::ZERO);
    let preview = world.preview();
    let trash = FakeTrash::default();
    let run = world.run(&trash, &preview, &[BUNDLE]);
    assert!(matches!(run, Err(FfiError::PreviewInvalid { detail }) if detail.contains("expired")));
    assert!(trash.moved_names().is_empty());
}

fn invalid_input(error: FfiError) -> String {
    match error {
        FfiError::InvalidInput { detail } => detail,
        other => panic!("expected InvalidInput, got {other:?}"),
    }
}

#[test]
fn bad_selections_are_invalid_input_and_do_not_spend_the_preview() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    let token = CancellationToken::default();
    for bad in ["u1-99", "x1-0"] {
        let run = world.execute(&trash, &preview.preview_id, &[bad], &token);
        assert!(invalid_input(run.unwrap_err()).contains("unknown item"));
    }
    let empty = world.execute(&trash, &preview.preview_id, &[], &token);
    assert!(invalid_input(empty.unwrap_err()).contains("nothing is selected"));
    for name in [GROUP, "HTTPStorages/com.example.Fixture"] {
        let run = world.run(&trash, &preview, &[BUNDLE, name]);
        let wanted = item(&preview, name).item_id.clone();
        assert!(invalid_input(run.unwrap_err()).contains(&wanted), "{name}");
    }
    assert!(trash.moved_names().is_empty());
    // Still spendable: none of the refusals above consumed it.
    assert_eq!(
        world.run(&trash, &preview, &[BUNDLE]).unwrap().moved_count,
        1
    );
}

#[test]
fn a_leftovers_only_selection_is_refused_before_consuming() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    let run = world.run(&trash, &preview, &[PREFS, "Caches/com.example.Fixture"]);
    assert_eq!(
        invalid_input(run.unwrap_err()),
        "select the app to uninstall it"
    );
    assert!(trash.moved_names().is_empty());
    assert_eq!(
        world.run(&trash, &preview, &[BUNDLE]).unwrap().moved_count,
        1
    );
}

#[test]
fn running_app_is_refused_and_spends_the_preview() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    world.probe.running.store(true, Ordering::SeqCst);
    let run = world.run(&trash, &preview, &[BUNDLE, "Caches/com.example.Fixture"]);
    assert!(
        matches!(expect_refusal(run.unwrap_err()), FfiUninstallRefusal::AppRunning { app } if app == EXE)
    );
    world.probe.running.store(false, Ordering::SeqCst);
    let retry = world.run(&trash, &preview, &[BUNDLE]);
    assert!(matches!(retry, Err(FfiError::PreviewInvalid { .. })));
    world.probe.fails.store(true, Ordering::SeqCst);
    let fresh = world.preview();
    let failed = world.run(&trash, &fresh, &[BUNDLE]);
    assert!(matches!(
        expect_refusal(failed.unwrap_err()),
        FfiUninstallRefusal::AppCheckFailed { .. }
    ));
    assert!(trash.moved_names().is_empty());
}

#[test]
fn a_second_copy_installed_after_the_preview_refuses_leftovers() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    // Different case: library folders resolve case-insensitively.
    let twin = app_entry(
        &world.catalog.root,
        "Fixture Copy",
        Some("com.example.fixture"),
    );
    world.catalog.apps.lock().unwrap().push(twin);
    let run = world.run(&trash, &preview, &[BUNDLE, "Caches/com.example.Fixture"]);
    assert_eq!(
        expect_refusal(run.unwrap_err()),
        FfiUninstallRefusal::DuplicateBundleId
    );
    assert!(trash.moved_names().is_empty());
}

/// O5 looks past the listing: a copy with the same bundle id in a folder
/// inside `/Applications` or in `~/Applications` makes every leftover
/// report-only, though neither copy is listed.
#[test]
fn a_copy_outside_the_listing_makes_leftovers_report_only() {
    for in_user_apps in [false, true] {
        let world = World::new();
        let twin = if in_user_apps {
            app_entry(&world.home.join("Applications"), APP, Some(ID))
        } else {
            app_entry(&world.catalog.root.join("Suite"), APP, Some(ID))
        };
        let place = if in_user_apps {
            &world.catalog.user
        } else {
            &world.catalog.nested
        };
        place.lock().unwrap().push(twin);
        assert_eq!(world.list().len(), 2, "the listing stays the same");
        let preview = world.preview();
        let selectable: Vec<_> = preview.items.iter().filter(|i| i.selectable).collect();
        assert_eq!(selectable.len(), 1, "user apps: {in_user_apps}");
        assert_eq!(selectable[0].kind, FfiUninstallItemKind::AppBundle);
        assert!(matches!(
            item(&preview, "Caches/com.example.Fixture").ownership,
            FfiUninstallOwnership::ReportOnly { .. }
        ));
    }
}

/// A copy found outside the listing after the preview refuses leftovers.
#[test]
fn a_second_copy_outside_the_listing_after_the_preview_refuses_leftovers() {
    for in_user_apps in [false, true] {
        let world = World::new();
        let trash = FakeTrash::default();
        let preview = world.preview();
        let twin = app_entry(&world.root.join("elsewhere"), "Fixture Copy", Some(ID));
        let place = if in_user_apps {
            &world.catalog.user
        } else {
            &world.catalog.nested
        };
        place.lock().unwrap().push(twin);
        let run = world.run(&trash, &preview, &[BUNDLE, "Caches/com.example.Fixture"]);
        assert_eq!(
            expect_refusal(run.unwrap_err()),
            FfiUninstallRefusal::DuplicateBundleId,
            "user apps: {in_user_apps}"
        );
        assert!(trash.moved_names().is_empty());
    }
}

/// A link in `~/Applications` to the app itself is that app: its leftovers
/// stay owned, and the run goes ahead.
#[test]
fn a_link_to_the_app_itself_does_not_block_its_leftovers() {
    let world = World::new();
    let user_apps = world.home.join("Applications");
    std::fs::create_dir_all(&user_apps).unwrap();
    let link = user_apps.join(BUNDLE);
    std::os::unix::fs::symlink(world.catalog.root.join(BUNDLE), &link).unwrap();
    let mut entry = app_entry(&user_apps, APP, Some(ID));
    entry.path = link;
    world.catalog.user.lock().unwrap().push(entry);
    let trash = FakeTrash::default();
    let preview = world.preview();
    assert!(item(&preview, "Caches/com.example.Fixture").selectable);
    let report = world.run(&trash, &preview, &[BUNDLE, "Caches/com.example.Fixture"]);
    assert_eq!(report.unwrap().moved_count, 2);
}

#[test]
fn a_bundle_only_run_ignores_a_new_second_copy() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    let twin = app_entry(&world.catalog.root, "Fixture Copy", Some(ID));
    world.catalog.apps.lock().unwrap().push(twin);
    assert_eq!(
        world.run(&trash, &preview, &[BUNDLE]).unwrap().moved_count,
        1
    );
}

#[test]
fn an_unreadable_inventory_at_execute_refuses_leftovers() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    world.catalog.unreadable.store(true, Ordering::SeqCst);
    let run = world.run(&trash, &preview, &[BUNDLE, PREFS]);
    assert_eq!(
        expect_refusal(run.unwrap_err()),
        FfiUninstallRefusal::InventoryUnavailable
    );
    assert!(trash.moved_names().is_empty());
}

#[test]
fn an_unreadable_inventory_at_preview_makes_leftovers_report_only() {
    let world = World::new();
    world.list();
    world.catalog.unreadable.store(true, Ordering::SeqCst);
    let id = world.app_id();
    let preview = world
        .session
        .preview_uninstall(&id, BY_NAME, &world.catalog, &world.probe, &world.brew)
        .unwrap();
    let selectable: Vec<_> = preview.items.iter().filter(|i| i.selectable).collect();
    assert_eq!(selectable.len(), 1);
    assert_eq!(selectable[0].kind, FfiUninstallItemKind::AppBundle);
}

#[test]
fn a_rule_saved_after_the_preview_stops_the_run() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    world.save_rule(&world.lib("Caches/com.example.Fixture"));
    let run = world.run(&trash, &preview, &[BUNDLE]);
    assert!(matches!(run, Err(FfiError::ProtectionChanged)));
    let again = world.run(&trash, &preview, &[BUNDLE]);
    assert!(
        matches!(again, Err(FfiError::PreviewInvalid { .. })),
        "the preview was dropped"
    );
    assert!(trash.moved_names().is_empty());
}

#[test]
fn a_held_leftover_is_shown_unselectable_and_refused_before_consuming() {
    let world = World::new();
    let held = "Application Support/com.example.Fixture";
    world.save_rule(&world.lib(held));
    let preview = world.preview();
    let data = item(&preview, held);
    assert!(matches!(
        data.held_by,
        Some(FfiProtectionGuard::Kept { .. })
    ));
    assert!(!data.selectable);
    let selectable_sum: u64 = preview
        .items
        .iter()
        .filter(|i| i.selectable)
        .map(|i| i.size_bytes)
        .sum();
    assert_eq!(preview.selectable_bytes, selectable_sum);
    let trash = FakeTrash::default();
    let run = world.run(&trash, &preview, &[BUNDLE, held]);
    assert!(invalid_input(run.unwrap_err()).contains("held by a saved rule"));
    // The preview is intact: the rest of the selection runs, the held item stays.
    let report = world
        .run(&trash, &preview, &[BUNDLE, "Caches/com.example.Fixture"])
        .unwrap();
    assert_eq!(trash.moved_names(), [BUNDLE, CACHE_NAME]);
    assert_eq!(report.stopped, None);
}

#[test]
fn a_cancelled_token_attempts_nothing() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    let token = CancellationToken::default();
    token.cancel();
    let ids = [
        item(&preview, BUNDLE).item_id.as_str(),
        item(&preview, PREFS).item_id.as_str(),
    ];
    let report = world
        .execute(&trash, &preview.preview_id, &ids, &token)
        .unwrap();
    assert_eq!(report.stopped, Some(FfiUninstallStop::Cancelled));
    assert!(report
        .results
        .iter()
        .all(|r| r.outcome == FfiItemOutcome::NotAttempted));
    assert_eq!(report.not_attempted_count, 2);
    assert!(trash.moved_names().is_empty());
}

#[test]
fn cancelling_mid_run_stops_the_rest() {
    let world = World::new();
    let preview = world.preview();
    let token = CancellationToken::default();
    let trash = FakeTrash {
        on_move: Some(Box::new(|_| token.cancel())),
        ..FakeTrash::default()
    };
    let ids = [
        item(&preview, BUNDLE).item_id.as_str(),
        item(&preview, PREFS).item_id.as_str(),
    ];
    let report = world
        .execute(&trash, &preview.preview_id, &ids, &token)
        .unwrap();
    assert_eq!(report.stopped, Some(FfiUninstallStop::Cancelled));
    assert_eq!((report.moved_count, report.not_attempted_count), (1, 1));
    assert_eq!(trash.moved_names(), [BUNDLE]);
}

#[test]
fn an_automation_denial_stops_the_run() {
    let world = World::new();
    let preview = world.preview();
    let trash = FakeTrash {
        fail_on: Some((BUNDLE, TrashError::AutomationDenied("no".into()))),
        ..FakeTrash::default()
    };
    let report = world.run(&trash, &preview, &[BUNDLE, PREFS]).unwrap();
    assert_eq!(report.stopped, Some(FfiUninstallStop::AutomationDenied));
    assert!(matches!(
        outcome(&report, &preview, BUNDLE),
        FfiItemOutcome::Failed {
            reason: FfiTrashFailure::AutomationDenied,
            source_still_present: true,
            ..
        }
    ));
    assert_eq!(
        outcome(&report, &preview, PREFS),
        &FfiItemOutcome::NotAttempted
    );
    assert!(trash.moved_names().is_empty());
}

#[test]
fn a_failed_bundle_leaves_every_leftover_untouched() {
    let world = World::new();
    let preview = world.preview();
    let trash = FakeTrash {
        fail_on: Some((BUNDLE, TrashError::Failed("busy".into()))),
        ..FakeTrash::default()
    };
    let report = world.run(&trash, &preview, &[PREFS, BUNDLE]).unwrap();
    assert_eq!(report.stopped, None);
    assert_eq!((report.failed_count, report.not_attempted_count), (1, 1));
    assert!(trash.moved_names().is_empty());
}

#[test]
fn the_happy_path_moves_only_the_selected_items_bundle_first() {
    let world = World::new();
    let preview = world.preview();
    let trash = FakeTrash::default();
    // Selected out of plan order; the data folder and the others stay out.
    let report = world
        .run(
            &trash,
            &preview,
            &[PREFS, "Caches/com.example.Fixture", BUNDLE],
        )
        .unwrap();
    assert_eq!(trash.moved_names(), [BUNDLE, CACHE_NAME, PREFS]);
    assert_eq!(report.moved_count, 3);
    assert_eq!(report.results.len(), 3);
    assert_eq!(report.results[0].kind, FfiUninstallItemKind::AppBundle);
    assert_eq!(report.bytes_moved_to_trash, report.bytes_selected);
    assert_eq!(report.stopped, None);
    let untouched = world.lib("Application Support/com.example.Fixture");
    assert!(untouched.exists(), "the data folder was not selected");
    let progress = world.listener.0.lock().unwrap();
    assert!(progress.iter().all(|p| p.operation == "uninstall"));
    assert_eq!(progress.last().unwrap().completed, 3);
    assert!(!world.session.is_busy());
}

#[test]
fn uninstall_shares_the_gate_with_storage_and_clean() {
    let world = World::new();
    let preview = world.preview();
    // Another operation holds the gate: every uninstall call is Busy, and a
    // Busy execute does not spend the preview.
    let held = world.session.begin().unwrap();
    assert!(matches!(
        world.session.list_installed_apps(&world.catalog),
        Err(FfiError::Busy)
    ));
    let apps_id = world.app_id();
    let busy_preview = world.session.preview_uninstall(
        &apps_id,
        BY_NAME,
        &world.catalog,
        &world.probe,
        &world.brew,
    );
    assert!(matches!(busy_preview, Err(FfiError::Busy)));
    let trash = FakeTrash::default();
    assert!(matches!(
        world.run(&trash, &preview, &[BUNDLE]),
        Err(FfiError::Busy)
    ));
    drop(held);
    // While uninstall runs, a storage scan or a second operation is Busy.
    let probe_gate = |_: &Path| {
        let scan = world.session.scan_storage(
            &world.root,
            &CancellationToken::default(),
            &Listener::default(),
        );
        assert!(matches!(scan, Err(FfiError::Busy)));
        assert!(matches!(world.session.begin(), Err(FfiError::Busy)));
        assert!(world.session.is_busy());
    };
    let trash = FakeTrash {
        on_move: Some(Box::new(probe_gate)),
        ..FakeTrash::default()
    };
    assert_eq!(
        world.run(&trash, &preview, &[BUNDLE]).unwrap().moved_count,
        1
    );
}

#[test]
fn the_app_list_loads_beside_a_scan_and_a_preview_waits_for_it() {
    let world = World::new();
    let scan = world
        .session
        .begin_scan(crate::session::ScanSlot::Clean)
        .unwrap();
    assert!(world.session.list_installed_apps(&world.catalog).is_ok());
    let app_id = world.app_id();
    let preview = || {
        world
            .session
            .preview_uninstall(&app_id, BY_NAME, &world.catalog, &world.probe, &world.brew)
    };
    assert!(matches!(preview(), Err(FfiError::Busy)));
    drop(scan);
    assert!(preview().is_ok());
    let _own = world
        .session
        .begin_scan(crate::session::ScanSlot::Apps)
        .unwrap();
    assert!(matches!(
        world.session.list_installed_apps(&world.catalog),
        Err(FfiError::Busy)
    ));
}

#[test]
fn an_untrusted_home_refuses_preview_and_execute() {
    let world = World::new();
    let preview = world.preview();
    world
        .session
        .inject_clean_inputs(&world.root, &world.home, world.store_dir.clone());
    let trash = FakeTrash::default();
    let run = world.run(&trash, &preview, &[BUNDLE]);
    assert!(matches!(run, Err(FfiError::UntrustedHome { .. })));
    let id = world.app_id();
    let again =
        world
            .session
            .preview_uninstall(&id, BY_NAME, &world.catalog, &world.probe, &world.brew);
    assert!(matches!(again, Err(FfiError::UntrustedHome { .. })));
    // Nothing was spent: the preview runs once HOME is trusted.
    world
        .session
        .inject_clean_inputs(&world.home, &world.home, world.store_dir.clone());
    assert_eq!(
        world.run(&trash, &preview, &[BUNDLE]).unwrap().moved_count,
        1
    );
}

fn add_app(world: &World, name: &str, id: Option<&str>) {
    let entry = app_entry(&world.catalog.root, name, id);
    std::fs::create_dir_all(&entry.path).unwrap();
    world.catalog.apps.lock().unwrap().push(entry);
}

fn preview_of(world: &World, name: &str) -> Result<FfiUninstallPreview, FfiError> {
    let apps = world.list();
    let app = apps.iter().find(|a| a.name == name).unwrap();
    world.session.preview_uninstall(
        &app.app_id,
        BY_NAME,
        &world.catalog,
        &world.probe,
        &world.brew,
    )
}

#[test]
fn a_missing_or_invalid_bundle_id_searches_no_leftovers() {
    let world = World::new();
    add_app(&world, "Zed Noid", None);
    add_app(&world, "Zed Badid", Some("bad/id"));
    for name in ["Zed Noid", "Zed Badid"] {
        let preview = preview_of(&world, name).unwrap();
        assert!(!preview.leftovers_searched, "{name}");
        assert!(preview.leftovers_skipped_reason.is_some(), "{name}");
        assert_eq!(preview.items.len(), 1);
        assert_eq!(preview.items[0].ownership, FfiUninstallOwnership::App);
    }
    assert_eq!(
        preview_of(&world, "Zed Badid")
            .unwrap()
            .bundle_id
            .as_deref(),
        Some("bad/id")
    );
    assert_eq!(preview_of(&world, "Zed Noid").unwrap().bundle_id, None);
    let normal = world.preview();
    assert!(normal.leftovers_searched);
    assert_eq!(normal.leftovers_skipped_reason, None);
    assert_eq!(normal.bundle_id.as_deref(), Some(ID));
}

#[test]
fn an_unknown_process_name_shows_unknown_and_refuses_execution() {
    let world = World::new();
    *world.catalog.executable.lock().unwrap() = None;
    let preview = world.preview();
    assert!(matches!(preview.run_state, FfiAppRunState::Unknown { .. }));
    let trash = FakeTrash::default();
    let run = world.run(&trash, &preview, &[BUNDLE]);
    assert_eq!(
        expect_refusal(run.unwrap_err()),
        FfiUninstallRefusal::ExecutableUnknown
    );
    assert!(trash.moved_names().is_empty());
}

#[test]
fn an_app_removed_since_the_listing_cannot_be_previewed() {
    let world = World::new();
    let id = world.list()[0].app_id.clone();
    world.catalog.apps.lock().unwrap().clear();
    let run =
        world
            .session
            .preview_uninstall(&id, BY_NAME, &world.catalog, &world.probe, &world.brew);
    assert!(
        matches!(run, Err(FfiError::PreviewInvalid { detail }) if detail.contains("no longer installed"))
    );
}

#[test]
fn a_busy_rules_lease_does_not_spend_the_preview() {
    let world = World::new();
    let trash = FakeTrash::default();
    let preview = world.preview();
    let store = ProtectionStore::at(world.store_dir.clone());
    let lease = store.lease().unwrap();
    assert!(matches!(
        world.run(&trash, &preview, &[BUNDLE]),
        Err(FfiError::Busy)
    ));
    drop(lease);
    assert_eq!(
        world.run(&trash, &preview, &[BUNDLE]).unwrap().moved_count,
        1
    );
}

#[test]
fn an_app_starting_mid_run_stops_the_rest() {
    let world = World::new();
    let preview = world.preview();
    let trash = FakeTrash {
        on_move: Some(Box::new(|_| {
            world.probe.running.store(true, Ordering::SeqCst)
        })),
        ..FakeTrash::default()
    };
    let report = world.run(&trash, &preview, &[BUNDLE, PREFS]).unwrap();
    assert_eq!(
        report.stopped,
        Some(FfiUninstallStop::AppRunning { app: EXE.into() })
    );
    assert_eq!((report.moved_count, report.not_attempted_count), (1, 1));
    assert_eq!(trash.moved_names(), [BUNDLE]);
}

#[test]
fn a_names_first_listing_shows_names_then_details_fill_in() {
    let world = World::new();
    let named = world.session.list_app_names(&world.catalog).unwrap();
    assert_eq!(named.len(), 2);
    let first = &named[0];
    assert_eq!(first.app.name, APP);
    assert_eq!(
        first.kind,
        FfiAppKind::Universal,
        "the kind comes with the names"
    );
    assert_eq!(first.app.size_bytes, 0, "sizes arrive with the details");
    assert_eq!(first.app.last_used_days, None);
    assert!(
        !world.session.is_busy(),
        "the gate is free once names are in"
    );
    let details = world
        .session
        .app_details(&first.app.app_id, &world.catalog)
        .unwrap();
    assert_eq!(
        details.app_id, first.app.app_id,
        "the app id holds across the size phase"
    );
    assert_eq!(details.size_bytes, 4);
    assert_eq!(details.last_used_at, Some(FIXTURE_LAST_USED));
    assert!(matches!(
        world.session.app_details("a999-0", &world.catalog),
        Err(FfiError::PreviewInvalid { .. })
    ));
}

#[test]
fn a_preview_opens_before_the_details_and_survives_them() {
    let world = World::new();
    let named = world.session.list_app_names(&world.catalog).unwrap();
    let app_id = named
        .iter()
        .find(|a| a.app.name == APP)
        .unwrap()
        .app
        .app_id
        .clone();
    let preview = world
        .session
        .preview_uninstall(&app_id, BY_NAME, &world.catalog, &world.probe, &world.brew)
        .unwrap();
    let bundle = preview
        .items
        .iter()
        .find(|i| i.kind == FfiUninstallItemKind::AppBundle)
        .unwrap();
    assert_eq!(
        bundle.size_bytes, 4,
        "the preview measures an unmeasured app"
    );
    world.session.app_details(&app_id, &world.catalog).unwrap();
    let state = world.session.uninstall_state();
    assert_eq!(
        state.preview.as_ref().map(|p| p.id.clone()),
        Some(preview.preview_id),
        "details never drop the preview"
    );
}

const NAMED: &str = "Application Support/Orchard";

/// D3: a folder under the app's declared name is listed apart from its data
/// and moves only when it was picked. Without `by_name` it is not looked up.
#[test]
fn a_named_folder_is_offered_and_moves_only_when_picked() {
    let world = World::with_named_folder("Orchard");
    let trash = FakeTrash::default();
    let preview = world.preview();
    let named = item(&preview, NAMED);
    assert_eq!(named.ownership, FfiUninstallOwnership::Named);
    assert!(named.selectable && named.size_bytes >= 4);
    let report = world.run(&trash, &preview, &[BUNDLE]).unwrap();
    assert_eq!(report.moved_count, 1);
    assert_eq!(trash.moved_names(), [BUNDLE]);

    let trash = FakeTrash::default();
    let preview = world.preview();
    let report = world.run(&trash, &preview, &[BUNDLE, NAMED]).unwrap();
    assert_eq!(report.moved_count, 2);
    assert_eq!(trash.moved_names(), [BUNDLE, "Orchard"]);

    let without = world
        .session
        .preview_uninstall(
            &world.app_id(),
            PLAIN,
            &world.catalog,
            &world.probe,
            &world.brew,
        )
        .unwrap();
    assert!(!without.items.iter().any(|i| i.path.ends_with(NAMED)));
}

/// The four places an app that claims a name can be installed.
fn claim_from(world: &World, place: usize) -> std::path::PathBuf {
    let (list, dir) = match place {
        0 => (&world.catalog.apps, world.catalog.root.clone()),
        1 => (&world.catalog.nested, world.catalog.root.join("Suite")),
        2 => (&world.catalog.user, world.home.join("Applications")),
        _ => (&world.catalog.system, world.root.join("system")),
    };
    let entry = app_entry(&dir, "Other App", Some("com.example.other"));
    declare(&entry.path, "orchard");
    let path = entry.path.clone();
    list.lock().unwrap().push(entry);
    path
}

/// D2: another app with the name, wherever it is installed, locks the folder.
#[test]
fn a_folder_another_app_claims_is_shown_and_locked() {
    for place in 0..4 {
        let world = World::with_named_folder("Orchard");
        claim_from(&world, place);
        let trash = FakeTrash::default();
        let preview = world.preview();
        let named = item(&preview, NAMED);
        assert_eq!(
            named.ownership,
            FfiUninstallOwnership::ReportOnly {
                reason: "Other App uses this name too".into()
            },
            "place {place}"
        );
        assert!(!named.selectable);
        let run = world.run(&trash, &preview, &[BUNDLE, NAMED]);
        assert!(invalid_input(run.unwrap_err()).contains("uses this name too"));
        assert!(trash.moved_names().is_empty());
        // The app's own leftovers are not in doubt.
        assert!(item(&preview, "Caches/com.example.Fixture").selectable);
    }
}

/// D4: the claim is read again before the move, and only for picked folders.
#[test]
fn an_app_that_claims_the_name_after_the_preview_refuses_the_run() {
    for place in 0..4 {
        let world = World::with_named_folder("Orchard");
        let trash = FakeTrash::default();
        let preview = world.preview();
        claim_from(&world, place);
        let run = world.run(&trash, &preview, &[BUNDLE, PREFS, NAMED]);
        assert_eq!(
            expect_refusal(run.unwrap_err()),
            FfiUninstallRefusal::NameClaimed {
                app: "Other App".into(),
                path: item(&preview, NAMED).path.clone(),
            },
            "place {place}"
        );
        assert!(trash.moved_names().is_empty());

        let world = World::with_named_folder("Orchard");
        let preview = world.preview();
        claim_from(&world, place);
        let run = world.run(&trash, &preview, &[BUNDLE, PREFS]);
        assert_eq!(run.unwrap().moved_count, 2);
    }
}

#[test]
fn a_named_folder_that_changed_or_is_held_does_not_move() {
    let world = World::with_named_folder("Orchard");
    let trash = FakeTrash::default();
    let preview = world.preview();
    let folder = world.lib(NAMED);
    std::fs::rename(&folder, world.lib("Application Support/Older")).unwrap();
    std::fs::create_dir(&folder).unwrap();
    let report = world.run(&trash, &preview, &[BUNDLE, NAMED]).unwrap();
    assert_eq!((report.moved_count, report.skipped_count), (1, 1));
    assert_eq!(trash.moved_names(), [BUNDLE]);

    let world = World::with_named_folder("Orchard");
    world.save_rule(&world.lib(NAMED));
    let trash = FakeTrash::default();
    let preview = world.preview();
    let named = item(&preview, NAMED);
    assert!(!named.selectable && named.held_by.is_some());
    let run = world.run(&trash, &preview, &[BUNDLE, NAMED]);
    assert!(invalid_input(run.unwrap_err()).contains("held by a saved rule"));
    assert!(trash.moved_names().is_empty());
}

/// An app in a folder that cannot be read may use the name: the named folder is
/// held at the preview and refused at the run, and nothing else is.
#[test]
fn an_unread_folder_of_apps_holds_a_named_folder() {
    let world = World::with_named_folder("Orchard");
    world.catalog.unread_folder.store(true, Ordering::SeqCst);
    let preview = world.preview();
    assert!(matches!(
        &item(&preview, NAMED).ownership,
        FfiUninstallOwnership::ReportOnly { reason } if reason.contains("could not be read")
    ));
    assert!(item(&preview, "Caches/com.example.Fixture").selectable);

    let world = World::with_named_folder("Orchard");
    let trash = FakeTrash::default();
    let preview = world.preview();
    world.catalog.unread_folder.store(true, Ordering::SeqCst);
    let run = world.run(&trash, &preview, &[BUNDLE, NAMED]);
    assert_eq!(
        expect_refusal(run.unwrap_err()),
        FfiUninstallRefusal::ClaimsUnknown
    );
    assert!(trash.moved_names().is_empty());
    let preview = world.preview();
    let run = world.run(&trash, &preview, &[BUNDLE, PREFS]);
    assert_eq!(run.unwrap().moved_count, 2);
}

/// The real inventory says so too: `~/Applications` is asked first, so this
/// reads no folder of this Mac.
#[test]
fn the_real_catalog_reports_an_unread_user_folder() {
    use std::os::unix::fs::PermissionsExt;
    let world = World::new();
    let user = world.home.join("Applications");
    std::fs::create_dir_all(&user).unwrap();
    let mode = |bits| std::fs::set_permissions(&user, std::fs::Permissions::from_mode(bits));
    mode(0o000).unwrap();
    let known = catalog::SystemCatalog.claims_known(&world.home);
    mode(0o755).unwrap();
    assert!(!known);
}

/// Refused while the app is still installed: once it is gone, its folder can no
/// longer be reviewed.
#[test]
fn a_program_using_a_picked_named_folder_refuses_the_run() {
    let world = World::with_named_folder("Orchard");
    let trash = FakeTrash::default();
    *world.open_files.0.lock().unwrap() = Some("node".into());
    let preview = world.preview();
    let run = world.run(&trash, &preview, &[BUNDLE, NAMED]);
    assert_eq!(
        expect_refusal(run.unwrap_err()),
        FfiUninstallRefusal::FolderInUse {
            holder: "node".into(),
            path: item(&preview, NAMED).path.clone(),
        }
    );
    assert!(trash.moved_names().is_empty());
    let preview = world.preview();
    let run = world.run(&trash, &preview, &[BUNDLE, PREFS]);
    assert_eq!(run.unwrap().moved_count, 2);
}

/// `com.example.Fixture.Origin` can be an app of its own: once one is installed,
/// what is under its identifier is not the uninstalled app's part.
#[test]
fn an_app_installed_since_keeps_what_is_under_its_identifier() {
    let world = World::new();
    let part = "Caches/com.example.Fixture.Origin";
    std::fs::create_dir_all(world.lib(part)).unwrap();
    std::fs::write(world.lib(part).join("f"), b"1234").unwrap();
    let trash = FakeTrash::default();
    let preview = world.preview();
    assert_eq!(item(&preview, part).ownership, FfiUninstallOwnership::Named);
    let id = Some("com.example.fixture.origin");
    let origin = app_entry(&world.catalog.root, "Origin", id);
    world.catalog.apps.lock().unwrap().push(origin);
    let refused = world.run(&trash, &preview, &[BUNDLE, part]);
    assert!(matches!(
        refused,
        Err(FfiError::UninstallRefused {
            refusal: FfiUninstallRefusal::NameClaimed { .. }
        })
    ));
    assert!(trash.moved_names().is_empty());
}

/// The same for a helper that an app installed since carries too.
#[test]
fn an_app_installed_since_with_the_same_helper_keeps_what_the_helper_has() {
    let world = World::new();
    let part = "Caches/com.example.Fixture.Sync";
    std::fs::create_dir_all(world.lib(part)).unwrap();
    std::fs::write(world.lib(part).join("f"), b"1234").unwrap();
    let trash = FakeTrash::default();
    let preview = world.preview();
    let studio = app_entry(&world.catalog.root, "Studio", Some("com.example.Studio"));
    let helper = studio.path.join("Contents/Helpers/Sync.app/Contents");
    std::fs::create_dir_all(&helper).unwrap();
    let plist = "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>com.example.Fixture.Sync</string></dict></plist>";
    std::fs::write(helper.join("Info.plist"), plist).unwrap();
    world.catalog.apps.lock().unwrap().push(studio);
    let refused = world.run(&trash, &preview, &[BUNDLE, part]);
    assert!(matches!(
        refused,
        Err(FfiError::UninstallRefused {
            refusal: FfiUninstallRefusal::NameClaimed { .. }
        })
    ));
    assert!(trash.moved_names().is_empty());
}

fn homebrew_outcome(report: &FfiUninstallReport) -> &FfiHomebrewOutcome {
    &report.homebrew.as_ref().unwrap().outcome
}

#[test]
fn a_homebrew_app_goes_to_the_trash_and_then_off_homebrews_list() {
    let world = World::new();
    world.make_cask("");
    let listed = world.list();
    let preview = world.preview_with_homebrew();
    for app in &listed {
        let expected = preview.homebrew.as_ref().filter(|_| app.name == APP);
        assert_eq!(app.homebrew.as_ref(), expected);
    }
    let cask = preview.homebrew.as_ref().unwrap();
    assert_eq!((cask.token.as_str(), cask.refusal), ("fixture", None));
    assert!(cask.command.ends_with("brew uninstall --cask fixture"));
    let trash = world.taking_trash();
    let report = world.run(&trash, &preview, &[BUNDLE]).unwrap();
    assert_eq!(trash.moved_names(), [BUNDLE]);
    assert_eq!(homebrew_outcome(&report), &FfiHomebrewOutcome::Removed);
    let steps = world.listener.0.lock().unwrap();
    assert_eq!(steps.last().unwrap().operation, "homebrew");
    drop(steps);
    let calls = world.brew.calls.lock().unwrap().clone();
    assert_eq!(calls, ["uninstall --cask --force fixture"]);
    let again = world.session.retry_homebrew(&world.brew);
    assert!(matches!(again, Err(FfiError::PreviewInvalid { .. })));
}

#[test]
fn a_failed_homebrew_run_can_be_tried_again() {
    let world = World::new();
    world.make_cask("");
    world.brew.fails.store(true, Ordering::SeqCst);
    let preview = world.preview_with_homebrew();
    let trash = world.taking_trash();
    let report = world.run(&trash, &preview, &[BUNDLE]).unwrap();
    assert_eq!(report.moved_count, 1);
    assert!(matches!(
        homebrew_outcome(&report),
        FfiHomebrewOutcome::StillListed { detail } if detail.contains("it broke")
    ));
    // The app put back in the meantime is never deleted.
    std::fs::create_dir(world.app_path()).unwrap();
    let back = world.session.retry_homebrew(&world.brew).unwrap();
    assert_eq!(back.outcome, FfiHomebrewOutcome::AppPresent);
    assert_eq!(world.brew.calls.lock().unwrap().len(), 1);
    std::fs::remove_dir(world.app_path()).unwrap();
    world.brew.fails.store(false, Ordering::SeqCst);
    let removed = world.session.retry_homebrew(&world.brew).unwrap();
    assert_eq!(removed.outcome, FfiHomebrewOutcome::Removed);
    assert!(!world.session.is_busy());
}

#[test]
fn homebrew_never_runs_for_an_app_that_did_not_move() {
    let world = World::new();
    world.make_cask("");
    let preview = world.preview_with_homebrew();
    let trash = FakeTrash {
        fail_on: Some((BUNDLE, TrashError::AutomationDenied("no".into()))),
        ..FakeTrash::default()
    };
    let report = world.run(&trash, &preview, &[BUNDLE]).unwrap();
    assert_eq!(report.homebrew, None);
    // Finder answered, but the app is still there.
    let preview = world.preview_with_homebrew();
    let report = world
        .run(&FakeTrash::default(), &preview, &[BUNDLE])
        .unwrap();
    assert_eq!(homebrew_outcome(&report), &FfiHomebrewOutcome::AppPresent);
    assert!(world.brew.calls.lock().unwrap().is_empty());
}

#[test]
fn a_cask_homebrew_must_remove_itself_moves_nothing() {
    let world = World::new();
    world.make_cask(r#",{"uninstall":[{"pkgutil":"com.example.fixture"}]}"#);
    let preview = world.preview_with_homebrew();
    let cask = preview.homebrew.as_ref().unwrap();
    assert_eq!(cask.refusal, Some(FfiHomebrewRefusal::NeedsPassword));
    let trash = world.taking_trash();
    let refused = world.run(&trash, &preview, &[BUNDLE]);
    assert!(matches!(refused, Err(FfiError::InvalidInput { .. })));
    assert!(trash.moved_names().is_empty());
}

#[test]
fn a_cask_homebrew_knows_by_another_name_moves_nothing() {
    let world = World::new();
    world.make_cask("");
    *world.brew.renamed.lock().unwrap() = Some("newer".into());
    let preview = world.preview_with_homebrew();
    let cask = preview.homebrew.as_ref().unwrap();
    assert_eq!(cask.refusal, Some(FfiHomebrewRefusal::Unreadable));
    // Renamed only once the app had moved: Homebrew is not run.
    *world.brew.renamed.lock().unwrap() = None;
    let preview = world.preview_with_homebrew();
    *world.brew.renamed.lock().unwrap() = Some("newer".into());
    let report = world
        .run(&world.taking_trash(), &preview, &[BUNDLE])
        .unwrap();
    assert_eq!(
        homebrew_outcome(&report),
        &FfiHomebrewOutcome::RecordChanged
    );
    assert!(world.brew.calls.lock().unwrap().is_empty());
}

#[test]
fn a_homebrew_record_that_changed_after_the_review_refuses_the_run() {
    let world = World::new();
    let preview = world.preview_with_homebrew();
    assert_eq!(preview.homebrew, None);
    world.make_cask("");
    let trash = world.taking_trash();
    let refused = world.run(&trash, &preview, &[BUNDLE]);
    assert!(matches!(refused, Err(FfiError::PreviewInvalid { .. })));
    assert!(trash.moved_names().is_empty());
}

#[test]
fn a_preview_not_asked_about_homebrew_leaves_it_alone() {
    let world = World::new();
    world.make_cask("");
    let preview = world.preview();
    assert_eq!(preview.homebrew, None);
    let trash = world.taking_trash();
    let report = world.run(&trash, &preview, &[BUNDLE]).unwrap();
    assert_eq!(report.homebrew, None);
    assert!(world.brew.calls.lock().unwrap().is_empty());
}
