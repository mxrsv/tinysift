use std::fs;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};

use super::super::ownership::find_leftovers;
use super::super::{AppEntry, Ownership, RemovalItem};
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

    /// Writes `<file>.app` with an Info.plist of these keys (a value of
    /// `<true/>` is written as is) and returns its inventory entry.
    fn app(&self, file: &str, id: Option<&str>, keys: &[(&str, &str)]) -> AppEntry {
        self.app_in(&self.apps.clone(), file, id, keys)
    }

    fn app_in(&self, dir: &Path, file: &str, id: Option<&str>, keys: &[(&str, &str)]) -> AppEntry {
        let path = dir.join(format!("{file}.app"));
        fs::create_dir_all(path.join("Contents")).unwrap();
        let body: String = keys
            .iter()
            .map(|(key, value)| match *value {
                "<true/>" => format!("<key>{key}</key><true/>"),
                text => format!("<key>{key}</key><string>{text}</string>"),
            })
            .collect();
        fs::write(
            path.join("Contents/Info.plist"),
            format!(
                r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>{body}</dict></plist>"#
            ),
        )
        .unwrap();
        AppEntry {
            name: file.into(),
            path,
            bundle_id: id.map(String::from),
            size: 0,
            last_used_days: None,
        }
    }

    /// The app under test: declares `Fixture`, runs as `FixtureExec`.
    fn fixture(&self) -> AppEntry {
        self.app(
            "Renamed Fixture",
            Some(ID),
            &[
                ("CFBundleName", "Fixture"),
                ("CFBundleExecutable", "FixtureExec"),
            ],
        )
    }

    fn folder(&self, rel: &str) -> PathBuf {
        let path = self.home.join("Library").join(rel);
        fs::create_dir_all(&path).unwrap();
        fs::write(path.join("f"), b"1234").unwrap();
        path
    }

    fn scan(&self, app: &AppEntry, inventory: Option<&[AppEntry]>) -> Vec<RemovalItem> {
        find_leftovers(
            &self.home,
            app.bundle_id.as_deref(),
            inventory,
            &app.path,
            NameSearch::On,
        )
    }

    /// Scans with the app and `others` installed.
    fn scan_with(&self, app: &AppEntry, others: &[AppEntry]) -> Vec<RemovalItem> {
        let inventory: Vec<_> = std::iter::once(app).chain(others).cloned().collect();
        self.scan(app, Some(&inventory))
    }
}

fn names(items: &[RemovalItem]) -> Vec<String> {
    let mut names: Vec<_> = items
        .iter()
        .map(|i| {
            let parent = i.path.parent().unwrap().file_name().unwrap();
            let name = i.path.file_name().unwrap();
            format!("{}/{}", parent.to_string_lossy(), name.to_string_lossy())
        })
        .collect();
    names.sort();
    names
}

fn locked_reason(items: &[RemovalItem]) -> String {
    assert_eq!(items.len(), 1, "{items:?}");
    match &items[0].ownership {
        Ownership::ReportOnly { reason } => reason.clone(),
        other => panic!("expected a locked folder, got {other:?}"),
    }
}

// D1: what is offered.

#[test]
fn a_folder_with_the_declared_name_is_found_in_each_of_the_three_places() {
    let mac = Mac::new();
    let app = mac.fixture();
    for place in ["Application Support", "Caches", "Logs"] {
        mac.folder(&format!("{place}/Fixture"));
    }
    for place in ["Containers", "Group Containers", "Preferences", "WebKit"] {
        mac.folder(&format!("{place}/Fixture"));
    }
    let items = mac.scan_with(&app, &[]);
    assert_eq!(
        names(&items),
        [
            "Application Support/Fixture",
            "Caches/Fixture",
            "Logs/Fixture"
        ]
    );
    assert!(items.iter().all(|i| i.ownership == Ownership::Named));
    assert!(items.iter().all(|i| i.size > 0), "each is measured");
}

#[test]
fn the_display_name_counts_and_letter_case_does_not() {
    let mac = Mac::new();
    let app = mac.app(
        "X",
        Some(ID),
        &[
            ("CFBundleDisplayName", "Fixture Pro"),
            ("CFBundleName", "FIXTURE"),
        ],
    );
    mac.folder("Application Support/fixture pro");
    mac.folder("Caches/fixture");
    assert_eq!(
        names(&mac.scan_with(&app, &[])),
        ["Application Support/fixture pro", "Caches/fixture"],
        "the folder keeps its own spelling"
    );
}

#[test]
fn lookalike_file_and_executable_names_find_nothing() {
    let mac = Mac::new();
    let app = mac.fixture();
    for name in [
        "Fixture 2",
        "Fixture-updater",
        "My Fixture",
        "Fix ture",
        "Fixtur",
        "Renamed Fixture",
        "FixtureExec",
    ] {
        mac.folder(&format!("Application Support/{name}"));
    }
    assert!(mac.scan_with(&app, &[]).is_empty());
}

#[test]
fn unusable_declared_names_find_nothing() {
    for name in ["..", ".hidden", "ab", "a/b", "a:b", "Fix\u{9}ture", "  "] {
        let mac = Mac::new();
        let app = mac.app("X", Some(ID), &[("CFBundleName", name)]);
        for folder in [".hidden", "ab", "a/b", "a:b", "Fix\u{9}ture"] {
            mac.folder(&format!("Application Support/{folder}"));
        }
        assert!(mac.scan_with(&app, &[]).is_empty(), "{name:?}");
    }
}

#[test]
fn a_plain_file_with_the_name_is_not_a_folder() {
    let mac = Mac::new();
    let app = mac.fixture();
    fs::create_dir_all(mac.home.join("Library/Logs")).unwrap();
    fs::write(mac.home.join("Library/Logs/Fixture"), b"x").unwrap();
    assert!(mac.scan_with(&app, &[]).is_empty());
}

#[test]
fn a_name_equal_to_the_identifier_is_listed_once_under_the_identifier() {
    let mac = Mac::new();
    let app = mac.app("X", Some(ID), &[("CFBundleName", ID)]);
    mac.folder(&format!("Application Support/{ID}"));
    let items = mac.scan_with(&app, &[]);
    assert_eq!(items.len(), 1);
    assert!(matches!(items[0].ownership, Ownership::Owned { .. }));
}

#[test]
fn nothing_is_looked_up_by_name_without_a_valid_identifier_or_when_off() {
    let mac = Mac::new();
    let mut app = mac.fixture();
    mac.folder("Application Support/Fixture");
    let inventory = [app.clone()];
    let off = find_leftovers(
        &mac.home,
        Some(ID),
        Some(&inventory),
        &app.path,
        NameSearch::Off,
    );
    assert!(off.is_empty());
    for id in [None, Some("..".to_string())] {
        app.bundle_id = id;
        assert!(mac.scan_with(&app, &[]).is_empty());
    }
}

#[test]
fn a_symlinked_folder_is_uncertain() {
    let mac = Mac::new();
    let app = mac.fixture();
    let target = mac.folder("elsewhere");
    fs::create_dir_all(mac.home.join("Library/Caches")).unwrap();
    symlink(target, mac.home.join("Library/Caches/Fixture")).unwrap();
    let items = mac.scan_with(&app, &[]);
    assert_eq!(items.len(), 1);
    assert!(matches!(items[0].ownership, Ownership::Uncertain { .. }));
}

// D2 and D6: what locks a folder.

#[test]
fn another_app_locks_the_folder_by_any_of_its_names() {
    let other = Some("com.example.Other");
    /// The other app's file name, identifier and Info.plist keys.
    type Claim = (
        &'static str,
        Option<&'static str>,
        &'static [(&'static str, &'static str)],
    );
    let claims: [Claim; 5] = [
        ("Other", other, &[("CFBundleName", "Fixture")]),
        ("Other", other, &[("CFBundleDisplayName", "fixture")]),
        ("Other", other, &[("CFBundleExecutable", "Fixture")]),
        ("Fixture", other, &[]),
        ("Other", Some("Fixture"), &[]),
    ];
    for (file, id, keys) in claims {
        let mac = Mac::new();
        let app = mac.fixture();
        mac.folder("Application Support/Fixture");
        let other = mac.app(file, id, keys);
        let reason = locked_reason(&mac.scan_with(&app, &[other]));
        assert_eq!(reason, format!("{file} uses this name too"), "{keys:?}");
    }
}

#[test]
fn an_app_whose_plist_cannot_be_read_still_claims_its_file_name() {
    let mac = Mac::new();
    let app = mac.fixture();
    mac.folder("Caches/Fixture");
    let other = mac.app("Fixture", None, &[]);
    fs::write(other.path.join("Contents/Info.plist"), b"not a plist").unwrap();
    assert!(locked_reason(&mac.scan_with(&app, &[other])).contains("uses this name too"));
}

#[test]
fn a_background_helper_does_not_lock_by_its_executable_alone() {
    let mac = Mac::new();
    let app = mac.fixture();
    mac.folder("Application Support/Fixture");
    let id = Some("com.example.helper");
    let runs_as = ("CFBundleExecutable", "fixture");
    for flag in ["<true/>", "1", "YES"] {
        let helper = mac.app("Helper", id, &[runs_as, ("LSBackgroundOnly", flag)]);
        let items = mac.scan_with(&app, &[helper]);
        assert_eq!(items[0].ownership, Ownership::Named, "{flag}");
    }
    let named = mac.app(
        "Helper",
        id,
        &[("CFBundleName", "Fixture"), ("LSBackgroundOnly", "<true/>")],
    );
    locked_reason(&mac.scan_with(&app, &[named]));
    let foreground = mac.app("Helper", id, &[runs_as, ("LSBackgroundOnly", "0")]);
    locked_reason(&mac.scan_with(&app, &[foreground]));
}

#[test]
fn the_app_itself_or_a_link_to_it_is_not_another_claimant() {
    let mac = Mac::new();
    let app = mac.fixture();
    mac.folder("Application Support/Fixture");
    let link = mac.home.join("Applications/Fixture.app");
    fs::create_dir_all(link.parent().unwrap()).unwrap();
    symlink(&app.path, &link).unwrap();
    let linked = AppEntry {
        name: "Fixture".into(),
        path: link,
        ..app.clone()
    };
    let items = mac.scan_with(&app, &[linked]);
    assert_eq!(items[0].ownership, Ownership::Named);
}

#[test]
fn an_unreadable_inventory_or_a_second_copy_locks_every_named_folder() {
    let mac = Mac::new();
    let app = mac.fixture();
    mac.folder("Application Support/Fixture");
    assert!(locked_reason(&mac.scan(&app, None)).contains("could not be listed"));
    // The same identifier under names that claim nothing.
    let copy = mac.app("Copy", Some(ID), &[("CFBundleName", "Copy")]);
    assert!(locked_reason(&mac.scan_with(&app, &[copy])).contains("same bundle identifier"));
}

#[test]
fn folders_of_macos_and_shared_runtimes_are_never_offered() {
    for name in [
        "AddressBook",
        "CallHistoryDB",
        "CloudDocs",
        "CrashReporter",
        "DiagnosticReports",
        "electron",
        "Google",
    ] {
        let mac = Mac::new();
        let app = mac.app("X", Some(ID), &[("CFBundleName", name)]);
        mac.folder(&format!("Application Support/{name}"));
        let reason = locked_reason(&mac.scan_with(&app, &[]));
        assert!(reason.contains("macOS or by several apps"), "{reason}");
    }
}

#[test]
fn two_folders_that_differ_only_in_case_hold_each_other() {
    let found = ["Fixture".to_string(), "fixture".to_string()];
    let app = Path::new("/nowhere/App.app");
    assert!(hold("Logs", "Fixture", &found, app, Some(&[])).is_some());
    assert_eq!(hold("Logs", "Fixture", &found[..1], app, Some(&[])), None);
}

#[test]
fn composed_and_decomposed_accents_are_one_name() {
    assert!(same_name("Caf\u{e9}", "CAFE\u{301}"));
    assert!(!same_name("Caf\u{e9}", "Cafe"));
}

/// APFS keeps one entry for these, so a claim in the other spelling counts.
#[test]
fn a_claim_that_differs_only_as_apfs_folds_names_still_locks() {
    let mac = Mac::new();
    let app = mac.app("X", Some(ID), &[("CFBundleName", "Stra\u{df}e")]);
    mac.folder("Application Support/Stra\u{df}e");
    let other = mac.app("Other", None, &[("CFBundleName", "STRASSE")]);
    assert!(locked_reason(&mac.scan_with(&app, &[other])).contains("uses this name too"));
}

#[test]
fn the_steam_folder_is_held_for_what_it_holds() {
    let mac = Mac::new();
    let app = mac.app("Steam", Some(ID), &[("CFBundleName", "Steam")]);
    mac.folder("Application Support/Steam");
    let reason = locked_reason(&mac.scan_with(&app, &[]));
    assert!(reason.contains("games"), "{reason}");
    mac.folder("Logs/Steam");
    let items = mac.scan_with(&app, &[]);
    assert_eq!(
        items[1].ownership,
        Ownership::Named,
        "its logs hold no game"
    );
}

/// A folder of apps that could not be read may hold one that uses the name;
/// the app's own identifier still vouches for its other leftovers.
#[test]
fn an_unread_folder_of_apps_holds_only_what_was_found_by_name() {
    let mac = Mac::new();
    let app = mac.fixture();
    mac.folder("Application Support/Fixture");
    mac.folder(&format!("Caches/{ID}"));
    let inventory = [app.clone()];
    let items = find_leftovers(
        &mac.home,
        Some(ID),
        Some(&inventory),
        &app.path,
        NameSearch::Hold,
    );
    assert!(matches!(items[0].ownership, Ownership::Owned { .. }));
    assert!(
        matches!(&items[1].ownership, Ownership::ReportOnly { reason } if reason.contains("could not be read")),
        "{items:?}"
    );
}

// What the app's own files say (spec 2026-12-25-uninstall-general-rules, U4).

fn resource(app: &AppEntry, name: &str, text: &str) {
    let folder = app.path.join("Contents/Resources");
    fs::create_dir_all(&folder).unwrap();
    fs::write(folder.join(name), text).unwrap();
}

#[test]
fn a_folder_a_browser_declares_below_its_vendors_is_found_and_the_vendors_is_not() {
    let mac = Mac::new();
    let app = mac.app("X", Some(ID), &[("CrProductDirName", "Google/Chrome")]);
    for folder in ["Google/Chrome", "Google/Chrome Beta", "Google/Drive"] {
        mac.folder(&format!("Application Support/{folder}"));
        mac.folder(&format!("Logs/{folder}"));
    }
    mac.folder("Caches/Google/Chrome");
    let items = mac.scan_with(&app, &[]);
    assert_eq!(names(&items), ["Google/Chrome", "Google/Chrome"]);
    assert!(items.iter().all(|i| i.ownership == Ownership::Named));
    // A second app that keeps the same folder locks it.
    let fork = mac.app(
        "Fork",
        Some("org.fork.App"),
        &[("CrProductDirName", "Google/Chrome")],
    );
    for item in mac.scan_with(&app, std::slice::from_ref(&fork)) {
        assert!(matches!(item.ownership, Ownership::ReportOnly { .. }));
    }
    let inventory = [app.clone(), fork];
    let claims = LeftoverClaims::new(ID, &app.path, &inventory);
    let claimant = |by_name| claims.claimant(&items[0].path, by_name);
    assert_eq!(claimant(true).as_deref(), Some("Fork"));
    assert_eq!(claimant(false), None);
}

#[test]
fn a_declared_folder_never_leads_out_of_its_place_or_to_a_vendors_folder() {
    for product in [
        "../Fixture",
        "/Fixture",
        "a/b/Fixture",
        "Google",
        "Google/..",
        "ab/Fixture",
    ] {
        let mac = Mac::new();
        let app = mac.app("X", Some(ID), &[("CrProductDirName", product)]);
        for folder in [
            "Fixture",
            "Application Support/a/b/Fixture",
            "Application Support/ab/Fixture",
        ] {
            mac.folder(folder);
        }
        mac.folder("Application Support/Google/Chrome");
        let items = mac.scan_with(&app, &[]);
        assert!(
            items
                .iter()
                .all(|i| matches!(i.ownership, Ownership::ReportOnly { .. })),
            "{product}: {items:?}"
        );
    }
}

#[test]
fn a_jetbrains_tool_names_its_own_version_folder() {
    let mac = Mac::new();
    for (id, found) in [("com.jetbrains.intellij", 3), ("com.other.intellij", 0)] {
        let app = mac.app("Idea", Some(id), &[]);
        resource(
            &app,
            "product-info.json",
            r#"{"dataDirectoryName": "IntelliJIdea2026.3"}"#,
        );
        for place in PLACES {
            mac.folder(&format!("{place}/JetBrains/IntelliJIdea2026.3"));
            mac.folder(&format!("{place}/JetBrains/IntelliJIdea2025.1"));
        }
        assert_eq!(mac.scan_with(&app, &[]).len(), found, "{id}");
    }
}

#[test]
fn an_electron_updaters_cache_is_found_by_the_name_its_file_gives() {
    let mac = Mac::new();
    let app = mac.app("X", Some(ID), &[]);
    mac.folder("Caches/fixture-updater");
    mac.folder("Application Support/fixture-updater");
    assert!(mac.scan_with(&app, &[]).is_empty());
    for line in ["fixture-updater", "'fixture-updater'"] {
        resource(
            &app,
            "app-update.yml",
            &format!("provider: generic\nupdaterCacheDirName: {line}\n"),
        );
        assert_eq!(names(&mac.scan_with(&app, &[])), ["Caches/fixture-updater"]);
    }
}

#[test]
fn an_electron_updaters_cache_may_lie_inside_its_makers_folder() {
    let mac = Mac::new();
    let app = mac.app("X", Some(ID), &[]);
    mac.folder("Caches/Acme/fixture-updater");
    resource(
        &app,
        "app-update.yml",
        "updaterCacheDirName: Acme/fixture-updater\n",
    );
    assert_eq!(names(&mac.scan_with(&app, &[])), ["Acme/fixture-updater"]);
    // A cleanup row is one folder of Caches, so a path names none.
    assert_eq!(updater_folder(&app.path), None);
}

/// An app that keeps `Acme` and, below it, `Acme/Paint`: moving the first takes
/// the second along, and whatever another app keeps there.
#[test]
fn a_folder_inside_another_is_not_listed_beside_it_and_keeps_it_when_kept() {
    let mac = Mac::new();
    let keys = [("CFBundleName", "Acme"), ("CrProductDirName", "Acme/Paint")];
    let app = mac.app("X", Some(ID), &keys);
    mac.folder("Application Support/Acme/Paint");
    mac.folder("Application Support/Acme/Paint Beta");
    let items = mac.scan_with(&app, &[]);
    assert_eq!(names(&items), ["Application Support/Acme"]);
    assert_eq!(items[0].ownership, Ownership::Named);
    for product in ["Acme/Paint Beta", "Paint"] {
        let other = mac.app("Beta", Some("org.b.App"), &[("CrProductDirName", product)]);
        let items = mac.scan_with(&app, &[other]);
        let outer = items.iter().find(|item| item.path.ends_with("Acme"));
        assert!(
            matches!(outer.unwrap().ownership, Ownership::ReportOnly { .. }),
            "{product}"
        );
    }
}

#[test]
fn a_declared_folder_the_identifier_finds_too_is_listed_once() {
    let mac = Mac::new();
    let app = mac.app("X", Some(ID), &[("CrProductDirName", ID)]);
    mac.folder(&format!("Caches/{ID}"));
    let items = mac.scan_with(&app, &[]);
    assert_eq!(items.len(), 1);
    assert_ne!(items[0].ownership, Ownership::Named);
}

/// APFS finds a folder in any letter case; the item is named as the disk does.
#[test]
fn a_declared_folder_is_nested_whatever_its_letter_case() {
    let mac = Mac::new();
    let keys = [("CFBundleName", "acme"), ("CrProductDirName", "Acme/Paint")];
    let app = mac.app("X", Some(ID), &keys);
    mac.folder("Application Support/acme/paint");
    assert_eq!(
        names(&mac.scan_with(&app, &[])),
        ["Application Support/acme"]
    );
    let other = mac.app("Paint", Some("org.b.App"), &[]);
    let items = mac.scan_with(&app, &[other]);
    assert!(items
        .iter()
        .all(|item| matches!(item.ownership, Ownership::ReportOnly { .. })));
}
