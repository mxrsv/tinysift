use super::super::*;
use crate::clean::test_support::*;

fn layout(label: &str) -> PathBuf {
    let dir = fixture_dir(label, &[], 0);
    for (folder, name, bytes) in [
        ("logs", "a", 40_000usize),
        ("targets", "t", 80_000),
        ("downloads", "d", 20_000),
    ] {
        std::fs::create_dir(dir.join(folder)).unwrap();
        std::fs::write(dir.join(folder).join(name), vec![7u8; bytes]).unwrap();
    }
    dir
}

fn providers(dir: &Path) -> Vec<Box<dyn CleanProvider>> {
    vec![
        Box::new(Fixture::new("user-logs", &dir.join("logs"))),
        Box::new(Fixture::new("rust-targets", &dir.join("targets"))),
        Box::new(Fixture::new("downloads-old", &dir.join("downloads"))),
    ]
}

fn id_of(discovery: &FfiDiscovery, category: &str) -> String {
    discovery
        .categories
        .iter()
        .find(|c| c.id == category)
        .and_then(|c| c.candidates.first())
        .map(|c| c.id.clone())
        .unwrap()
}

/// The project holding the scanned target folder, at its real path: `clean_goal` matches the
/// Projects result by path, since the Projects page scans into a slot of its own.
fn project_of(discovery: &FfiDiscovery, sleeping: bool) -> FfiProject {
    let id = id_of(discovery, "rust-targets");
    let path = discovery
        .categories
        .iter()
        .flat_map(|c| &c.candidates)
        .find(|c| c.id == id)
        .map(|c| c.path.clone())
        .unwrap();
    FfiProject {
        root: "/p/a".into(),
        name: "a".into(),
        git_root: None,
        outputs: vec![FfiProjectOutput {
            candidate_id: Some(id),
            path,
            kind: "target".into(),
            size_bytes: 80_000,
            kept_reason: None,
            in_use_by: None,
            unticked: None,
        }],
        total_bytes: 80_000,
        last_activity_at: Some(1),
        activity_source: FfiActivitySource::Commit,
        sleeping,
        activity_proven: true,
        linked_worktree: false,
    }
}

#[test]
fn the_goal_stages_ids_whose_preview_frees_exactly_its_figure() {
    let dir = layout("goal-equal");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let all = ids(&discovery);
    let projects = Some(vec![project_of(&discovery, true)]);
    let goal = session
        .clean_goal(
            1,
            all.clone(),
            vec![],
            FfiDeleteMode::Permanent,
            projects.clone(),
        )
        .unwrap();
    // The free logs come first and reach one byte on their own.
    assert_eq!(goal.candidate_ids, [id_of(&discovery, "user-logs")]);
    let big = session
        .clean_goal(u64::MAX, all, vec![], FfiDeleteMode::Permanent, projects)
        .unwrap();
    assert_eq!(
        big.candidate_ids,
        [
            id_of(&discovery, "user-logs"),
            id_of(&discovery, "rust-targets")
        ]
    );
    assert!(!big
        .candidate_ids
        .contains(&id_of(&discovery, "downloads-old")));
    assert_eq!(big.shortfall_bytes, u64::MAX - big.sure_bytes);
    let preview = session
        .clean_preview_with_mode(big.candidate_ids, FfiDeleteMode::Permanent)
        .unwrap();
    assert_eq!(preview.bytes_to_free, big.sure_bytes);
    remove(&dir);
}

#[test]
fn without_a_projects_result_build_output_does_not_count() {
    let dir = layout("goal-no-projects");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let goal = session
        .clean_goal(
            u64::MAX,
            ids(&discovery),
            vec![],
            FfiDeleteMode::Permanent,
            None,
        )
        .unwrap();
    assert!(goal.projects_missing);
    assert_eq!(goal.candidate_ids, [id_of(&discovery, "user-logs")]);
    remove(&dir);
}

#[test]
fn trash_mode_counts_nothing_and_a_kept_path_is_never_picked() {
    let dir = layout("goal-kept");
    let session = TestSession::new();
    let discovery = discover(&session, &providers(&dir)).unwrap();
    let trash = session
        .clean_goal(1, ids(&discovery), vec![], FfiDeleteMode::Trash, None)
        .unwrap();
    assert!(trash.trash_mode && trash.candidate_ids.is_empty());
    assert!(trash.after_trash_bytes > 0);
    let seen = session.clean_protection().unwrap();
    let logs = id_of(&discovery, "user-logs");
    session.clean_keep(logs, revision(&seen)).unwrap();
    let goal = session
        .clean_goal(1, ids(&discovery), vec![], FfiDeleteMode::Permanent, None)
        .unwrap();
    assert!(goal.candidate_ids.is_empty(), "{goal:?}");
    remove(&dir);
}

#[test]
fn only_what_the_page_offers_or_ticked_is_picked() {
    let dir = layout("goal-among");
    let session = TestSession::new();
    // Nothing ticked: a download the page offers is taken, one it does not offer is not.
    let list: Vec<Box<dyn CleanProvider>> = vec![
        Box::new(Fixture::new("user-logs", &dir.join("logs"))),
        Box::new(Fixture::new("npm", &dir.join("targets"))),
        Box::new(Fixture::new("cargo", &dir.join("downloads"))),
    ];
    let discovery = discover(&session, &list).unwrap();
    let npm = id_of(&discovery, "npm");
    let ask = |ticked: Vec<String>, among: Vec<String>| {
        session
            .clean_goal(u64::MAX, ticked, among, FfiDeleteMode::Permanent, None)
            .unwrap()
    };
    assert!(ask(vec![], vec![]).candidate_ids.is_empty());
    let goal = ask(vec![], vec![npm.clone()]);
    assert_eq!(goal.candidate_ids, std::slice::from_ref(&npm));
    assert_eq!(goal.beyond_default_categories, ["npm"]);
    // Offering an unticked item that no download brings back still picks nothing of it.
    let logs = id_of(&discovery, "user-logs");
    assert_eq!(ask(vec![], ids(&discovery)).candidate_ids.len(), 2);
    assert!(!ask(vec![], ids(&discovery)).candidate_ids.contains(&logs));
    assert_eq!(ask(vec![logs.clone()], vec![]).candidate_ids, [logs]);
    remove(&dir);
}
