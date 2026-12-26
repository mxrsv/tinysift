//! Where a Chromium-based app keeps its web profiles inside its data folder
//! (`~/Library/Application Support/<App>`): the folder itself, and the
//! nested places below. Only these are looked in; there is no open-ended
//! walk, so a folder tree the app keeps for something else costs nothing.
//!
//! The places were read in Mole (GPL-3.0, d9e6407) and ClearDisk (MIT,
//! fb5429c): Electron's session partitions, Chromium's own profile names,
//! and the folders Figma and Lark name themselves.

use std::path::{Path, PathBuf};

use super::app_containers::is_kept_app;
use crate::clean::fs_safe::is_dir_safe;

/// Nested places any app may use, `*` standing for the rest of a name.
const PLACES: &[&[&str]] = &[&["Partitions", "*"], &["Default"], &["Profile *"]];

/// Nested places of one app, by the name of its data folder.
const APP_PLACES: &[(&str, &[&str])] = &[
    ("Figma", &["DesktopProfile", "v*"]),
    ("LarkShell", LARK_EXPLORER),
    ("LarkShell", LARK_MAIN),
    ("LarkInternational", LARK_EXPLORER),
    ("LarkInternational", LARK_MAIN),
];
const LARK_EXPLORER: &[&str] = &["aha", "users", "*", "profile_explorer"];
const LARK_MAIN: &[&str] = &["iron", "users", "*", "profile_main"];

/// Whole folder names left alone too: `KEPT_APPS` whose product name is a
/// common word, and browsers built on Electron or Qt, which write no
/// `History` file (`is_browsers`).
const KEPT_FOLDERS: &[&str] = &[
    "box",
    "secrets",
    "min",
    "wavebox",
    "beaker browser",
    "qutebrowser",
    "falkon",
    "dooble",
];

/// Whether `app` is one of the apps whose data is left alone (`KEPT_APPS`),
/// by the name of its folder.
pub(super) fn is_kept(app: &Path) -> bool {
    let name = app.file_name().and_then(|name| name.to_str());
    name.is_some_and(|name| {
        KEPT_FOLDERS
            .iter()
            .any(|kept| kept.eq_ignore_ascii_case(name))
            || is_kept_app(&name.replace(' ', ""))
    })
}

/// Whether `profile` is a web browser's own, which keeps the pages visited:
/// a browser `BrowserKind` does not know is no app with a web page inside,
/// and its sites' data is not one app's.
pub(super) fn is_browsers(profile: &Path) -> bool {
    std::fs::symlink_metadata(profile.join("History")).is_ok()
}

/// The nested profile folders of `app` that are real folders, every folder
/// on the way too. Whether one really is Chromium's is the caller's to check.
pub(super) fn nested(app: &Path) -> Vec<PathBuf> {
    if is_kept(app) {
        return Vec::new();
    }
    let own = APP_PLACES
        .iter()
        .filter(|(name, _)| app.file_name().is_some_and(|n| n == *name))
        .map(|(_, place)| *place);
    let mut found: Vec<PathBuf> = PLACES
        .iter()
        .copied()
        .chain(own)
        .flat_map(|place| expand(app, place))
        .filter(|profile| !is_browsers(profile))
        .collect();
    found.sort();
    found.dedup();
    found
}

fn expand(base: &Path, place: &[&str]) -> Vec<PathBuf> {
    let Some((part, rest)) = place.split_first() else {
        return vec![base.to_path_buf()];
    };
    let here: Vec<PathBuf> = match part.strip_suffix('*') {
        None => vec![base.join(part)],
        // A folder that cannot be listed offers nothing: its caches could
        // not be measured either.
        Some(prefix) => std::fs::read_dir(base)
            .into_iter()
            .flatten()
            .flatten()
            .filter(|entry| {
                let name = entry.file_name();
                name.to_str().is_some_and(|name| name.starts_with(prefix))
            })
            .map(|entry| entry.path())
            .collect(),
    };
    here.into_iter()
        .filter(|path| is_dir_safe(path))
        .flat_map(|path| expand(&path, rest))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::os::unix::fs::symlink;

    fn found(app: &Path) -> Vec<String> {
        nested(app)
            .iter()
            .map(|p| p.strip_prefix(app).unwrap().display().to_string())
            .collect()
    }

    #[test]
    fn only_the_known_places_are_looked_in() {
        let home = tempfile::tempdir().unwrap();
        let notion = home.path().join("Notion");
        for dir in [
            "Partitions/notion",
            "Default",
            "Profile 2",
            "Workspaces/Default",
            "DesktopProfile/v39",
            "aha/users/7/profile_explorer",
        ] {
            fs::create_dir_all(notion.join(dir)).unwrap();
        }
        fs::write(notion.join("Partitions/file"), b"x").unwrap();
        assert_eq!(
            found(&notion),
            ["Default", "Partitions/notion", "Profile 2"]
        );
    }

    #[test]
    fn figma_and_lark_have_places_of_their_own() {
        let home = tempfile::tempdir().unwrap();
        let figma = home.path().join("Figma");
        fs::create_dir_all(figma.join("DesktopProfile/v39")).unwrap();
        fs::create_dir_all(figma.join("DesktopProfile/backup")).unwrap();
        assert_eq!(found(&figma), ["DesktopProfile/v39"]);
        let lark = home.path().join("LarkShell");
        for dir in [
            "aha/users/7/profile_explorer",
            "iron/users/7/profile_main",
            "iron/users/7/other",
        ] {
            fs::create_dir_all(lark.join(dir)).unwrap();
        }
        assert_eq!(
            found(&lark),
            ["aha/users/7/profile_explorer", "iron/users/7/profile_main"]
        );
    }

    #[test]
    fn a_symlink_on_the_way_leads_nowhere() {
        let home = tempfile::tempdir().unwrap();
        let outside = home.path().join("outside");
        fs::create_dir_all(outside.join("main")).unwrap();
        let app = home.path().join("App");
        fs::create_dir_all(&app).unwrap();
        symlink(&outside, app.join("Partitions")).unwrap();
        symlink(&outside, app.join("Default")).unwrap();
        assert!(found(&app).is_empty());
    }
}
