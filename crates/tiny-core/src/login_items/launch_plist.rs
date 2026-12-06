//! Reading one launchd property list: the keys Login Items shows or acts on.
//! The file is opened here with `O_NOFOLLOW`, so a symlinked plist is
//! refused, never followed, and a file the user may not read is an error the
//! caller turns into an `unreadable` row.

use std::collections::BTreeMap;
use std::fs::OpenOptions;
use std::io::Read;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Component, Path, PathBuf};

/// A launchd plist is a few kilobytes; anything far larger is not one.
const MAX_PLIST_BYTES: u64 = 1 << 20;

/// A property list value, as far as Login Items reads one.
#[derive(Debug, Clone, PartialEq)]
pub(crate) enum Value {
    String(String),
    Bool(bool),
    Integer(i64),
    Real(f64),
    Array(Vec<Value>),
    Dict(BTreeMap<String, Value>),
    /// Data, dates and anything deeper than the parser goes.
    Other,
}

impl Value {
    fn as_str(&self) -> Option<&str> {
        match self {
            Value::String(s) => Some(s),
            _ => None,
        }
    }

    /// launchd reads a `true` boolean; some installers write `1`.
    fn truthy(&self) -> bool {
        match self {
            Value::Bool(b) => *b,
            Value::Integer(n) => *n != 0,
            _ => false,
        }
    }
}

/// The keys of a launchd job that decide how Login Items lists it.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct LaunchPlist {
    pub label: Option<String>,
    /// `Program`, else `ProgramArguments[0]`; for an app's SMAppService
    /// plist, `BundleProgram` (relative to the app) when neither is set.
    pub program: Option<String>,
    /// `BundleProgram`, kept apart: it is relative to the owning app.
    pub bundle_program: Option<String>,
    /// `ProgramArguments` after the program itself.
    pub arguments: Vec<String>,
    pub run_at_load: bool,
    /// `KeepAlive` true, or a non-empty `KeepAlive` dictionary.
    pub keep_alive: bool,
    pub scheduled: bool,
    pub on_demand_triggers: bool,
    /// `LimitLoadToSessionType`, `None` when absent.
    pub session_types: Option<Vec<String>>,
    pub associated_bundle_ids: Vec<String>,
    /// The plist's own `Disabled` key.
    pub disabled: bool,
}

impl LaunchPlist {
    /// Whether launchd loads it in the user's `Aqua` session; an absent key
    /// means it does for an agent.
    pub fn loads_in_aqua(&self) -> bool {
        self.session_types
            .as_ref()
            .is_none_or(|types| types.iter().any(|t| t == "Aqua"))
    }

    pub(crate) fn from_value(value: &Value) -> Option<Self> {
        let Value::Dict(map) = value else {
            return None;
        };
        let get = |key: &str| map.get(key);
        let string = |key: &str| get(key).and_then(Value::as_str).map(str::to_string);
        let strings = |key: &str| -> Vec<String> {
            match get(key) {
                Some(Value::String(s)) => vec![s.clone()],
                Some(Value::Array(items)) => items
                    .iter()
                    .filter_map(Value::as_str)
                    .map(str::to_string)
                    .collect(),
                _ => Vec::new(),
            }
        };
        let mut program_arguments = strings("ProgramArguments");
        let first_argument = (!program_arguments.is_empty()).then(|| program_arguments.remove(0));
        let program = string("Program")
            .filter(|p| !p.is_empty())
            .or(first_argument)
            .filter(|p| !p.is_empty());
        let keep_alive = match get("KeepAlive") {
            Some(Value::Dict(conditions)) => !conditions.is_empty(),
            Some(other) => other.truthy(),
            None => false,
        };
        let present = |key: &str| get(key).is_some();
        Some(Self {
            label: string("Label").filter(|l| !l.trim().is_empty()),
            program,
            bundle_program: string("BundleProgram"),
            arguments: program_arguments,
            run_at_load: get("RunAtLoad").is_some_and(Value::truthy),
            keep_alive,
            scheduled: present("StartInterval") || present("StartCalendarInterval"),
            on_demand_triggers: ["MachServices", "Sockets", "WatchPaths", "QueueDirectories"]
                .iter()
                .any(|key| present(key)),
            session_types: get("LimitLoadToSessionType").map(|_| strings("LimitLoadToSessionType")),
            associated_bundle_ids: strings("AssociatedBundleIdentifiers"),
            disabled: get("Disabled").is_some_and(Value::truthy),
        })
    }
}

/// Reads `path` without following a symlink. The error is the reason a row
/// shows as `unreadable`.
pub fn read(path: &Path) -> Result<LaunchPlist, String> {
    let meta = std::fs::symlink_metadata(path).map_err(|e| e.to_string())?;
    if meta.file_type().is_symlink() {
        return Err("it is a symbolic link".into());
    }
    if !meta.file_type().is_file() {
        return Err("it is not a file".into());
    }
    let mut file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC)
        .open(path)
        .map_err(|e| e.to_string())?;
    let mut bytes = Vec::new();
    (&mut file)
        .take(MAX_PLIST_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(|e| e.to_string())?;
    if bytes.len() as u64 > MAX_PLIST_BYTES {
        return Err("it is too large to be a launchd job".into());
    }
    let value = parse(&bytes)?;
    LaunchPlist::from_value(&value).ok_or_else(|| "it is not a launchd job".into())
}

#[cfg(target_os = "macos")]
fn parse(bytes: &[u8]) -> Result<Value, String> {
    super::cf::parse_plist(bytes)
}

#[cfg(not(target_os = "macos"))]
fn parse(_bytes: &[u8]) -> Result<Value, String> {
    Err("property lists are read on macOS only".into())
}

/// The program `plist` names, made absolute against `app` for an
/// SMAppService `BundleProgram`. Rejects absolute paths or `..` so a
/// `BundleProgram` cannot escape its app bundle.
pub fn program_path(plist: &LaunchPlist, app: Option<&Path>) -> Option<PathBuf> {
    if let Some(program) = &plist.program {
        return Some(PathBuf::from(program));
    }
    let relative = plist.bundle_program.as_deref()?;
    let rel_path = Path::new(relative);
    if relative.is_empty()
        || rel_path.components().any(|component| {
            matches!(
                component,
                Component::RootDir | Component::Prefix(_) | Component::ParentDir
            )
        })
    {
        return None;
    }
    Some(app?.join(rel_path))
}

#[cfg(all(test, target_os = "macos"))]
mod tests {
    use super::*;

    fn write(dir: &Path, name: &str, body: &str) -> PathBuf {
        let path = dir.join(name);
        std::fs::write(&path, body).unwrap();
        path
    }

    pub(crate) fn xml(body: &str) -> String {
        format!(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\"><dict>{body}</dict></plist>\n"
        )
    }

    #[test]
    fn reads_the_keys_login_items_uses() {
        let dir = tempfile::tempdir().unwrap();
        let path = write(
            dir.path(),
            "a.plist",
            &xml("<key>Label</key><string>dev.test.a</string>\
                  <key>ProgramArguments</key><array><string>/bin/sh</string><string>/tmp/x.sh</string></array>\
                  <key>RunAtLoad</key><true/>\
                  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>\
                  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>3</integer></dict>\
                  <key>LimitLoadToSessionType</key><string>Background</string>\
                  <key>AssociatedBundleIdentifiers</key><string>com.example.app</string>"),
        );
        let plist = read(&path).unwrap();
        assert_eq!(plist.label.as_deref(), Some("dev.test.a"));
        assert_eq!(plist.program.as_deref(), Some("/bin/sh"));
        assert_eq!(plist.arguments, vec!["/tmp/x.sh".to_string()]);
        assert!(plist.run_at_load && plist.keep_alive && plist.scheduled);
        assert!(!plist.loads_in_aqua());
        assert_eq!(plist.associated_bundle_ids, vec!["com.example.app"]);
    }

    #[test]
    fn a_symlink_and_garbage_are_errors_not_jobs() {
        let dir = tempfile::tempdir().unwrap();
        let real = write(
            dir.path(),
            "real.plist",
            &xml("<key>Label</key><string>x.y</string>"),
        );
        let link = dir.path().join("link.plist");
        std::os::unix::fs::symlink(&real, &link).unwrap();
        assert!(read(&link).unwrap_err().contains("symbolic link"));
        let junk = write(dir.path(), "junk.plist", "not a plist {");
        assert!(read(&junk).is_err());
        assert!(read(&real).is_ok());
    }

    #[test]
    fn a_binary_plist_reads_like_xml() {
        let dir = tempfile::tempdir().unwrap();
        let path = write(
            dir.path(),
            "b.plist",
            &xml("<key>Label</key><string>dev.test.b</string><key>Program</key><string>/opt/b</string>"),
        );
        let status = std::process::Command::new("/usr/bin/plutil")
            .args(["-convert", "binary1"])
            .arg(&path)
            .status()
            .unwrap();
        assert!(status.success());
        let plist = read(&path).unwrap();
        assert_eq!(plist.program.as_deref(), Some("/opt/b"));
    }

    #[test]
    fn empty_program_falls_back_and_bundle_program_cannot_escape() {
        let dir = tempfile::tempdir().unwrap();
        let path = write(
            dir.path(),
            "empty.plist",
            &xml("<key>Label</key><string>dev.test.empty</string>\
                  <key>Program</key><string></string>\
                  <key>ProgramArguments</key><array><string>/opt/fallback</string><string>--run</string></array>"),
        );
        let plist = read(&path).unwrap();
        assert_eq!(plist.program.as_deref(), Some("/opt/fallback"));
        assert_eq!(plist.arguments, vec!["--run".to_string()]);

        let escaping = LaunchPlist {
            bundle_program: Some("../../tmp/evil".into()),
            ..Default::default()
        };
        assert_eq!(
            program_path(&escaping, Some(Path::new("/Applications/A.app"))),
            None
        );
        let absolute = LaunchPlist {
            bundle_program: Some("/tmp/evil".into()),
            ..Default::default()
        };
        assert_eq!(
            program_path(&absolute, Some(Path::new("/Applications/A.app"))),
            None
        );
        let valid = LaunchPlist {
            bundle_program: Some("Contents/MacOS/Helper".into()),
            ..Default::default()
        };
        assert_eq!(
            program_path(&valid, Some(Path::new("/Applications/A.app"))),
            Some(PathBuf::from("/Applications/A.app/Contents/MacOS/Helper"))
        );
    }
}
