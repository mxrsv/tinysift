//! A page's own Clean scan (`clean_discover_page`, independent page scans
//! IS1): it runs beside Smart Clean's, keeps a result of its own, and writes
//! still wait for every scan (IS2).

use super::*;

fn page_scan(
    session: &TinySession,
    page: FfiCleanPage,
    categories: &[&str],
    providers: &[Box<dyn CleanProvider>],
) -> Result<FfiDiscovery, FfiError> {
    let options = CleanOptions {
        category: categories.iter().map(|c| c.to_string()).collect(),
        ..CleanOptions::default()
    };
    session.discover_clean_scoped(
        page.into(),
        options,
        providers,
        &NotRunning,
        &tiny_core::clean::open_files::NoOpenFiles,
        &CancellationToken::default(),
        &Progress::default(),
    )
}

fn logs(root: &Path) -> Vec<Box<dyn CleanProvider>> {
    vec![Box::new(Fixture::new("logs", root))]
}

#[test]
fn a_page_scan_runs_while_smart_clean_scans_and_each_keeps_its_own_results() {
    let dir = fixture_dir("page-beside", &["a", "b"], 1);
    let session = TestSession::new();
    let home = ids(&discover(&session, &logs(&dir)).unwrap());
    let home_preview = session.clean_preview(home.clone()).unwrap();

    // Smart Clean's scan holds its slot; each page's scan still runs.
    let smart_clean = session.begin_scan(ScanSlot::Clean).unwrap();
    let projects =
        ids(&page_scan(&session, FfiCleanPage::Projects, &["logs"], &logs(&dir)).unwrap());
    let browsers =
        ids(&page_scan(&session, FfiCleanPage::Browsers, &["logs"], &logs(&dir)).unwrap());
    drop(smart_clean);

    assert_eq!(projects.len(), 2);
    assert!(projects
        .iter()
        .all(|id| !home.contains(id) && !browsers.contains(id)));
    // Neither page scan replaced Smart Clean's result or its preview.
    let rebuilt = session.clean_preview(home.clone()).unwrap();
    assert_eq!(rebuilt.items.len(), home_preview.items.len());
    // A page's candidates preview from the page's own result.
    let page_preview = session.clean_preview(projects.clone()).unwrap();
    assert_eq!(page_preview.items.len(), 2);
    // A Smart Clean rescan leaves the page's result alone.
    discover(&session, &logs(&dir)).unwrap();
    assert!(session.clean_preview(projects).is_ok());
    remove(&dir);
}

#[test]
fn a_page_scan_waits_for_its_own_slot_and_for_writes() {
    let dir = fixture_dir("page-gate", &["a"], 1);
    let session = TestSession::new();
    {
        let _same = session.begin_scan(ScanSlot::CleanProjects).unwrap();
        let busy = page_scan(&session, FfiCleanPage::Projects, &["logs"], &logs(&dir));
        assert!(matches!(busy, Err(FfiError::Busy)), "{busy:?}");
    }
    {
        let _write = session.begin().unwrap();
        let busy = page_scan(&session, FfiCleanPage::Browsers, &["logs"], &logs(&dir));
        assert!(matches!(busy, Err(FfiError::Busy)), "{busy:?}");
    }
    remove(&dir);
}

#[test]
fn a_write_still_waits_while_a_page_scans() {
    let dir = fixture_dir("page-write", &["a"], 1);
    let session = TestSession::new();
    let found = ids(&page_scan(&session, FfiCleanPage::Projects, &["logs"], &logs(&dir)).unwrap());
    let preview = session.clean_preview(found).unwrap();
    let trash = FakeTrash::default();
    let token = CancellationToken::default();
    {
        let _scanning = session.begin_scan(ScanSlot::CleanBrowsers).unwrap();
        let busy = execute(&session, &preview.preview_id, &dir, &trash, &token);
        assert!(matches!(busy, Err(FfiError::Busy)), "{busy:?}");
    }
    let report = execute(&session, &preview.preview_id, &dir, &trash, &token).unwrap();
    assert_eq!(report.moved_count, 1);
    remove(&dir);
}

#[test]
fn a_page_scan_must_name_its_categories() {
    let dir = fixture_dir("page-all", &["a"], 1);
    let session = TestSession::new();
    let refused = page_scan(&session, FfiCleanPage::Projects, &[], &logs(&dir));
    assert!(
        matches!(refused, Err(FfiError::InvalidInput { .. })),
        "{refused:?}"
    );
    remove(&dir);
}
