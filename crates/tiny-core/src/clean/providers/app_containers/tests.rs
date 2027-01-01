use super::*;
use crate::clean::discover::select_providers_with;
use crate::clean::open_files::HeldPaths;
use crate::clean::process::test_support::MockChecker;
use crate::clean::providers::app_orphans::MDFIND_ARGS;
use crate::clean::scan_context::ScanFindings;
use crate::runner::test_support::MockRunner;
use std::fs;
use std::os::unix::fs::symlink;

const WORD: &str = "com.microsoft.Word";
const SANDBOX: &str = "Library/Containers";
const GROUPS: &str = "Library/Group Containers";

fn installed(apps: &[(&str, &str)]) -> (InstalledApps, Arc<MockRunner>) {
    let lines: String = apps
        .iter()
        .map(|(path, id)| format!("{path}   kMDItemCFBundleIdentifier = {id}\n"))
        .collect();
    let runner = Arc::new(MockRunner::new().with_exit("mdfind", &MDFIND_ARGS, 0, &lines));
    let installed = InstalledApps::new(runner.clone());
    set_running(&installed, Ok(Vec::new()));
    (installed, runner)
}

/// The running apps for the whole test, instead of this Mac's.
fn set_running(installed: &InstalledApps, ids: RunningApps) {
    let later = Instant::now() + Duration::from_secs(600);
    *installed.running.lock().unwrap() = Some((later, ids));
}

fn place(place: Place, apps: &[(&str, &str)], open: HeldPaths) -> Containers {
    Containers {
        place,
        installed: installed(apps).0,
        open_files: Arc::new(open),
    }
}

fn write(home: &Path, rel: &str) -> PathBuf {
    let path = home.join(rel);
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(&path, vec![1u8; 4096]).unwrap();
    path
}

/// A file in the caches of the sandboxed app `id`.
fn cache(home: &Path, id: &str, rel: &str) -> PathBuf {
    write(home, &format!("{SANDBOX}/{id}/Data/Library/Caches/{rel}"))
}

fn discover(containers: &Containers, home: &Path) -> (Vec<String>, ScanFindings) {
    let idle = MockChecker::none();
    let ctx = ScanContext::new(None, &idle);
    let items = containers.discover_in(&ctx, home, "id", "label");
    let root = home.join(containers.place.root());
    let paths = items
        .iter()
        .map(|i| i.path.strip_prefix(&root).unwrap().display().to_string())
        .collect();
    (paths, ctx.take_findings())
}

#[test]
fn an_installed_apps_cache_entries_are_offered_and_nothing_beside_them() {
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let db = cache(h, WORD, "Cache.db");
    cache(h, WORD, "fsCachedData/a");
    // Nothing in the caches of the app that macOS or a tool needs.
    cache(h, WORD, "com.apple.e5rt.e5bundlecache/m");
    cache(h, WORD, "CloudKit/pending");
    cache(h, WORD, "ms-playwright/chromium/bin");
    let kept = [
        "Data/Documents/report.docx",
        "Data/tmp/draft",
        "Data/Library/Preferences/p.plist",
        "Data/Library/Cookies/c",
        "Data/Library/Application Support/state",
        "Data/Library/HTTPStorages/s",
    ]
    .map(|rel| write(h, &format!("{SANDBOX}/{WORD}/{rel}")));
    let caches = place(
        Place::Sandbox,
        &[("/Applications/Microsoft Word.app", WORD)],
        HeldPaths::default(),
    );
    let idle = MockChecker::none();
    let items = caches.discover_in(&ScanContext::new(None, &idle), h, "id", "label");
    let names: Vec<_> = items.iter().map(|i| i.path.file_name().unwrap()).collect();
    assert_eq!(names, ["Cache.db", "fsCachedData"]);
    assert!(items.iter().all(|i| i.risk == RiskLevel::Review
        && i.evidence[0]
            == Evidence::OwningApp {
                name: "Microsoft Word".into()
            }));
    assert_eq!(caches.check_in(h, &db), Ok(()));
    // Never the folder itself, nor what is deeper or beside it.
    let folder = db.parent().unwrap();
    assert!(caches.check_in(h, folder).is_err());
    assert!(caches.check_in(h, &folder.join("fsCachedData/a")).is_err());
    assert!(caches.check_in(h, &folder.join("CloudKit")).is_err());
    for path in kept {
        assert!(caches.check_in(h, &path).is_err(), "{}", path.display());
    }
}

#[test]
fn an_app_that_is_not_known_to_be_installed_is_left_to_leftovers() {
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let gone = cache(h, "com.gone.App", "a");
    // iOS apps' containers are named by a UUID, which tells no app.
    cache(h, "5B4C0E0A-0000-4000-8000-000000000000", "a");
    // Another app of the same name's start is not its owner.
    cache(h, "com.microsoft.Wordpad", "a");
    let caches = place(
        Place::Sandbox,
        &[("/Applications/Microsoft Word.app", WORD)],
        HeldPaths::default(),
    );
    assert!(discover(&caches, h).0.is_empty());
    assert!(caches.check_in(h, &gone).unwrap_err().contains("not known"));
    // Spotlight off: no app is known, so nothing is offered.
    let blind = place(Place::Sandbox, &[], HeldPaths::default());
    cache(h, WORD, "a");
    let (offered, findings) = discover(&blind, h);
    assert!(offered.is_empty());
    assert_eq!(findings.unreadable.len(), 1, "and it is not called empty");
}

/// An app Spotlight does not list, run from another disk or from macOS's
/// copy of it, still holds what its identifier owns.
#[test]
fn an_app_running_from_an_unlisted_place_holds_its_containers() {
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let group = write(
        h,
        &format!("{GROUPS}/group.com.acme.shared/Library/Caches/a"),
    );
    let own = cache(h, "com.acme.Paint", "a");
    let apps = [("/Applications/Paint.app", "com.acme.Paint")];
    let with_running = |kind, ids: RunningApps| {
        let containers = place(kind, &apps, HeldPaths::default());
        set_running(&containers.installed, ids);
        containers
    };
    let other = || Ok(vec![("com.acme.Draw".into(), "Draw".into())]);
    let groups = with_running(Place::Group, other());
    let (offered, findings) = discover(&groups, h);
    assert!(offered.is_empty());
    assert_eq!(findings.held[&group], "Draw");
    assert!(groups.check_in(h, &group).is_err());
    // A sandboxed app is held by itself alone.
    let sandbox = with_running(Place::Sandbox, other());
    assert_eq!(sandbox.check_in(h, &own), Ok(()));
    let itself = with_running(
        Place::Sandbox,
        Ok(vec![("com.acme.Paint".into(), "Paint".into())]),
    );
    assert!(itself.check_in(h, &own).is_err());
    let blind = with_running(Place::Sandbox, Err("no list".into()));
    assert_eq!(blind.check_in(h, &own), Err("no list".into()));
}

#[test]
fn an_extension_belongs_to_the_app_whose_identifier_it_extends() {
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let widget = cache(h, "com.acme.Paint.widget", "a");
    let apps = [
        ("/Applications/Paint.app", "com.acme.Paint"),
        ("/Applications/Acme.app", "com.acme"),
    ];
    let free = place(Place::Sandbox, &apps, HeldPaths::default());
    assert_eq!(
        discover(&free, h).0,
        ["com.acme.Paint.widget/Data/Library/Caches/a"]
    );
    // Any process of the bundle holds it, an extension's included.
    let runs = |path: &str, name: &str| {
        HeldPaths::default().with_executables([(PathBuf::from(path), name.to_string())])
    };
    let busy = place(
        Place::Sandbox,
        &apps,
        runs(
            "/Applications/Paint.app/Contents/PlugIns/W.appex/Contents/MacOS/W",
            "W",
        ),
    );
    let (offered, findings) = discover(&busy, h);
    assert!(offered.is_empty());
    assert_eq!(findings.held[&widget], "W");
    assert!(busy.check_in(h, &widget).is_err());
    let other = place(
        Place::Sandbox,
        &apps,
        runs("/Applications/Acme.app/Contents/MacOS/Acme", "Acme"),
    );
    assert_eq!(other.check_in(h, &widget), Ok(()));
}

#[test]
fn a_running_app_is_named_before_its_helper() {
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let entry = cache(h, WORD, "a");
    let bundle = "/Applications/Microsoft Word.app/Contents";
    let open = HeldPaths::default().with_executables([
        (
            PathBuf::from(format!("{bundle}/Helpers/H")),
            "Helper".to_string(),
        ),
        (
            PathBuf::from(format!("{bundle}/MacOS/Microsoft Word")),
            "Microsoft Word".to_string(),
        ),
    ]);
    let caches = place(
        Place::Sandbox,
        &[("/Applications/Microsoft Word.app", WORD)],
        open,
    );
    assert_eq!(discover(&caches, h).1.held[&entry], "Microsoft Word");
}

#[test]
fn a_file_open_in_the_container_holds_it_and_an_unread_process_list_refuses() {
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let entry = cache(h, WORD, "a");
    let doc = write(h, &format!("{SANDBOX}/{WORD}/Data/Documents/d"));
    let apps = [("/Applications/Microsoft Word.app", WORD)];
    let open = place(
        Place::Sandbox,
        &apps,
        HeldPaths::new([(doc, "reader".to_string())]),
    );
    let (offered, findings) = discover(&open, h);
    assert!(offered.is_empty());
    assert_eq!(findings.held[&entry], "reader");
    let blind = place(
        Place::Sandbox,
        &apps,
        HeldPaths::default().with_executables_unread("the process list could not be read"),
    );
    let (offered, findings) = discover(&blind, h);
    assert!(offered.is_empty(), "a Clean would refuse it");
    let caches = entry.parent().unwrap();
    assert!(findings.refused[caches].contains("could not be read"));
    assert!(blind
        .check_in(h, &entry)
        .unwrap_err()
        .contains("could not be read"));
}

/// Every identifier `KEPT_APPS` and macOS's rule leave alone, in both places.
#[test]
fn apps_whose_cache_may_be_the_only_copy_are_never_offered() {
    let ids = [
        "com.apple.Safari",
        "COM.APPLE.mail",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.lastpass.lastpassmacdesktop",
        "com.dashlane.dashlanephonefinal",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
        "com.authy.authy-mac",
        "com.yubico.yubioath",
        "in.sinew.Enpass-Desktop",
        "com.nordpass.macos.NordPass",
        "me.proton.pass.electron",
        "com.getdropbox.dropbox",
        "com.microsoft.OneDrive-mac",
        "com.microsoft.SyncReporter",
        "com.google.GoogleDrive",
        "com.google.drivefs",
        "com.box.desktop",
        "com.nextcloud.desktopclient",
        "com.owncloud.desktopclient",
        "com.backblaze.Backblaze",
        "com.synology.CloudStation",
        "mega.mac",
        "com.pcloud.pcloud.macos",
        "ch.protonmail.drive",
        "com.nordvpn.macos",
        "io.tailscale.ipn.macos",
        "com.wireguard.macos",
        "com.zerotier.ZeroTier-One",
        "com.cloudflare.1dot1dot1dot1.macos",
        "com.surfshark.vpnclient.macos",
        "com.nssurge.surge-mac",
        "com.west2online.ClashX",
        "com.sogou.inputmethod.sogou",
        "im.rime.inputmethod.Squirrel",
        "com.crowdstrike.falcon.App",
        "com.sentinelone.agent",
        "com.eset.ees.g2",
        "com.jamf.connect",
        "com.cisco.secureclient.gui",
        "com.markmcguill.strongbox.mac",
        "com.callpod.keepermac.lite",
        "com.siber.gsync",
        "com.outercorner.Secrets",
        "com.apple.Passwords",
        "com.example.AuthenticatorPro",
        "com.example.CoinWallet",
        "io.mountainduck",
        "ch.sudo.cyberduck",
        "com.tresorit.mac",
        "com.docker.docker",
        "dev.orbstack.OrbStack",
    ];
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let mut entries = Vec::new();
    for id in ids {
        entries.push((Place::Sandbox, cache(h, id, "a")));
        let group = write(h, &format!("{GROUPS}/group.{id}/Library/Caches/a"));
        entries.push((Place::Group, group));
    }
    let apps: Vec<(&str, &str)> = ids.iter().map(|id| ("/Applications/A.app", *id)).collect();
    let sandbox = place(Place::Sandbox, &apps, HeldPaths::default());
    let groups = place(Place::Group, &apps, HeldPaths::default());
    assert_eq!(discover(&sandbox, h).0, [""; 0]);
    assert_eq!(discover(&groups, h).0, [""; 0]);
    for (place, entry) in entries {
        let containers = match place {
            Place::Sandbox => &sandbox,
            Place::Group => &groups,
        };
        assert!(
            containers.check_in(h, &entry).is_err(),
            "{}",
            entry.display()
        );
    }
}

#[test]
fn a_group_is_held_by_any_app_of_its_vendor() {
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let group = |name: &str| write(h, &format!("{GROUPS}/{name}/Library/Caches/a"));
    let shared = group("group.net.whatsapp.WhatsApp.shared");
    group("57T9237FN3.net.whatsapp.family");
    // No vendor to read, an app that is gone, and macOS's behind a team.
    group("UBF8T346G9.Office");
    group("group.com.gone.shared");
    group("243LU875E5.groups.com.apple.podcasts");
    write(
        h,
        &format!("{GROUPS}/group.net.whatsapp.WhatsApp.shared/ChatStorage.sqlite"),
    );
    let apps = [
        ("/Applications/WhatsApp.app", "net.whatsapp.WhatsApp"),
        (
            "/Applications/WhatsApp Business.app",
            "net.whatsapp.WhatsAppSMB",
        ),
    ];
    let idle = place(Place::Group, &apps, HeldPaths::default());
    assert_eq!(
        discover(&idle, h).0,
        [
            "57T9237FN3.net.whatsapp.family/Library/Caches/a",
            "group.net.whatsapp.WhatsApp.shared/Library/Caches/a",
        ]
    );
    assert_eq!(idle.check_in(h, &shared), Ok(()));
    let running = HeldPaths::default().with_executables([(
        PathBuf::from("/Applications/WhatsApp Business.app/Contents/MacOS/WhatsApp Business"),
        "WhatsApp Business".to_string(),
    )]);
    let busy = place(Place::Group, &apps, running);
    let (offered, findings) = discover(&busy, h);
    assert!(offered.is_empty());
    assert_eq!(findings.held[&shared], "WhatsApp Business");
    assert!(busy.check_in(h, &shared).is_err());
}

#[test]
fn a_symlink_at_any_level_offers_nothing_and_one_swapped_in_is_refused() {
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let outside = h.join("outside");
    fs::create_dir_all(outside.join("Library/Caches/x")).unwrap();
    fs::create_dir_all(outside.join("Data/Library/Caches/x")).unwrap();
    write(h, "outside/Library/Caches/x/f");
    write(h, "outside/Data/Library/Caches/x/f");
    let ids = ["com.a.One", "com.a.Two", "com.a.Three", "com.a.Four"];
    let root = h.join(SANDBOX);
    fs::create_dir_all(&root).unwrap();
    symlink(&outside, root.join(ids[0])).unwrap();
    fs::create_dir_all(root.join(ids[1])).unwrap();
    symlink(&outside, root.join(ids[1]).join("Data")).unwrap();
    fs::create_dir_all(root.join(ids[2]).join("Data/Library")).unwrap();
    symlink(
        outside.join("Library/Caches"),
        root.join(ids[2]).join("Data/Library/Caches"),
    )
    .unwrap();
    fs::create_dir_all(root.join(ids[3]).join("Data/Library/Caches")).unwrap();
    symlink(&outside, root.join(ids[3]).join("Data/Library/Caches/x")).unwrap();
    let apps = ids.map(|id| ("/Applications/A.app", id));
    let caches = place(Place::Sandbox, &apps, HeldPaths::default());
    assert!(discover(&caches, h).0.is_empty());
    // A real folder at the scan, a link right before the removal.
    let entry = cache(h, "com.a.Four", "y/f")
        .parent()
        .unwrap()
        .to_path_buf();
    assert_eq!(caches.check_in(h, &entry), Ok(()));
    let data = root.join("com.a.Four/Data");
    fs::rename(&data, h.join("moved")).unwrap();
    symlink(h.join("moved"), &data).unwrap();
    assert!(caches.check_in(h, &entry).is_err());
}

/// macOS would ask the person: the two run only when the caller says the
/// access is there, even when they are named.
#[test]
fn containers_are_not_read_unless_the_caller_allows_it() {
    let ids = |opts: &CleanOptions| -> Vec<&'static str> {
        select_providers_with(opts, Arc::new(MockRunner::new()))
            .iter()
            .map(|p| p.id())
            .filter(|id| [SANDBOX_ID, GROUP_ID, "app-offline-data"].contains(id))
            .collect()
    };
    let named = CleanOptions {
        category: [SANDBOX_ID, GROUP_ID, "app-offline-data"]
            .map(String::from)
            .to_vec(),
        ..CleanOptions::default()
    };
    let all = CleanOptions {
        include_review: true,
        ..CleanOptions::default()
    };
    assert!(ids(&named).is_empty());
    assert!(ids(&all).is_empty());
    let allowed = CleanOptions {
        app_containers: true,
        ..all.clone()
    };
    assert_eq!(ids(&allowed), [SANDBOX_ID, GROUP_ID]);
    let web = CleanOptions {
        web_app_profiles: true,
        ..all
    };
    assert_eq!(ids(&web), ["app-offline-data"]);
}

/// The scan's cost in commands does not grow with the containers.
#[test]
fn one_question_to_spotlight_serves_every_container_of_both_categories() {
    for count in [10, 600] {
        let home = tempfile::tempdir().unwrap();
        let h = home.path();
        let ids: Vec<String> = (0..count).map(|n| format!("com.acme{n}.App")).collect();
        for id in &ids {
            cache(h, id, "a");
            write(h, &format!("{GROUPS}/group.{id}/Library/Caches/a"));
        }
        let apps: Vec<(&str, &str)> = ids
            .iter()
            .map(|id| ("/Applications/A.app", id.as_str()))
            .collect();
        let (installed, runner) = installed(&apps);
        let of = |place| Containers {
            place,
            installed: installed.clone(),
            open_files: Arc::new(HeldPaths::default()),
        };
        assert_eq!(discover(&of(Place::Sandbox), h).0.len(), count);
        assert_eq!(discover(&of(Place::Group), h).0.len(), count);
        assert_eq!(runner.output_calls.lock().unwrap().len(), 1, "{count}");
    }
}

/// The cache itself is in the Trash: only its app is asked about.
#[test]
fn an_app_that_runs_keeps_its_containers_caches_in_the_trash() {
    let home = tempfile::tempdir().unwrap();
    let h = home.path();
    let gone = h.join(format!("{SANDBOX}/com.acme.Paint/Data/Library/Caches/a"));
    let apps = [("/Applications/Paint.app", "com.acme.Paint")];
    let asked = |apps: &[(&str, &str)], running: RunningApps, path: &Path| {
        let containers = place(Place::Sandbox, apps, HeldPaths::default());
        set_running(&containers.installed, running);
        containers.blocks_put_back(Some(h.into()), path)
    };
    let paint = || Ok(vec![("com.acme.Paint".into(), "Paint".into())]);
    assert_eq!(asked(&apps, Ok(Vec::new()), &gone), Running::Nobody);
    assert_eq!(asked(&apps, paint(), &gone), Running::By("Paint".into()));
    // Uninstalled since: nothing runs, so it can go back.
    assert_eq!(asked(&[], Ok(Vec::new()), &gone), Running::Nobody);
    assert_eq!(asked(&[], paint(), &gone), Running::By("Paint".into()));
    // Deleted while it runs: its process no longer names its file.
    let deleted = HeldPaths::default().with_deleted_executables("1 process");
    let unnamed = place(Place::Sandbox, &[], deleted);
    assert!(matches!(
        unnamed.blocks_put_back(Some(h.into()), &gone),
        Running::CannotTell(_)
    ));
    let widget = h.join(format!(
        "{SANDBOX}/com.acme.Paint.Widget/Data/Library/Caches/a"
    ));
    assert_eq!(asked(&[], paint(), &widget), Running::By("Paint".into()));
    for (apps, running, path) in [
        (&apps[..], Err("no list".into()), &gone),
        (&[], Err("no list".into()), &gone),
        (&apps[..], Ok(Vec::new()), &h.join("elsewhere")),
    ] {
        let answer = asked(apps, running, path);
        assert!(matches!(answer, Running::CannotTell(_)), "{answer:?}");
    }
}
