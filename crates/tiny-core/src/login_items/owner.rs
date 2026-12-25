//! Who owns an item: the enclosing `.app` of its program, else an app named
//! in `AssociatedBundleIdentifiers`, else (in the later check) an app signed
//! by the same team. "Gone" is said only when an app was named and none with
//! that bundle id or name is installed, so a moved app is not gone.

use std::collections::HashMap;
use std::fs;
use std::path::{Component, Path, PathBuf};

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum OwnerState {
    Installed,
    /// An app was named (by path or bundle id) and no such app is installed.
    Gone,
    /// Nothing names an app.
    Unknown,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Owner {
    pub state: OwnerState,
    /// The app's name ([`app_name`]); a gone app has only its file name.
    pub name: Option<String>,
    pub bundle_id: Option<String>,
    /// Where the installed app is; `None` when gone or unknown.
    pub app_path: Option<PathBuf>,
}

impl Owner {
    pub fn unknown() -> Self {
        Self {
            state: OwnerState::Unknown,
            name: None,
            bundle_id: None,
            app_path: None,
        }
    }

    /// An app the index does not hold, named from its own files.
    pub(super) fn opened(app: &Path) -> Self {
        Self {
            state: OwnerState::Installed,
            name: Some(app_name(app)),
            bundle_id: crate::plist::read_string(
                &app.join("Contents/Info.plist"),
                "CFBundleIdentifier",
            ),
            app_path: Some(app.to_path_buf()),
        }
    }

    /// The same app without opening it: its file name, and no bundle id.
    pub(super) fn unopened(app: &Path) -> Self {
        Self {
            state: OwnerState::Installed,
            name: Some(file_name(app)),
            bundle_id: None,
            app_path: Some(app.to_path_buf()),
        }
    }

    pub fn installed(app: &InstalledApp) -> Self {
        Self {
            state: OwnerState::Installed,
            name: Some(app.name.clone()),
            bundle_id: app.bundle_id.clone(),
            app_path: Some(app.path.clone()),
        }
    }
}

/// One installed app.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InstalledApp {
    pub path: PathBuf,
    pub name: String,
    pub bundle_id: Option<String>,
}

/// The installed apps: every `.app` directly in each root, and one folder
/// deeper (`/Applications/Setapp`, `/Applications/Utilities`).
#[derive(Debug, Clone, Default)]
pub struct AppIndex {
    pub apps: Vec<InstalledApp>,
    by_id: HashMap<String, usize>,
    by_name: HashMap<String, usize>,
}

impl AppIndex {
    pub fn read(roots: &[PathBuf]) -> Self {
        let mut paths = Vec::new();
        for root in roots {
            for entry in read_dir_sorted(root) {
                if is_app(&entry) {
                    paths.push(entry);
                } else if is_plain_dir(&entry) {
                    paths.extend(read_dir_sorted(&entry).into_iter().filter(|p| is_app(p)));
                }
            }
        }
        Self::from_apps(
            paths
                .into_iter()
                .map(|path| InstalledApp {
                    name: app_name(&path),
                    bundle_id: crate::plist::read_string(
                        &path.join("Contents/Info.plist"),
                        "CFBundleIdentifier",
                    ),
                    path,
                })
                .collect(),
        )
    }

    pub fn from_apps(apps: Vec<InstalledApp>) -> Self {
        let mut by_id = HashMap::new();
        let mut by_name = HashMap::new();
        for (index, app) in apps.iter().enumerate() {
            if let Some(id) = &app.bundle_id {
                by_id.entry(id.to_ascii_lowercase()).or_insert(index);
            }
            by_name
                .entry(file_name(&app.path).to_lowercase())
                .or_insert(index);
        }
        Self {
            apps,
            by_id,
            by_name,
        }
    }

    pub fn by_bundle_id(&self, id: &str) -> Option<&InstalledApp> {
        self.by_id
            .get(&id.to_ascii_lowercase())
            .map(|i| &self.apps[*i])
    }

    /// The app whose bundle's file name (without `.app`) is `name`, so a
    /// moved app is found whatever name it is shown by.
    pub fn by_name(&self, name: &str) -> Option<&InstalledApp> {
        self.by_name
            .get(&name.to_lowercase())
            .map(|i| &self.apps[*i])
    }

    pub fn by_path(&self, path: &Path) -> Option<&InstalledApp> {
        self.apps.iter().find(|app| app.path == path)
    }

    /// The installed app whose bundle id `label` starts with, at a `.` or
    /// `-` boundary (`com.spotify.client.startuphelper` → Spotify). The
    /// longest such id wins.
    pub fn by_label_prefix(&self, label: &str) -> Option<&InstalledApp> {
        let label = label.to_ascii_lowercase();
        self.by_id
            .iter()
            .filter(|(id, _)| {
                label
                    .strip_prefix(id.as_str())
                    .is_some_and(|rest| rest.starts_with('.') || rest.starts_with('-'))
            })
            .max_by_key(|(id, _)| id.len())
            .map(|(_, i)| &self.apps[*i])
    }
}

fn read_dir_sorted(dir: &Path) -> Vec<PathBuf> {
    let mut entries: Vec<PathBuf> = fs::read_dir(dir)
        .map(|entries| entries.flatten().map(|e| e.path()).collect())
        .unwrap_or_default();
    entries.sort();
    entries
}

fn is_plain_dir(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|m| m.file_type().is_dir())
}

fn is_app(path: &Path) -> bool {
    path.extension().is_some_and(|e| e == "app") && is_plain_dir(path)
}

/// The name an app is shown by: its bundle's file name, unless that reads
/// like a machine name (`lghub`); then `CFBundleDisplayName`, else
/// `CFBundleName`, when one reads like a name, from the English
/// `InfoPlist.strings` first (where `lghub` keeps `Logitech G HUB`), then
/// `Info.plist`. A good file name is kept, as many apps' plist names are
/// worse (`Visual Studio Code` says `Code`).
pub fn app_name(path: &Path) -> String {
    let file = file_name(path);
    if !is_machine_name(&file) {
        return file;
    }
    let contents = path.join("Contents");
    ["en", "en-US", "English", "Base"]
        .into_iter()
        .map(|l| contents.join(format!("Resources/{l}.lproj/InfoPlist.strings")))
        .chain([contents.join("Info.plist")])
        .flat_map(|plist| {
            ["CFBundleDisplayName", "CFBundleName"]
                .into_iter()
                .filter_map(move |key| crate::plist::read_string(&plist, key))
        })
        .find(|name| !is_machine_name(name))
        .unwrap_or(file)
}

/// No uppercase letter and no space.
fn is_machine_name(name: &str) -> bool {
    !name.chars().any(|c| c.is_uppercase() || c.is_whitespace())
}

/// The bundle's file name without `.app`.
pub(super) fn file_name(path: &Path) -> String {
    path.file_stem()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_else(|| path.display().to_string())
}

/// The outermost `.app` bundle `path` lies in, if any: a helper nested in
/// an app belongs to the outer app.
pub fn enclosing_app(path: &Path) -> Option<PathBuf> {
    let mut built = PathBuf::new();
    for component in path.components() {
        built.push(component);
        if let Component::Normal(name) = component {
            if Path::new(name).extension().is_some_and(|e| e == "app") {
                return Some(built);
            }
        }
    }
    None
}

/// The owner of a launchd job from its program and plist, without
/// signatures. `bundled_in` is the app a bundled helper was found in.
pub fn resolve(
    index: &AppIndex,
    program: Option<&Path>,
    associated: &[String],
    bundled_in: Option<&Path>,
) -> Owner {
    resolve_with(index, program, associated, bundled_in, true)
}

/// [`resolve`] without opening the app `program` lies in: an app the index
/// does not hold goes by its file name, with no bundle id.
pub(super) fn resolve_unopened(
    index: &AppIndex,
    program: Option<&Path>,
    associated: &[String],
    bundled_in: Option<&Path>,
) -> Owner {
    resolve_with(index, program, associated, bundled_in, false)
}

fn resolve_with(
    index: &AppIndex,
    program: Option<&Path>,
    associated: &[String],
    bundled_in: Option<&Path>,
    opens: bool,
) -> Owner {
    if let Some(app) = bundled_in {
        return match index.by_path(app) {
            Some(app) => Owner::installed(app),
            None => Owner {
                state: OwnerState::Installed,
                name: Some(app_name(app)),
                bundle_id: None,
                app_path: Some(app.to_path_buf()),
            },
        };
    }
    let mut gone: Option<Owner> = None;
    if let Some(app) = program.and_then(enclosing_app) {
        if let Some(found) = index.by_path(&app) {
            return Owner::installed(found);
        }
        if is_plain_dir(&app) {
            // Installed somewhere the index does not look.
            return if opens {
                Owner::opened(&app)
            } else {
                Owner::unopened(&app)
            };
        }
        if let Some(moved) = index.by_name(&file_name(&app)) {
            return Owner::installed(moved);
        }
        gone = Some(Owner {
            state: OwnerState::Gone,
            name: Some(file_name(&app)),
            bundle_id: None,
            app_path: None,
        });
    }
    for id in associated {
        if let Some(app) = index.by_bundle_id(id) {
            return Owner::installed(app);
        }
    }
    if let Some(gone) = gone {
        return gone;
    }
    match associated.first() {
        Some(id) => Owner {
            state: OwnerState::Gone,
            name: None,
            bundle_id: Some(id.clone()),
            app_path: None,
        },
        None => Owner::unknown(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn index() -> AppIndex {
        AppIndex::from_apps(vec![
            InstalledApp {
                path: "/Applications/Alpha.app".into(),
                name: "Alpha".into(),
                bundle_id: Some("com.example.alpha".into()),
            },
            InstalledApp {
                path: "/Applications/Setapp/Beta.app".into(),
                name: "Beta".into(),
                bundle_id: Some("com.example.beta".into()),
            },
        ])
    }

    #[test]
    fn the_enclosing_app_is_the_outermost_bundle() {
        assert_eq!(
            enclosing_app(Path::new(
                "/Applications/Alpha.app/Contents/Library/LoginItems/H.app/Contents/MacOS/H"
            )),
            Some(PathBuf::from("/Applications/Alpha.app"))
        );
        assert_eq!(enclosing_app(Path::new("/usr/local/bin/x")), None);
    }

    #[test]
    fn owner_by_app_then_associated_id_then_gone_or_unknown() {
        let idx = index();
        let by_app = resolve(
            &idx,
            Some(Path::new("/Applications/Alpha.app/Contents/MacOS/Alpha")),
            &[],
            None,
        );
        assert_eq!(by_app.state, OwnerState::Installed);
        assert_eq!(by_app.bundle_id.as_deref(), Some("com.example.alpha"));

        let by_id = resolve(
            &idx,
            Some(Path::new("/Library/PrivilegedHelperTools/x")),
            &["com.example.beta".into()],
            None,
        );
        assert_eq!(by_id.name.as_deref(), Some("Beta"));

        let moved = resolve(
            &idx,
            Some(Path::new("/Users/x/Apps/Alpha.app/Contents/MacOS/Alpha")),
            &[],
            None,
        );
        assert_eq!(moved.state, OwnerState::Installed);

        let gone_app = resolve(
            &idx,
            Some(Path::new("/Applications/Gone.app/Contents/MacOS/Gone")),
            &[],
            None,
        );
        assert_eq!(gone_app.state, OwnerState::Gone);
        assert_eq!(gone_app.name.as_deref(), Some("Gone"));

        let gone_id = resolve(&idx, None, &["com.example.removed".into()], None);
        assert_eq!(gone_id.state, OwnerState::Gone);

        let unknown = resolve(&idx, Some(Path::new("/opt/homebrew/bin/x")), &[], None);
        assert_eq!(unknown.state, OwnerState::Unknown);
    }

    #[test]
    fn label_prefix_takes_the_longest_id_at_a_boundary() {
        let idx = index();
        assert_eq!(
            idx.by_label_prefix("com.example.alpha.LoginHelper")
                .map(|a| a.name.as_str()),
            Some("Alpha")
        );
        assert!(idx.by_label_prefix("com.example.alphabet").is_none());
    }

    /// `<folder>.app` under `root` with `names` as its Info.plist strings.
    fn bundle(root: &Path, folder: &str, names: &[(&str, &str)]) -> PathBuf {
        let app = root.join(format!("{folder}.app"));
        fs::create_dir_all(app.join("Contents")).unwrap();
        let keys: String = names
            .iter()
            .map(|(key, value)| format!("<key>{key}</key><string>{value}</string>"))
            .collect();
        fs::write(
            app.join("Contents/Info.plist"),
            format!(
                "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>{keys}</dict></plist>"
            ),
        )
        .unwrap();
        app
    }

    #[test]
    fn a_machine_folder_name_gives_way_to_the_name_the_app_shows() {
        let dir = tempfile::tempdir().unwrap();
        let name =
            |folder: &str, names: &[(&str, &str)]| app_name(&bundle(dir.path(), folder, names));
        assert_eq!(
            name(
                "lghub",
                &[
                    ("CFBundleDisplayName", " Logitech G HUB "),
                    ("CFBundleName", "LGHUB")
                ]
            ),
            "Logitech G HUB"
        );
        assert_eq!(
            name(
                "logioptionsplus_agent",
                &[("CFBundleName", "Logi Options+")]
            ),
            "Logi Options+"
        );
        // A blank or machine-like display name is passed over.
        assert_eq!(
            name(
                "blank",
                &[("CFBundleDisplayName", "  "), ("CFBundleName", "Blank App")]
            ),
            "Blank App"
        );
        assert_eq!(
            name(
                "agentd",
                &[
                    ("CFBundleDisplayName", "agent_d"),
                    ("CFBundleName", "Agent")
                ]
            ),
            "Agent"
        );
        // Nothing better: the folder's name stays.
        assert_eq!(
            name("ghosttool", &[("CFBundleName", "ghost_tool")]),
            "ghosttool"
        );
        assert_eq!(name("bare", &[]), "bare");
    }

    /// The shape of `lghub` and `logioptionsplus_agent`: the machine name in
    /// `Info.plist`, the shown one only in the English `InfoPlist.strings`.
    #[test]
    fn the_english_localized_name_wins_over_a_machine_name_in_info_plist() {
        let dir = tempfile::tempdir().unwrap();
        for localization in ["en", "en-US", "English", "Base"] {
            let app = bundle(
                &dir.path().join(localization),
                "lghub",
                &[("CFBundleDisplayName", "lghub"), ("CFBundleName", "lghub")],
            );
            let lproj = app.join(format!("Contents/Resources/{localization}.lproj"));
            fs::create_dir_all(&lproj).unwrap();
            fs::write(
                lproj.join("InfoPlist.strings"),
                "\"CFBundleDisplayName\" = \"Logitech G HUB\";\n",
            )
            .unwrap();
            assert_eq!(app_name(&app), "Logitech G HUB", "{localization}");
        }
    }

    #[test]
    fn a_folder_name_that_reads_like_a_name_is_kept() {
        let dir = tempfile::tempdir().unwrap();
        for (folder, shown) in [
            ("Visual Studio Code", "Code"),
            ("Google Chrome", "Google Chrome"),
            ("Grok Build", "Cursor"),
            ("iTerm", "iTerm2"),
            ("zoom us", "Zoom"),
        ] {
            let app = bundle(
                dir.path(),
                folder,
                &[("CFBundleDisplayName", shown), ("CFBundleName", shown)],
            );
            assert_eq!(app_name(&app), folder);
        }
    }

    #[test]
    fn every_way_to_an_owner_gives_one_name_and_a_moved_app_is_found_by_file_name() {
        let dir = tempfile::tempdir().unwrap();
        let apps = dir.path().join("Applications");
        let names = [("CFBundleDisplayName", "Logitech G HUB")];
        let indexed = bundle(&apps, "lghub", &names);
        let outside = bundle(&dir.path().join("Elsewhere"), "lghub", &names);
        let index = AppIndex::read(std::slice::from_ref(&apps));
        let program = |app: &Path| app.join("Contents/MacOS/agent");
        let moved = dir.path().join("Old/lghub.app");

        for owner in [
            resolve(&index, Some(&program(&indexed)), &[], None),
            resolve(&index, None, &[], Some(&indexed)),
            resolve(&AppIndex::default(), None, &[], Some(&outside)),
            resolve(&index, Some(&program(&outside)), &[], None),
            resolve(&index, Some(&program(&moved)), &[], None),
        ] {
            assert_eq!(owner.state, OwnerState::Installed);
            assert_eq!(owner.name.as_deref(), Some("Logitech G HUB"));
        }
        assert_eq!(
            index.by_name("lghub").map(|a| a.path.as_path()),
            Some(indexed.as_path())
        );

        // A gone app has only its file name.
        let gone = resolve(&AppIndex::default(), Some(&program(&moved)), &[], None);
        assert_eq!(
            (gone.state, gone.name.as_deref()),
            (OwnerState::Gone, Some("lghub"))
        );
    }
}
