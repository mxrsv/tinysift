//! The generative AI model Chrome keeps on this Mac, for display only.
//!
//! Chrome downloads it for its on-device AI features and downloads it again
//! when the files are deleted. It removes them itself, and stays without
//! them, once On-device AI is turned off in its settings
//! (<https://support.google.com/chrome/answer/16961953>). So no category
//! offers these folders: the app shows their size and opens that setting.

use std::fs;
use std::path::{Path, PathBuf};

use super::{Browser, BrowserKind};

const MODEL_FOLDER: &str = "OptGuideOnDeviceModel";

/// The folders of `browser` that hold the model: in the data root, and in a
/// profile. Empty for a browser other than Chrome, whose settings page is
/// the only one known to remove it.
pub fn folders(browser: &Browser) -> Vec<PathBuf> {
    if browser.kind != BrowserKind::Chrome {
        return Vec::new();
    }
    std::iter::once(&browser.data_root)
        .chain(browser.profiles.iter().map(|profile| &profile.data_dir))
        .map(|dir| dir.join(MODEL_FOLDER))
        .filter(|path| is_real_folder(path))
        .collect()
}

fn is_real_folder(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|m| m.file_type().is_dir())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::browsers::discover;

    const CHROME: &str = "Library/Application Support/Google/Chrome";
    const BRAVE: &str = "Library/Application Support/BraveSoftware/Brave-Browser";

    fn browser(home: &Path, root: &str) {
        let root = home.join(root);
        fs::create_dir_all(root.join("Default")).unwrap();
        fs::write(
            root.join("Local State"),
            r#"{"profile":{"info_cache":{"Default":{"name":"Personal"}}}}"#,
        )
        .unwrap();
    }

    #[test]
    fn only_chromes_real_model_folders_are_listed() {
        let home = tempfile::tempdir().unwrap();
        let home = home.path();
        browser(home, CHROME);
        browser(home, BRAVE);
        assert!(discover(home).iter().all(|b| folders(b).is_empty()));

        for root in [CHROME, BRAVE] {
            fs::create_dir(home.join(root).join(MODEL_FOLDER)).unwrap();
        }
        let in_profile = home.join(CHROME).join("Default").join(MODEL_FOLDER);
        fs::create_dir(&in_profile).unwrap();
        let listed = || -> Vec<PathBuf> { discover(home).iter().flat_map(folders).collect() };
        let in_root = home.join(CHROME).join(MODEL_FOLDER);
        assert_eq!(listed(), [in_root.clone(), in_profile.clone()]);

        fs::remove_dir(&in_profile).unwrap();
        std::os::unix::fs::symlink(&in_root, &in_profile).unwrap();
        assert_eq!(listed(), [in_root]);
    }
}
