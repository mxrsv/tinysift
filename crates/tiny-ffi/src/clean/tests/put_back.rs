//! Put Back over FFI: which items of a run it offers, what each call moves,
//! and what the run says afterwards. Moves go to a `.Trash` in the test's own
//! temp folder.

use std::fs;

use super::*;

/// `downloads/` holding `names`, and a `.Trash` holding `old`.
fn layout(label: &str, names: &[&str]) -> (PathBuf, FakeTrash) {
    let dir = fixture_dir(label, &[], 0);
    for folder in ["downloads", "logs", ".Trash"] {
        fs::create_dir(dir.join(folder)).unwrap();
    }
    for name in names {
        fs::write(dir.join("downloads").join(name), name).unwrap();
    }
    fs::write(dir.join("logs/deleted"), b"1234").unwrap();
    fs::write(dir.join(".Trash/old"), b"1234").unwrap();
    let trash = FakeTrash {
        bin: Some(dir.join(".Trash")),
        moves: true,
        ..FakeTrash::default()
    };
    (dir, trash)
}

fn providers(dir: &Path) -> Vec<Box<dyn CleanProvider>> {
    let trash = Fixture {
        risk: RiskLevel::Destructive,
        desktop: false,
        empties_trash: true,
        extra: vec![dir.join(".Trash")],
        ..Fixture::new("trash", &dir.join("no-such-folder"))
    };
    vec![
        Box::new(Fixture::new("user-logs", &dir.join("logs"))),
        Box::new(Fixture::new("downloads-old", &dir.join("downloads"))),
        Box::new(trash),
    ]
}

/// Scans `dir` and cleans the candidates of `categories`, deleting what
/// Permanent mode deletes.
fn clean(
    session: &TinySession,
    dir: &Path,
    trash: &FakeTrash,
    categories: &[&str],
) -> FfiRemovalReport {
    let options = CleanOptions {
        include_trash: true,
        ..CleanOptions::default()
    };
    let discovery = discover_with(session, &providers(dir), options).unwrap();
    let picked = categories
        .iter()
        .flat_map(|id| candidate_ids(&discovery, id))
        .collect();
    let preview = session
        .clean_preview_with_mode(picked, FfiDeleteMode::Permanent)
        .unwrap();
    let own = dir.to_path_buf();
    session
        .remove_clean(
            &preview.preview_id,
            &move |_: &CleanOptions| providers(&own),
            &NotRunning,
            trash,
            trash,
            trash,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap()
}

/// Each item's name and where the run says it is.
fn places(run: &FfiPutBackRun) -> Vec<(&str, FfiPutBackState)> {
    let mut places: Vec<_> = run
        .items
        .iter()
        .map(|item| (item.path.rsplit('/').next().unwrap(), item.state))
        .collect();
    places.sort_by_key(|(name, _)| *name);
    places
}

fn item<'a>(run: &'a FfiPutBackRun, name: &str) -> &'a str {
    let found = run.items.iter().find(|item| item.path.ends_with(name));
    &found.unwrap().item_id
}

struct Open(&'static str);

impl AppProbe for Open {
    fn probe(&self, name: &str) -> std::result::Result<bool, String> {
        Ok(name == self.0)
    }
}

#[test]
fn a_run_offers_only_what_it_moved_and_puts_it_back() {
    let (dir, trash) = layout("put-back", &["a", "b"]);
    let session = TestSession::new();
    let report = clean(&session, &dir, &trash, &["user-logs", "downloads-old"]);
    assert_eq!((report.deleted_count, report.moved_count), (1, 2));
    let id = report.put_back_run.unwrap();
    let run = session.clean_put_back_run(id.clone()).unwrap();
    assert_eq!(
        places(&run),
        [
            ("a", FfiPutBackState::InTrash),
            ("b", FfiPutBackState::InTrash)
        ],
        "the deleted log is not listed"
    );
    let sizes: u64 = run.items.iter().map(|item| item.size_bytes).sum();
    assert_eq!(sizes, report.bytes_moved_to_trash);

    let a = item(&run, "/a").to_string();
    let first = session
        .put_back_with(&id, std::slice::from_ref(&a), &providers(&dir), &NotRunning)
        .unwrap();
    assert_eq!(first.results.len(), 1);
    assert_eq!(first.results[0].outcome, FfiPutBackOutcome::PutBack);
    assert_eq!(fs::read(dir.join("downloads/a")).unwrap(), b"a");
    assert_eq!(
        places(&first.run),
        [
            ("a", FfiPutBackState::PutBack),
            ("b", FfiPutBackState::InTrash)
        ]
    );

    // Cleaned again and gone from its place: this run never takes it twice.
    fs::remove_file(dir.join("downloads/a")).unwrap();
    let both: Vec<String> = run.items.iter().map(|i| i.item_id.clone()).collect();
    let second = session
        .put_back_with(&id, &both, &providers(&dir), &NotRunning)
        .unwrap();
    assert!(second
        .results
        .iter()
        .all(|r| r.outcome == FfiPutBackOutcome::PutBack));
    assert!(!dir.join("downloads/a").exists());
    assert_eq!(fs::read(dir.join("downloads/b")).unwrap(), b"b");
    remove(&dir);
}

#[test]
fn a_run_that_moved_nothing_offers_nothing() {
    let (dir, trash) = layout("put-back-none", &[]);
    let session = TestSession::new();
    let deleted = clean(&session, &dir, &trash, &["user-logs"]);
    assert_eq!((deleted.deleted_count, deleted.put_back_run), (1, None));
    let emptied = clean(&session, &dir, &trash, &["trash"]);
    assert_eq!((emptied.deleted_count, emptied.put_back_run), (1, None));
    assert_eq!(session.clean_put_back_run("b1".into()), None);
    remove(&dir);
}

/// A run empties the Trash before it moves anything there: its own items stay
/// on offer, an earlier run's are gone.
#[test]
fn emptying_the_trash_ends_earlier_runs_and_not_its_own() {
    let (dir, trash) = layout("put-back-emptied", &["first"]);
    let session = TestSession::new();
    let first = clean(&session, &dir, &trash, &["downloads-old"]);
    fs::write(dir.join("downloads/second"), b"second").unwrap();
    let second = clean(&session, &dir, &trash, &["trash", "downloads-old"]);
    assert_eq!((second.deleted_count, second.moved_count), (1, 1));
    let first = first.put_back_run.unwrap();
    let run = session.clean_put_back_run(first.clone()).unwrap();
    assert_eq!(places(&run), [("first", FfiPutBackState::Gone)]);
    let asked = [item(&run, "/first").to_string()];
    let report = session
        .put_back_with(&first, &asked, &providers(&dir), &NotRunning)
        .unwrap();
    assert_eq!(report.results[0].outcome, FfiPutBackOutcome::NotInTrash);
    let run = session.clean_put_back_run(second.put_back_run.unwrap());
    assert_eq!(
        places(&run.unwrap()),
        [("second", FfiPutBackState::InTrash)]
    );
    remove(&dir);
}

#[test]
fn an_unknown_run_or_item_or_a_busy_session_moves_nothing() {
    let (dir, trash) = layout("put-back-unknown", &["a"]);
    let session = TestSession::new();
    let report = clean(&session, &dir, &trash, &["downloads-old"]);
    let id = report.put_back_run.unwrap();
    let run = session.clean_put_back_run(id.clone()).unwrap();
    let a = item(&run, "/a").to_string();
    let call = |run: &str, items: &[String]| {
        session.put_back_with(run, items, &providers(&dir), &NotRunning)
    };
    assert!(matches!(
        call("b999", std::slice::from_ref(&a)),
        Err(FfiError::InvalidInput { .. })
    ));
    assert!(matches!(
        call(&id, &[a.clone(), "nope".into()]),
        Err(FfiError::InvalidInput { .. })
    ));
    let gate = session.begin().unwrap();
    assert!(matches!(
        call(&id, std::slice::from_ref(&a)),
        Err(FfiError::Busy)
    ));
    assert!(
        session.clean_put_back_run(id.clone()).is_some(),
        "looking needs no gate"
    );
    drop(gate);
    assert!(!dir.join("downloads/a").exists());
    assert_eq!(
        places(&session.clean_put_back_run(id).unwrap()),
        [("a", FfiPutBackState::InTrash)]
    );
    remove(&dir);
}

#[test]
fn an_open_app_keeps_its_item_on_offer() {
    let (dir, trash) = layout("put-back-app", &["a"]);
    let session = TestSession::new();
    let id = clean(&session, &dir, &trash, &["downloads-old"])
        .put_back_run
        .unwrap();
    for item in &mut session.clean_state().put_back[0].kept.items {
        item.trashed.apps = vec!["Slack".into()];
    }
    let run = session.clean_put_back_run(id.clone()).unwrap();
    let a = [item(&run, "/a").to_string()];
    let kept = session
        .put_back_with(&id, &a, &providers(&dir), &Open("Slack"))
        .unwrap();
    assert_eq!(
        kept.results[0].outcome,
        FfiPutBackOutcome::AppRunning {
            app: "Slack".into()
        }
    );
    assert_eq!(places(&kept.run), [("a", FfiPutBackState::InTrash)]);
    let back = session
        .put_back_with(&id, &a, &providers(&dir), &Open("Safari"))
        .unwrap();
    assert_eq!(places(&back.run), [("a", FfiPutBackState::PutBack)]);
    remove(&dir);
}

#[test]
fn an_item_changed_in_the_trash_is_never_called_gone() {
    let (dir, trash) = layout("put-back-changed", &["a"]);
    let session = TestSession::new();
    let id = clean(&session, &dir, &trash, &["downloads-old"])
        .put_back_run
        .unwrap();
    let there = session.clean_state().put_back[0].kept.items[0]
        .trashed
        .moved
        .trashed
        .clone();
    std::fs::write(&there, b"edited while it was in the Trash").unwrap();
    let run = session.clean_put_back_run(id.clone()).unwrap();
    assert_eq!(places(&run), [("a", FfiPutBackState::Replaced)]);
    let a = [item(&run, "/a").to_string()];
    let kept = session
        .put_back_with(&id, &a, &providers(&dir), &NotRunning)
        .unwrap();
    assert_eq!(kept.results[0].outcome, FfiPutBackOutcome::Replaced);
    assert_eq!(places(&kept.run), [("a", FfiPutBackState::Replaced)]);
    assert!(there.exists());
    remove(&dir);
}

#[test]
fn a_session_remembers_its_latest_runs_only() {
    let (dir, trash) = layout("put-back-many", &["a"]);
    let session = TestSession::new();
    let first = clean(&session, &dir, &trash, &["downloads-old"])
        .put_back_run
        .unwrap();
    // As many later ones as fit beside it, then one more.
    let stored = session.clean_state().put_back[0].clone();
    for n in 0..249 {
        let mut later = stored.clone();
        later.kept.id = format!("later-{n}");
        session.clean_state().put_back.push(later);
    }
    assert!(session.clean_put_back_run(first.clone()).is_some());
    std::fs::write(dir.join("downloads/a"), b"another one").unwrap();
    let last = clean(&session, &dir, &trash, &["downloads-old"])
        .put_back_run
        .unwrap();
    assert_eq!(session.clean_state().put_back.len(), 250);
    assert!(
        session.clean_put_back_run(first).is_none(),
        "the oldest goes"
    );
    assert!(session.clean_put_back_run("later-0".into()).is_some());
    assert!(session.clean_put_back_run(last).is_some());
    remove(&dir);
}

/// A later session with the same storage, as after a relaunch.
fn relaunched(dir: &Path) -> TinySession {
    let session = TinySession::default();
    let mut state = session.clean_state();
    state.home_inputs = Some((Some(dir.into()), Some(dir.into())));
    state.protection_dir = Some(dir.join("store/clean-protection"));
    state.keeps_put_back = true;
    drop(state);
    session
}

#[test]
fn past_runs_survive_a_relaunch_and_end_with_the_trash() {
    let (dir, trash) = layout("put-back-kept", &["a", "b"]);
    fs::create_dir(dir.join("store")).unwrap();
    let first = relaunched(&dir);
    let id = clean(&first, &dir, &trash, &["downloads-old"])
        .put_back_run
        .unwrap();
    assert!(dir.join("store/put-back.json").exists());

    let second = relaunched(&dir);
    let runs = second.clean_put_back_runs();
    assert_eq!(runs.len(), 1);
    assert_eq!(runs[0].run_id, id);
    assert_eq!(
        places(&runs[0]),
        [
            ("a", FfiPutBackState::InTrash),
            ("b", FfiPutBackState::InTrash)
        ]
    );
    let a = item(&runs[0], "/a").to_string();
    let report = second
        .put_back_with(&id, std::slice::from_ref(&a), &providers(&dir), &NotRunning)
        .unwrap();
    assert_eq!(report.results[0].outcome, FfiPutBackOutcome::PutBack);
    assert_eq!(
        places(&report.run),
        [
            ("a", FfiPutBackState::PutBack),
            ("b", FfiPutBackState::InTrash)
        ],
        "the row stays and says so"
    );
    assert_eq!(fs::read(dir.join("downloads/a")).unwrap(), b"a");

    let third = relaunched(&dir);
    assert_eq!(
        places(&third.clean_put_back_runs()[0]),
        [("b", FfiPutBackState::InTrash)]
    );
    fs::remove_file(dir.join(".Trash/b")).unwrap();
    assert!(third.clean_put_back_runs().is_empty());
    remove(&dir);
}

#[test]
fn nothing_is_kept_on_disk_unless_the_app_asks() {
    let (dir, trash) = layout("put-back-off", &["a"]);
    fs::create_dir(dir.join("store")).unwrap();
    let session = relaunched(&dir);
    session.clean_keep_put_back(false);
    clean(&session, &dir, &trash, &["downloads-old"]);
    assert!(!dir.join("store/put-back.json").exists());
    assert_eq!(session.clean_put_back_runs().len(), 1, "this session's own");
    assert!(relaunched(&dir).clean_put_back_runs().is_empty());
    remove(&dir);
}

#[test]
fn turned_off_the_file_names_nothing_and_is_not_written_again() {
    let (dir, trash) = layout("put-back-turned-off", &["a"]);
    fs::create_dir(dir.join("store")).unwrap();
    let session = relaunched(&dir);
    clean(&session, &dir, &trash, &["downloads-old"]);
    let file = dir.join("store/put-back.json");
    assert!(fs::read_to_string(&file).unwrap().contains(".Trash"));
    session.clean_keep_put_back(false);
    let empty = fs::read_to_string(&file).unwrap();
    assert!(!empty.contains(".Trash"), "{empty}");
    fs::write(dir.join("downloads/c"), "c").unwrap();
    clean(&session, &dir, &trash, &["downloads-old"]);
    assert_eq!(fs::read_to_string(&file).unwrap(), empty);
    assert_eq!(session.clean_put_back_runs().len(), 2, "still in memory");
    remove(&dir);
}

/// The file forgets what left the Trash; a list on screen does not.
#[test]
fn an_item_that_left_a_listed_run_stays_in_it_and_refuses_nothing() {
    let (dir, trash) = layout("put-back-left", &["a", "b"]);
    fs::create_dir(dir.join("store")).unwrap();
    clean(&relaunched(&dir), &dir, &trash, &["downloads-old"]);
    let session = relaunched(&dir);
    let run = session.clean_put_back_runs().remove(0);
    fs::remove_file(dir.join(".Trash/b")).unwrap();
    session.clean_keep_put_back(true);
    assert!(!fs::read_to_string(dir.join("store/put-back.json"))
        .unwrap()
        .contains(".Trash/b"));
    let all: Vec<String> = run.items.iter().map(|item| item.item_id.clone()).collect();
    let report = session
        .put_back_with(&run.run_id, &all, &providers(&dir), &NotRunning)
        .unwrap();
    assert_eq!(
        places(&report.run),
        [
            ("a", FfiPutBackState::PutBack),
            ("b", FfiPutBackState::Gone)
        ]
    );
    remove(&dir);
}
