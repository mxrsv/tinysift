use super::super::ownership::find_leftovers;
use super::super::{AppEntry, Consent, LeftoverClass, Ownership, RemovalItem};
use super::*;

const ID: &str = "com.example.Fixture";

/// A temp Mac: `apps` stands for `/Applications`, `home` holds the Library.
struct Mac {
    _dir: tempfile::TempDir,
    home: PathBuf,
    apps: PathBuf,
}

impl Mac {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let base = fs::canonicalize(dir.path()).unwrap();
        let (home, apps) = (base.join("home"), base.join("apps"));
        fs::create_dir_all(home.join("Library")).unwrap();
        fs::create_dir_all(&apps).unwrap();
        Self {
            _dir: dir,
            home,
            apps,
        }
    }

    /// A bundle at `below` the app folder with only an identifier.
    fn app(&self, below: &str, id: &str) -> AppEntry {
        let path = self.apps.join(below);
        write_plist(
            &path.join("Contents/Info.plist"),
            &format!("<key>CFBundleIdentifier</key><string>{id}</string>"),
        );
        AppEntry {
            name: path.file_stem().unwrap().to_str().unwrap().into(),
            path,
            bundle_id: Some(id.into()),
            size: 0,
            last_used_days: None,
        }
    }

    fn file(&self, below: &str) {
        let path = self.home.join("Library").join(below);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, b"1234").unwrap();
    }

    fn scan(&self, app: &AppEntry, others: &[AppEntry], search: NameSearch) -> Vec<RemovalItem> {
        let inventory: Vec<_> = std::iter::once(app).chain(others).cloned().collect();
        let id = app.bundle_id.as_deref();
        find_leftovers(&self.home, id, Some(&inventory), &app.path, search)
    }

    /// Each listed path below `Library` with how it is owned.
    fn listed(&self, app: &AppEntry, others: &[AppEntry]) -> Vec<(String, Ownership)> {
        let library = self.home.join("Library");
        let mut listed: Vec<_> = self
            .scan(app, others, NameSearch::On)
            .into_iter()
            .map(|item| {
                let below = item.path.strip_prefix(&library).unwrap();
                (below.to_str().unwrap().to_string(), item.ownership)
            })
            .collect();
        listed.sort_by(|a, b| a.0.cmp(&b.0));
        listed
    }
}

fn write_plist(path: &Path, body: &str) {
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    let text = format!(
        r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>{body}</dict></plist>"#
    );
    fs::write(path, text).unwrap();
}

const DATA: Ownership = Ownership::Owned {
    class: LeftoverClass::DataRisk,
};
const CACHE: Ownership = Ownership::Owned {
    class: LeftoverClass::Regenerable,
};

fn held(reason: &str) -> Ownership {
    Ownership::ReportOnly {
        reason: reason.into(),
    }
}

#[test]
fn the_apps_own_identifier_is_found_in_the_other_places() {
    let mac = Mac::new();
    let app = mac.app("Fixture.app", ID);
    let host = "3F2504E0-4F89-11D3-9A0C-0305E82C3301";
    let expected = [
        "Application Scripts/com.example.Fixture".to_string(),
        format!("{RECENT_DOCUMENTS}/com.example.fixture.sfl3"),
        "Cookies/com.example.Fixture.binarycookies".into(),
        "Logs/com.example.Fixture".into(),
        format!("Preferences/ByHost/com.example.Fixture.{host}.plist"),
    ];
    for (index, below) in expected.iter().enumerate() {
        let is_folder = matches!(index, 0 | 3);
        mac.file(&if is_folder {
            format!("{below}/f")
        } else {
            below.clone()
        });
    }
    for other in [
        format!("{RECENT_DOCUMENTS}/com.example.fixtures.sfl3"),
        format!("{RECENT_DOCUMENTS}/com.example.fixture.other.sfl3"),
        format!("Preferences/ByHost/com.example.Fixture.Part.{host}.plist"),
        format!("Preferences/ByHost/com.example.FixtureX.{host}.plist"),
    ] {
        mac.file(&other);
    }
    assert_eq!(
        mac.listed(&app, &[]),
        expected.map(|below| (below, DATA)),
        "exact places only, and all of them the person's data"
    );
    assert!(mac.scan(&app, &[], NameSearch::Off).is_empty());
}

#[test]
fn a_part_inside_the_bundle_is_the_apps_as_surely_as_its_own_identifier() {
    let mac = Mac::new();
    let app = mac.app("Fixture.app", ID);
    mac.app(
        "Fixture.app/Contents/PlugIns/Share.appex",
        "com.example.Fixture.Share",
    );
    // Another maker's part, which other apps may carry too.
    mac.app(
        "Fixture.app/Contents/Frameworks/S.framework/Up.app",
        "org.sparkle-project.Up",
    );
    mac.file("Containers/com.example.fixture.share/f");
    mac.file("Caches/com.example.Fixture.Share/f");
    mac.file("Caches/com.example.Fixture.ShipIt/f");
    mac.file("Caches/org.sparkle-project.Up/f");
    mac.file("HTTPStorages/com.example.Fixture.Share.binarycookies");
    assert_eq!(
        mac.listed(&app, &[]),
        [
            ("Caches/com.example.Fixture.Share".to_string(), CACHE),
            ("Caches/com.example.Fixture.ShipIt".into(), CACHE),
            ("Containers/com.example.fixture.share".into(), DATA),
            (
                "HTTPStorages/com.example.Fixture.Share.binarycookies".into(),
                DATA
            ),
        ]
    );
}

#[test]
fn a_part_only_its_name_shows_goes_only_when_picked_by_itself() {
    let mac = Mac::new();
    let app = mac.app("Fixture.app", ID);
    mac.file("Preferences/com.example.Fixture.Old.plist");
    mac.file("Preferences/com.example.FixtureOld.plist");
    mac.file("Preferences/com.example.Fixture..plist");
    mac.file("Caches/com.example.Fixture.nightly/f");
    mac.file("Caches/com.example.Fixture.Beta.Share/f");
    let listed = mac.listed(&app, &[]);
    assert_eq!(
        listed,
        [
            (
                "Caches/com.example.Fixture.Beta.Share".to_string(),
                held(REASON_EDITION)
            ),
            (
                "Caches/com.example.Fixture.nightly".into(),
                held(REASON_EDITION)
            ),
            (
                "Preferences/com.example.Fixture.Old.plist".into(),
                Ownership::Named
            ),
        ]
    );
    let named = &listed[2].1;
    assert!(named.allows(Consent::PerItem) && !named.allows(Consent::Explicit));
    let items = mac.scan(&app, &[], NameSearch::Hold);
    assert!(items
        .iter()
        .all(|item| matches!(item.ownership, Ownership::ReportOnly { .. })));
}

#[test]
fn an_identifier_that_names_only_a_vendor_or_a_host_has_no_parts() {
    for id in ["com.example", "com.github.author", "notion.id"] {
        let mac = Mac::new();
        let app = mac.app("Fixture.app", id);
        mac.file(&format!("Caches/{id}.Other/f"));
        assert!(mac.listed(&app, &[]).is_empty(), "{id}");
        // One the bundle holds may be, when it is picked by itself.
        mac.app(
            "Fixture.app/Contents/XPCServices/O.xpc",
            &format!("{id}.Other"),
        );
        let listed = mac.listed(&app, &[]);
        assert_eq!(listed.len(), 1, "{id}");
        assert_eq!(listed[0].1, Ownership::Named, "{id}");
    }
}

/// `com.brave.Browser.origin` is an app of its own, not a part of Brave.
#[test]
fn another_installed_app_keeps_what_is_under_its_identifier() {
    let mac = Mac::new();
    let app = mac.app("Fixture.app", ID);
    let sibling = mac.app("Origin.app", "com.example.fixture.origin");
    for name in ["origin", "origin.Share", "originals"] {
        mac.file(&format!("Caches/com.example.Fixture.{name}/f"));
    }
    let owned = held("Origin uses this name too");
    let path = |name: &str| mac.home.join("Library/Caches").join(name);
    assert_eq!(
        mac.listed(&app, std::slice::from_ref(&sibling)),
        [
            (
                "Caches/com.example.Fixture.origin".to_string(),
                owned.clone()
            ),
            ("Caches/com.example.Fixture.origin.Share".into(), owned),
            (
                "Caches/com.example.Fixture.originals".into(),
                Ownership::Named
            ),
        ]
    );
    let inventory = [app.clone(), sibling];
    let others = OtherParts::new(ID, &app.path, &inventory);
    let claimant = |name: &str| others.path_claimant(&path(name));
    assert_eq!(
        claimant("com.example.Fixture.origin").as_deref(),
        Some("Origin")
    );
    assert_eq!(claimant("com.example.Fixture"), None);
    assert_eq!(claimant("com.example.Fixture.originals"), None);
}

/// An Apple app can be uninstalled too, so another Apple app keeps its own.
#[test]
fn another_apple_app_keeps_what_is_under_its_identifier() {
    let mac = Mac::new();
    let app = mac.app("Fixture.app", "com.apple.dt.Fixture");
    let sibling = mac.app("Origin.app", "com.apple.dt.fixture.origin");
    mac.file("Caches/com.apple.dt.Fixture.origin/f");
    assert_eq!(
        mac.listed(&app, &[sibling]),
        [(
            "Caches/com.apple.dt.Fixture.origin".to_string(),
            held("Origin uses this name too")
        )]
    );
}

#[test]
fn a_job_that_runs_a_program_inside_the_app_is_shown_and_kept() {
    let mac = Mac::new();
    let app = mac.app("Fixture.app", ID);
    let inside = app.path.join("Contents/MacOS/agent");
    let job = |name: &str, body: String| {
        write_plist(&mac.home.join("Library/LaunchAgents").join(name), &body);
    };
    job(
        "org.other.agent.plist",
        format!(
            "<key>ProgramArguments</key><array><string>{}</string><string>-x</string></array>",
            inside.display()
        ),
    );
    job(
        "org.other.shell.plist",
        "<key>Program</key><string>/bin/sh</string>".into(),
    );
    assert_eq!(
        mac.listed(&app, &[]),
        [(
            "LaunchAgents/org.other.agent.plist".to_string(),
            held(REASON_JOB)
        )]
    );
}

/// Two apps of one maker carry the same helper: what it keeps is not one's own.
#[test]
fn a_part_another_app_carries_too_is_shown_and_kept() {
    for id in [ID, "com.example"] {
        let mac = Mac::new();
        let app = mac.app("Fixture.app", id);
        let studio = mac.app("Studio.app", "com.example.Studio");
        let helper = format!("{id}.Sync");
        mac.app("Fixture.app/Contents/Helpers/Sync.app", &helper);
        mac.app("Studio.app/Contents/Helpers/Sync.app", &helper);
        mac.file(&format!("Caches/{helper}/f"));
        mac.file(&format!("Preferences/{helper}.plist"));
        let listed = mac.listed(&app, std::slice::from_ref(&studio));
        assert_eq!(listed.len(), 2);
        assert!(listed
            .iter()
            .all(|(_, owned)| *owned == held("Studio uses this name too")));
        let inventory = [app.clone(), studio];
        let path = mac.home.join("Library/Caches").join(&helper);
        assert_eq!(
            OtherParts::new(id, &app.path, &inventory)
                .path_claimant(&path)
                .as_deref(),
            Some("Studio")
        );
    }
}

/// An app of the same maker with a helper that cannot be identified.
#[test]
fn a_part_is_kept_when_an_app_of_the_maker_cannot_be_read_in_full() {
    for (other, is_held) in [("com.example.Studio", true), ("org.other.App", false)] {
        let mac = Mac::new();
        let app = mac.app("Fixture.app", ID);
        mac.app(
            "Fixture.app/Contents/Helpers/Sync.app",
            "com.example.Fixture.Sync",
        );
        let other = mac.app("Other.app", other);
        fs::create_dir_all(other.path.join("Contents/Helpers/Odd.app")).unwrap();
        mac.file("Caches/com.example.Fixture.Sync/f");
        let listed = mac.listed(&app, &[other]);
        let expected = if is_held {
            held(REASON_UNREAD_PART)
        } else {
            CACHE
        };
        assert_eq!(listed[0].1, expected);
    }
}

/// `sift` sees fewer apps than the desktop and has one answer for every item; a
/// folder of apps that cannot be read leaves the desktop no surer.
#[test]
fn a_part_inside_the_bundle_is_not_the_apps_for_sure_when_not_every_app_is_seen() {
    let mac = Mac::new();
    let app = mac.app("Fixture.app", ID);
    mac.app(
        "Fixture.app/Contents/Helpers/Sync.app",
        "com.example.Fixture.Sync",
    );
    mac.file("Caches/com.example.Fixture.Sync/f");
    let owned = |search| mac.scan(&app, &[], search).remove(0).ownership;
    assert_eq!(owned(NameSearch::Narrow), Ownership::Named);
    assert!(matches!(
        owned(NameSearch::Hold),
        Ownership::ReportOnly { .. }
    ));
}

#[test]
fn an_entry_below_a_link_is_not_the_apps_for_sure() {
    let mac = Mac::new();
    let app = mac.app("Fixture.app", ID);
    mac.file(&format!("{RECENT_DOCUMENTS}/com.example.fixture.sfl3"));
    let support = mac.home.join("Library/Application Support");
    let elsewhere = mac.home.join("Elsewhere");
    fs::rename(&support, &elsewhere).unwrap();
    std::os::unix::fs::symlink(&elsewhere, &support).unwrap();
    let listed = mac.listed(&app, &[]);
    assert!(matches!(listed[0].1, Ownership::Uncertain { .. }));
}

/// A suite holds a copy of the app that was installed by itself.
#[test]
fn a_copy_of_the_app_inside_another_keeps_its_parts() {
    let mac = Mac::new();
    let app = mac.app("Fixture.app", ID);
    let suite = mac.app("Suite.app", "org.suite.App");
    mac.app("Suite.app/Contents/Applications/Fixture.app", ID);
    mac.file("Caches/com.example.Fixture.ShipIt/f");
    mac.file("Preferences/com.example.Fixture.Old.plist");
    let listed = mac.listed(&app, &[suite]);
    assert_eq!(listed.len(), 2);
    assert!(listed
        .iter()
        .all(|(_, owned)| *owned == held("Suite uses this name too")));
}
