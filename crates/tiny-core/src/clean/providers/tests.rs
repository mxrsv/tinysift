use super::*;

#[test]
fn every_known_category_has_family() {
    for id in known_category_ids() {
        // Must not panic. Result discarded; coverage is what we test.
        let _ = category_family(id);
    }
}

#[test]
fn family_id_and_label_stable() {
    assert_eq!(Family::Dev.id(), "dev");
    assert_eq!(Family::UserStorage.id(), "user-storage");
    assert_eq!(Family::System.id(), "system");
    assert_eq!(Family::Dev.label(), "Dev caches");
    assert_eq!(Family::UserStorage.label(), "User storage");
    assert_eq!(Family::System.label(), "System leftovers");
}

/// Deliberate desktop decision for every category. A new provider fails
/// this test until it is added here, so eligibility is never implicit.
const DESKTOP_TRASH: &[(&str, Option<ReportOnly>)] = &[
    ("user-logs", None),
    ("xcode-derived", None),
    ("user-caches", None),
    ("electron-app-caches", None),
    ("app-offline-data", None),
    ("sandbox-caches", None),
    ("group-caches", None),
    ("xcode-archives", None),
    ("xcode-devicesupport", None),
    ("xcode-previews", None),
    ("xcode-caches", None),
    ("cargo", None),
    ("npm", None),
    ("npx-packages", None),
    // Runs `pnpm store prune`, not a per-path move.
    ("pnpm", Some(ReportOnly::NotPerPathTrash)),
    ("yarn", None),
    // Runs `uv cache prune`, not a per-path move. Without uv its folder is
    // moved (`uv_leaves_by_path_only_when_it_is_not_found`).
    ("uv", Some(ReportOnly::NotPerPathTrash)),
    // Run `bun pm cache rm` / `pip3 cache purge`, not a per-path move.
    ("bun-cache", Some(ReportOnly::NotPerPathTrash)),
    ("pip-cache", Some(ReportOnly::NotPerPathTrash)),
    ("puppeteer", None),
    ("playwright", None),
    ("cypress", None),
    ("huggingface", None),
    ("lmstudio-models", None),
    // Removal is `ollama rm`, which asks the local server (AM6).
    ("ollama-models", Some(ReportOnly::NotPerPathTrash)),
    ("codex-runtimes", None),
    ("codex-releases", None),
    ("agent-releases", None),
    ("agent-transcripts", None),
    ("agent-logs", None),
    ("node-modules", None),
    ("python-caches", None),
    ("rust-targets", None),
    ("build-folders", None),
    ("gradle-maven", None),
    ("jetbrains", None),
    ("vscode", None),
    ("ios-simulators", None),
    // Runs `xcrun simctl delete <udid>`, not a per-path move.
    ("simulator-devices", Some(ReportOnly::NotPerPathTrash)),
    // Root-owned: no unprivileged route; the app deletes them as
    // administrator, the CLI refuses them (no sudo).
    (
        "system-simulator-caches",
        Some(ReportOnly::NeedsAdministrator),
    ),
    // Runs `xcrun simctl runtime delete`, not a per-path move.
    ("simulator-runtimes", Some(ReportOnly::NotPerPathTrash)),
    // Without Xcode only System Settings > General > Storage removes
    // them; TinySift never changes /System/Library/AssetsV2.
    (
        "simulator-runtime-images",
        Some(ReportOnly::XcodeNotInstalled),
    ),
    ("android-sdk", None),
    ("go-cache", None),
    ("dev-tool-caches", None),
    // Runs `conda clean --all --yes`, not a per-path move.
    ("conda-cache", Some(ReportOnly::NotPerPathTrash)),
    ("nvm-versions", None),
    // Runs `rustup toolchain uninstall <name>`, not a per-path move.
    ("rustup-toolchains", Some(ReportOnly::NotPerPathTrash)),
    // Runs `brew cleanup --prune=30`, not a per-path move.
    ("homebrew", Some(ReportOnly::NotPerPathTrash)),
    // Runs `docker image prune` / `docker builder prune`, not a per-path move.
    ("docker", Some(ReportOnly::NotPerPathTrash)),
    // Destructive: `docker volume prune` deletes container data.
    ("docker-volumes", Some(ReportOnly::Destructive)),
    ("downloads-old", None),
    ("screenshots-old", None),
    ("mail-attachments", None),
    ("device-updates", None),
    ("macos-installers", None),
    ("streaming-caches", None),
    ("chat-caches", None),
    ("browser-caches", None),
    ("browser-offline-data", None),
    ("browser-profiles", None),
    ("quarantine", None),
    ("crash-reports", None),
    // Folder names are matched against bundle IDs, so live data such as
    // `Code` (VS Code) or `AddressBook` is flagged as orphaned.
    ("app-orphans", Some(ReportOnly::UnreliableMatch)),
    // Destructive: `tmutil deletelocalsnapshots` and Empty Trash.
    ("time-machine-local", Some(ReportOnly::Destructive)),
    ("font-quicklook-caches", None),
    // Never moved or deleted path by path; the app may empty it as a
    // whole when it asks for the row (`desktop_empties_trash`).
    ("trash", Some(ReportOnly::Destructive)),
];

#[test]
fn every_category_has_a_deliberate_desktop_decision() {
    let decided: Vec<&str> = DESKTOP_TRASH.iter().map(|(id, _)| *id).collect();
    assert_eq!(decided, known_category_ids());
    let runner: Arc<dyn CommandRunner> =
        Arc::new(crate::runner::test_support::MockRunner::new().with_which("uv"));
    let providers = all_providers_with(&crate::options::CleanOptions::default(), runner);
    assert_eq!(providers.len(), DESKTOP_TRASH.len());
    for provider in providers {
        let expected = DESKTOP_TRASH
            .iter()
            .find(|(id, _)| *id == provider.id())
            .map(|(_, value)| *value);
        assert_eq!(
            Some(desktop_report_only(provider.as_ref())),
            expected,
            "{}",
            provider.id()
        );
    }
}

/// uv is the one category whose route depends on its tool being there.
#[test]
fn uv_leaves_by_path_only_when_it_is_not_found() {
    use crate::runner::test_support::MockRunner;
    let routes = |runner: MockRunner| {
        let uv = dev_caches::UvCache::with_runner(Arc::new(runner));
        (desktop_report_only(&uv), removed_for_good(&uv))
    };
    assert_eq!(routes(MockRunner::new()), (None, false));
    assert_eq!(
        routes(MockRunner::new().with_which("uv")),
        (Some(ReportOnly::NotPerPathTrash), true)
    );
}

/// `sift clean` must not offer these as recoverable, `conda-cache` and
/// `rustup-toolchains` included. Report-only categories are absent: nothing
/// of theirs is removed.
#[test]
fn categories_whose_tool_removes_for_good_are_named() {
    let runner: Arc<dyn CommandRunner> =
        Arc::new(crate::runner::test_support::MockRunner::new().with_which("uv"));
    let providers = all_providers_with(&crate::options::CleanOptions::default(), runner);
    let for_good: Vec<&str> = providers
        .iter()
        .filter(|p| removed_for_good(p.as_ref()))
        .map(|p| p.id())
        .collect();
    assert_eq!(
        for_good,
        [
            "pnpm",
            "uv",
            "bun-cache",
            "pip-cache",
            "simulator-devices",
            "simulator-runtimes",
            "conda-cache",
            "rustup-toolchains",
            "homebrew",
            "docker",
            "docker-volumes",
            "time-machine-local",
        ]
    );
}

#[test]
fn only_the_trash_can_be_emptied_from_the_desktop() {
    let runner: Arc<dyn CommandRunner> = Arc::new(crate::runner::test_support::MockRunner::new());
    let providers = all_providers_with(&crate::options::CleanOptions::default(), runner);
    let emptied: Vec<&str> = providers
        .iter()
        .filter(|p| p.desktop_empties_trash())
        .map(|p| p.id())
        .collect();
    assert_eq!(emptied, ["trash"]);
}

#[test]
fn every_category_states_why_its_items_are_candidates() {
    let runner: Arc<dyn CommandRunner> = Arc::new(crate::runner::test_support::MockRunner::new());
    let opts = crate::options::CleanOptions {
        idle_days: 45,
        ..Default::default()
    };
    let providers = all_providers_with(&opts, runner);
    let ids: Vec<&str> = providers.iter().map(|p| p.id()).collect();
    assert_eq!(ids, known_category_ids());
    for provider in &providers {
        let reason = provider.inclusion_reason();
        assert!(!reason.trim().is_empty(), "{} has no reason", provider.id());
    }
    let reason_of = |id: &str| {
        providers
            .iter()
            .find(|p| p.id() == id)
            .unwrap()
            .inclusion_reason()
    };
    for idle in [
        "node-modules",
        "rust-targets",
        "python-caches",
        "downloads-old",
    ] {
        assert!(
            reason_of(idle).contains("45 days"),
            "{idle} names its threshold"
        );
    }
}

/// A per-path provider that would let the desktop move its items.
struct NeedsAdmin;

impl CleanProvider for NeedsAdmin {
    fn id(&self) -> &'static str {
        "needs-admin"
    }
    fn label(&self) -> &'static str {
        "needs-admin"
    }
    fn inclusion_reason(&self) -> String {
        "fixture".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Safe
    }
    fn discover(&self, _: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        Ok(Vec::new())
    }
    fn execute(&self, _: &[CleanItem], _: ExecAction) -> Result<ExecReport> {
        panic!("never executed")
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn needs_admin(&self) -> bool {
        true
    }
}

#[test]
fn a_category_that_needs_admin_has_no_unprivileged_desktop_route() {
    assert_eq!(
        desktop_report_only(&NeedsAdmin),
        Some(ReportOnly::NeedsAdministrator)
    );
}

#[test]
fn per_path_app_gates_name_the_owning_app() {
    let h = std::path::PathBuf::from(std::env::var_os("HOME").unwrap());
    let browser = browser_caches::BrowserCaches::new();
    let chrome = h.join("Library/Application Support/Google/Chrome/Default/Cache");
    assert_eq!(browser.item_apps(&chrome), vec!["Google Chrome"]);
    assert!(browser.item_apps(Path::new("/elsewhere")).len() > 1);
    let caches = user_caches::UserCaches::with_runner(Arc::new(
        crate::runner::test_support::MockRunner::new(),
    ));
    assert_eq!(
        caches.item_apps(&h.join("Library/Caches/com.apple.Safari")),
        vec!["Safari"]
    );
    assert_eq!(
        xcode::XcodeDerivedData.item_apps(Path::new("/x")),
        vec!["Xcode", "xcodebuild"]
    );
}

#[test]
fn cargo_guard_refuses_everything_but_the_pinned_cache_dirs() {
    // Exercises the guard only; no execute or Trash path runs.
    let h = std::path::PathBuf::from(std::env::var_os("HOME").unwrap());
    let cargo = dev_caches::CargoCache;
    for pinned in ["registry/cache", "registry/src", "git/db", "git/checkouts"] {
        assert!(cargo.check_item(&h.join(".cargo").join(pinned)).is_ok());
    }
    for other in [".cargo/bin", ".cargo/credentials.toml", ".cargo", ".rustup"] {
        assert!(cargo.check_item(&h.join(other)).is_err(), "{other}");
    }
}

#[test]
fn every_category_says_how_its_items_come_back() {
    for id in known_category_ids() {
        assert!(comes_back(id).is_some(), "{id}");
    }
    assert_eq!(comes_back("not-a-category"), None);
}

/// Deliberate desktop section for every category. A new provider fails
/// this test until it is added here, so build output never lands in
/// Rebuilt just because `comes_back` says a build restores it.
const SECTIONS: &[(&str, Section)] = &[
    ("user-logs", Section::Rebuilt),
    ("xcode-derived", Section::Rebuilt),
    ("user-caches", Section::Rebuilt),
    ("electron-app-caches", Section::Rebuilt),
    // Can hold pages saved for offline reading, as a browser's.
    ("app-offline-data", Section::YourFiles),
    ("sandbox-caches", Section::Rebuilt),
    ("group-caches", Section::Rebuilt),
    ("xcode-archives", Section::YourFiles),
    ("xcode-devicesupport", Section::Rebuilt),
    ("xcode-previews", Section::Rebuilt),
    ("xcode-caches", Section::Rebuilt),
    ("cargo", Section::Rebuilt),
    ("npm", Section::Rebuilt),
    ("npx-packages", Section::Rebuilt),
    ("pnpm", Section::Rebuilt),
    ("yarn", Section::Rebuilt),
    ("uv", Section::Rebuilt),
    ("bun-cache", Section::Rebuilt),
    ("pip-cache", Section::Rebuilt),
    ("puppeteer", Section::Rebuilt),
    ("playwright", Section::Rebuilt),
    ("cypress", Section::Rebuilt),
    ("huggingface", Section::Rebuilt),
    ("lmstudio-models", Section::Rebuilt),
    ("ollama-models", Section::Rebuilt),
    ("codex-runtimes", Section::Rebuilt),
    ("codex-releases", Section::Rebuilt),
    ("agent-releases", Section::Rebuilt),
    // A conversation is the only copy: Trash in every mode (I1).
    ("agent-transcripts", Section::YourFiles),
    ("agent-logs", Section::Rebuilt),
    ("node-modules", Section::BuildOutput),
    // Keeps its idle rule on the desktop too (`all_build_output` does not
    // reach it), so it is not listed per project like build output.
    ("python-caches", Section::Rebuilt),
    ("rust-targets", Section::BuildOutput),
    ("build-folders", Section::BuildOutput),
    ("gradle-maven", Section::Rebuilt),
    ("jetbrains", Section::Rebuilt),
    ("vscode", Section::Rebuilt),
    ("ios-simulators", Section::Rebuilt),
    ("simulator-devices", Section::Rebuilt),
    ("system-simulator-caches", Section::Rebuilt),
    ("simulator-runtimes", Section::Rebuilt),
    ("simulator-runtime-images", Section::Rebuilt),
    ("android-sdk", Section::Rebuilt),
    ("go-cache", Section::Rebuilt),
    ("dev-tool-caches", Section::Rebuilt),
    ("conda-cache", Section::Rebuilt),
    ("nvm-versions", Section::Rebuilt),
    ("rustup-toolchains", Section::Rebuilt),
    ("homebrew", Section::Rebuilt),
    ("docker", Section::Rebuilt),
    ("docker-volumes", Section::YourFiles),
    ("downloads-old", Section::YourFiles),
    ("screenshots-old", Section::YourFiles),
    ("mail-attachments", Section::YourFiles),
    // Finder and the App Store download them again.
    ("device-updates", Section::Rebuilt),
    ("macos-installers", Section::Rebuilt),
    ("streaming-caches", Section::Rebuilt),
    ("chat-caches", Section::Rebuilt),
    ("browser-caches", Section::Rebuilt),
    // Can hold files saved for offline reading, which nothing recreates.
    ("browser-offline-data", Section::YourFiles),
    ("browser-profiles", Section::Rebuilt),
    ("quarantine", Section::Rebuilt),
    ("crash-reports", Section::Rebuilt),
    ("app-orphans", Section::YourFiles),
    ("time-machine-local", Section::YourFiles),
    ("font-quicklook-caches", Section::Rebuilt),
    ("trash", Section::YourFiles),
];

#[test]
fn every_category_has_a_deliberate_desktop_section() {
    let decided: Vec<&str> = SECTIONS.iter().map(|(id, _)| *id).collect();
    assert_eq!(
        decided,
        known_category_ids(),
        "every category needs a deliberate section in SECTIONS"
    );
    for (id, section) in SECTIONS {
        assert_eq!(category_section(id), Some(*section), "{id}");
    }
    assert_eq!(category_section("not-a-category"), None);
}

#[test]
fn only_the_desktop_option_lists_every_projects_build_output() {
    let runner: Arc<dyn CommandRunner> = Arc::new(crate::runner::test_support::MockRunner::new());
    let labels = |all_build_output| {
        let opts = crate::options::CleanOptions {
            all_build_output,
            ..Default::default()
        };
        all_providers_with(&opts, runner.clone())
            .into_iter()
            .filter(|p| matches!(p.id(), "node-modules" | "rust-targets" | "build-folders"))
            .map(|p| (p.label(), p.risk()))
            .collect::<Vec<_>>()
    };
    assert_eq!(
        labels(false),
        [
            ("node_modules (idle)", RiskLevel::Review),
            ("Rust target/ (idle)", RiskLevel::Review),
            ("Build folders (idle)", RiskLevel::Review)
        ]
    );
    assert_eq!(
        labels(true),
        [
            ("node_modules", RiskLevel::Review),
            ("Rust target/", RiskLevel::Review),
            ("Build folders", RiskLevel::Review)
        ]
    );
}

/// CA1: each build output description states the days chosen, 7 by default.
#[test]
fn build_output_descriptions_state_the_days_chosen() {
    let runner: Arc<dyn CommandRunner> = Arc::new(crate::runner::test_support::MockRunner::new());
    let reasons = |opts: crate::options::CleanOptions| {
        all_providers_with(&opts, runner.clone())
            .into_iter()
            .filter(|p| matches!(p.id(), "node-modules" | "rust-targets" | "build-folders"))
            .map(|p| p.inclusion_reason())
            .collect::<Vec<_>>()
    };
    let desktop = |build_output_safe_days| crate::options::CleanOptions {
        all_build_output: true,
        build_output_safe_days,
        ..Default::default()
    };
    let by_default = reasons(crate::options::CleanOptions {
        all_build_output: true,
        ..Default::default()
    });
    assert_eq!(by_default, reasons(desktop(7)));
    for days in [7, 14, 30] {
        let stated = reasons(desktop(days));
        assert_eq!(stated.len(), 3);
        for reason in stated {
            assert!(
                reason.ends_with(&format!("uncommitted changes for {days} days")),
                "{reason}"
            );
        }
    }
}

#[test]
#[should_panic(expected = "unknown category id")]
fn category_family_panics_on_unknown() {
    let _ = category_family("definitely-not-a-category");
}

#[test]
fn tool_ids_are_owned_by_exactly_the_expected_provider() {
    let providers = all_providers_with(
        &crate::options::CleanOptions::default(),
        Arc::new(crate::runner::test_support::MockRunner::new()),
    );
    for (owner, path) in [
        ("docker", "<docker:images>"),
        ("homebrew", "<homebrew:cleanup>"),
        ("docker-volumes", "<docker:volumes>"),
        (
            "time-machine-local",
            "<tmutil:com.apple.TimeMachine.2025-01-01-000000.local>",
        ),
        (
            "simulator-runtimes",
            "<simulator-runtime:0A8C5D2E-1111-4A1B-8C2D-3E4F5A6B7C8D>",
        ),
    ] {
        for provider in &providers {
            assert_eq!(
                provider.owns_tool_id(Path::new(path)),
                provider.id() == owner,
                "{}: {path}",
                provider.id()
            );
        }
    }
    for provider in providers {
        for malformed in [
            "relative/file",
            "<simulator-runtime:../../Documents>",
            "<tmutil:com.apple.TimeMachine.../../x.local>",
        ] {
            assert!(!provider.owns_tool_id(Path::new(malformed)));
        }
    }
}

/// A temporary home folder holding `dirs`, removed when dropped. Its path is
/// resolved (`/var` is a symlink on macOS), as a real home folder is.
fn home_with(dirs: &[&str]) -> (tempfile::TempDir, std::path::PathBuf) {
    let tmp = tempfile::tempdir().unwrap();
    let home = std::fs::canonicalize(tmp.path()).unwrap();
    for dir in dirs {
        std::fs::create_dir_all(home.join(dir)).unwrap();
    }
    (tmp, home)
}

#[test]
fn search_roots_cover_project_and_agent_folders_that_exist() {
    let (_tmp, home) = home_with(&[
        "Documents",
        "Code",
        "scratch",
        "conductor/workspaces",
        "orca/workspaces",
        ".codex/worktrees",
        ".superset/worktrees",
        ".t3/worktrees",
    ]);
    let rel: Vec<_> = project_roots::dev_search_roots_in(&home)
        .into_iter()
        .map(|r| r.strip_prefix(&home).unwrap().to_path_buf())
        .collect();
    let expected: Vec<std::path::PathBuf> = [
        "Documents",
        "Code",
        "scratch",
        "conductor/workspaces",
        "orca/workspaces",
        ".codex/worktrees",
        ".superset/worktrees",
        ".t3/worktrees",
    ]
    .iter()
    .map(Into::into)
    .collect();
    assert_eq!(rel, expected);
}

#[test]
fn search_roots_skip_files_and_missing_folders() {
    let (_tmp, home) = home_with(&["Documents", "conductor"]);
    std::fs::write(home.join("scratch"), b"not a folder").unwrap();
    assert_eq!(
        project_roots::dev_search_roots_in(&home),
        [home.join("Documents")]
    );
}

/// A symlinked root is never walked, so it must not hide the real folder it
/// points at, wherever that folder sits in the list.
#[test]
fn a_symlinked_root_is_left_out_and_its_target_kept() {
    let (_tmp, home) = home_with(&["Code", "Documents/scratch"]);
    let link = |target: &str, name: &str| {
        std::os::unix::fs::symlink(home.join(target), home.join(name)).unwrap()
    };
    link("Code", "Projects");
    link("Documents/scratch", "scratch");
    link(".", "Workspace");
    assert_eq!(
        project_roots::dev_search_roots_in(&home),
        [home.join("Documents"), home.join("Code")]
    );
}

/// Clean refuses an item below a symlinked folder, so a root reached through
/// one is not searched.
#[test]
fn an_agent_root_under_a_symlinked_folder_is_left_out() {
    let (_tmp, home) = home_with(&["Documents", "dotfiles/codex/worktrees"]);
    std::os::unix::fs::symlink(home.join("dotfiles/codex"), home.join(".codex")).unwrap();
    assert!(home.join(".codex/worktrees").is_dir());
    assert_eq!(
        project_roots::dev_search_roots_in(&home),
        [home.join("Documents")]
    );
}

/// Only folders below the home folder are checked: a home path that passes
/// through a symlink (`/var` on macOS) keeps its roots, as before.
#[test]
fn a_home_reached_through_a_symlink_keeps_its_roots() {
    let tmp = tempfile::tempdir().unwrap();
    std::fs::create_dir_all(tmp.path().join("scratch")).unwrap();
    assert_eq!(
        project_roots::dev_search_roots_in(tmp.path()),
        [tmp.path().join("scratch")]
    );
}

#[test]
fn a_folder_scan_builds_only_the_build_output_providers_walking_that_folder() {
    use crate::options::CleanOptions;
    let runner: Arc<dyn CommandRunner> = Arc::new(crate::runner::test_support::MockRunner::new());
    let folder = std::env::temp_dir().join("tiny-folder-scope-root");
    let opts = CleanOptions {
        root: Some(folder.clone()),
        ..CleanOptions::default()
    };
    let ids: Vec<&str> = all_providers_with(&opts, runner.clone())
        .iter()
        .map(|p| p.id())
        .collect();
    assert_eq!(ids, FOLDER_CATEGORY_IDS);
    assert_eq!(search_roots(&opts), vec![folder]);
    // Every folder category is a known one, in the canonical order.
    let known: Vec<&str> = known_category_ids()
        .iter()
        .copied()
        .filter(|id| FOLDER_CATEGORY_IDS.contains(id))
        .collect();
    assert_eq!(known, FOLDER_CATEGORY_IDS);
    // Without a folder nothing changes: every provider, the home's project folders.
    let whole = CleanOptions::default();
    assert_eq!(
        all_providers_with(&whole, runner).len(),
        known_category_ids().len()
    );
    assert_eq!(search_roots(&whole), dev_search_roots());
}

#[test]
fn a_folder_scan_stays_out_of_library_hidden_folders_and_packages() {
    use std::path::Path;
    let home = Path::new("/Users/alice");
    for open in [
        "",
        "clients/acme",
        "Documents/web",
        "LibraryProjects/app",
        "scratch/try",
    ] {
        assert!(
            folder_scan_allowed(home, &home.join(open)),
            "{open} was refused"
        );
    }
    for refused in [
        "Library",
        "Library/Python/3.13",
        "library/Application Support",
        ".vscode/extensions",
        ".cursor",
        ".codex/worktrees/app",
        ".x/y/z",
    ] {
        assert!(
            !folder_scan_allowed(home, &home.join(refused)),
            "{refused} was taken"
        );
    }
    assert!(!folder_scan_allowed(home, Path::new("/Applications")));

    // A package, as macOS sees one: the folder itself or one above it.
    let real = std::env::temp_dir().join(format!("tiny-folder-scan-{}", std::process::id()));
    let inside_app = real.join("tools/Tool.app/Contents/Resources");
    std::fs::create_dir_all(&inside_app).unwrap();
    assert!(folder_scan_allowed(&real, &real.join("tools")));
    assert!(!folder_scan_allowed(&real, &real.join("tools/Tool.app")));
    assert!(!folder_scan_allowed(&real, &inside_app));
    std::fs::remove_dir_all(&real).unwrap();
}
