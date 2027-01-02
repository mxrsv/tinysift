use std::collections::HashSet;
use std::path::PathBuf;

use anyhow::Result;

use crate::cli::CleanOpts;
use crate::util::{format_bytes, plural};

mod cli_validate;
mod discover;
mod execute;
pub(crate) mod picker;
mod picker_drill;
pub mod providers;
mod report;
pub(super) use report::truncate;
mod types;

use discover::CategoryGroup;
use picker::ActionChoice;
use tiny_core::clean::execute::ReviewExclusion;
use types::CleanAction;

const TRASH_ID: &str = "trash";

pub fn run(opts: crate::cli::CleanOpts) -> Result<()> {
    cli_validate::validate(&opts)?;

    let found = discover::discover(&opts)?;
    for diagnostic in &found.diagnostics {
        eprintln!("{diagnostic}");
    }
    let discovery = found.report;
    let routes = Routes::of(&opts);
    if found.failed {
        // What was read is still worth seeing; only cleaning is refused.
        if !discovery.groups.is_empty() {
            println!("Cleanup candidates (incomplete)");
            println!();
            report::print_summary(&discovery, &found.failed_categories);
            if opts.dry_run {
                let refs: Vec<&CategoryGroup> = discovery.groups.iter().collect();
                report::print_plan(&refs, &routes, &found.failed_categories);
            }
            println!();
        }
        anyhow::bail!(report::incomplete_error(
            &discovery,
            &found.failed_categories,
            &providers::all_providers(&(&opts).into()),
            opts.hard,
        ));
    }

    println!("Cleanup candidates");
    println!();
    report::print_summary(&discovery, &[]);

    if discovery.groups.is_empty() {
        return Ok(());
    }

    if opts.dry_run {
        let refs: Vec<&CategoryGroup> = discovery.groups.iter().collect();
        report::print_plan(&refs, &routes, &[]);
        println!();
        println!("(dry-run — no changes made)");
        return Ok(());
    }

    let selected: Vec<&CategoryGroup> = if opts.yes {
        // -y + --category: skip picker entirely, plan = the named categories.
        discovery.groups.iter().collect()
    } else {
        let indices = picker::pick_categories_grouped(&discovery.groups)?;
        if indices.is_empty() {
            println!("No categories selected.");
            return Ok(());
        }
        indices.into_iter().map(|i| &discovery.groups[i]).collect()
    };

    report::print_plan(&selected, &routes, &[]);

    // Stage 2: optional drill-down. Triggered by --review-paths upfront,
    // or by the `Review paths` action menu entry mid-flow.
    let mut excluded_paths: HashSet<PathBuf> = HashSet::new();
    let mut already_drilled = false;
    if opts.review_paths && !opts.yes {
        excluded_paths = picker::drill_down(&selected)?;
        already_drilled = true;
        if !excluded_paths.is_empty() {
            println!();
            println!("({} path(s) excluded by review)", excluded_paths.len());
        }
    }

    if let Some(warning) = Destination::of(&selected, &excluded_paths, &routes).warning() {
        eprintln!("\n{warning}");
    }

    let action = decide_action(
        &opts,
        &selected,
        &routes,
        &mut excluded_paths,
        &mut already_drilled,
    )?;
    match action {
        CleanAction::DryRun => {
            println!();
            println!("(dry-run — no changes made)");
            Ok(())
        }
        CleanAction::Cancel => {
            println!("Aborted.");
            Ok(())
        }
        CleanAction::Trash | CleanAction::HardDelete => {
            let report = execute::execute(&selected, action, &excluded_paths, &opts)?;
            print_exec_report(&report);
            require_complete(&report)
        }
    }
}

/// Where each category's items can go, by category id. A category in neither
/// set is only reported, or is the Trash itself.
#[derive(Default)]
pub(crate) struct Routes {
    trash: HashSet<&'static str>,
    for_good: HashSet<&'static str>,
}

impl Routes {
    pub(crate) fn of(opts: &CleanOpts) -> Self {
        let mut routes = Self::default();
        for provider in providers::all_providers(&opts.into()) {
            if providers::removed_for_good(provider.as_ref()) {
                routes.for_good.insert(provider.id());
            } else if provider.desktop_trash_paths() && !provider.needs_admin() {
                routes.trash.insert(provider.id());
            }
        }
        routes
    }

    pub(crate) fn for_good(&self, group: &CategoryGroup) -> bool {
        self.for_good.contains(group.id.as_str())
    }

    pub(crate) fn to_trash(&self, group: &CategoryGroup) -> bool {
        self.trash.contains(group.id.as_str())
    }
}

/// What "Move to Trash" means for the items still selected.
pub(crate) struct Destination {
    /// Categories that skip the Trash whichever way they are removed.
    for_good: Vec<String>,
    /// Something selected can go to the Trash, and the run is not refused
    /// for emptying the Trash as well.
    offers_trash: bool,
}

impl Destination {
    fn of(selected: &[&CategoryGroup], excluded: &HashSet<PathBuf>, routes: &Routes) -> Self {
        let left: Vec<&CategoryGroup> = selected
            .iter()
            .copied()
            .filter(|group| left_items(group, excluded).next().is_some())
            .collect();
        Self {
            for_good: left
                .iter()
                .filter(|group| routes.for_good(group))
                .map(|group| group.label.clone())
                .collect(),
            offers_trash: left.iter().any(|g| routes.to_trash(g))
                && !selected.iter().any(|group| group.id == TRASH_ID),
        }
    }

    fn warning(&self) -> Option<String> {
        (!self.for_good.is_empty()).then(|| {
            format!(
                "Warning: these have no Trash and are removed for good: {}.",
                self.for_good.join(", ")
            )
        })
    }

    /// The menu's Trash row, or `None` when it would move nothing there.
    fn trash_choice(&self) -> Option<String> {
        self.offers_trash.then(|| match self.for_good.as_slice() {
            [] => "Move to Trash (recoverable)".into(),
            [only] => format!("Move to Trash, but delete {only} for good"),
            [first, rest @ ..] => format!(
                "Move to Trash, but delete {first} and {} more for good",
                rest.len()
            ),
        })
    }
}

/// The items of `group` the executor will not keep for the review.
fn left_items<'a>(
    group: &'a CategoryGroup,
    excluded: &'a HashSet<PathBuf>,
) -> impl Iterator<Item = &'a types::CleanItem> {
    let review = ReviewExclusion::new(excluded);
    group
        .items
        .iter()
        .filter(move |item| !review.keeps(&item.path))
}

fn decide_action(
    opts: &CleanOpts,
    selected: &[&CategoryGroup],
    routes: &Routes,
    excluded_paths: &mut HashSet<PathBuf>,
    already_drilled: &mut bool,
) -> Result<CleanAction> {
    if opts.yes {
        // Validation already enforced --hard + TINY_CONFIRM_HARD=1 if --hard.
        return Ok(if opts.hard {
            CleanAction::HardDelete
        } else {
            CleanAction::Trash
        });
    }
    let prefer_hard = opts.hard;
    loop {
        let offer_review = !*already_drilled;
        let choice = picker::pick_action_with_review(
            prefer_hard,
            offer_review,
            &Destination::of(selected, excluded_paths, routes),
        )?;
        let action = match choice {
            ActionChoice::Trash => CleanAction::Trash,
            ActionChoice::HardDelete => CleanAction::HardDelete,
            ActionChoice::DryRun => CleanAction::DryRun,
            ActionChoice::Cancel => CleanAction::Cancel,
            ActionChoice::ReviewPaths => {
                *excluded_paths = picker::drill_down(selected)?;
                *already_drilled = true;
                if !excluded_paths.is_empty() {
                    println!();
                    println!("({} path(s) excluded by review)", excluded_paths.len());
                }
                continue;
            }
        };
        if matches!(action, CleanAction::HardDelete) {
            let left = || selected.iter().flat_map(|g| left_items(g, excluded_paths));
            let total = left().fold(0u64, |sum, item| sum.saturating_add(item.size));
            let count = left().count();
            if !picker::confirm_hard_delete(count, total)? {
                return Ok(CleanAction::Cancel);
            }
        }
        return Ok(action);
    }
}

fn print_exec_report(report: &types::ExecReport) {
    println!();
    let removed = report.removed_paths.len();
    println!("✓ removed {}", plural(removed, "path"));
    let requested = report.removal_requested.len();
    if requested > 0 {
        println!(
            "↻ requested removal of {}; the tool finishes it in the background",
            plural(requested, "item")
        );
    }
    let partly = report.partly_removed.len();
    if partly > 0 {
        let freed = report
            .partly_removed
            .iter()
            .fold(0u64, |sum, (_, bytes)| sum.saturating_add(*bytes));
        println!(
            "◐ deleted part of {} path{} for good (about {} freed)",
            partly,
            if partly == 1 { "" } else { "s" },
            format_bytes(freed)
        );
    }
    if !report.failed.is_empty() {
        println!();
        println!("Failures ({}):", report.failed.len());
        for (path, err) in &report.failed {
            println!("  ✗ {}: {}", path.display(), err);
        }
    }
    if let Some(app) = &report.skipped_running_app {
        println!();
        println!(
            "⚠ skipped because {} is running. Quit {} and rerun.",
            app, app
        );
    }
}

fn require_complete(report: &types::ExecReport) -> Result<()> {
    if !report.failed.is_empty() || report.skipped_running_app.is_some() {
        anyhow::bail!("cleanup incomplete; see the per-item report above");
    }
    Ok(())
}

#[cfg(test)]
mod outcome_tests {
    use super::*;
    #[test]
    fn partial_and_refused_cleanup_are_command_failures() {
        let failed = types::ExecReport {
            failed: vec![(PathBuf::from("/fixture"), "refused".into())],
            ..Default::default()
        };
        assert!(require_complete(&failed).is_err());
        let running = types::ExecReport {
            skipped_running_app: Some("Fixture".into()),
            ..Default::default()
        };
        assert!(require_complete(&running).is_err());
        assert!(require_complete(&types::ExecReport::default()).is_ok());
    }
}

#[cfg(test)]
pub(crate) mod destination_tests {
    use super::*;
    use types::{CleanItem, RiskLevel};

    pub fn routes() -> Routes {
        Routes {
            trash: HashSet::from(["user-logs"]),
            for_good: HashSet::from(["conda-cache", "rustup-toolchains"]),
        }
    }

    /// One item at `/x/<id>`.
    pub fn group(id: &str) -> CategoryGroup {
        CategoryGroup {
            seen: Default::default(),
            id: id.into(),
            label: id.into(),
            risk: RiskLevel::Review,
            items: vec![CleanItem {
                category_id: id.into(),
                category_label: id.into(),
                path: PathBuf::from(format!("/x/{id}")),
                size: 1,
                risk: RiskLevel::Review,
                evidence: Vec::new(),
            }],
            total_size: 1,
        }
    }

    fn of(ids: &[&str], unticked: &[&str]) -> Destination {
        let groups: Vec<CategoryGroup> = ids.iter().map(|id| group(id)).collect();
        let unticked = unticked.iter().map(|id| PathBuf::from(format!("/x/{id}")));
        let selected: Vec<&CategoryGroup> = groups.iter().collect();
        Destination::of(&selected, &unticked.collect(), &routes())
    }

    fn row(ids: &[&str], unticked: &[&str]) -> Option<String> {
        of(ids, unticked).trash_choice()
    }

    /// conda and rustup were offered under "Move to Trash (recoverable)".
    #[test]
    fn the_trash_row_promises_recovery_only_when_all_of_it_goes_there() {
        let conda_named = "Move to Trash, but delete conda-cache for good";
        assert_eq!(
            row(&["user-logs"], &[]).unwrap(),
            "Move to Trash (recoverable)"
        );
        assert_eq!(
            row(&["user-logs", "conda-cache"], &[]).unwrap(),
            conda_named
        );
        let all = ["user-logs", "conda-cache", "rustup-toolchains"];
        assert_eq!(
            row(&all, &[]).unwrap(),
            "Move to Trash, but delete conda-cache and 1 more for good"
        );
        assert_eq!(row(&all, &["rustup-toolchains"]).unwrap(), conda_named);
        let warning = of(&all, &[]).warning().unwrap();
        assert!(warning.contains("conda-cache, rustup-toolchains"));
        assert_eq!(of(&["user-logs"], &[]).warning(), None);
    }

    #[test]
    fn no_trash_row_when_nothing_would_go_there() {
        // A reported-only category cannot go there either.
        for ids in [
            &["conda-cache"][..],
            &["conda-cache", "ollama-models"],
            &["ollama-models"],
            &["trash"],
            // The executor refuses the whole run when the Trash is in it.
            &["trash", "user-logs"],
        ] {
            assert_eq!(row(ids, &[]), None, "{ids:?}");
        }
        assert_eq!(row(&["user-logs", "conda-cache"], &["user-logs"]), None);
    }

    /// The real providers: conda and rustup have no Trash, logs do, a model
    /// `sift` only lists has neither.
    #[test]
    fn routes_follow_the_providers() {
        let opts = CleanOpts {
            dry_run: true,
            yes: false,
            hard: false,
            category: Vec::new(),
            include_review: false,
            include_destructive: false,
            review_paths: false,
            idle_days: 30,
        };
        let routes = Routes::of(&opts);
        for id in ["conda-cache", "rustup-toolchains"] {
            assert!(routes.for_good(&group(id)) && !routes.trash.contains(id));
        }
        assert!(routes.trash.contains("user-logs"));
        for id in ["ollama-models", "trash", "system-simulator-caches"] {
            assert!(!routes.for_good(&group(id)) && !routes.trash.contains(id));
        }
    }
}
