//! What gone apps left, moved through the fake `Trash`.

use super::*;
use std::rc::Rc;

use crate::uninstall::{GoneApp, GoneItem, PresentApps};

const PAINT: usize = 0;
const DRAW: usize = 1;

struct Left {
    _root: TempDir,
    home: PathBuf,
    store: ProtectionStore,
    apps: Vec<GoneApp>,
    plan: CheckedLeftovers,
}

impl Left {
    /// `org.acme.Paint` left a container and settings, `net.site.Draw` a container.
    fn new() -> Self {
        let (root, base) = real_tempdir();
        let home = base.join("home");
        let app = |id: &str, below: &[&str]| GoneApp {
            bundle_id: id.into(),
            name: None,
            items: below
                .iter()
                .map(|below| {
                    let path = home.join("Library").join(below);
                    make_dir(&path);
                    GoneItem { path, size: 4 }
                })
                .collect(),
            size: 4 * below.len() as u64,
            last_changed: 0,
        };
        let apps = vec![
            app(
                "org.acme.Paint",
                &["Containers/org.acme.Paint", "Caches/org.acme.Paint"],
            ),
            app("net.site.Draw", &["Containers/net.site.Draw"]),
        ];
        Self {
            plan: CheckedLeftovers::freeze(&apps, &home),
            store: ProtectionStore::at(base.join("store/clean-protection")),
            home,
            apps,
            _root: root,
        }
    }

    fn path(&self, app: usize, item: usize) -> PathBuf {
        self.apps[app].items[item].path.clone()
    }

    fn run_using(
        &self,
        select: &[usize],
        now: &[GoneApp],
        trash: &dyn Trash,
        open_files: &dyn OpenFiles,
        cancel: Option<&AtomicBool>,
    ) -> Result<UninstallReport, UninstallRefusal> {
        let now = Rc::new(StillGone {
            apps: now.to_vec(),
            ..StillGone::default()
        });
        self.run_scanning(select, &|| Ok(now.clone()), trash, open_files, cancel)
    }

    fn run_scanning(
        &self,
        select: &[usize],
        still_gone: &dyn Fn() -> Result<Rc<StillGone>, StopReason>,
        trash: &dyn Trash,
        open_files: &dyn OpenFiles,
        cancel: Option<&AtomicBool>,
    ) -> Result<UninstallReport, UninstallRefusal> {
        let lease = self.store.lease().unwrap();
        let ctx = LeftoversContext {
            home: &self.home,
            trash,
            still_gone,
            open_files,
            cancel,
            progress: None,
            policy: &lease,
        };
        execute_checked_leftovers(&self.plan, &select.iter().copied().collect(), &ctx)
    }

    fn run(&self, select: &[usize], now: &[GoneApp], trash: &dyn Trash) -> UninstallReport {
        self.run_using(select, now, trash, &NoOpenFiles, None)
            .unwrap()
    }
}

/// Says a program uses `path`.
struct Uses(PathBuf);

impl OpenFiles for Uses {
    fn holder_inside(&self, path: &Path) -> Option<String> {
        (path == self.0).then(|| "node".into())
    }
    fn running_from(&self, _path: &Path) -> Running {
        Running::Nobody
    }
    fn held_by(&self, _path: &Path, _names: &[&str]) -> Running {
        Running::Nobody
    }
}

#[test]
fn only_the_selected_apps_items_move() {
    let left = Left::new();
    let trash = TestTrash::new();
    let report = left.run(&[PAINT], &left.apps, &trash);
    assert_eq!(trash.moved(), [left.path(PAINT, 0), left.path(PAINT, 1)]);
    assert_eq!(
        (report.moved_count(), report.bytes_moved_to_trash()),
        (2, 8)
    );
    let indexes: Vec<usize> = report.results.iter().map(|r| r.index).collect();
    assert_eq!(indexes, [0, 1]);
    let trash = TestTrash::new();
    let report = left.run(&[DRAW], &left.apps, &trash);
    assert_eq!(report.results[0].index, 2);
    assert_eq!(trash.moved(), [left.path(DRAW, 0)]);
}

#[test]
fn an_empty_or_unknown_selection_moves_nothing() {
    let left = Left::new();
    let trash = TestTrash::new();
    let run = |select: &[usize]| left.run_using(select, &left.apps, &trash, &NoOpenFiles, None);
    assert_eq!(run(&[]).unwrap_err(), UninstallRefusal::NothingSelected);
    assert_eq!(
        run(&[PAINT, 9]).unwrap_err(),
        UninstallRefusal::UnknownItem(9)
    );
    assert!(trash.moved().is_empty());
}

/// The scan made for the run no longer lists the app (it is back, or was
/// used), or lists other items: all of it stays, and the other app still goes.
#[test]
fn an_app_the_new_scan_sees_differently_keeps_everything() {
    let left = Left::new();
    let mut fewer = left.apps.clone();
    fewer[PAINT].items.pop();
    let mut more = left.apps.clone();
    more[PAINT].items.push(GoneItem {
        path: left.home.join("Library/Logs/org.acme.Paint"),
        size: 1,
    });
    let mut larger = left.apps.clone();
    larger[PAINT].items[0].size += 1;
    let mut used = left.apps.clone();
    used[PAINT].last_changed += 1;
    for now in [vec![left.apps[DRAW].clone()], fewer, more, larger, used] {
        let trash = TestTrash::new();
        let report = left.run(&[PAINT, DRAW], &now, &trash);
        assert_eq!(
            outcomes(&report),
            [
                skipped(SkipReason::Changed),
                skipped(SkipReason::Changed),
                ItemOutcome::MovedToTrash
            ]
        );
        assert_eq!(trash.moved(), [left.path(DRAW, 0)]);
    }
}

/// Finder can hold the first item for minutes: what comes back meanwhile keeps
/// what is left of it, and a scan that then fails ends the run.
#[test]
fn an_app_that_comes_back_during_the_run_keeps_the_rest() {
    let left = Left::new();
    let trash = TestTrash::new();
    let scan = || {
        let back = !trash.moved().is_empty();
        Ok(Rc::new(StillGone {
            apps: if back { Vec::new() } else { left.apps.clone() },
            present: PresentApps::from_ids(back.then_some("org.acme.Paint")),
        }))
    };
    let report = left
        .run_scanning(&[PAINT, DRAW], &scan, &trash, &NoOpenFiles, None)
        .unwrap();
    assert_eq!(
        outcomes(&report),
        [
            ItemOutcome::MovedToTrash,
            skipped(SkipReason::Changed),
            skipped(SkipReason::Changed)
        ]
    );

    let trash = TestTrash::new();
    let failed = StopReason::AppCheckFailed("no Spotlight".into());
    let scan = || match trash.moved().is_empty() {
        true => Ok(Rc::new(StillGone {
            apps: left.apps.clone(),
            ..StillGone::default()
        })),
        false => Err(failed.clone()),
    };
    let report = left
        .run_scanning(&[PAINT, DRAW], &scan, &trash, &NoOpenFiles, None)
        .unwrap();
    assert_eq!(report.stopped, Some(failed));
    assert_eq!(trash.moved(), [left.path(PAINT, 0)]);
    assert_eq!(
        outcomes(&report)[1..],
        [ItemOutcome::NotAttempted, ItemOutcome::NotAttempted]
    );
}

/// A folder with a plain name was the gone app's while nothing went by it. An app
/// of another vendor that takes the name keeps it.
#[test]
fn a_folder_whose_name_is_taken_during_the_run_stays() {
    let mut left = Left::new();
    let folder = left.home.join("Library/Application Support/Paint");
    make_dir(&folder);
    left.apps[PAINT].items.push(GoneItem {
        path: folder,
        size: 4,
    });
    left.plan = CheckedLeftovers::freeze(&left.apps, &left.home);
    for (taken_by, moved) in [("net.other.paint", 1), ("net.other.Draw", 3)] {
        let trash = TestTrash::new();
        let scan = || {
            let taken = !trash.moved().is_empty();
            Ok(Rc::new(StillGone {
                apps: left.apps.clone(),
                present: PresentApps::from_ids(taken.then_some(taken_by)),
            }))
        };
        left.run_scanning(&[PAINT], &scan, &trash, &NoOpenFiles, None)
            .unwrap();
        assert_eq!(trash.moved().len(), moved, "{taken_by}");
    }
}

#[test]
fn a_program_using_one_item_keeps_the_whole_app() {
    let left = Left::new();
    let trash = TestTrash::new();
    let uses = Uses(left.path(PAINT, 1));
    let report = left
        .run_using(&[PAINT, DRAW], &left.apps, &trash, &uses, None)
        .unwrap();
    let in_use = skipped(SkipReason::InUse {
        holder: "node".into(),
    });
    assert_eq!(
        outcomes(&report),
        [in_use.clone(), in_use, ItemOutcome::MovedToTrash]
    );
}

/// Opened once the run is past the check for the whole app.
#[test]
fn an_item_opened_halfway_keeps_the_rest() {
    struct Later<'a>(&'a TestTrash<'a>);
    impl OpenFiles for Later<'_> {
        fn holder_inside(&self, path: &Path) -> Option<String> {
            (path.ends_with("Caches/org.acme.Paint") && !self.0.moved().is_empty())
                .then(|| "node".into())
        }
        fn running_from(&self, _path: &Path) -> Running {
            Running::Nobody
        }
        fn held_by(&self, _path: &Path, _names: &[&str]) -> Running {
            Running::Nobody
        }
    }
    let mut left = Left::new();
    let logs = left.home.join("Library/Logs/org.acme.Paint");
    make_dir(&logs);
    left.apps[PAINT].items.push(GoneItem {
        path: logs,
        size: 4,
    });
    left.plan = CheckedLeftovers::freeze(&left.apps, &left.home);
    let trash = TestTrash::new();
    let report = left
        .run_using(&[PAINT], &left.apps, &trash, &Later(&trash), None)
        .unwrap();
    let in_use = skipped(SkipReason::InUse {
        holder: "node".into(),
    });
    assert_eq!(
        outcomes(&report),
        [ItemOutcome::MovedToTrash, in_use.clone(), in_use]
    );
}

#[test]
fn a_replaced_linked_missing_or_kept_item_stays() {
    let left = Left::new();
    let path = left.path(PAINT, 0);
    fs::rename(&path, path.with_file_name("older")).unwrap();
    make_dir(&path);
    let trash = TestTrash::new();
    let report = left.run(&[PAINT], &left.apps, &trash);
    assert_eq!(outcomes(&report)[0], skipped(SkipReason::Changed));
    assert_eq!(trash.moved(), [left.path(PAINT, 1)]);

    let left = Left::new();
    swap_for_symlink(&left.path(DRAW, 0));
    let trash = TestTrash::new();
    let report = left.run(&[DRAW], &left.apps, &trash);
    assert_eq!(outcomes(&report), [skipped(SkipReason::Symlink)]);

    let left = Left::new();
    swap_for_symlink(&left.home.join("Library/Containers"));
    let report = left.run(&[DRAW], &left.apps, &trash);
    assert_eq!(outcomes(&report), [skipped(SkipReason::OutsideRoots)]);

    let left = Left::new();
    fs::remove_dir_all(left.path(DRAW, 0)).unwrap();
    let report = left.run(&[DRAW], &left.apps, &trash);
    assert_eq!(outcomes(&report), [skipped(SkipReason::Missing)]);

    let left = Left::new();
    {
        let mut lease = left.store.lease().unwrap();
        let revision = lease.snapshot().revision;
        lease
            .add(revision, &left.path(DRAW, 0), RuleScope::Directory)
            .unwrap();
    }
    let report = left.run(&[DRAW], &left.apps, &trash);
    assert!(matches!(
        outcomes(&report)[0],
        ItemOutcome::Skipped(SkipReason::Kept { .. })
    ));
    assert!(trash.moved().is_empty());
}

#[test]
fn stop_and_a_denied_automation_end_the_run() {
    let left = Left::new();
    let cancel = AtomicBool::new(false);
    let mut trash = TestTrash::new();
    trash.after = Box::new(|_| cancel.store(true, Ordering::Release));
    let report = left
        .run_using(
            &[PAINT, DRAW],
            &left.apps,
            &trash,
            &NoOpenFiles,
            Some(&cancel),
        )
        .unwrap();
    assert_eq!(report.stopped, Some(StopReason::Cancelled));
    assert_eq!(
        outcomes(&report),
        [
            ItemOutcome::MovedToTrash,
            ItemOutcome::NotAttempted,
            ItemOutcome::NotAttempted
        ]
    );

    let denied = TrashError::AutomationDenied("no".into());
    let trash = TestTrash::failing("org.acme.Paint", denied);
    let report = left.run(&[PAINT, DRAW], &left.apps, &trash);
    assert_eq!(report.stopped, Some(StopReason::AutomationDenied));
    assert!(matches!(outcomes(&report)[0], ItemOutcome::Failed { .. }));
    assert_eq!(
        outcomes(&report)[1..],
        [ItemOutcome::NotAttempted, ItemOutcome::NotAttempted]
    );
    assert!(trash.moved().is_empty());
}
