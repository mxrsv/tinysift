//! `sift analyze`: what takes the space in one folder, read-only. The walk is
//! the same one as the app's Storage folder scan.

use std::io::{IsTerminal, Write};
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use serde_json::json;
use tiny_core::progress::Progress;
use tiny_core::space_lens::{self, SpaceNode, SpaceReport};

use crate::cli::AnalyzeOpts;
use crate::util::format_bytes;

pub fn run(opts: AnalyzeOpts) -> Result<()> {
    let home = tiny_core::clean::trash_plan::account_home();
    let root = match opts.path {
        Some(path) if path.is_absolute() => path,
        Some(path) => std::env::current_dir()
            .context("could not read the current directory")?
            .join(path),
        None => home.clone().context("could not find your home folder")?,
    };
    // Drops `.` and a trailing slash. `..` stays, for core to refuse.
    let root: PathBuf = root.components().collect();

    let live = !opts.json && std::io::stderr().is_terminal();
    let show = |progress: Progress| {
        if let Some(total) = progress.total {
            let mut err = std::io::stderr().lock();
            let _ = write!(err, "\r\x1b[KMeasuring… {}/{total}", progress.completed);
            let _ = err.flush();
        }
    };
    let result = space_lens::scan(&root, None, live.then_some(&show));
    if live {
        eprint!("\r\x1b[K");
    }
    let report = result.with_context(|| format!("could not analyze {}", root.display()))?;

    if opts.json {
        let value = json_report(&report, opts.limit);
        println!("{}", serde_json::to_string_pretty(&value)?);
    } else {
        print!("{}", text_report(&report, opts.limit, home.as_deref()));
    }
    Ok(())
}

/// The items to show, then how many entries are left out, their bytes, and
/// whether those bytes are a lower bound.
fn split(root: &SpaceNode, limit: usize) -> (&[SpaceNode], u64, u64, bool) {
    let shown = &root.children[..root.children.len().min(limit)];
    let hidden = &root.children[shown.len()..];
    let count = root.omitted_count + hidden.len() as u64;
    let bytes = hidden.iter().fold(root.omitted_bytes, |sum, node| {
        sum.saturating_add(node.bytes)
    });
    // The engine keeps no flags for what it omitted itself, so under an
    // incomplete root that remainder cannot be called exact.
    let lower_bound = hidden.iter().any(|n| n.unreadable || n.depth_limited)
        || (root.omitted_count > 0 && (root.unreadable || root.depth_limited));
    (shown, count, bytes, lower_bound)
}

fn json_report(report: &SpaceReport, limit: usize) -> serde_json::Value {
    let (shown, omitted_count, omitted_bytes, omitted_lower_bound) = split(&report.root, limit);
    let items: Vec<_> = shown
        .iter()
        .map(|node| {
            json!({
                "name": node.name,
                "path": node.path,
                "bytes": node.bytes,
                "is_directory": node.is_directory,
                "unreadable": node.unreadable,
                "depth_limited": node.depth_limited,
            })
        })
        .collect();
    json!({
        "path": report.root.path,
        "bytes": report.root.bytes,
        "incomplete": report.incomplete,
        "files_scanned": report.files_scanned,
        "unreadable_count": report.skipped_count,
        "unreadable_paths": report.skipped_paths,
        "depth_limited_count": report.depth_limited_count,
        "other_volume_count": report.other_volume_count,
        "items": items,
        "omitted_count": omitted_count,
        "omitted_bytes": omitted_bytes,
        "omitted_incomplete": omitted_lower_bound,
    })
}

fn text_report(report: &SpaceReport, limit: usize, home: Option<&Path>) -> String {
    use std::fmt::Write;

    let root = &report.root;
    let (shown, omitted_count, omitted_bytes, omitted_lower_bound) = split(root, limit);
    let mut out = String::new();
    let _ = writeln!(
        out,
        "{}  {}",
        printable(&tilde(&root.path, home)),
        size(root.bytes, root.unreadable || root.depth_limited)
    );
    if shown.is_empty() && omitted_count == 0 {
        out.push_str("  (nothing here)\n");
    }
    for node in shown {
        let slash = if node.is_directory { "/" } else { "" };
        let _ = writeln!(
            out,
            "  {:>12}  {:>4}  {}{slash}",
            size(node.bytes, node.unreadable || node.depth_limited),
            share(node.bytes, root.bytes),
            printable(&node.name)
        );
    }
    if omitted_count > 0 {
        let noun = if omitted_count == 1 { "item" } else { "items" };
        let _ = writeln!(
            out,
            "  {:>12}  {:>4}  {omitted_count} smaller {noun}",
            size(omitted_bytes, omitted_lower_bound),
            share(omitted_bytes, root.bytes)
        );
    }
    if report.skipped_count > 0 {
        let noun = if report.skipped_count == 1 {
            "path"
        } else {
            "paths"
        };
        let _ = writeln!(
            out,
            "\n{} {noun} could not be read, so sizes marked ≥ are lower bounds. --json lists them.",
            report.skipped_count
        );
    }
    if report.depth_limited_count > 0 {
        let _ = writeln!(
            out,
            "\nSome folders are nested too deep to measure, so sizes marked ≥ are lower bounds."
        );
    }
    if report.other_volume_count > 0 {
        let _ = writeln!(out, "\nFolders on other volumes are not counted.");
    }
    out
}

fn size(bytes: u64, lower_bound: bool) -> String {
    if lower_bound {
        format!("≥ {}", format_bytes(bytes))
    } else {
        format_bytes(bytes)
    }
}

fn share(bytes: u64, total: u64) -> String {
    if total == 0 {
        return String::new();
    }
    let percent = bytes as f64 * 100.0 / total as f64;
    if bytes > 0 && percent < 1.0 {
        "<1%".into()
    } else {
        format!("{percent:.0}%")
    }
}

fn tilde(path: &str, home: Option<&Path>) -> String {
    match home.and_then(|home| Path::new(path).strip_prefix(home).ok()) {
        Some(rest) if rest.as_os_str().is_empty() => "~".into(),
        Some(rest) => format!("~/{}", rest.display()),
        None => path.to_string(),
    }
}

/// A file name can hold escape sequences or newlines; neither reaches the terminal.
fn printable(text: &str) -> String {
    text.chars()
        .map(|c| if c.is_control() { '\u{fffd}' } else { c })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn node(name: &str, bytes: u64) -> SpaceNode {
        SpaceNode {
            name: name.into(),
            path: format!("/Users/me/{name}"),
            bytes,
            age_seconds: 0,
            is_directory: true,
            children: Vec::new(),
            omitted_count: 0,
            omitted_bytes: 0,
            unreadable: false,
            depth_limited: false,
        }
    }

    fn report(children: Vec<SpaceNode>) -> SpaceReport {
        let mut root = node("", 0);
        root.path = "/Users/me".into();
        root.bytes = children.iter().map(|c| c.bytes).sum();
        root.children = children;
        SpaceReport {
            root,
            files_scanned: 0,
            skipped_paths: Vec::new(),
            skipped_count: 0,
            depth_limited_count: 0,
            other_volume_count: 0,
            incomplete: false,
            cancelled: false,
        }
    }

    #[test]
    fn limit_folds_the_rest_into_the_engines_own_remainder() {
        let mut report = report(vec![node("a", 600), node("b", 300), node("c", 100)]);
        report.root.omitted_count = 5;
        report.root.omitted_bytes = 50;
        let value = json_report(&report, 1);
        assert_eq!(value["items"].as_array().unwrap().len(), 1);
        assert_eq!(value["omitted_count"], 7);
        assert_eq!(value["omitted_bytes"], 450);
    }

    #[test]
    fn a_lower_bound_is_marked_on_the_item_and_explained() {
        let mut child = node("Library", 2048);
        child.unreadable = true;
        let mut report = report(vec![child, node("code", 1024)]);
        report.skipped_count = 3;
        let text = text_report(&report, 20, Some(Path::new("/Users/me")));
        assert!(text.contains("≥ 2.00 KB"));
        assert!(!text.contains("≥ 1.00 KB"));
        assert!(text.contains("3 paths could not be read"));
    }

    #[test]
    fn an_unreadable_item_behind_the_limit_keeps_the_remainder_a_lower_bound() {
        let mut locked = node("locked", 1024);
        locked.unreadable = true;
        let report = report(vec![node("code", 4096), locked]);
        assert!(text_report(&report, 1, None).contains("≥ 1.00 KB"));
        assert_eq!(json_report(&report, 1)["omitted_incomplete"], true);
        assert_eq!(json_report(&report, 2)["omitted_incomplete"], false);
    }

    #[test]
    fn control_characters_in_a_name_are_not_printed() {
        let report = report(vec![node("evil\x1b[2J\nname", 1)]);
        let text = text_report(&report, 20, None);
        assert!(!text.contains('\x1b'));
        assert!(text.contains("evil\u{fffd}[2J\u{fffd}name/"));
    }

    #[test]
    fn home_is_shortened_only_on_a_whole_component() {
        let home = Some(Path::new("/Users/me"));
        assert_eq!(tilde("/Users/me", home), "~");
        assert_eq!(tilde("/Users/me/code", home), "~/code");
        assert_eq!(tilde("/Users/meow", home), "/Users/meow");
    }
}
