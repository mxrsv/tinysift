use crate::util::{format_bytes, plural};

use super::discover::{CategoryGroup, DiscoveryReport};
use super::providers::{desktop_report_only, CleanProvider};
use super::types::{CleanItem, Evidence};
use super::Routes;

const PATH_PREVIEW_LIMIT: usize = 20;

/// `failed` is `CliDiscovery::failed_categories`: a listed category among
/// them was read in part, so its sizes are lower bounds, as in `sift scan`.
/// The report does not say which of its paths was the one.
fn size(bytes: u64, lower_bound: bool) -> String {
    if lower_bound {
        format!("≥ {}", format_bytes(bytes))
    } else {
        format_bytes(bytes)
    }
}

fn in_part(group: &CategoryGroup, failed: &[(String, String)]) -> bool {
    failed.iter().any(|(id, _)| *id == group.id)
}

/// Why nothing is cleaned after a scan that could not read everything, and
/// what can be: a category read in full, named alone. One whose items `sift`
/// lists but never takes (`providers`, `hard`) is no example of that, nor is
/// one that runs a tool or empties the Trash: those cannot be undone.
pub fn incomplete_error(
    report: &DiscoveryReport,
    failed: &[(String, String)],
    providers: &[Box<dyn CleanProvider>],
    hard: bool,
) -> String {
    let takes = |group: &CategoryGroup| {
        providers.iter().any(|provider| {
            provider.id() == group.id
                && desktop_report_only(provider.as_ref()).is_none()
                && !(hard
                    && group
                        .items
                        .iter()
                        .any(|item| provider.hard_delete_refusal(item).is_some()))
        })
    };
    let stopped = "cleanup discovery incomplete; no cleanup was started";
    match report
        .groups
        .iter()
        .find(|group| !in_part(group, failed) && takes(group))
    {
        Some(whole) => format!(
            "{stopped}. To clean a category that was read in full, name it, for example: --category {}",
            whole.id
        ),
        None => stopped.to_string(),
    }
}

pub fn print_summary(report: &DiscoveryReport, failed: &[(String, String)]) {
    if report.groups.is_empty() {
        println!("(no cleanup candidates discovered)");
    } else {
        for group in &report.groups {
            println!(
                "  {:<28} {:>10}   {}   ({})",
                truncate(&group.label, 28),
                size(group.total_size, in_part(group, failed)),
                pad_badge(group.risk.badge()),
                plural(group.items.len(), "item"),
            );
        }
        let grand: u64 = report.groups.iter().map(|g| g.total_size).sum();
        println!();
        println!("  Total: {}", size(grand, !failed.is_empty()));
    }
    if !report.skipped_running.is_empty() {
        println!();
        for (cat, app) in &report.skipped_running {
            println!(
                "  ⚠ skipped {} — {} is running. Quit {} and rerun.",
                cat, app, app
            );
        }
    }
}

pub fn print_plan(groups: &[&CategoryGroup], routes: &Routes, failed: &[(String, String)]) {
    println!();
    println!("== Cleanup plan ==");
    let mut grand = 0u64;
    for group in groups {
        println!();
        println!(
            "[{}] {} — {} ({}){}",
            group.id,
            group.label,
            size(group.total_size, in_part(group, failed)),
            plural(group.items.len(), "item"),
            if routes.for_good(group) {
                ", no Trash: removed for good"
            } else {
                ""
            },
        );
        for item in group.items.iter().take(PATH_PREVIEW_LIMIT) {
            let note = item_note(item)
                .map(|n| format!("  {n}"))
                .unwrap_or_default();
            println!(
                "  {:>10}  {}{note}",
                size(item.size, in_part(group, failed)),
                item.path.display()
            );
        }
        if group.items.len() > PATH_PREVIEW_LIMIT {
            println!("  ... and {} more", group.items.len() - PATH_PREVIEW_LIMIT);
        }
        grand = grand.saturating_add(group.total_size);
    }
    println!();
    println!("Grand total: {}", size(grand, !failed.is_empty()));
}

fn pad_badge(badge: &str) -> String {
    format!("{:<11}", badge)
}

pub fn truncate(s: &str, max: usize) -> String {
    if s.chars().count() <= max {
        s.to_string()
    } else {
        let mut out: String = s.chars().take(max - 1).collect();
        out.push('…');
        out
    }
}

/// What an item whose path names no file is, e.g. `iOS 26.0.1 (23A8464)`
/// for a simulator runtime image.
pub(super) fn item_note(item: &CleanItem) -> Option<String> {
    item.evidence.iter().find_map(|evidence| match evidence {
        Evidence::SimulatorRuntime {
            identifier,
            version,
            build,
        } => {
            // `com.apple.CoreSimulator.SimRuntime.iOS-26-0` -> `iOS`
            let runtime = identifier.rsplit('.').next().unwrap_or(identifier);
            let platform = runtime.split('-').next().unwrap_or(runtime);
            Some(format!("{platform} {version} ({build})"))
        }
        _ => None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use tiny_core::clean::types::RiskLevel;

    fn item(evidence: Vec<Evidence>) -> CleanItem {
        CleanItem {
            category_id: "simulator-runtimes".into(),
            category_label: "Unused simulator runtimes".into(),
            path: "<simulator-runtime:1732E568-CE24-44BA-B87A-12934CCCC76F>".into(),
            size: 0,
            risk: RiskLevel::Review,
            evidence,
        }
    }

    #[test]
    fn simulator_runtimes_are_named_beside_their_placeholder() {
        let runtime = Evidence::SimulatorRuntime {
            identifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-0".into(),
            version: "26.0.1".into(),
            build: "23A8464".into(),
        };
        assert_eq!(
            item_note(&item(vec![runtime])).as_deref(),
            Some("iOS 26.0.1 (23A8464)")
        );
        assert_eq!(item_note(&item(vec![Evidence::NotGitRepo])), None);
        assert_eq!(item_note(&item(Vec::new())), None);
    }

    #[test]
    fn the_category_named_after_an_incomplete_scan_is_one_sift_takes() {
        let group = |id: &str| {
            let mut item = item(Vec::new());
            item.category_id = id.into();
            CategoryGroup {
                id: id.into(),
                label: id.into(),
                risk: RiskLevel::Review,
                items: vec![item],
                total_size: 1,
                seen: Default::default(),
            }
        };
        let named = |ids: &[&str], hard: bool| {
            let report = DiscoveryReport {
                groups: ids.iter().map(|id| group(id)).collect(),
                skipped_running: Vec::new(),
            };
            let failed = [("node-modules".to_string(), "unreadable".to_string())];
            let providers = super::super::providers::all_providers(
                &tiny_core::options::CleanOptions::default(),
            );
            incomplete_error(&report, &failed, &providers, hard)
                .split_once("--category ")
                .map(|(_, id)| id.to_string())
        };
        let refused = [
            "node-modules",
            "trash",
            "system-simulator-caches",
            "ollama-models",
            "simulator-runtime-images",
            "app-orphans",
        ];
        assert_eq!(named(&refused, false), None);
        let mut with_one = refused.to_vec();
        with_one.extend(["macos-installers", "rust-targets"]);
        assert_eq!(named(&with_one, false).as_deref(), Some("macos-installers"));
        assert_eq!(named(&with_one, true).as_deref(), Some("rust-targets"));
    }
}
