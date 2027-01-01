//! The preview a Clean runs with nobody watching
//! (`clean_preview_unattended`): core picks its items, so what may enter it
//! is decided here. Temp dirs and `FakeTrash` only.

use tiny_core::clean::types::Evidence;

use super::*;

/// The names an unattended preview takes when one plain log and what `other`
/// finds were scanned. `other` gets a folder holding one file, `other`.
fn taken_beside(name: &str, other: impl FnOnce(&Path) -> Fixture) -> Vec<String> {
    taken_beside_in(FfiDeleteMode::Trash, name, other)
}

fn taken_beside_in(
    mode: FfiDeleteMode,
    name: &str,
    other: impl FnOnce(&Path) -> Fixture,
) -> Vec<String> {
    let dir = fixture_dir(name, &[], 0);
    let (logs, others) = (dir.join("logs"), dir.join("others"));
    for (folder, file) in [(&logs, "log"), (&others, "other")] {
        std::fs::create_dir(folder).unwrap();
        std::fs::write(folder.join(file), b"1234").unwrap();
    }
    let providers: Vec<Box<dyn CleanProvider>> = vec![
        Box::new(Fixture::new("user-logs", &logs)),
        Box::new(other(&others)),
    ];
    let session = TestSession::new();
    let discovery = discover(&session, &providers).unwrap();
    assert_eq!(ids(&discovery).len(), 2, "both were found");
    let preview = session
        .clean_preview_unattended(mode, Vec::new())
        .unwrap()
        .unwrap();
    remove(&dir);
    let mut names: Vec<_> = preview
        .items
        .iter()
        .map(|item| item.path.rsplit('/').next().unwrap().to_string())
        .collect();
    names.sort();
    names
}

#[test]
fn a_safe_item_an_app_makes_again_goes_to_the_trash() {
    let dir = fixture_dir("unattended-safe", &["a"], 4);
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Fixture::new("user-logs", &dir))];
    let session = TestSession::new();
    let discovery = discover(&session, &providers).unwrap();

    let preview = session
        .clean_preview_unattended(FfiDeleteMode::Trash, Vec::new())
        .unwrap()
        .unwrap();

    assert_eq!(preview.items.len(), 1);
    assert_eq!(preview.items[0].candidate_id, ids(&discovery)[0]);
    assert!(!preview.items[0].permanent, "it moves to the Trash");
    remove(&dir);
}

#[test]
fn an_item_that_needs_a_look_stays() {
    let taken = taken_beside("unattended-review", |root| Fixture {
        risk: RiskLevel::Review,
        ..Fixture::new("user-caches", root)
    });
    assert_eq!(taken, ["log"]);
}

fn owned(id: &'static str, root: &Path) -> Fixture {
    Fixture {
        risk: RiskLevel::Review,
        evidence: vec![Evidence::OwningApp {
            name: "sccache".into(),
        }],
        ..Fixture::new(id, root)
    }
}

#[test]
fn an_app_cache_with_a_known_owner_goes_although_it_is_rated_review() {
    let taken = taken_beside("unattended-owned", |root| owned("user-caches", root));
    assert_eq!(taken, ["log", "other"]);
}

#[test]
fn an_app_cache_with_facts_but_no_owner_stays() {
    for (name, fact) in [
        ("unattended-no-owner", Evidence::NotGitRepo),
        ("unattended-owner-unknown", Evidence::OwningAppUnknown),
    ] {
        let taken = taken_beside(name, |root| Fixture {
            evidence: vec![fact],
            ..owned("user-caches", root)
        });
        assert_eq!(taken, ["log"], "{name}");
    }
}

/// A vendor's folder says `Google Chrome` for every app's cache inside it.
#[test]
fn a_cache_in_a_vendors_folder_stays_whoever_it_names() {
    let dir = fixture_dir("unattended-vendor", &[], 0);
    let caches = dir.join("Library/Caches");
    for folder in ["Google/Other App", "org.example.App"] {
        std::fs::create_dir_all(caches.join(folder)).unwrap();
        std::fs::write(caches.join(folder).join("cache"), b"1234").unwrap();
    }
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(owned("user-caches", &caches))];
    let session = TestSession::new();
    let discovery = discover(&session, &providers).unwrap();
    assert_eq!(ids(&discovery).len(), 2, "both were found");

    let preview = session
        .clean_preview_unattended(FfiDeleteMode::Trash, Vec::new())
        .unwrap()
        .unwrap();

    let names: Vec<_> = preview
        .items
        .iter()
        .map(|item| item.path.rsplit('/').next().unwrap())
        .collect();
    assert_eq!(names, ["org.example.App"]);
    remove(&dir);
}

/// A log rotated away while the scan still ran must not stop the others.
#[test]
fn an_item_gone_before_the_scan_ended_does_not_stop_the_rest() {
    let dir = fixture_dir("unattended-gone", &["log"], 4);
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Fixture {
        extra: vec![dir.join("rotated")],
        ..Fixture::new("user-logs", &dir)
    })];
    let session = TestSession::new();
    let discovery = discover(&session, &providers).unwrap();
    assert_eq!(ids(&discovery).len(), 2, "the scan listed both");

    let preview = session
        .clean_preview_unattended(FfiDeleteMode::Trash, Vec::new())
        .unwrap()
        .unwrap();

    assert_eq!(preview.items.len(), 1);
    assert!(preview.items[0].path.ends_with("/log"));
    remove(&dir);
}

#[test]
fn a_known_owner_opens_no_other_review_category() {
    let taken = taken_beside("unattended-owned-other", |root| owned("jetbrains", root));
    assert_eq!(taken, ["log"]);
}

#[test]
fn the_persons_own_files_stay_even_when_safe() {
    let taken = taken_beside("unattended-files", |root| {
        Fixture::new("downloads-old", root)
    });
    assert_eq!(taken, ["log"]);
}

#[test]
fn what_comes_back_only_when_the_person_reinstalls_it_stays() {
    for (name, id) in [
        ("unattended-playwright", "playwright"),
        ("unattended-cypress", "cypress"),
        ("unattended-puppeteer", "puppeteer"),
        ("unattended-agent-releases", "agent-releases"),
    ] {
        let taken = taken_beside(name, |root| Fixture::new(id, root));
        assert_eq!(taken, ["log"], "{id}");
    }
}

#[test]
fn what_has_no_way_to_the_trash_stays_and_stops_nothing() {
    let taken = taken_beside("unattended-tool", |root| Fixture {
        desktop: false,
        ..Fixture::new("docker", root)
    });
    assert_eq!(taken, ["log"]);
}

#[test]
fn a_private_looking_item_and_one_no_app_claims_stay() {
    let private = Evidence::Sensitive {
        reason: "recovery codes".into(),
    };
    for (name, doubt) in [
        ("unattended-private", private),
        ("unattended-unclaimed", Evidence::OwningAppUnknown),
    ] {
        let taken = taken_beside(name, |root| Fixture {
            evidence: vec![doubt],
            ..Fixture::new("user-caches", root)
        });
        assert_eq!(taken, ["log"], "{name}");
    }
}

#[test]
fn a_scan_with_nothing_to_take_is_no_error() {
    let dir = fixture_dir("unattended-nothing", &["a"], 4);
    let providers: Vec<Box<dyn CleanProvider>> =
        vec![Box::new(Fixture::new("downloads-old", &dir))];
    let session = TestSession::new();
    discover(&session, &providers).unwrap();

    let preview = session.clean_preview_unattended(FfiDeleteMode::Trash, Vec::new());

    assert!(matches!(preview, Ok(None)), "{preview:?}");
    remove(&dir);
}

#[test]
fn without_a_scan_it_says_so_instead_of_nothing_to_take() {
    let preview = TestSession::new().clean_preview_unattended(FfiDeleteMode::Trash, Vec::new());
    assert!(
        matches!(preview, Err(FfiError::PreviewInvalid { .. })),
        "{preview:?}"
    );
}

#[test]
fn an_item_the_person_keeps_is_nothing_to_take() {
    let dir = fixture_dir("unattended-kept", &["a"], 4);
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Fixture::new("user-logs", &dir))];
    let session = TestSession::new();
    let discovery = discover(&session, &providers).unwrap();
    keep_candidate(&session, &ids(&discovery)[0]);

    let preview = session.clean_preview_unattended(FfiDeleteMode::Trash, Vec::new());

    assert!(matches!(preview, Ok(None)), "{preview:?}");
    remove(&dir);
}

/// One item a scheduled Clean may take (`log`), and one of every kind it may
/// not: a Review item, the person's file, a tool's, a private-looking one, build
/// output, and a safe folder (`holder`) with a Review item inside.
fn every_kind(dir: &Path) -> Vec<Box<dyn CleanProvider>> {
    let at = |folder: &str| dir.join(folder);
    let review = |id, folder: &str| Fixture {
        risk: RiskLevel::Review,
        ..Fixture::new(id, &at(folder))
    };
    vec![
        Box::new(Fixture::new("user-logs", &at("logs"))),
        Box::new(review("user-caches", "review")),
        Box::new(Fixture::new("downloads-old", &at("files"))),
        Box::new(Fixture {
            desktop: false,
            ..Fixture::new("docker", &at("tool"))
        }),
        Box::new(Fixture {
            evidence: vec![Evidence::Sensitive {
                reason: "recovery codes".into(),
            }],
            ..Fixture::new("vscode", &at("private"))
        }),
        Box::new(Fixture::new("rust-targets", &at("build"))),
        Box::new(Fixture::new("jetbrains", &at("outer"))),
        Box::new(review("electron-app-caches", "outer/holder")),
    ]
}

/// Runs the unattended preview of `every_kind` in `mode` and says what each
/// sink was asked to do.
fn steps_of_a_run(name: &str, mode: FfiDeleteMode) -> Vec<String> {
    let dir = fixture_dir(name, &[], 0);
    for file in [
        "logs/log",
        "review/cache",
        "files/file",
        "tool/image",
        "private/codes",
        "build/target",
        "outer/holder/inside",
    ] {
        let path = dir.join(file);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, b"1234").unwrap();
    }
    let session = TestSession::new();
    let discovery = discover(&session, &every_kind(&dir)).unwrap();
    assert_eq!(ids(&discovery).len(), 8, "every kind was found");

    let preview = session
        .clean_preview_unattended(mode, Vec::new())
        .unwrap()
        .unwrap();
    let sinks = FakeTrash::default();
    session
        .remove_clean(
            &preview.preview_id,
            &|_: &CleanOptions| every_kind(&dir),
            &NotRunning,
            &sinks,
            &sinks,
            &sinks,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap();
    remove(&dir);
    sinks.steps()
}

#[test]
fn a_run_moves_only_what_may_go_and_deletes_nothing() {
    let steps = steps_of_a_run("unattended-run", FfiDeleteMode::Trash);
    assert_eq!(steps, ["trash log"]);
}

/// The low-space Clean: the same items and no others, deleted for good.
#[test]
fn a_run_for_good_deletes_only_what_may_go() {
    let steps = steps_of_a_run("unattended-run-for-good", FfiDeleteMode::Permanent);
    assert_eq!(steps, ["delete log"]);
}

#[test]
fn for_good_an_owned_app_cache_goes_and_a_doubted_one_stays() {
    let mode = FfiDeleteMode::Permanent;
    let owner = taken_beside_in(mode, "for-good-owned", |root| owned("user-caches", root));
    assert_eq!(owner, ["log", "other"]);
    let doubted = taken_beside_in(mode, "for-good-unclaimed", |root| Fixture {
        evidence: vec![Evidence::OwningAppUnknown],
        ..owned("user-caches", root)
    });
    assert_eq!(doubted, ["log"]);
}

/// It would only fill the Trash, where it frees nothing, and nothing the
/// person agreed to delete may turn into a move.
#[test]
fn for_good_what_goes_to_the_trash_in_every_mode_stays() {
    let installer = |root: &Path| Fixture::new("macos-installers", root);
    let trash = taken_beside("trash-installer", installer);
    assert_eq!(trash, ["log", "other"]);
    let for_good = taken_beside_in(FfiDeleteMode::Permanent, "for-good-installer", installer);
    assert_eq!(for_good, ["log"]);
}

/// The app tells the person that build output waits for them.
#[test]
fn for_good_xcode_previews_stay() {
    let previews = |root: &Path| Fixture::new("xcode-previews", root);
    let trash = taken_beside("trash-previews", previews);
    assert_eq!(trash, ["log", "other"]);
    let for_good = taken_beside_in(FfiDeleteMode::Permanent, "for-good-previews", previews);
    assert_eq!(for_good, ["log"]);
}

/// A group the person turned off can still be read for a folder around it, so
/// the caller names it and nothing of it goes.
#[test]
fn a_category_to_skip_stays() {
    let dir = fixture_dir("unattended-skipping", &[], 0);
    let (logs, caches) = (dir.join("logs"), dir.join("caches"));
    for (folder, file) in [(&logs, "log"), (&caches, "cache")] {
        std::fs::create_dir(folder).unwrap();
        std::fs::write(folder.join(file), b"1234").unwrap();
    }
    let providers: Vec<Box<dyn CleanProvider>> = vec![
        Box::new(Fixture::new("user-logs", &logs)),
        Box::new(Fixture::new("user-caches", &caches)),
    ];
    let session = TestSession::new();
    discover(&session, &providers).unwrap();

    let skipping = vec!["user-caches".to_string()];
    let both = vec!["user-caches".to_string(), "user-logs".to_string()];
    for mode in [FfiDeleteMode::Trash, FfiDeleteMode::Permanent] {
        let preview = session
            .clean_preview_unattended(mode, skipping.clone())
            .unwrap()
            .unwrap();
        let paths: Vec<_> = preview.items.iter().map(|item| &item.path).collect();
        assert!(
            paths.len() == 1 && paths[0].ends_with("logs/log"),
            "{paths:?}"
        );

        let none = session.clean_preview_unattended(mode, both.clone());
        assert!(none.unwrap().is_none());
    }
    remove(&dir);
}
