//! D15: what counts as Apple's own, which Login Items never lists or
//! touches. Decided by the program's path or its code signature, never by a
//! `com.apple.*` label: an item with such a label whose program is not
//! signed by Apple is listed with `not_apple_signed`.
//!
//! The path rule is instant and runs while listing. The signature check
//! (`codesign`, 6–644 ms per program) runs afterwards, in parallel, cached
//! by path + modification time ([`SignatureCache`]).

use std::collections::HashMap;
use std::path::{Component, Path, PathBuf};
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

/// Apple-signed wrappers that launch another program; unwrap them so
/// `/usr/bin/env node ...` or `/usr/bin/open -a MyApp` are never mistaken
/// for Apple's own system services.
const MAX_WRAPPER_DEPTH: usize = 8;

/// An interpreter or launcher wrapper's subject: unwraps `env`, `nohup`,
/// `caffeinate` and `open`, then judges an interpreter by its script file.
/// Inline commands (`-c`, `-e`, `-lc`) and relative paths are never Apple's.
pub fn subject(program: Option<&Path>, arguments: &[String]) -> Subject {
    let Some(initial) = program else {
        return Subject::Unknown;
    };
    let mut current: PathBuf = initial.to_path_buf();
    let mut args = arguments;

    for _ in 0..MAX_WRAPPER_DEPTH {
        let Some(name) = current.file_name().and_then(|n| n.to_str()) else {
            return Subject::File(current);
        };
        match name {
            "open" => return Subject::NotApple,
            "env" => {
                let Some((cmd, rest)) = unwrap_env(args) else {
                    return Subject::NotApple;
                };
                current = PathBuf::from(cmd);
                args = rest;
                continue;
            }
            "nohup" => {
                let Some((cmd, rest)) = args.split_first() else {
                    return Subject::NotApple;
                };
                current = PathBuf::from(cmd);
                args = rest;
                continue;
            }
            "caffeinate" => {
                let Some((cmd, rest)) = unwrap_caffeinate(args) else {
                    return Subject::NotApple;
                };
                current = PathBuf::from(cmd);
                args = rest;
                continue;
            }
            _ => break,
        }
    }

    let Some(interpreter_name) = current
        .file_name()
        .and_then(|n| n.to_str())
        .filter(|name| INTERPRETERS.contains(name))
    else {
        return if current.is_absolute() {
            Subject::File(current)
        } else {
            Subject::NotApple
        };
    };

    let mut after_double_dash = false;
    for arg in args {
        if !after_double_dash {
            if arg == "--" {
                after_double_dash = true;
                continue;
            }
            if is_inline_code_flag(interpreter_name, arg) {
                return Subject::NotApple;
            }
            if arg.starts_with('-') {
                continue;
            }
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

fn is_inline_code_flag(interpreter: &str, arg: &str) -> bool {
    let inline_flag = match interpreter {
        "node" | "ruby" | "perl" | "osascript" => b'e',
        // POSIX shells and Python use `-c` for inline code (`-e` in shells is `errexit`).
        _ => b'c',
    };
    arg.starts_with('-')
        && !arg.starts_with("--")
        && arg.len() > 1
        && arg[1..].bytes().all(|b| b.is_ascii_alphabetic())
        && arg[1..].bytes().any(|b| b == inline_flag)
}

fn unwrap_env(args: &[String]) -> Option<(&str, &[String])> {
    let mut index = 0;
    while let Some(arg) = args.get(index) {
        if arg == "--" {
            let cmd = args.get(index + 1)?;
            return Some((cmd.as_str(), &args[index + 2..]));
        }
        if matches!(arg.as_str(), "-u" | "-C" | "-P" | "-S") {
            // `-S` splits one string into arguments; we cannot safely locate a
            // signed Apple target inside it, so treat it as user-defined.
            if arg == "-S" {
                return None;
            }
            index += 2;
            continue;
        }
        if arg.starts_with('-') || arg.contains('=') {
            index += 1;
            continue;
        }
        return Some((arg.as_str(), &args[index + 1..]));
    }
    None
}

fn unwrap_caffeinate(args: &[String]) -> Option<(&str, &[String])> {
    let mut index = 0;
    while let Some(arg) = args.get(index) {
        if matches!(arg.as_str(), "-t" | "-w") {
            index += 2;
            continue;
        }
        if arg.starts_with('-') {
            index += 1;
            continue;
        }
        return Some((arg.as_str(), &args[index + 1..]));
    }
    None
}

/// The path rule: a subject under a system folder is Apple's. Rejects `..`
/// segments so `/System/../tmp/x` is never treated as a system path.
pub fn under_system_dir(path: &Path) -> bool {
    if path
        .components()
        .any(|component| matches!(component, Component::ParentDir))
    {
        return false;
    }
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

/// Checks one file, through the cache. A check that did not finish reads as
/// unsigned here, and is not remembered.
pub fn check(path: &Path, runner: &dyn CommandRunner, cache: &SignatureCache) -> Signature {
    verdict(path, runner, cache).unwrap_or(Signature {
        apple: false,
        team_id: None,
    })
}

/// `None` when nothing was judged: `codesign` did not finish, as while macOS
/// waits for the person to answer its question about the file's folder, or
/// they answered Don't Allow.
fn verdict(path: &Path, runner: &dyn CommandRunner, cache: &SignatureCache) -> Option<Signature> {
    if let Some(found) = cache.get(path) {
        return Some(found);
    }
    let path_text = path.to_string_lossy();
    let verified = runner
        .output(
            CODESIGN,
            &["--verify", "-R=anchor apple", "--", &path_text],
            CODESIGN_TIMEOUT,
        )
        .ok()?;
    if !verified.success() && refused(path) {
        return None;
    }
    let apple = verified.success();
    let team_id = if apple {
        None
    } else {
        let Ok(outcome) = runner.output(
            CODESIGN,
            &["-dv", "--verbose=2", "--", &path_text],
            CODESIGN_TIMEOUT,
        ) else {
            // Not Apple's is known; whose it is can be asked again.
            return Some(Signature {
                apple: false,
                team_id: None,
            });
        };
        parse_team_id(&outcome.stderr).or(parse_team_id(&outcome.stdout))
    };
    let signature = Signature { apple, team_id };
    cache.put(path, signature.clone());
    Some(signature)
}

/// Whether macOS keeps this process out of `path`: `EPERM`, where a file mode
/// gives `EACCES`. Asked of the file, never read from `codesign`'s words, which
/// repeat a path the item's author chose.
/// Waits for as long as macOS asks the person about the folder.
pub(super) fn refused(path: &Path) -> bool {
    let opened = std::fs::metadata(path).and_then(|found| {
        if found.is_dir() {
            std::fs::read_dir(path).map(|_| ())
        } else if found.is_file() {
            std::fs::File::open(path).map(|_| ())
        } else {
            // A pipe would never answer.
            Ok(())
        }
    });
    opened.is_err_and(|e| e.raw_os_error() == Some(libc::EPERM))
}

/// Checks every path, `CHECK_THREADS` at a time, on a pool of its own so
/// nothing queues behind or ahead of Rayon's global pool. Paths already in
/// `cache` are answered without spawning any threads; one that could not be
/// judged is left out.
pub fn check_all(
    paths: &[PathBuf],
    runner: &dyn CommandRunner,
    cache: &SignatureCache,
) -> HashMap<PathBuf, Signature> {
    use rayon::prelude::*;
    let mut results = HashMap::with_capacity(paths.len());
    let mut uncached = Vec::new();
    for path in paths {
        if let Some(found) = cache.get(path) {
            results.insert(path.clone(), found);
        } else {
            uncached.push(path);
        }
    }
    if uncached.is_empty() {
        return results;
    }
    let threads = uncached.len().min(CHECK_THREADS);
    let fresh: HashMap<PathBuf, Signature> = match rayon::ThreadPoolBuilder::new()
        .num_threads(threads)
        .thread_name(|i| format!("tiny-login-sign-{i}"))
        .build()
    {
        Ok(pool) => pool.install(|| {
            uncached
                .par_iter()
                .filter_map(|path| Some(((*path).clone(), verdict(path, runner, cache)?)))
                .collect()
        }),
        Err(_) => uncached
            .iter()
            .filter_map(|path| Some(((*path).clone(), verdict(path, runner, cache)?)))
            .collect(),
    };
    results.extend(fresh);
    results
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
    fn wrappers_and_combined_inline_flags_are_never_hidden_as_apple() {
        assert_eq!(
            subject(
                Some(Path::new("/usr/bin/env")),
                &args(&["FOO=1", "node", "/Users/a/server.js"])
            ),
            Subject::File("/Users/a/server.js".into())
        );
        assert_eq!(
            subject(
                Some(Path::new("/usr/bin/env")),
                &args(&["python3", "-c", "import time"])
            ),
            Subject::NotApple
        );
        assert_eq!(
            subject(Some(Path::new("/usr/bin/open")), &args(&["-a", "MyApp"])),
            Subject::NotApple
        );
        assert_eq!(
            subject(
                Some(Path::new("/usr/bin/nohup")),
                &args(&["/opt/tool/daemon"])
            ),
            Subject::File("/opt/tool/daemon".into())
        );
        assert_eq!(
            subject(
                Some(Path::new("/usr/bin/caffeinate")),
                &args(&["-i", "/opt/tool/daemon"])
            ),
            Subject::File("/opt/tool/daemon".into())
        );
        assert_eq!(
            subject(
                Some(Path::new("/bin/sh")),
                &args(&["-lc", "/System/Library/CoreServices/foo"])
            ),
            Subject::NotApple
        );
        assert_eq!(
            subject(
                Some(Path::new("/bin/sh")),
                &args(&["-e", "/System/Library/CoreServices/foo.sh"])
            ),
            Subject::File("/System/Library/CoreServices/foo.sh".into())
        );
        assert_eq!(
            subject(
                Some(Path::new("/bin/bash")),
                &args(&["-eu", "/Users/a/run.sh"])
            ),
            Subject::File("/Users/a/run.sh".into())
        );
        assert_eq!(
            subject(
                Some(Path::new("/usr/bin/osascript")),
                &args(&["-e", "display dialog \"hi\""])
            ),
            Subject::NotApple
        );
        assert_eq!(
            subject(Some(Path::new("/usr/bin/perl")), &args(&["-ne", "print"])),
            Subject::NotApple
        );
    }

    #[test]
    fn system_dirs_are_prefix_matched_on_whole_folders() {
        assert!(under_system_dir(Path::new("/System/Library/x")));
        assert!(under_system_dir(Path::new("/usr/libexec/x")));
        assert!(under_system_dir(Path::new("/usr/sbin/x")));
        assert!(!under_system_dir(Path::new("/usr/sbinx/x")));
        assert!(!under_system_dir(Path::new("/usr/bin/python3")));
        assert!(!under_system_dir(Path::new("/System/../tmp/evil")));
    }

    #[test]
    fn team_id_is_read_from_codesign_details() {
        let text = "Executable=/A\nAuthority=Developer ID Application: X (ABCDE12345)\nTeamIdentifier=ABCDE12345\n";
        assert_eq!(parse_team_id(text).as_deref(), Some("ABCDE12345"));
        assert_eq!(parse_team_id("TeamIdentifier=not set\n"), None);
    }
}
