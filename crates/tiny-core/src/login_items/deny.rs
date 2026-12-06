//! D15: what counts as Apple's own, which Login Items never lists or
//! touches. Decided by the program's path or its code signature, never by a
//! `com.apple.*` label: an item with such a label whose program is not
//! signed by Apple is listed with `not_apple_signed`.
//!
//! The path rule is instant and runs while listing. The signature check
//! (`codesign`, 6–644 ms per program) runs afterwards, in parallel, cached
//! by path + modification time ([`SignatureCache`]).

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, SystemTime};

use crate::runner::CommandRunner;

pub(crate) const CODESIGN: &str = "/usr/bin/codesign";
const CODESIGN_TIMEOUT: Duration = Duration::from_secs(15);
/// `codesign` waits on disk, not CPU; this many run at once.
const CHECK_THREADS: usize = 8;

/// Programs under these folders are Apple's (sealed system volume or
/// Apple-only tool folders).
pub const SYSTEM_DIRS: &[&str] = &["/System/", "/usr/libexec/", "/usr/sbin/"];

/// Tentative rule (open question 2, deferred 2026-12-05): when an item's
/// program is one of these interpreters, the item is judged by the script
/// it runs, not by the Apple-signed interpreter.
pub const INTERPRETERS: &[&str] = &[
    "sh",
    "bash",
    "zsh",
    "dash",
    "ksh",
    "csh",
    "tcsh",
    "python",
    "python3",
    "node",
    "ruby",
    "perl",
    "osascript",
];

/// What the Apple check looks at for one item.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Subject {
    /// The file whose path and signature decide.
    File(PathBuf),
    /// An interpreter running something that is not a script file
    /// (`sh -c '…'`): never Apple's.
    NotApple,
    /// No program is known (an override with no plist).
    Unknown,
}

/// The tentative interpreter rule in one place: an interpreter's subject
/// is its first argument that is not an option; an inline command (`-c`,
/// `-e`) or a relative script is never Apple's.
pub fn subject(program: Option<&Path>, arguments: &[String]) -> Subject {
    let Some(program) = program else {
        return Subject::Unknown;
    };
    let is_interpreter = program
        .file_name()
        .and_then(|n| n.to_str())
        .is_some_and(|name| INTERPRETERS.contains(&name));
    if !is_interpreter {
        return Subject::File(program.to_path_buf());
    }
    for arg in arguments {
        if arg == "-c" || arg == "-e" {
            return Subject::NotApple;
        }
        if arg.starts_with('-') {
            continue;
        }
        let script = Path::new(arg);
        return if script.is_absolute() {
            Subject::File(script.to_path_buf())
        } else {
            Subject::NotApple
        };
    }
    // An interpreter reading its script from somewhere else (stdin).
    Subject::NotApple
}

/// The path rule: a subject under a system folder is Apple's.
pub fn under_system_dir(path: &Path) -> bool {
    let text = path.to_string_lossy();
    SYSTEM_DIRS.iter().any(|dir| text.starts_with(dir))
}

/// One signature verdict.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Signature {
    /// `codesign --verify -R="anchor apple"` passed.
    pub apple: bool,
    /// The `TeamIdentifier`, when signed by a developer.
    pub team_id: Option<String>,
}

/// Verdicts by path + modification time, shared across reads of a session.
#[derive(Debug, Default)]
pub struct SignatureCache {
    entries: Mutex<HashMap<(PathBuf, Option<SystemTime>), Signature>>,
}

impl SignatureCache {
    fn key(path: &Path) -> (PathBuf, Option<SystemTime>) {
        let modified = std::fs::metadata(path).and_then(|m| m.modified()).ok();
        (path.to_path_buf(), modified)
    }

    pub fn get(&self, path: &Path) -> Option<Signature> {
        let key = Self::key(path);
        self.entries
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .get(&key)
            .cloned()
    }

    fn put(&self, path: &Path, signature: Signature) {
        let key = Self::key(path);
        self.entries
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .insert(key, signature);
    }

    pub fn len(&self) -> usize {
        self.entries.lock().map(|e| e.len()).unwrap_or_default()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }
}

/// Checks one file, through the cache.
pub fn check(path: &Path, runner: &dyn CommandRunner, cache: &SignatureCache) -> Signature {
    if let Some(found) = cache.get(path) {
        return found;
    }
    let path_text = path.to_string_lossy();
    let apple = runner
        .output(
            CODESIGN,
            &["--verify", "-R=anchor apple", &path_text],
            CODESIGN_TIMEOUT,
        )
        .is_ok_and(|outcome| outcome.success());
    let team_id = if apple {
        None
    } else {
        runner
            .output(
                CODESIGN,
                &["-dv", "--verbose=2", &path_text],
                CODESIGN_TIMEOUT,
            )
            .ok()
            .and_then(|outcome| parse_team_id(&outcome.stderr).or(parse_team_id(&outcome.stdout)))
    };
    let signature = Signature { apple, team_id };
    cache.put(path, signature.clone());
    signature
}

/// Checks every path, `CHECK_THREADS` at a time, on a pool of its own so
/// nothing queues behind or ahead of Rayon's global pool.
pub fn check_all(
    paths: &[PathBuf],
    runner: &dyn CommandRunner,
    cache: &SignatureCache,
) -> HashMap<PathBuf, Signature> {
    use rayon::prelude::*;
    let run = || {
        paths
            .par_iter()
            .map(|path| (path.clone(), check(path, runner, cache)))
            .collect()
    };
    match rayon::ThreadPoolBuilder::new()
        .num_threads(CHECK_THREADS)
        .thread_name(|i| format!("tiny-login-sign-{i}"))
        .build()
    {
        Ok(pool) => pool.install(run),
        Err(_) => paths
            .iter()
            .map(|path| (path.clone(), check(path, runner, cache)))
            .collect(),
    }
}

fn parse_team_id(text: &str) -> Option<String> {
    text.lines()
        .find_map(|line| line.trim().strip_prefix("TeamIdentifier="))
        .map(str::trim)
        .filter(|id| !id.is_empty() && *id != "not set")
        .map(str::to_string)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(list: &[&str]) -> Vec<String> {
        list.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn an_interpreter_is_judged_by_its_script() {
        let sh = Path::new("/bin/sh");
        assert_eq!(
            subject(Some(sh), &args(&["-l", "/Users/a/run.sh"])),
            Subject::File("/Users/a/run.sh".into())
        );
        assert_eq!(
            subject(Some(sh), &args(&["-c", "echo hi"])),
            Subject::NotApple
        );
        assert_eq!(
            subject(Some(Path::new("/usr/bin/python3")), &args(&["rel.py"])),
            Subject::NotApple
        );
        assert_eq!(
            subject(Some(Path::new("/opt/x/bin/tool")), &args(&["--flag"])),
            Subject::File("/opt/x/bin/tool".into())
        );
        assert_eq!(subject(None, &[]), Subject::Unknown);
    }

    #[test]
    fn system_dirs_are_prefix_matched_on_whole_folders() {
        assert!(under_system_dir(Path::new("/System/Library/x")));
        assert!(under_system_dir(Path::new("/usr/libexec/x")));
        assert!(under_system_dir(Path::new("/usr/sbin/x")));
        assert!(!under_system_dir(Path::new("/usr/sbinx/x")));
        assert!(!under_system_dir(Path::new("/usr/bin/python3")));
    }

    #[test]
    fn team_id_is_read_from_codesign_details() {
        let text = "Executable=/A\nAuthority=Developer ID Application: X (ABCDE12345)\nTeamIdentifier=ABCDE12345\n";
        assert_eq!(parse_team_id(text).as_deref(), Some("ABCDE12345"));
        assert_eq!(parse_team_id("TeamIdentifier=not set\n"), None);
    }
}
