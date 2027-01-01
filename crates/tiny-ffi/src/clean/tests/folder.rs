//! Smart Clean on one folder (folder-scope spec FS1–FS3, FS10): only the
//! build-output categories, walked from the folder with today's rules; the
//! folder checked before anything is scanned; the result kept apart from the
//! home's, with the same preview and removal. Temp dirs, fake runners and
//! `FakeTrash` only.

use std::sync::Arc;

use tiny_core::clean::open_files::NoOpenFiles;
use tiny_core::clean::providers::FOLDER_CATEGORY_IDS;

use super::build_output::{candidate, project, Git, NoTools};
use super::*;

/// A temp home the session trusts, with its own saved-rules store. Each test
/// names its own `label`: `fixture_dir` alone can hand two tests started in
/// the same microsecond one folder.
fn session_with_home(label: &str) -> (TestSession, PathBuf) {
    let session = TestSession::new();
    let home = fixture_dir(label, &[], 0);
    session.clean_state().home_inputs = Some((Some(home.clone()), Some(home.clone())));
    (session, home)
}

/// The desktop's options: Review categories, every project's build output.
fn desktop() -> CleanOptions {
    CleanOptions {
        include_review: true,
        all_build_output: true,
        ..CleanOptions::default()
    }
}

fn scan_folder(
    session: &TinySession,
    root: &Path,
    runner: Arc<dyn CommandRunner>,
) -> Result<FfiDiscovery, FfiError> {
    session.discover_clean_in_holding(
        &root.to_string_lossy(),
        desktop(),
        runner,
        &NotRunning,
        &NoOpenFiles,
        &CancellationToken::default(),
        &Progress::default(),
    )
}

fn listed(discovery: &FfiDiscovery, path: &Path) -> bool {
    let path = path.to_string_lossy();
    discovery
        .categories
        .iter()
        .flat_map(|c| &c.candidates)
        .any(|c| c.path == path)
}

/// `<root>/<name>/package.json`, 40 days old, naming `dist` as its output,
/// beside `dist/`.
fn dist_project(root: &Path, name: &str) -> PathBuf {
    let dir = root.join(name);
    std::fs::create_dir_all(dir.join("dist")).unwrap();
    std::fs::write(dir.join("dist/i.js"), b"x").unwrap();
    let manifest = dir.join("package.json");
    std::fs::write(&manifest, br#"{"main": "dist/i.js"}"#).unwrap();
    let when = SystemTime::now() - Duration::from_secs(40 * 86_400);
    std::fs::File::open(&manifest)
        .unwrap()
        .set_modified(when)
        .unwrap();
    dir.join("dist")
}

#[test]
fn a_folder_outside_the_project_folders_lists_its_build_output_by_todays_rules() {
    let (session, home) = session_with_home("folder-outside-roots");
    // Not one of the home's project folders (`Documents`, `Projects`, ...).
    let root = home.join("clients/acme");
    let web = project(&root, "web", "package.json", "node_modules", 40);
    let engine = project(&root, "engine", "Cargo.toml", "target", 40);
    let lib = dist_project(&root, "lib");
    // A default project folder outside the chosen one is not walked.
    let elsewhere = project(&home.join("Documents"), "other", "Cargo.toml", "target", 40);

    let discovery = scan_folder(&session, &root, Arc::new(NoTools)).unwrap();
    for category in &discovery.categories {
        assert!(
            FOLDER_CATEGORY_IDS.contains(&category.id.as_str()),
            "{} ran on a folder",
            category.id
        );
    }
    for path in [&web, &engine, &lib] {
        // Outside git, build output is offered for review, saying why.
        let found = candidate(&discovery, path);
        assert_eq!(found.risk, FfiRisk::Review, "{path:?}");
        assert!(
            found.evidence.contains(&FfiEvidence::NotGitRepo),
            "{path:?}: {:?}",
            found.evidence
        );
    }
    assert!(!listed(&discovery, &elsewhere));
    remove(&home);
}

#[test]
fn a_folder_in_git_follows_the_idle_rule_and_its_removal_is_unchanged() {
    let (session, home) = session_with_home("folder-in-git");
    let root = home.join("work/clients");
    std::fs::create_dir_all(&root).unwrap();
    std::fs::create_dir(root.join(".git")).unwrap();
    // Git says every project's last commit is 30 days old and its tree clean.
    let target = project(&root, "crate", "Cargo.toml", "target", 40);
    let discovery = scan_folder(&session, &root, Arc::new(Git::untracked())).unwrap();
    let found = candidate(&discovery, &target);
    assert_eq!(found.risk, FfiRisk::Safe);

    // The removal rebuilds the providers from the folder scan's own options.
    let preview = session.clean_preview(vec![found.id.clone()]).unwrap();
    assert_eq!(preview.items.len(), 1);
    let factory = |stored: &CleanOptions| {
        assert_eq!(stored.root.as_deref(), Some(root.as_path()));
        all_providers_with(stored, Arc::new(Git::untracked()))
    };
    let trash = FakeTrash::default();
    let report = session
        .execute_clean(
            &preview.preview_id,
            &factory,
            &NotRunning,
            &trash,
            &CancellationToken::default(),
            &Progress::default(),
        )
        .unwrap();
    assert_eq!(outcomes(&report), vec![FfiItemOutcome::MovedToTrash]);
    assert_eq!(*trash.moved.lock().unwrap(), vec![target]);
    remove(&home);
}

#[test]
fn a_folder_is_checked_before_anything_is_scanned() {
    let (session, home) = session_with_home("folder-checked");
    let inside = home.join("dev/app");
    std::fs::create_dir_all(&inside).unwrap();
    project(&inside, "web", "package.json", "node_modules", 40);
    std::fs::write(home.join("notes.txt"), b"x").unwrap();
    let link = home.join("to-app");
    std::os::unix::fs::symlink(&inside, &link).unwrap();
    let outside = home.parent().unwrap().to_path_buf();

    for root in [
        outside.clone(),
        home.join("missing"),
        home.join("notes.txt"),
        link,
        PathBuf::from("dev/app"),
    ] {
        let result = scan_folder(&session, &root, Arc::new(NoTools));
        assert!(
            matches!(result, Err(FfiError::InvalidInput { .. })),
            "{root:?} was taken: {result:?}"
        );
    }
    assert!(session.clean_state().folder.discovery.is_none());
    // The folder itself is taken.
    assert!(scan_folder(&session, &inside, Arc::new(NoTools)).is_ok());
    remove(&home);
}

#[test]
fn tool_folders_and_apps_are_never_a_folder_scan() {
    let (session, home) = session_with_home("folder-tools");
    // An editor's extension and a language's packages: their build output
    // never comes back once removed (FS15).
    let extension = home.join(".vscode/extensions/gitlens");
    project(&extension, "dist", "package.json", "node_modules", 40);
    let packages = home.join("Library/Python/3.13/lib/python/site-packages/click/__pycache__");
    std::fs::create_dir_all(&packages).unwrap();
    std::fs::write(packages.join("core.pyc"), vec![0u8; 40]).unwrap();
    let app = home.join("Applications/Tool.app");
    project(
        &app.join("Contents/Resources"),
        "ui",
        "package.json",
        "node_modules",
        40,
    );
    for root in [
        home.join(".vscode"),
        extension.clone(),
        home.join("Library"),
        home.join("Library/Python"),
        home.join("library/Python"),
        home.join(".x/y"),
        home.join(".codex/worktrees"),
        app.clone(),
        app.join("Contents/Resources"),
    ] {
        std::fs::create_dir_all(&root).unwrap();
        let result = scan_folder(&session, &root, Arc::new(NoTools));
        assert!(
            matches!(result, Err(FfiError::NotProjectFolder { .. })),
            "{root:?} was taken: {result:?}"
        );
    }
    assert!(session.clean_state().folder.discovery.is_none());
    remove(&home);
}

#[test]
fn a_folder_scan_steps_over_an_app_inside_it() {
    let (session, home) = session_with_home("folder-app-inside");
    let root = home.join("clients");
    let web = project(&root, "web", "package.json", "node_modules", 40);
    // An app copied into the folder: its bundled projects are its own.
    let bundled = project(
        &root.join("Tool.app/Contents/Resources"),
        "ui",
        "package.json",
        "node_modules",
        40,
    );
    let discovery = scan_folder(&session, &root, Arc::new(NoTools)).unwrap();
    assert!(listed(&discovery, &web), "the project is listed");
    assert!(!listed(&discovery, &bundled), "nothing inside the app is");
    remove(&home);
}

#[test]
fn a_folder_scan_keeps_the_home_results_and_their_preview() {
    let (session, home) = session_with_home("folder-keeps-home");
    let logs = home.join("Library/Logs");
    std::fs::create_dir_all(&logs).unwrap();
    for name in ["a.log", "b.log"] {
        std::fs::write(logs.join(name), vec![b'x'; 64]).unwrap();
    }
    let providers: Vec<Box<dyn CleanProvider>> = vec![Box::new(Fixture::new("logs", &logs))];
    let whole = discover(&session, &providers).unwrap();
    let home_ids = ids(&whole);
    let home_preview = session.clean_preview(vec![home_ids[0].clone()]).unwrap();

    let root = home.join("dev");
    let web = project(&root, "web", "package.json", "node_modules", 40);
    let folder = scan_folder(&session, &root, Arc::new(NoTools)).unwrap();
    let web_id = candidate(&folder, &web).id.clone();
    assert!(!listed(&folder, &logs.join("a.log")));

    // Each scan answers for its own candidates.
    let protection = session.clean_protection().unwrap();
    assert_eq!(protection.discovery_id, Some(whole.discovery_id.clone()));
    let in_folder = session.clean_folder_protection().unwrap();
    assert_eq!(in_folder.discovery_id, Some(folder.discovery_id.clone()));
    // One preview names one scan's candidates.
    assert!(matches!(
        session.clean_preview(vec![web_id.clone(), home_ids[1].clone()]),
        Err(FfiError::PreviewInvalid { .. })
    ));
    let folder_preview = session.clean_preview(vec![web_id.clone()]).unwrap();
    assert_ne!(folder_preview.preview_id, home_preview.preview_id);

    // The home's preview was neither replaced nor made stale.
    let trash = FakeTrash::default();
    let report = execute(
        &session,
        &home_preview.preview_id,
        &logs,
        &trash,
        &CancellationToken::default(),
    )
    .unwrap();
    assert_eq!(outcomes(&report), vec![FfiItemOutcome::MovedToTrash]);

    // Back to the whole home: the folder's results go, the home's stay.
    session.clean_discard_folder();
    assert!(matches!(
        session.clean_preview(vec![web_id]),
        Err(FfiError::PreviewInvalid { .. })
    ));
    assert_eq!(
        session.clean_folder_protection().unwrap().discovery_id,
        None
    );
    assert!(session.clean_preview(vec![home_ids[1].clone()]).is_ok());
    remove(&home);
}

#[test]
fn a_second_folder_scan_replaces_only_the_first_folders_results() {
    let (session, home) = session_with_home("folder-second-scan");
    let first = project(&home.join("a"), "web", "package.json", "node_modules", 40);
    let second = project(&home.join("b"), "web", "package.json", "node_modules", 40);
    let one = scan_folder(&session, &home.join("a"), Arc::new(NoTools)).unwrap();
    let first_id = candidate(&one, &first).id.clone();
    let two = scan_folder(&session, &home.join("b"), Arc::new(NoTools)).unwrap();
    assert!(!listed(&two, &first));
    assert!(listed(&two, &second));
    assert!(matches!(
        session.clean_preview(vec![first_id]),
        Err(FfiError::PreviewInvalid { .. })
    ));
    // No home scan ran, and none was made.
    assert_eq!(session.clean_protection().unwrap().discovery_id, None);
    remove(&home);
}

#[test]
fn a_folder_left_alone_is_listed_nowhere_in_a_scan() {
    let (session, home) = session_with_home("folder-left-out");
    let root = home.join("clients/acme");
    let web = project(&root, "web", "package.json", "node_modules", 40);
    let engine = project(&root, "engine", "Cargo.toml", "target", 40);
    let lib = dist_project(&root, "lib");

    // One project, and one left-out folder inside another's output, which
    // removing that output would carry away.
    std::fs::create_dir_all(lib.join("keep")).unwrap();
    session
        .set_left_out_folders(vec![
            root.join("web").to_string_lossy().into_owned(),
            lib.join("keep").to_string_lossy().into_owned(),
        ])
        .unwrap();
    let discovery = scan_folder(&session, &root, Arc::new(NoTools)).unwrap();
    assert!(listed(&discovery, &engine));
    assert!(!listed(&discovery, &web));
    assert!(!listed(&discovery, &lib));

    // A new list drops what the old one had listed: neither an item nor a
    // preview of it can run.
    let id = candidate(&discovery, &engine).id.clone();
    session.clean_preview(vec![id.clone()]).unwrap();
    session.set_left_out_folders(Vec::new()).unwrap();
    assert!(matches!(
        session.clean_preview(vec![id]),
        Err(FfiError::PreviewInvalid { .. })
    ));
    let discovery = scan_folder(&session, &root, Arc::new(NoTools)).unwrap();
    for path in [&web, &engine, &lib] {
        assert!(listed(&discovery, path), "{path:?}");
    }
    remove(&home);
}
