//! Running-app detection.
//!
//! Wraps `pgrep -a -x <name>` (exit 0 = at least one matching process) behind
//! the `AppProbe` trait so tests can inject deterministic answers. `-a`: by
//! default `pgrep` leaves out its own ancestors, so the terminal, editor or
//! agent a command runs inside, and this app itself, would read as not running.
//! A failed `pgrep` is an error, never "not running".

use super::open_files::Running;
use std::path::Path;
use std::time::Duration;

use crate::runner::CommandRunner;

/// Absolute so a Finder-launched app does not depend on its minimal `PATH`.
pub(crate) const PGREP: &str = "/usr/bin/pgrep";
const PROBE_TIMEOUT: Duration = Duration::from_secs(5);

/// Fallible running-app check. `Err` means the answer is unknown, and a
/// caller acting on the result must refuse rather than assume "not running".
pub trait AppProbe {
    fn probe(&self, name: &str) -> Result<bool, String>;

    /// Whether any process runs an executable inside `bundle`: the app or a
    /// helper it ships, whatever their names. Read from the process table, so
    /// a test probe gets the real answer unless it overrides this.
    fn probe_bundle(&self, bundle: &Path) -> Result<bool, String> {
        Ok(crate::processes::runs_from(bundle))
    }
}

/// `pgrep -a -x` through the bounded runner: exit 0 = running, exit 1 = not
/// running, anything else (other exit, spawn failure, timeout) = unknown.
pub struct RunnerProbe<'r>(pub &'r dyn CommandRunner);

impl AppProbe for RunnerProbe<'_> {
    fn probe(&self, name: &str) -> Result<bool, String> {
        pgrep(self.0, &["-a", "-x", "--", &escape_regex(name)])
    }
}

/// `pgrep -f`: whether any command line matches the extended regex
/// `pattern`. For tools that run as a script (`node …/pnpm.cjs`), whose
/// process name is the interpreter's. Unknown is an error, as in `RunnerProbe`.
pub fn command_line_running(runner: &dyn CommandRunner, pattern: &str) -> Result<bool, String> {
    pgrep(runner, &["-a", "-f", "--", pattern])
}

/// `command_line_running` for a program the user knows as `name`.
pub(crate) fn running_by_command_line(
    runner: &dyn CommandRunner,
    pattern: &str,
    name: &str,
) -> Running {
    match command_line_running(runner, pattern) {
        Ok(false) => Running::Nobody,
        Ok(true) => Running::By(name.into()),
        Err(why) => Running::CannotTell(format!("running-{name} check failed: {why}")),
    }
}

/// How many processes have exactly this name. Unknown is an error, as in
/// `RunnerProbe`.
pub(crate) fn running_count(runner: &dyn CommandRunner, name: &str) -> Result<usize, String> {
    let args = ["-a", "-x", "--", &escape_regex(name)];
    Ok(match pgrep_output(runner, &args)? {
        Some(pids) => pids.lines().count(),
        None => 0,
    })
}

fn pgrep(runner: &dyn CommandRunner, args: &[&str]) -> Result<bool, String> {
    Ok(pgrep_output(runner, args)?.is_some())
}

/// The PIDs `pgrep` listed, one per line, or `None` when nothing matched.
fn pgrep_output(runner: &dyn CommandRunner, args: &[&str]) -> Result<Option<String>, String> {
    let outcome = runner
        .output(PGREP, args, PROBE_TIMEOUT)
        .map_err(|e| e.to_string())?;
    match outcome.status {
        Some(0) => Ok(Some(outcome.stdout)),
        Some(1) => Ok(None),
        status => Err(format!(
            "pgrep exited with {status:?}: {}",
            outcome.stderr.trim()
        )),
    }
}

/// `pgrep` matches an extended regex; app names such as `c++` must match
/// literally.
fn escape_regex(name: &str) -> String {
    name.chars().fold(String::new(), |mut out, c| {
        if r"\.^$|?*+()[]{}".contains(c) {
            out.push('\\');
        }
        out.push(c);
        out
    })
}

#[cfg(test)]
pub mod test_support {
    use super::AppProbe;
    use std::collections::HashSet;
    use std::path::Path;
    use std::process::{Child, Command};

    /// A process named `name` whose executable sits in `folder`: a copy of
    /// `/bin/sleep`, signed again, since macOS kills a copied system binary.
    /// The caller kills it.
    pub fn run_from(folder: &Path, name: &str) -> Child {
        std::fs::create_dir_all(folder).unwrap();
        let exe = folder.join(name);
        std::fs::copy("/bin/sleep", &exe).unwrap();
        let signed = Command::new("/usr/bin/codesign")
            .args(["--force", "--sign", "-"])
            .arg(&exe)
            .output()
            .unwrap();
        assert!(signed.status.success(), "{signed:?}");
        let child = Command::new(&exe).arg("30").spawn().unwrap();
        // Until `exec` is done the process table may show the parent's image.
        std::thread::sleep(std::time::Duration::from_millis(200));
        child
    }

    /// A probe whose answer is always unknown.
    pub struct FailingProbe;

    impl AppProbe for FailingProbe {
        fn probe(&self, _name: &str) -> Result<bool, String> {
            Err("probe unavailable".into())
        }
    }

    pub struct MockChecker {
        running: HashSet<String>,
    }

    impl MockChecker {
        pub fn with_running<I, S>(names: I) -> Self
        where
            I: IntoIterator<Item = S>,
            S: Into<String>,
        {
            Self {
                running: names.into_iter().map(Into::into).collect(),
            }
        }

        pub fn none() -> Self {
            Self {
                running: HashSet::new(),
            }
        }
    }

    impl AppProbe for MockChecker {
        fn probe(&self, name: &str) -> Result<bool, String> {
            Ok(self.running.contains(name))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::process::Command;

    #[test]
    fn runner_probe_distinguishes_running_absent_and_unknown() {
        use crate::runner::test_support::MockRunner;
        use crate::runner::{CommandError, CommandOutcome};
        let exit = |code| {
            Ok(CommandOutcome {
                status: Some(code),
                stdout: String::new(),
                stderr: String::new(),
            })
        };
        let runner = MockRunner::new()
            .with_output(PGREP, &["-a", "-x", "--", "Xcode"], exit(0))
            .with_output(PGREP, &["-a", "-x", "--", "Mail"], exit(1))
            .with_output(PGREP, &["-a", "-x", "--", "Bad"], exit(2))
            .with_output(
                PGREP,
                &["-a", "-x", "--", "Slow"],
                Err(CommandError::Timeout {
                    bin: PGREP.into(),
                    timeout_ms: 5000,
                }),
            );
        let probe = RunnerProbe(&runner);
        assert_eq!(probe.probe("Xcode"), Ok(true));
        assert_eq!(probe.probe("Mail"), Ok(false));
        assert!(probe.probe("Bad").is_err());
        assert!(probe.probe("Slow").is_err());
    }

    #[test]
    fn runner_probe_works_against_the_real_pgrep() {
        use crate::runner::RealRunner;
        // pgrep excludes its own ancestors (so not `launchd`); a child is not one.
        let mut child = Command::new("/bin/sleep").arg("5").spawn().unwrap();
        let probe = RunnerProbe(&RealRunner);
        let running = probe.probe("sleep");
        let absent = probe.probe("tiny-no-such-process-xyz");
        let _ = child.kill();
        let _ = child.wait();
        assert_eq!(running, Ok(true));
        assert_eq!(absent, Ok(false));
    }

    /// RE2: `tiny clean` run from a terminal, an editor or an agent must see
    /// that app. This test binary is `pgrep`'s parent.
    #[test]
    fn runner_probe_sees_its_own_ancestors() {
        use crate::runner::RealRunner;
        let exe = std::env::current_exe().unwrap();
        let name = exe.file_name().unwrap().to_str().unwrap();
        assert_eq!(RunnerProbe(&RealRunner).probe(name), Ok(true), "{name}");
    }

    /// SS-2: a helper of another name keeps the app running.
    #[test]
    fn bundle_probe_sees_a_helper_of_another_name() {
        use crate::runner::RealRunner;
        let dir = tempfile::tempdir().unwrap();
        let bundle = dir.path().join("Fixture.app");
        let mut helper = super::test_support::run_from(
            &bundle.join("Contents/Library/LoginItems/Helper.app/Contents/MacOS"),
            "tiny-fixture-helper",
        );
        let probe = RunnerProbe(&RealRunner);
        let inside = probe.probe_bundle(&bundle);
        let sibling = probe.probe_bundle(&dir.path().join("Fixture"));
        let by_name = probe.probe("Fixture");
        let _ = helper.kill();
        let _ = helper.wait();
        let after = probe.probe_bundle(&bundle);
        assert_eq!((inside, sibling, by_name), (Ok(true), Ok(false), Ok(false)));
        assert_eq!(after, Ok(false));
    }

    #[test]
    fn app_names_are_matched_literally_not_as_regex() {
        use crate::runner::RealRunner;
        assert_eq!(escape_regex("c++"), r"c\+\+");
        assert_eq!(escape_regex("abc("), r"abc\(");
        let mut child = Command::new("/bin/sleep").arg("5").spawn().unwrap();
        let probe = RunnerProbe(&RealRunner);
        let results: Vec<_> = ["c++", "[", "abc(", "sl..p", "-x"]
            .iter()
            .map(|name| probe.probe(name))
            .collect();
        let _ = child.kill();
        let _ = child.wait();
        // `[` alone is an invalid regex and `sl..p` would match `sleep`.
        assert_eq!(results, vec![Ok(false); 5]);
    }
}
