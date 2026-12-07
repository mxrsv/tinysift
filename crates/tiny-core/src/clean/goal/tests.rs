use super::*;
use crate::clean::providers::{
    comes_back, item_trash_only, known_category_ids, trash_in_every_mode,
};
use crate::clean::types::RiskLevel;
use std::path::PathBuf;

fn cand(key: &str, category: &str, size: u64, preselected: bool) -> GoalCandidate {
    GoalCandidate {
        key: key.into(),
        item: CleanItem {
            category_id: category.into(),
            category_label: category.into(),
            path: PathBuf::from(format!("/Users/x/{key}")),
            size,
            risk: RiskLevel::Safe,
            evidence: vec![],
        },
        tool: None,
        preselected,
        held: false,
        kept: false,
        report_only: false,
        needs_admin: false,
        sleeping_project: false,
        last_used: None,
    }
}

const GB: u64 = 1_000_000_000;

/// One fixture: a free cache (2 GB), a sleeping project's build (3 GB, old),
/// two active-ish rebuilds, a download that starts unticked (4 GB) and a
/// Trash-only folder. Default ticks: logs, sleeping build, node-modules.
fn fixture() -> Vec<GoalCandidate> {
    let mut sleeping = cand("sleep", "node-modules", 3 * GB, true);
    sleeping.sleeping_project = true;
    sleeping.last_used = Some(100);
    let mut older = cand("older", "rust-targets", GB, true);
    older.sleeping_project = true;
    older.last_used = Some(50);
    vec![
        cand("active", "node-modules", 6 * GB, true),
        cand("logs", "user-logs", 2 * GB, true),
        sleeping,
        older,
        cand("dl", "cargo", 4 * GB, false),
        cand("mine", "downloads-old", 50 * GB, true),
        cand("trash", "trash", 9 * GB, false),
    ]
}

fn run(gap: u64) -> GoalSelection {
    select_for_goal(&fixture(), gap, DeleteMode::Permanent, true)
}

#[test]
fn price_classes_follow_what_brings_the_item_back() {
    assert_eq!(price_class("user-logs", false), Some(PriceClass::Free));
    assert_eq!(
        price_class("node-modules", true),
        Some(PriceClass::SleepingBuild)
    );
    assert_eq!(
        price_class("node-modules", false),
        Some(PriceClass::ActiveBuild)
    );
    assert_eq!(price_class("cargo", false), Some(PriceClass::Download));
    assert_eq!(price_class("downloads-old", false), None);
    assert_eq!(price_class("trash", false), None);
    assert!(PriceClass::Free < PriceClass::SleepingBuild);
    assert!(PriceClass::SleepingBuild < PriceClass::Download);
    assert!(PriceClass::Download < PriceClass::ActiveBuild);
}

#[test]
fn inside_a_class_the_longest_unused_goes_first_then_the_largest() {
    let p = |key, last_used, size| Priced {
        key,
        class: PriceClass::Free,
        last_used,
        size,
    };
    assert_eq!(
        price_order(&p("a", Some(1), 1), &p("b", Some(2), 9)),
        Ordering::Less
    );
    assert_eq!(
        price_order(&p("a", Some(5), 1), &p("b", None, 9)),
        Ordering::Less
    );
    assert_eq!(
        price_order(&p("a", None, 9), &p("b", None, 1)),
        Ordering::Less
    );
}

// AC1: below the default ticks.
#[test]
fn a_small_target_takes_only_the_cheapest() {
    let s = run(2 * GB);
    assert_eq!(s.keys, ["logs"]);
    assert_eq!((s.sure_bytes, s.shortfall), (2 * GB, 0));
    assert!(s.beyond_default.is_empty());
}

// AC1: equal to what starts ticked (2 + 1 + 3 + 6 = 12 GB).
#[test]
fn a_target_equal_to_the_default_ticks_takes_them_all_in_price_order() {
    let s = run(12 * GB);
    assert_eq!(s.keys, ["logs", "older", "sleep", "active"]);
    assert_eq!((s.sure_bytes, s.shortfall), (12 * GB, 0));
    assert!(s.beyond_default.is_empty());
}

// AC1: above them, the download that starts unticked is added and named.
#[test]
fn a_larger_target_adds_downloads_and_names_the_group() {
    let s = run(15 * GB);
    assert_eq!(s.keys, ["logs", "older", "sleep", "active", "dl"]);
    assert_eq!(s.sure_bytes, 16 * GB);
    assert_eq!(s.beyond_default, ["cargo"]);
    assert_eq!(s.shortfall, 0);
}

// AC1: not reachable, the exact shortfall; the user's own files stay out.
#[test]
fn an_unreachable_target_reports_the_exact_shortfall() {
    let s = run(100 * GB);
    assert_eq!(s.sure_bytes, 16 * GB);
    assert_eq!(s.shortfall, 84 * GB);
    assert!(!s.keys.contains(&"mine".to_string()));
    assert!(!s.keys.contains(&"trash".to_string()));
}

#[test]
fn no_gap_ticks_nothing() {
    let s = run(0);
    assert!(s.already_enough && s.keys.is_empty());
}

#[test]
fn trash_mode_counts_nothing_and_reports_what_the_trash_would_hold() {
    let s = select_for_goal(&fixture(), 5 * GB, DeleteMode::Trash, true);
    assert!(s.trash_mode && s.keys.is_empty());
    assert_eq!((s.sure_bytes, s.shortfall), (0, 5 * GB));
    assert_eq!(s.after_trash_bytes, 16 * GB);
}

#[test]
fn a_model_goes_to_the_trash_so_it_is_never_ticked() {
    let c = vec![
        cand("m", "lmstudio-models", 8 * GB, false),
        cand("hf", "huggingface", 8 * GB, false),
    ];
    let s = select_for_goal(&c, 8 * GB, DeleteMode::Permanent, true);
    assert!(s.keys.is_empty());
    assert_eq!(s.after_trash_bytes, 16 * GB);
}

#[test]
fn a_missing_projects_scan_is_flagged() {
    let s = select_for_goal(&fixture(), GB, DeleteMode::Permanent, false);
    assert!(s.projects_missing);
}

// AC2: whatever the target, nothing forbidden is ever selected.
#[test]
fn no_target_selects_a_forbidden_item() {
    let mut all = Vec::new();
    for (i, id) in known_category_ids().iter().enumerate() {
        for (j, preselected) in [true, false].into_iter().enumerate() {
            for flag in 0..6 {
                let mut c = cand(&format!("{i}-{j}-{flag}"), id, 1 + i as u64, preselected);
                match flag {
                    1 => c.held = true,
                    2 => c.kept = true,
                    3 => c.report_only = true,
                    4 => c.needs_admin = true,
                    5 => c.item.evidence.push(Evidence::Sensitive {
                        reason: "key".into(),
                    }),
                    _ => {}
                }
                all.push(c);
            }
        }
    }
    let mut owned = cand("unknown-owner", "user-caches", 7, true);
    owned.item.evidence.push(Evidence::OwningAppUnknown);
    all.push(owned);
    for tool in [
        Some(DesktopTool::Prune),
        Some(DesktopTool::Remove { sure: false }),
        Some(DesktopTool::Remove { sure: true }),
        Some(DesktopTool::Request),
        None,
    ] {
        let list: Vec<GoalCandidate> = all
            .iter()
            .cloned()
            .map(|mut c| {
                c.tool = tool;
                c
            })
            .collect();
        for gap in [1, 1_000, 1 << 40, u64::MAX / 2, u64::MAX] {
            let s = select_for_goal(&list, gap, DeleteMode::Permanent, true);
            for key in &s.keys {
                let c = list.iter().find(|c| &c.key == key).unwrap();
                let id = c.item.category_id.as_str();
                assert!(
                    matches!(
                        comes_back(id),
                        Some(
                            ComesBack::Rebuild { .. }
                                | ComesBack::Redownload
                                | ComesBack::AppRecreates
                        )
                    ),
                    "{id} is Trash-only or not recoverable"
                );
                assert_ne!(id, "trash");
                assert!(
                    !trash_in_every_mode(id),
                    "{id} goes to the Trash in every mode"
                );
                assert!(!item_trash_only(&c.item));
                assert!(!c.item.evidence.contains(&Evidence::OwningAppUnknown));
                assert!(
                    !(c.held || c.kept || c.report_only || c.needs_admin),
                    "{key}"
                );
                assert!(!c
                    .item
                    .evidence
                    .iter()
                    .any(|e| matches!(e, Evidence::Sensitive { .. })));
                assert!(!matches!(
                    tool,
                    Some(DesktopTool::Prune | DesktopTool::Remove { sure: false })
                ));
            }
            let sum: u64 = s
                .keys
                .iter()
                .map(|k| list.iter().find(|c| &c.key == k).unwrap().item.size)
                .sum();
            assert_eq!(sum, s.sure_bytes);
            assert_eq!(s.shortfall, gap.saturating_sub(s.sure_bytes));
        }
        let s = select_for_goal(&list, u64::MAX, DeleteMode::Trash, true);
        assert!(s.keys.is_empty());
    }
}
