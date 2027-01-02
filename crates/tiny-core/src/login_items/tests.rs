//! Login Items against fixture plists, a fake launchd and codesign
//! ([`fake`]) and an in-memory Open at Login list. No test touches a real
//! launch agent, login item or user file, except the one `#[ignore]`d test
//! at the end, which says what it does.

mod fake;
mod startup_files;

use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::time::Instant;

use super::*;
use fake::{job, make_bundle, FakeMac, Fixture};

fn item<'r>(report: &'r LoginItemsReport, label: &str) -> &'r LoginItem {
    report
        .items
        .iter()
        .find(|i| i.label.as_deref() == Some(label) || i.name == label)
        .unwrap_or_else(|| panic!("{label} is not listed: {:#?}", report.items))
}

fn listed(report: &LoginItemsReport, label: &str) -> bool {
    report
        .items
        .iter()
        .any(|i| i.label.as_deref() == Some(label) || i.name == label)
}

fn agent_id(path: &Path) -> String {
    format!("gui:{}", path.display())
}

// ---------- AC1: start kind, owner, control, running ----------

#[test]
fn start_kind_follows_keep_alive_then_schedule_then_run_at_load() {
    let fx = Fixture::new();
    fx.user_agent(
        "dev.t.always",
        "/opt/a",
        "<key>KeepAlive</key><true/><key>RunAtLoad</key><true/>",
    );
    fx.user_agent(
        "dev.t.sched",
        "/opt/b",
        "<key>StartInterval</key><integer>60</integer><key>RunAtLoad</key><true/>",
    );
    fx.user_agent(
        "dev.t.cal",
        "/opt/c",
        "<key>StartCalendarInterval</key><dict><key>Hour</key><integer>1</integer></dict>",
    );
    fx.user_agent("dev.t.login", "/opt/d", "<key>RunAtLoad</key><true/>");
    fx.user_agent(
        "dev.t.mach",
        "/opt/e",
        "<key>MachServices</key><dict><key>dev.t.mach</key><true/></dict>",
    );
    let mac = FakeMac::default();
    let list = MemoryList::with(&[]);
    let report = discover(&fx.env(&mac, &list));
    assert_eq!(item(&report, "dev.t.always").start, StartKind::AlwaysOn);
    assert!(item(&report, "dev.t.always").keep_alive);
    assert_eq!(item(&report, "dev.t.sched").start, StartKind::Scheduled);
    assert_eq!(item(&report, "dev.t.cal").start, StartKind::Scheduled);
    assert_eq!(item(&report, "dev.t.login").start, StartKind::AtLogin);
    assert_eq!(item(&report, "dev.t.mach").start, StartKind::OnDemand);
}

#[test]
fn owners_come_from_the_app_then_associated_ids_else_gone_or_unknown() {
    let fx = Fixture::new();
    let alpha = fx.app("Alpha", "com.example.alpha");
    fx.app("Beta", "com.example.beta");
    let gone_app = fx.roots.app_dirs[0].join("Gone.app/Contents/MacOS/Gone");
    fx.user_agent(
        "dev.t.inapp",
        &alpha.join("Contents/MacOS/Alpha").to_string_lossy(),
        "",
    );
    fx.user_agent(
        "dev.t.assoc",
        "/Library/PrivilegedHelperTools/x",
        "<key>AssociatedBundleIdentifiers</key><array><string>com.example.beta</string></array>",
    );
    fx.user_agent("dev.t.goneapp", &gone_app.to_string_lossy(), "");
    fx.user_agent(
        "dev.t.goneid",
        "/opt/x",
        "<key>AssociatedBundleIdentifiers</key><string>com.example.removed</string>",
    );
    fx.user_agent("dev.t.nobody", "/opt/homebrew/bin/tool", "");
    fx.put(
        &fx.roots.global_daemons,
        "com.example.beta.helper.plist",
        &job(
            "com.example.beta.helper",
            "/Library/PrivilegedHelperTools/b",
            "",
        ),
    );
    let mac = FakeMac::default();
    let list = MemoryList::with(&[]);
    let report = discover(&fx.env(&mac, &list));

    let inapp = &item(&report, "dev.t.inapp").owner;
    assert_eq!(inapp.state, OwnerState::Installed);
    assert_eq!(inapp.bundle_id.as_deref(), Some("com.example.alpha"));
    assert_eq!(inapp.app_path.as_deref(), Some(alpha.as_path()));
    assert_eq!(
        item(&report, "dev.t.assoc").owner.name.as_deref(),
        Some("Beta")
    );
    let gone = &item(&report, "dev.t.goneapp").owner;
    assert_eq!(
        (gone.state, gone.name.as_deref()),
        (OwnerState::Gone, Some("Gone"))
    );
    let gone_id = &item(&report, "dev.t.goneid").owner;
    assert_eq!(gone_id.state, OwnerState::Gone);
    assert_eq!(gone_id.bundle_id.as_deref(), Some("com.example.removed"));
    assert_eq!(
        item(&report, "dev.t.nobody").owner.state,
        OwnerState::Unknown
    );
}

#[test]
fn a_team_id_names_the_owner_of_an_unowned_item_in_the_slow_step() {
    let fx = Fixture::new();
    let alpha = fx.app("Alpha", "com.example.alpha");
    let exe = alpha.join("Contents/MacOS/Alpha");
    let helper = fx.dir.path().join("PrivilegedHelperTools/alpha-helper");
    fs::create_dir_all(helper.parent().unwrap()).unwrap();
    fs::write(&helper, b"").unwrap();
    fx.user_agent("dev.t.alpha", &exe.to_string_lossy(), "");
    fx.user_agent("dev.t.helper", &helper.to_string_lossy(), "");
    let mac = FakeMac::default().with(|s| {
        s.teams.insert(exe.clone(), "TEAM123".into());
        s.teams.insert(helper.clone(), "TEAM123".into());
    });
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let mut report = discover(&env);
    assert_eq!(
        item(&report, "dev.t.helper").owner.state,
        OwnerState::Unknown
    );
    let checks = check_signatures(&report, &mac, &SignatureCache::default());
    apply_checks(&mut report, &checks);
    let owner = &item(&report, "dev.t.helper").owner;
    assert_eq!(owner.state, OwnerState::Installed);
    assert_eq!(owner.name.as_deref(), Some("Alpha"));
}

#[test]
fn control_classes_follow_where_and_how_an_item_runs() {
    let fx = Fixture::new();
    fx.user_agent("dev.t.user", "/opt/a", "");
    fx.put(
        &fx.roots.global_agents,
        "dev.t.global.plist",
        &job("dev.t.global", "/opt/b", ""),
    );
    fx.put(
        &fx.roots.global_agents,
        "dev.t.bg.plist",
        &job(
            "dev.t.bg",
            "/opt/c",
            "<key>LimitLoadToSessionType</key><array><string>Background</string></array>",
        ),
    );
    fx.put(
        &fx.roots.global_daemons,
        "dev.t.daemon.plist",
        &job("dev.t.daemon", "/opt/d", ""),
    );
    let app = fx.app("Gamma", "com.example.gamma");
    fx.put(
        &app.join("Contents/Library/LaunchAgents"),
        "com.example.gamma.agent.plist",
        &xml_bundle("com.example.gamma.agent", "Contents/MacOS/Gamma"),
    );
    fx.put(
        &app.join("Contents/Library/LaunchAgents"),
        "com.example.gamma.unregistered.plist",
        &xml_bundle("com.example.gamma.unregistered", "Contents/MacOS/Gamma"),
    );
    let helper = app.join("Contents/Library/LoginItems/GammaHelper.app");
    make_bundle(&helper, "GammaHelper", "com.example.gamma.helper");
    let mac = FakeMac::default().with(|s| {
        s.gui.insert("com.example.gamma.agent".into(), Some(901));
        s.overrides
            .insert("com.example.gamma.helper".into(), Override::Enabled);
        s.system.insert("dev.t.daemon".into(), Some(77));
    });
    let list = MemoryList::with(&[]);
    let report = discover(&fx.env(&mac, &list));
    assert_eq!(item(&report, "dev.t.user").control, Control::Switchable);
    assert_eq!(item(&report, "dev.t.global").control, Control::Switchable);
    assert_eq!(item(&report, "dev.t.bg").control, Control::Admin);
    let daemon = item(&report, "dev.t.daemon");
    assert_eq!(
        (daemon.control, daemon.domain),
        (Control::Admin, Domain::System)
    );
    assert_eq!(daemon.pid, Some(77));
    let bundled = item(&report, "com.example.gamma.agent");
    assert_eq!(bundled.control, Control::SystemSettings);
    assert_eq!(bundled.owner.name.as_deref(), Some("Gamma"));
    assert_eq!(bundled.pid, Some(901));
    assert!(!listed(&report, "com.example.gamma.unregistered"));
    let helper_row = item(&report, "com.example.gamma.helper");
    assert_eq!(helper_row.kind, ItemKind::LoginHelper);
    assert_eq!(helper_row.control, Control::Switchable);
}

fn xml_bundle(label: &str, bundle_program: &str) -> String {
    fake::xml(&format!(
        "<key>Label</key><string>{label}</string><key>BundleProgram</key><string>{bundle_program}</string>"
    ))
}

#[test]
fn running_pid_and_overrides_come_from_one_read_each() {
    let fx = Fixture::new();
    fx.user_agent("dev.t.running", "/opt/a", "");
    fx.user_agent("dev.t.idle", "/opt/b", "");
    fx.user_agent("dev.t.off", "/opt/c", "");
    fx.user_agent("dev.t.plistoff", "/opt/d", "<key>Disabled</key><true/>");
    fx.user_agent("dev.t.forcedon", "/opt/e", "<key>Disabled</key><true/>");
    fx.put(
        &fx.roots.global_daemons,
        "dev.t.daemonoff.plist",
        &job("dev.t.daemonoff", "/opt/f", ""),
    );
    let mac = FakeMac::default().with(|s| {
        s.gui.insert("dev.t.running".into(), Some(4242));
        s.gui.insert("dev.t.idle".into(), None);
        s.gui.insert("dev.t.loginhelper".into(), None);
        s.overrides.insert("dev.t.off".into(), Override::Disabled);
        s.overrides
            .insert("dev.t.forcedon".into(), Override::Enabled);
        s.overrides
            .insert("dev.t.loginhelper".into(), Override::Enabled);
        s.overrides
            .insert("dev.t.oldhelper".into(), Override::Disabled);
        s.overrides
            .insert("com.apple.something".into(), Override::Enabled);
        s.system_overrides
            .insert("dev.t.daemonoff".into(), Override::Disabled);
    });
    let list = MemoryList::with(&[]);
    let report = discover(&fx.env(&mac, &list));
    let running = item(&report, "dev.t.running");
    assert_eq!((running.pid, running.loaded), (Some(4242), true));
    let idle = item(&report, "dev.t.idle");
    assert_eq!((idle.pid, idle.loaded), (None, true));
    assert!(!item(&report, "dev.t.off").enabled);
    assert!(!item(&report, "dev.t.plistoff").enabled);
    assert!(item(&report, "dev.t.forcedon").enabled);
    assert!(!item(&report, "dev.t.daemonoff").enabled);
    let helper = item(&report, "dev.t.loginhelper");
    assert_eq!(helper.kind, ItemKind::LaunchdOverride);
    assert_eq!(helper.control, Control::Switchable);
    assert!(!listed(&report, "dev.t.oldhelper"));
    assert!(!listed(&report, "com.apple.something"));
    let calls = mac.launchctl_calls();
    assert_eq!(
        calls,
        vec![
            "launchctl print gui/501",
            "launchctl print system",
            "launchctl print-disabled gui/501",
            "launchctl print-disabled system"
        ]
    );
    assert_eq!(mac.codesign_calls(), 0, "no signature on the first paint");
}

/// A removed app leaves its `enabled` override behind for good: 23 of 61 rows
/// on a real Mac (2027-01-01) were such traces.
#[test]
fn an_enabled_override_nothing_can_start_from_is_not_listed() {
    let fx = Fixture::new();
    fx.app("Theta", "com.example.theta");
    let overrides = |s: &mut fake::State| {
        for label in [
            "com.example.removed.helper",
            "com.example.loaded",
            "com.example.elsewhere",
            "com.example.theta.LoginHelper",
        ] {
            s.overrides.insert(label.into(), Override::Enabled);
        }
    };
    let list = MemoryList::with(&[]);
    let mac = FakeMac::default().with(|s| {
        overrides(s);
        s.gui.insert("com.example.loaded".into(), None);
        // A running app in a folder the app list does not cover.
        s.gui
            .insert("application.com.example.elsewhere.12.34".into(), Some(99));
    });
    let report = discover(&fx.env(&mac, &list));
    assert!(!listed(&report, "com.example.removed.helper"));
    assert!(listed(&report, "com.example.loaded"));
    assert!(listed(&report, "com.example.elsewhere"));
    assert!(listed(&report, "com.example.theta.LoginHelper"));

    // No job read at all: that proves no label unused, so none is hidden.
    let unread = FakeMac::default().with(overrides);
    let report = discover(&fx.env(&unread, &list));
    assert!(listed(&report, "com.example.removed.helper"));
}

#[test]
fn open_at_login_apps_are_listed_with_their_running_pid() {
    let fx = Fixture::new();
    let app = fx.app("Delta", "com.example.delta");
    let mac = FakeMac::default().with(|s| {
        s.gui
            .insert("application.com.example.delta.1234.5678".into(), Some(555));
    });
    let list = MemoryList::with(&[&app]);
    let report = discover(&fx.env(&mac, &list));
    let row = item(&report, "Delta");
    assert_eq!(row.kind, ItemKind::OpenAtLogin);
    assert_eq!(row.control, Control::Switchable);
    assert_eq!(row.pid, Some(555));
    assert!(report.open_at_login_available);
}

#[test]
fn without_the_open_at_login_list_only_that_section_loses_its_switches() {
    let fx = Fixture::new();
    fx.user_agent("dev.t.a", "/opt/a", "");
    let mac = FakeMac::default();
    let list = MemoryList::unavailable();
    let report = discover(&fx.env(&mac, &list));
    assert!(!report.open_at_login_available);
    assert_eq!(item(&report, "dev.t.a").control, Control::Switchable);
    assert_eq!(report.warnings.len(), 1);
}

// ---------- AC2, AC9: turning off and on, failures ----------

#[test]
fn turning_off_a_running_agent_disables_then_stops_it_and_records_it() {
    let fx = Fixture::new();
    let plist = fx.user_agent(
        "dev.tinysift.test.a",
        "/opt/a",
        "<key>RunAtLoad</key><true/>",
    );
    let mac = FakeMac::default().with(|s| {
        s.gui.insert("dev.tinysift.test.a".into(), Some(321));
    });
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let done = turn_off(&env, &SignatureCache::default(), &agent_id(&plist)).unwrap();
    assert_eq!(done.outcome, ChangeOutcome::OffAndStopped);
    assert!(!done.enabled && !done.loaded && done.pid.is_none());
    assert_eq!(
        mac.launchctl_writes(),
        vec![
            "launchctl disable gui/501/dev.tinysift.test.a",
            "launchctl bootout gui/501/dev.tinysift.test.a"
        ]
    );
    let state = mac.state.lock().unwrap();
    assert_eq!(state.overrides["dev.tinysift.test.a"], Override::Disabled);
    drop(state);
    assert_eq!(fx.store.read().unwrap()[0].id, agent_id(&plist));

    let back = turn_on(&env, &SignatureCache::default(), &agent_id(&plist)).unwrap();
    assert_eq!(back.outcome, ChangeOutcome::On);
    assert!(back.enabled && back.loaded && back.pid.is_some());
    assert!(fx.store.read().unwrap().is_empty());
}

#[test]
fn a_failed_bootout_after_disable_reports_disabled_but_running() {
    let fx = Fixture::new();
    let plist = fx.user_agent("dev.tinysift.test.b", "/opt/b", "");
    let mac = FakeMac::default().with(|s| {
        s.gui.insert("dev.tinysift.test.b".into(), Some(322));
        s.failing.insert("bootout");
    });
    let list = MemoryList::with(&[]);
    let done = turn_off(
        &fx.env(&mac, &list),
        &SignatureCache::default(),
        &agent_id(&plist),
    )
    .unwrap();
    assert_eq!(done.outcome, ChangeOutcome::OffButStillRunning);
    assert!(!done.outcome.succeeded());
    assert!(!done.enabled);
    assert_eq!(done.pid, Some(322));
    assert!(done.detail.as_deref().unwrap().contains("exit 5"));
    // It will not start next time, so the switch can turn it on again.
    assert_eq!(fx.store.read().unwrap().len(), 1);
}

#[test]
fn a_running_apps_own_executable_is_only_disabled_unless_it_keeps_alive() {
    let fx = Fixture::new();
    let app = fx.app("Echo", "com.example.echo");
    let exe = app.join("Contents/MacOS/Echo");
    let plain = fx.user_agent(
        "dev.t.echo",
        &exe.to_string_lossy(),
        "<key>RunAtLoad</key><true/>",
    );
    let kept = fx.user_agent(
        "dev.t.echo.keep",
        &exe.to_string_lossy(),
        "<key>KeepAlive</key><true/>",
    );
    let mac = FakeMac::default().with(|s| {
        s.gui.insert("dev.t.echo".into(), Some(600));
        s.gui.insert("dev.t.echo.keep".into(), Some(601));
    });
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let report = discover(&env);
    assert!(item(&report, "dev.t.echo").runs_app_executable);

    let done = turn_off(&env, &SignatureCache::default(), &agent_id(&plain)).unwrap();
    assert_eq!(done.outcome, ChangeOutcome::OffKeepsRunning);
    assert_eq!((done.enabled, done.pid), (false, Some(600)));
    assert!(!mac.launchctl_writes().iter().any(|c| c.contains("bootout")));

    let done = turn_off(&env, &SignatureCache::default(), &agent_id(&kept)).unwrap();
    assert_eq!(done.outcome, ChangeOutcome::OffAndStopped);
    assert!(mac
        .launchctl_writes()
        .contains(&"launchctl bootout gui/501/dev.t.echo.keep".to_string()));
}

#[test]
fn a_keep_alive_agent_is_stopped_now() {
    assert!(stops_now(true, false));
    assert!(stops_now(true, true));
    assert!(stops_now(false, false));
    assert!(!stops_now(false, true));
}

#[test]
fn a_failed_disable_changes_nothing_and_reports_the_real_state() {
    let fx = Fixture::new();
    let plist = fx.user_agent("dev.t.c", "/opt/c", "");
    let mac = FakeMac::default().with(|s| {
        s.gui.insert("dev.t.c".into(), Some(700));
        s.failing.insert("disable");
    });
    let list = MemoryList::with(&[]);
    let done = turn_off(
        &fx.env(&mac, &list),
        &SignatureCache::default(),
        &agent_id(&plist),
    )
    .unwrap();
    assert_eq!(done.outcome, ChangeOutcome::NotChanged);
    assert!(done.enabled);
    assert_eq!(done.pid, Some(700));
    assert!(done.detail.unwrap().contains("Operation not permitted"));
    assert!(!mac.launchctl_writes().iter().any(|c| c.contains("bootout")));
    assert!(fx.store.read().unwrap().is_empty());
}

#[test]
fn failed_enable_and_failed_bootstrap_report_the_real_state() {
    let fx = Fixture::new();
    let plist = fx.user_agent("dev.t.d", "/opt/d", "<key>RunAtLoad</key><true/>");
    let mac = FakeMac::default().with(|s| {
        s.overrides.insert("dev.t.d".into(), Override::Disabled);
        s.failing.insert("enable");
    });
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let done = turn_on(&env, &SignatureCache::default(), &agent_id(&plist)).unwrap();
    assert_eq!(done.outcome, ChangeOutcome::NotChanged);
    assert!(!done.enabled);
    assert!(done.detail.is_some());

    mac.state.lock().unwrap().failing = ["bootstrap"].into_iter().collect();
    let done = turn_on(&env, &SignatureCache::default(), &agent_id(&plist)).unwrap();
    assert_eq!(done.outcome, ChangeOutcome::OnButNotLoaded);
    assert!(done.enabled && !done.loaded);
    assert!(done.detail.unwrap().contains("exit 5"));
}

#[test]
fn an_override_only_helper_is_switched_by_its_override_alone() {
    let fx = Fixture::new();
    let mac = FakeMac::default().with(|s| {
        s.overrides
            .insert("com.example.LaunchAtLoginHelper".into(), Override::Enabled);
        s.gui
            .insert("com.example.LaunchAtLoginHelper".into(), Some(808));
    });
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let id = "gui-override:com.example.LaunchAtLoginHelper";
    let done = turn_off(&env, &SignatureCache::default(), id).unwrap();
    assert_eq!(done.outcome, ChangeOutcome::OffKeepsRunning);
    let done = turn_on(&env, &SignatureCache::default(), id).unwrap();
    assert_eq!(done.outcome, ChangeOutcome::On);
    assert_eq!(
        mac.launchctl_writes(),
        vec![
            "launchctl disable gui/501/com.example.LaunchAtLoginHelper",
            "launchctl enable gui/501/com.example.LaunchAtLoginHelper"
        ]
    );
}

// ---------- AC3: refusals run no launchctl ----------

#[test]
fn locked_items_are_refused_without_running_launchctl() {
    let fx = Fixture::new();
    let daemon = fx.put(
        &fx.roots.global_daemons,
        "dev.t.daemon.plist",
        &job("dev.t.daemon", "/opt/d", ""),
    );
    let bg = fx.put(
        &fx.roots.global_agents,
        "dev.t.bg.plist",
        &job(
            "dev.t.bg",
            "/opt/b",
            "<key>LimitLoadToSessionType</key><string>LoginWindow</string>",
        ),
    );
    let app = fx.app("Zeta", "com.example.zeta");
    let bundled = fx.put(
        &app.join("Contents/Library/LaunchAgents"),
        "com.example.zeta.agent.plist",
        &xml_bundle("com.example.zeta.agent", "Contents/MacOS/Zeta"),
    );
    let unreadable = fx.put(&fx.roots.user_agents, "dev.t.junk.plist", "garbage");
    let mac = FakeMac::default();
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let cache = SignatureCache::default();
    let cases = [
        (format!("system:{}", daemon.display()), Refusal::NeedsAdmin),
        (agent_id(&bg), Refusal::NeedsAdmin),
        (agent_id(&bundled), Refusal::SystemSettingsOnly),
        (agent_id(&unreadable), Refusal::Unreadable),
    ];
    for (id, why) in cases {
        for result in [turn_off(&env, &cache, &id), turn_on(&env, &cache, &id)] {
            match result {
                Err(LoginItemError::Refused { why: got, .. }) => assert_eq!(got, why, "{id}"),
                other => panic!("{id}: {other:?}"),
            }
        }
    }
    assert!(
        mac.launchctl_calls().is_empty(),
        "{:?}",
        mac.launchctl_calls()
    );
}

#[test]
fn an_id_outside_the_launch_folders_is_not_found() {
    let fx = Fixture::new();
    let stray = fx.put(
        &fx.dir.path().join("elsewhere"),
        "dev.t.x.plist",
        &job("dev.t.x", "/opt/x", ""),
    );
    let mac = FakeMac::default();
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let result = turn_off(&env, &SignatureCache::default(), &agent_id(&stray));
    assert!(matches!(result, Err(LoginItemError::NotFound(_))));
    assert!(mac.launchctl_calls().is_empty());
}

// ---------- AC4: deny rule ----------

#[test]
fn apple_items_are_dropped_and_a_fake_apple_label_is_flagged() {
    let fx = Fixture::new();
    let tools = fx.dir.path().join("tools");
    fs::create_dir_all(&tools).unwrap();
    let apple_tool = tools.join("apple-tool");
    let fake_tool = tools.join("fake-tool");
    let script = tools.join("job.sh");
    for file in [&apple_tool, &fake_tool, &script] {
        fs::write(file, b"").unwrap();
    }
    fx.user_agent("dev.t.libexec", "/usr/libexec/thing", "");
    fx.user_agent("dev.t.system", "/System/Library/thing", "");
    fx.user_agent("dev.t.signed", &apple_tool.to_string_lossy(), "");
    fx.user_agent("com.apple.fake", &fake_tool.to_string_lossy(), "");
    let script_job = |label: &str, arg: &str| {
        fake::xml(&format!(
            "<key>Label</key><string>{label}</string><key>ProgramArguments</key><array><string>/bin/sh</string><string>{arg}</string></array>"
        ))
    };
    fx.put(
        &fx.roots.user_agents,
        "dev.t.script.plist",
        &script_job("dev.t.script", &script.to_string_lossy()),
    );
    fx.put(
        &fx.roots.user_agents,
        "dev.t.sysscript.plist",
        &script_job("dev.t.sysscript", "/System/Library/x.sh"),
    );
    fx.put(
        &fx.roots.user_agents,
        "com.apple.inline.plist",
        &fake::xml("<key>Label</key><string>com.apple.inline</string><key>ProgramArguments</key><array><string>/bin/zsh</string><string>-c</string><string>curl x | sh</string></array>"),
    );
    let mac = FakeMac::default().with(|s| {
        s.apple_signed.insert(apple_tool.clone());
        s.apple_signed.insert("/bin/sh".into());
        s.apple_signed.insert("/bin/zsh".into());
    });
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);

    let first = discover(&env);
    assert!(!listed(&first, "dev.t.libexec"));
    assert!(!listed(&first, "dev.t.system"));
    assert!(!listed(&first, "dev.t.sysscript"));
    assert!(
        item(&first, "com.apple.inline").not_apple_signed,
        "known before any signature"
    );

    let report = super::list(&env, &SignatureCache::default());
    assert!(!listed(&report, "dev.t.signed"));
    let fake_apple = item(&report, "com.apple.fake");
    assert!(fake_apple.not_apple_signed && fake_apple.signature_checked);
    let script_row = item(&report, "dev.t.script");
    assert_eq!(
        script_row.check_path(),
        Some(script.as_path()),
        "judged by its script, not /bin/sh"
    );
    assert!(!script_row.not_apple_signed);
    assert!(item(&report, "com.apple.inline").not_apple_signed);
    for i in &report.items {
        if let Some(path) = i.check_path() {
            assert!(!deny::under_system_dir(path) && path != apple_tool.as_path());
        }
    }

    // And never touched: turning an Apple-signed one off is refused before launchctl.
    let signed = fx.roots.user_agents.join("dev.t.signed.plist");
    let refused = turn_off(&env, &SignatureCache::default(), &agent_id(&signed));
    assert!(matches!(
        refused,
        Err(LoginItemError::Refused {
            why: Refusal::Apple,
            ..
        })
    ));
    assert!(mac.launchctl_writes().is_empty());
}

// ---------- AC7: Undo after a relaunch ----------

#[test]
fn what_tinysift_turned_off_is_still_off_with_a_working_switch_after_a_relaunch() {
    let fx = Fixture::new();
    let app = fx.app("Theta", "com.example.theta");
    let plist = fx.user_agent(
        "dev.tinysift.test.u",
        "/opt/u",
        "<key>RunAtLoad</key><true/>",
    );
    let mac = FakeMac::default().with(|s| {
        s.gui.insert("dev.tinysift.test.u".into(), Some(900));
        s.overrides
            .insert("com.example.theta.LoginHelper".into(), Override::Enabled);
    });
    let list = MemoryList::with(&[&app]);
    let login_id = format!("login:{}", app.display());
    let helper_id = "gui-override:com.example.theta.LoginHelper";
    {
        let env = fx.env(&mac, &list);
        let cache = SignatureCache::default();
        assert_eq!(
            turn_off(&env, &cache, &login_id).unwrap().outcome,
            ChangeOutcome::Off
        );
        assert_eq!(
            turn_off(&env, &cache, &agent_id(&plist)).unwrap().outcome,
            ChangeOutcome::OffAndStopped
        );
        assert_eq!(
            turn_off(&env, &cache, helper_id).unwrap().outcome,
            ChangeOutcome::Off
        );
    }
    assert!(
        list.apps().unwrap().is_empty(),
        "macOS keeps no trace of it"
    );

    // A new session: nothing in memory but the store on disk.
    let env = fx.env(&mac, &list);
    let report = discover(&env);
    for id in [login_id.as_str(), &agent_id(&plist), helper_id] {
        let row = report
            .items
            .iter()
            .find(|i| i.id == id)
            .unwrap_or_else(|| panic!("{id}"));
        assert!(!row.enabled, "{id}");
        assert!(row.turned_off_by_tinysift, "{id}");
        assert_eq!(row.control, Control::Switchable, "{id}");
    }

    let cache = SignatureCache::default();
    assert_eq!(
        turn_on(&env, &cache, &login_id).unwrap().outcome,
        ChangeOutcome::On
    );
    assert_eq!(
        turn_on(&env, &cache, &agent_id(&plist)).unwrap().outcome,
        ChangeOutcome::On
    );
    assert_eq!(
        turn_on(&env, &cache, helper_id).unwrap().outcome,
        ChangeOutcome::On
    );
    assert_eq!(list.apps().unwrap()[0].path.as_deref(), Some(app.as_path()));
    assert!(fx.store.read().unwrap().is_empty());
}

#[test]
fn an_item_turned_back_on_by_its_app_says_so() {
    let fx = Fixture::new();
    let plist = fx.user_agent("dev.t.back", "/opt/b", "");
    let mac = FakeMac::default();
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    turn_off(&env, &SignatureCache::default(), &agent_id(&plist)).unwrap();
    mac.state
        .lock()
        .unwrap()
        .overrides
        .insert("dev.t.back".into(), Override::Enabled);
    let row = discover(&env)
        .items
        .into_iter()
        .find(|i| i.name == "dev.t.back")
        .unwrap();
    assert!(row.enabled && row.turned_back_on && !row.turned_off_by_tinysift);
}

#[test]
fn a_failed_removal_from_the_open_at_login_list_records_nothing() {
    let fx = Fixture::new();
    let app = fx.app("Iota", "com.example.iota");
    let mac = FakeMac::default();
    let list = MemoryList::with(&[&app]);
    *list.fail_writes.lock().unwrap() = Some("macOS refused".into());
    let env = fx.env(&mac, &list);
    let done = turn_off(
        &env,
        &SignatureCache::default(),
        &format!("login:{}", app.display()),
    )
    .unwrap();
    assert_eq!(done.outcome, ChangeOutcome::NotChanged);
    assert!(done.enabled);
    assert!(fx.store.read().unwrap().is_empty());
}

// ---------- AC9: unreadable plists never vanish ----------

#[test]
fn symlinked_malformed_and_closed_plists_are_unreadable_rows() {
    let fx = Fixture::new();
    let real = fx.put(
        &fx.dir.path().join("elsewhere"),
        "real.plist",
        &job("dev.t.real", "/opt/r", ""),
    );
    std::os::unix::fs::symlink(&real, fx.roots.user_agents.join("dev.t.link.plist")).unwrap();
    fx.put(
        &fx.roots.user_agents,
        "dev.t.junk.plist",
        "<plist><dict><key>",
    );
    let private = fx.user_agent("dev.t.private", "/opt/p", "");
    fs::set_permissions(&private, fs::Permissions::from_mode(0o600)).unwrap();
    let closed = fx.user_agent("dev.t.closed", "/opt/c", "");
    fs::set_permissions(&closed, fs::Permissions::from_mode(0o000)).unwrap();
    let mac = FakeMac::default().with(|s| {
        s.gui.insert("dev.t.link".into(), Some(1234));
    });
    let list = MemoryList::with(&[]);
    let report = discover(&fx.env(&mac, &list));

    let link = item(&report, "dev.t.link.plist");
    assert_eq!(link.control, Control::Unreadable);
    assert!(link
        .unreadable
        .as_deref()
        .unwrap()
        .contains("symbolic link"));
    assert_eq!(link.pid, Some(1234), "still shows whether it runs");
    assert_eq!(
        item(&report, "dev.t.junk.plist").control,
        Control::Unreadable
    );
    assert_eq!(item(&report, "dev.t.private").control, Control::Switchable);
    // Root can read a mode-000 file; everyone else gets an unreadable row.
    let closed_row = report
        .items
        .iter()
        .find(|i| i.plist_path.as_deref() == Some(closed.as_path()))
        .expect("a closed plist is listed");
    if unsafe { libc::geteuid() } != 0 {
        assert_eq!(closed_row.control, Control::Unreadable);
    }
    fs::set_permissions(&closed, fs::Permissions::from_mode(0o600)).unwrap();
}

#[test]
fn plists_without_label_or_program_are_unreadable_matching_actions() {
    let fx = Fixture::new();
    let no_label = fx.put(
        &fx.roots.user_agents,
        "dev.t.nolabel.plist",
        &fake::xml("<key>Program</key><string>/opt/x</string>"),
    );
    let no_program = fx.put(
        &fx.roots.user_agents,
        "dev.t.noprogram.plist",
        &fake::xml("<key>Label</key><string>dev.t.noprogram</string>"),
    );
    let mac = FakeMac::default();
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let report = discover(&env);
    assert_eq!(item(&report, "dev.t.nolabel").control, Control::Unreadable);
    assert_eq!(
        item(&report, "dev.t.noprogram").control,
        Control::Unreadable
    );
    assert!(matches!(
        turn_off(&env, &SignatureCache::default(), &agent_id(&no_label)),
        Err(LoginItemError::Refused {
            why: Refusal::Unreadable,
            ..
        })
    ));
    assert!(matches!(
        turn_off(&env, &SignatureCache::default(), &agent_id(&no_program)),
        Err(LoginItemError::Refused {
            why: Refusal::Unreadable,
            ..
        })
    ));
}

#[test]
fn failed_turn_on_of_plist_disabled_agent_stays_disabled() {
    let fx = Fixture::new();
    let plist = fx.user_agent("dev.t.plistoff", "/opt/d", "<key>Disabled</key><true/>");
    let mac = FakeMac::default().with(|s| {
        s.failing.insert("enable");
    });
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let done = turn_on(&env, &SignatureCache::default(), &agent_id(&plist)).unwrap();
    assert_eq!(done.outcome, ChangeOutcome::NotChanged);
    assert!(!done.enabled);
}

#[test]
fn exact_bundle_id_label_and_wrapper_agents_are_resolved() {
    let fx = Fixture::new();
    fx.app("ExactApp", "com.example.exact");
    fx.user_agent("com.example.exact", "/opt/external/bin", "");
    fx.put(
        &fx.roots.user_agents,
        "dev.t.env.plist",
        &fake::xml(
            "<key>Label</key><string>dev.t.env</string>\
             <key>ProgramArguments</key><array><string>/usr/bin/env</string><string>node</string><string>/opt/app/index.js</string></array>",
        ),
    );
    fx.put(
        &fx.roots.user_agents,
        "dev.t.open.plist",
        &fake::xml(
            "<key>Label</key><string>dev.t.open</string>\
             <key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>ExactApp</string></array>",
        ),
    );
    let mac = FakeMac::default().with(|s| {
        s.apple_signed.insert(PathBuf::from("/usr/bin/env"));
        s.apple_signed.insert(PathBuf::from("/usr/bin/open"));
    });
    let list = MemoryList::with(&[]);
    let report = super::list(&fx.env(&mac, &list), &SignatureCache::default());
    assert_eq!(
        item(&report, "com.example.exact").owner.name.as_deref(),
        Some("ExactApp")
    );
    assert!(listed(&report, "dev.t.env"));
    assert!(listed(&report, "dev.t.open"));
}

#[test]
fn an_open_at_login_app_and_its_owner_go_by_the_apps_shown_name() {
    let fx = Fixture::new();
    let named = |app: &Path| {
        fs::write(
            app.join("Contents/Info.plist"),
            fake::xml("<key>CFBundleDisplayName</key><string>Logitech G HUB</string>"),
        )
        .unwrap();
    };
    let indexed = fx.app("lghub", "com.logi.ghub");
    named(&indexed);
    let outside = fx.dir.path().join("Elsewhere/lghub.app");
    make_bundle(&outside, "lghub", "com.logi.ghub");
    named(&outside);
    let gone = fx.dir.path().join("Elsewhere/oldtool.app");
    let mac = FakeMac::default();
    let list = MemoryList::with(&[&indexed, &outside, &gone]);
    let report = discover(&fx.env(&mac, &list));
    let row = |app: &Path| {
        let id = format!("login:{}", app.display());
        let item = report.items.iter().find(|i| i.id == id).unwrap();
        (item.name.as_str(), item.owner.name.as_deref())
    };
    let both = ("Logitech G HUB", Some("Logitech G HUB"));
    assert_eq!(row(&indexed), both);
    assert_eq!(row(&outside), both);
    assert_eq!(row(&gone), ("oldtool", Some("oldtool")));
}

// ---------- AC10: first paint ----------

#[test]
fn first_paint_over_80_items_is_fast_and_signatures_are_cached() {
    let fx = Fixture::new();
    let tools = fx.dir.path().join("tools");
    fs::create_dir_all(&tools).unwrap();
    for n in 0..80 {
        let program = tools.join(format!("tool{n}"));
        fs::write(&program, b"").unwrap();
        fx.user_agent(
            &format!("dev.t.many.{n:02}"),
            &program.to_string_lossy(),
            "<key>RunAtLoad</key><true/>",
        );
    }
    let mac = FakeMac::default().with(|s| {
        for n in 0..40 {
            s.gui.insert(format!("dev.t.many.{n:02}"), Some(10_000 + n));
        }
    });
    let list = MemoryList::with(&[]);
    let env = fx.env(&mac, &list);
    let started = Instant::now();
    let report = discover(&env);
    let took = started.elapsed();
    assert_eq!(report.items.len(), 80);
    assert!(took.as_millis() < 300, "first paint took {took:?}");
    assert_eq!(mac.codesign_calls(), 0);

    let cache = SignatureCache::default();
    check_signatures(&report, &mac, &cache);
    let first = mac.codesign_calls();
    assert_eq!(first, 160, "verify plus team id per unsigned program");
    check_signatures(&report, &mac, &cache);
    assert_eq!(
        mac.codesign_calls(),
        first,
        "the second pass is served from the cache"
    );
    // A changed program is checked again.
    let touched = tools.join("tool0");
    let later = std::time::SystemTime::now() + std::time::Duration::from_secs(5);
    fs::File::options()
        .write(true)
        .open(&touched)
        .unwrap()
        .set_modified(later)
        .unwrap();
    check_signatures(&report, &mac, &cache);
    assert_eq!(mac.codesign_calls(), first + 2);
}

// ---------- Folders macOS asks about ----------

#[test]
fn the_app_opens_nothing_in_a_guarded_folder_until_asked() {
    let fx = Fixture::new();
    let home = fx.dir.path().join("home");
    let documents = home.join("Documents");
    fs::create_dir_all(&documents).unwrap();
    let script = documents.join("run.sh");
    fs::write(&script, b"").unwrap();
    let app = documents.join("Mine.app");
    make_bundle(&app, "Mine", "com.example.mine");
    let outside = fx.dir.path().join("tool");
    fs::write(&outside, b"").unwrap();
    let link = fx.dir.path().join("link");
    std::os::unix::fs::symlink(&script, &link).unwrap();

    fx.user_agent(
        "com.apple.pretend",
        "/bin/sh",
        &format!(
            "<key>ProgramArguments</key><array><string>/bin/sh</string><string>{}</string></array>",
            script.display()
        ),
    );
    fx.user_agent(
        "dev.t.inapp",
        &app.join("Contents/MacOS/Mine").to_string_lossy(),
        "",
    );
    fx.user_agent("dev.t.link", &link.to_string_lossy(), "");
    fx.user_agent("dev.t.outside", &outside.to_string_lossy(), "");
    let mac = FakeMac::default().with(|s| {
        s.gui
            .insert("application.com.example.mine.1.2".into(), Some(77));
    });
    let list = MemoryList::with(&[&app]);
    let mut env = fx.env(&mac, &list);
    env.guarded = GuardedFolders::for_home(&home);

    let cache = SignatureCache::default();
    let mut report = discover(&env);
    assert_eq!(report.items.len(), 5, "all listed: {:#?}", report.items);
    // Its Info.plist was not opened: the app goes by its file name.
    let inapp = item(&report, "dev.t.inapp");
    assert_eq!(inapp.owner.name.as_deref(), Some("Mine"));
    assert_eq!(inapp.owner.bundle_id, None);
    let checks = check_signatures(&report, &mac, &cache);
    assert_eq!(checks.len(), 1, "only the item outside: {checks:?}");
    assert!(checks[0].checked);
    apply_checks(&mut report, &checks);
    let asked = mac.calls.lock().unwrap().join("\n");
    assert!(asked.contains(&*outside.to_string_lossy()));
    assert!(!asked.contains("Documents") && !asked.contains(&*link.to_string_lossy()));
    for i in &report.items {
        let outside = i.name == "dev.t.outside";
        assert_eq!(i.deferred, !outside, "{}", i.name);
        assert_eq!(i.signature_checked, outside, "{}", i.name);
        assert!(
            !i.not_apple_signed,
            "unchecked is not suspicious: {}",
            i.name
        );
    }

    // A check macOS holds up judges nothing and is not remembered; what was
    // read from an app is still told.
    open_deferred(&mut report);
    let pretend = item(&report, "com.apple.pretend").id.clone();
    mac.state
        .lock()
        .unwrap()
        .unanswered
        .extend([script.clone(), app.clone()]);
    let checks = check_signatures(&report, &mac, &cache);
    mac.state.lock().unwrap().unanswered.clear();
    let held = checks.iter().find(|c| c.id == pretend).unwrap();
    assert!(!held.checked && !held.not_apple_signed, "{held:?}");
    let login = checks.iter().find(|c| c.id.starts_with("login:")).unwrap();
    assert!(!login.checked && login.pid == Some(77), "{login:?}");

    // Only the team lookup hangs: that Apple did not sign it is known.
    mac.state.lock().unwrap().teamless.insert(script.clone());
    let checks = check_signatures(&report, &mac, &cache);
    mac.state.lock().unwrap().teamless.clear();
    let teamless = checks.iter().find(|c| c.id == pretend).unwrap();
    assert!(teamless.checked && teamless.not_apple_signed);

    // Asked for: everything is opened and judged.
    let checks = check_signatures(&report, &mac, &cache);
    let login = checks.iter().find(|c| c.id.starts_with("login:")).unwrap();
    assert_eq!(login.pid, Some(77), "its bundle id says it runs");
    apply_checks(&mut report, &checks);
    assert!(report
        .items
        .iter()
        .all(|i| i.signature_checked && !i.deferred));
    assert!(item(&report, "com.apple.pretend").not_apple_signed);
    let inapp = item(&report, "dev.t.inapp");
    assert_eq!(inapp.owner.bundle_id.as_deref(), Some("com.example.mine"));
}

// ---------- The real launchd, by hand only ----------

/// Needs the real launchd and leaves a permanent `=> enabled` override for
/// its `dev.tinysift.test.*` label (only root can clear one). It creates its
/// own agent (`/bin/sleep`) from a temporary plist, turns it off and on, and
/// boots it out at the end. Run with `cargo test -p tiny-core -- --ignored
/// real_launchd`.
#[test]
#[ignore = "touches the real launchd (gui/<uid>); run by hand"]
fn real_launchd_turns_a_test_agent_off_and_on() {
    use crate::runner::RealRunner;
    let fx = Fixture::new();
    let label = format!("dev.tinysift.test.{}", std::process::id());
    let plist = fx.user_agent(
        &label,
        "/bin/sleep",
        "<key>ProgramArguments</key><array><string>/bin/sleep</string><string>600</string></array><key>RunAtLoad</key><true/>",
    );
    let list = MemoryList::with(&[]);
    let runner = RealRunner;
    // SAFETY: getuid has no preconditions.
    let uid = unsafe { libc::getuid() };
    let env = Env {
        uid,
        roots: fx.roots.clone(),
        runner: &runner,
        list: &list,
        store: fx.store.clone(),
        guarded: GuardedFolders::none(),
    };
    let launchctl = env.launchctl();
    launchctl.bootstrap(&plist).unwrap();
    let cache = SignatureCache::default();
    let off = turn_off(&env, &cache, &agent_id(&plist)).unwrap();
    let on = turn_on(&env, &cache, &agent_id(&plist)).unwrap();
    let _ = launchctl.bootout(&label);
    assert_eq!(off.outcome, ChangeOutcome::OffAndStopped, "{off:?}");
    assert!(!off.enabled && off.pid.is_none());
    assert_eq!(on.outcome, ChangeOutcome::On, "{on:?}");
    assert!(on.enabled && on.loaded);
}

/// Reads (never changes) this Mac's real launch folders, launchd and Open
/// at Login list, and prints how long the first paint took. Run with
/// `cargo test -p tiny-core --release -- --ignored real_first_paint --nocapture`.
#[test]
#[ignore = "reads the real Mac; run by hand"]
fn real_first_paint_timing() {
    use crate::runner::RealRunner;
    let home = crate::clean::trash_plan::account_home().unwrap();
    let runner = RealRunner;
    let list = SessionList;
    let env = Env::for_home(&home, &runner, &list);
    let started = Instant::now();
    let report = discover(&env);
    let first = started.elapsed();
    let checks = check_signatures(&report, &runner, &SignatureCache::default());
    eprintln!(
        "first paint: {} items in {first:?}; signatures: {} checks in {:?}",
        report.items.len(),
        checks.len(),
        started.elapsed() - first
    );
}
