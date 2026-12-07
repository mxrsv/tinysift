//! The space goal: the price of removing a candidate, and the selection that
//! reaches a gap of free space at the lowest price.
//!
//! One implementation: the app stages the keys `select_for_goal` returns and
//! never sorts or picks on its own. Only bytes deleted for good in the run
//! count toward the goal, the same rule as "Free after Clean".

use std::cmp::Ordering;
use std::collections::BTreeSet;

use super::providers::{comes_back, item_trash_only, trash_in_every_mode, DesktopTool};
use super::trash_plan::{removal_for, DeleteMode, Removal};
use super::types::{CleanItem, ComesBack, Evidence};

/// What bringing a removed item back costs, cheapest first. The derived order
/// is the price order.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum PriceClass {
    /// The app or system writes it again on its own.
    Free,
    /// Build output of a sleeping project: nobody pays until they return.
    SleepingBuild,
    /// A tool or app downloads it again.
    Download,
    /// A build output of an active project, or a rebuild outside a project.
    ActiveBuild,
}

/// The price class of an item, or `None` when no price applies (only the
/// Trash brings it back, it cannot be undone, or the category is unknown).
pub fn price_class(category_id: &str, sleeping_project: bool) -> Option<PriceClass> {
    match comes_back(category_id)? {
        ComesBack::AppRecreates => Some(PriceClass::Free),
        ComesBack::Rebuild { .. } if sleeping_project => Some(PriceClass::SleepingBuild),
        ComesBack::Rebuild { .. } => Some(PriceClass::ActiveBuild),
        ComesBack::Redownload => Some(PriceClass::Download),
        ComesBack::TrashOnly | ComesBack::NotRecoverable => None,
    }
}

/// The price order: cheaper class first; inside a class, unused longest first
/// (an unknown date after every known one), then largest first. `key` breaks
/// the last tie so the order is stable.
pub fn price_order(a: &Priced<'_>, b: &Priced<'_>) -> Ordering {
    a.class
        .cmp(&b.class)
        .then_with(|| match (a.last_used, b.last_used) {
            (Some(x), Some(y)) => x.cmp(&y),
            (Some(_), None) => Ordering::Less,
            (None, Some(_)) => Ordering::Greater,
            (None, None) => Ordering::Equal,
        })
        .then_with(|| b.size.cmp(&a.size))
        .then_with(|| a.key.cmp(b.key))
}

/// The fields `price_order` compares.
#[derive(Debug, Clone, Copy)]
pub struct Priced<'a> {
    pub key: &'a str,
    pub class: PriceClass,
    pub last_used: Option<i64>,
    pub size: u64,
}

/// One discovered candidate as the goal sees it. The caller fills the facts
/// from its records; core decides.
#[derive(Debug, Clone)]
pub struct GoalCandidate {
    /// The caller's key (the FFI candidate ID).
    pub key: String,
    pub item: CleanItem,
    /// The category's `desktop_tool`, when the app runs tool commands.
    pub tool: Option<DesktopTool>,
    /// The item starts ticked on the page.
    pub preselected: bool,
    /// A process holds it.
    pub held: bool,
    /// The person kept it, or protection refuses it.
    pub kept: bool,
    /// The app only shows it.
    pub report_only: bool,
    /// Deleting it needs an administrator.
    pub needs_admin: bool,
    /// Build output of a sleeping project.
    pub sleeping_project: bool,
    /// Unix seconds of the last use, when known.
    pub last_used: Option<i64>,
}

/// What the goal decided.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct GoalSelection {
    /// Keys to tick, in price order: the default ticks first, then any group
    /// taken beyond them.
    pub keys: Vec<String>,
    /// Sum of the selected sizes: bytes deleted for good in this run.
    pub sure_bytes: u64,
    /// The gap that was asked for.
    pub gap: u64,
    /// Bytes still missing, zero when reached.
    pub shortfall: u64,
    /// Category ids taken beyond what starts ticked, for the confirmation.
    pub beyond_default: Vec<String>,
    /// Bytes that would free space only after the Trash is emptied: the
    /// Trash mode's whole offer, or items bound for the Trash in every mode.
    pub after_trash_bytes: u64,
    /// Use Trash for rebuilt items is on: nothing counts.
    pub trash_mode: bool,
    /// Nothing from Projects was passed, so none of it counts.
    pub projects_missing: bool,
    /// The person has enough free space already.
    pub already_enough: bool,
}

/// Facts that rule an item out whatever the mode.
fn base_allowed(c: &GoalCandidate) -> bool {
    !(c.held
        || c.kept
        || c.report_only
        || c.needs_admin
        || c.item
            .evidence
            .iter()
            .any(|e| matches!(e, Evidence::Sensitive { .. })))
        && price_class(&c.item.category_id, c.sleeping_project).is_some()
}

/// Picks the removals that reach `gap` bytes at the lowest price.
///
/// From an empty selection it adds the items that start ticked in price
/// order. Still short, it adds unticked items that download again, in price
/// order (D3). It never adds an item whose removal is not for good, a
/// Trash-only or unrecoverable one, the Trash, or one held, kept, private,
/// report-only or administrator-only. `projects_scanned` false only sets
/// `projects_missing`; the caller leaves Projects out.
pub fn select_for_goal(
    candidates: &[GoalCandidate],
    gap: u64,
    mode: DeleteMode,
    projects_scanned: bool,
) -> GoalSelection {
    let mut out = GoalSelection {
        gap,
        projects_missing: !projects_scanned,
        ..GoalSelection::default()
    };
    if gap == 0 {
        out.already_enough = true;
        return out;
    }
    let based: Vec<&GoalCandidate> = candidates.iter().filter(|c| base_allowed(c)).collect();
    if mode == DeleteMode::Trash {
        out.trash_mode = true;
        out.after_trash_bytes = based.iter().fold(0, |s, c| s.saturating_add(c.item.size));
        out.shortfall = gap;
        return out;
    }
    // Deleted for good in this run: a delete, or a tool that removes for good
    // and whose size is sure (never a prune or an "up to" figure).
    let mut sure: Vec<&GoalCandidate> = Vec::new();
    for c in based {
        // Bound for the Trash in every mode, whatever route a tool offers.
        if trash_in_every_mode(&c.item.category_id)
            || item_trash_only(&c.item)
            || c.item.evidence.contains(&Evidence::OwningAppUnknown)
        {
            out.after_trash_bytes = out.after_trash_bytes.saturating_add(c.item.size);
            continue;
        }
        match removal_for(&c.item, &[], DeleteMode::Permanent, c.tool) {
            Removal::Delete
            | Removal::RunTool(DesktopTool::Request | DesktopTool::Remove { sure: true }) => {
                sure.push(c)
            }
            Removal::MoveToTrash => {
                out.after_trash_bytes = out.after_trash_bytes.saturating_add(c.item.size)
            }
            _ => {}
        }
    }
    let by_price = |a: &&GoalCandidate, b: &&GoalCandidate| price_order(&priced(a), &priced(b));
    let mut ticked: Vec<&GoalCandidate> = sure.iter().copied().filter(|c| c.preselected).collect();
    let mut beyond: Vec<&GoalCandidate> = sure
        .iter()
        .copied()
        .filter(|c| {
            !c.preselected && matches!(comes_back(&c.item.category_id), Some(ComesBack::Redownload))
        })
        .collect();
    ticked.sort_by(by_price);
    beyond.sort_by(by_price);

    let mut groups = BTreeSet::new();
    for (c, is_beyond) in ticked
        .into_iter()
        .map(|c| (c, false))
        .chain(beyond.into_iter().map(|c| (c, true)))
    {
        if out.sure_bytes >= gap {
            break;
        }
        out.sure_bytes = out.sure_bytes.saturating_add(c.item.size);
        out.keys.push(c.key.clone());
        if is_beyond {
            groups.insert(c.item.category_id.clone());
        }
    }
    out.beyond_default = groups.into_iter().collect();
    out.shortfall = gap.saturating_sub(out.sure_bytes);
    out
}

/// `base_allowed` proved a price exists.
fn priced(c: &GoalCandidate) -> Priced<'_> {
    Priced {
        key: &c.key,
        class: price_class(&c.item.category_id, c.sleeping_project)
            .unwrap_or(PriceClass::ActiveBuild),
        last_used: c.last_used,
        size: c.item.size,
    }
}

#[cfg(test)]
mod tests;
