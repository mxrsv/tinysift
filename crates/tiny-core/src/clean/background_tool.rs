//! Stopping a tool that keeps a cache busy with no window to quit: the sccache
//! server. The tool's own stop command only, through the bounded runner; never
//! a signal and never a shell.
//!
//! A build that loses its server fails, so nothing is stopped while a compiler
//! or a build tool runs, and an unanswered check refuses.

use std::thread;
use std::time::{Duration, Instant};

use super::process::AppProbe;
use crate::runner::CommandRunner;

/// Any of these may be compiling through the server.
const BUILDERS: &[&str] = &[
    "cargo", "rustc", "clang", "clang++", "gcc", "g++", "cc", "c++", "ninja", "make",
];

/// The server waits up to 10 s for its last requests before it exits.
const STOP_TIMEOUT: Duration = Duration::from_secs(15);
const EXIT_WAIT: Duration = Duration::from_secs(12);
const EXIT_POLL: Duration = Duration::from_millis(250);

struct Tool {
    process: &'static str,
    stop: &'static [&'static str],
}

const TOOLS: &[Tool] = &[Tool {
    process: "sccache",
    stop: &["--stop-server"],
}];

/// What can be done now about a tool that holds a cache.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ToolState {
    /// It runs, and nothing that needs it does.
    Stoppable,
    /// A build that may use it runs.
    InUse {
        by: String,
    },
    NotRunning,
    /// Not a tool TinySift stops, or its command was not found.
    Unsupported,
    /// A process check gave no answer.
    Unknown {
        detail: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ToolStop {
    /// No process of that name is left.
    Stopped,
    /// Nothing was run: `tool_state` was not `Stoppable`.
    Refused(ToolState),
    /// The command ran, and a process of that name is still there: a server on
    /// another port or socket does not answer it.
    StillRunning,
    Failed {
        detail: String,
    },
}

fn tool(process: &str) -> Option<&'static Tool> {
    TOOLS.iter().find(|tool| tool.process == process)
}

/// Whether the tool behind `process` can be stopped now. Read-only.
pub fn tool_state(process: &str, runner: &dyn CommandRunner, probe: &dyn AppProbe) -> ToolState {
    let Some(tool) = tool(process) else {
        return ToolState::Unsupported;
    };
    match probe.probe(tool.process) {
        Ok(true) => {}
        Ok(false) => return ToolState::NotRunning,
        Err(detail) => return ToolState::Unknown { detail },
    }
    for builder in BUILDERS {
        match probe.probe(builder) {
            Ok(false) => {}
            Ok(true) => {
                return ToolState::InUse {
                    by: builder.to_string(),
                }
            }
            Err(detail) => return ToolState::Unknown { detail },
        }
    }
    if !runner.which(tool.process) {
        return ToolState::Unsupported;
    }
    ToolState::Stoppable
}

/// Stops the tool behind `process` with its own command, after checking again
/// that nothing uses it, and waits for its processes to go.
pub fn stop_tool(process: &str, runner: &dyn CommandRunner, probe: &dyn AppProbe) -> ToolStop {
    stop_within(process, runner, probe, EXIT_WAIT)
}

fn stop_within(
    process: &str,
    runner: &dyn CommandRunner,
    probe: &dyn AppProbe,
    wait: Duration,
) -> ToolStop {
    let state = tool_state(process, runner, probe);
    let (Some(tool), ToolState::Stoppable) = (tool(process), &state) else {
        return match state {
            ToolState::NotRunning => ToolStop::Stopped,
            state => ToolStop::Refused(state),
        };
    };
    // The exit code decides nothing: only a server that is gone counts.
    if let Err(error) = runner.output(tool.process, tool.stop, STOP_TIMEOUT) {
        return ToolStop::Failed {
            detail: error.to_string(),
        };
    }
    let deadline = Instant::now() + wait;
    loop {
        match probe.probe(tool.process) {
            Ok(false) => return ToolStop::Stopped,
            Ok(true) if Instant::now() >= deadline => return ToolStop::StillRunning,
            Ok(true) => thread::sleep(EXIT_POLL.min(wait)),
            Err(detail) => return ToolStop::Failed { detail },
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runner::test_support::MockRunner;
    use std::collections::HashSet;

    const STOP: &str = "sccache --stop-server";

    /// Answers from the runner's calls: `sccache` is gone once the stop ran,
    /// unless it `stays`.
    struct Probe<'a> {
        runner: &'a MockRunner,
        running: HashSet<&'static str>,
        failing: Option<&'static str>,
        stays: bool,
    }

    impl AppProbe for Probe<'_> {
        fn probe(&self, name: &str) -> Result<bool, String> {
            if self.failing == Some(name) {
                return Err("no answer".into());
            }
            let stopped = !self.stays && name == "sccache" && ran(self.runner);
            Ok(self.running.contains(name) && !stopped)
        }
    }

    fn ran(runner: &MockRunner) -> bool {
        runner
            .output_calls
            .lock()
            .unwrap()
            .iter()
            .any(|c| c == STOP)
    }

    fn runner(status: i32) -> MockRunner {
        MockRunner::new()
            .with_which("sccache")
            .with_exit("sccache", &["--stop-server"], status, "")
    }

    fn probe<'a>(runner: &'a MockRunner, running: &[&'static str]) -> Probe<'a> {
        Probe {
            runner,
            running: running.iter().copied().collect(),
            failing: None,
            stays: false,
        }
    }

    fn stop(process: &str, runner: &MockRunner, probe: &Probe<'_>) -> ToolStop {
        stop_within(process, runner, probe, Duration::from_millis(1))
    }

    #[test]
    fn an_idle_server_is_stopped_with_its_own_command() {
        let runner = runner(0);
        let probe = probe(&runner, &["sccache"]);
        assert_eq!(tool_state("sccache", &runner, &probe), ToolState::Stoppable);
        assert!(!ran(&runner), "reading the state runs nothing");
        assert_eq!(stop("sccache", &runner, &probe), ToolStop::Stopped);
        assert!(ran(&runner));
    }

    #[test]
    fn a_build_or_an_unanswered_check_keeps_the_server() {
        for builder in BUILDERS {
            let runner = runner(0);
            let probe = probe(&runner, &["sccache", builder]);
            assert_eq!(
                stop("sccache", &runner, &probe),
                ToolStop::Refused(ToolState::InUse {
                    by: builder.to_string()
                })
            );
            assert!(!ran(&runner), "{builder}");
        }
        for failing in ["sccache", "rustc"] {
            let runner = runner(0);
            let mut probe = probe(&runner, &["sccache"]);
            probe.failing = Some(failing);
            assert!(matches!(
                stop("sccache", &runner, &probe),
                ToolStop::Refused(ToolState::Unknown { .. })
            ));
            assert!(!ran(&runner), "{failing}");
        }
    }

    #[test]
    fn a_server_that_stays_is_a_failure_whatever_the_command_said() {
        for status in [0, 2] {
            let runner = runner(status);
            let mut probe = probe(&runner, &["sccache"]);
            probe.stays = true;
            assert_eq!(stop("sccache", &runner, &probe), ToolStop::StillRunning);
        }
    }

    #[test]
    fn only_a_known_tool_that_is_found_is_stopped() {
        let runner = runner(0);
        let chrome = probe(&runner, &["Google Chrome", "sccache"]);
        assert_eq!(
            stop("Google Chrome", &runner, &chrome),
            ToolStop::Refused(ToolState::Unsupported)
        );
        assert_eq!(
            stop("sccache", &MockRunner::new(), &chrome),
            ToolStop::Refused(ToolState::Unsupported)
        );
        assert_eq!(
            stop("sccache", &runner, &probe(&runner, &[])),
            ToolStop::Stopped
        );
        assert!(!ran(&runner));
    }
}
