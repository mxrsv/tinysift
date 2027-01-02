//! What a process runs, crossing the boundary. Filled only by `process_tasks`.

use tiny_core::processes::{task, ProcessInfo};

/// What one process runs, for telling one `node` from another.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiProcessTask {
    pub pid: u32,
    pub start_time: u64,
    /// `next dev`. `None` when the process's own name already says it, or nothing safe does.
    pub name: Option<String>,
    /// The name is a package runner's (`npm run dev`): what it started says more.
    pub is_runner: bool,
    /// A browser started to be driven by a program: headless, or with a debugging connection.
    pub is_automated_browser: bool,
}

impl FfiProcessTask {
    pub(super) fn read(process: &ProcessInfo) -> Self {
        let task = task::task(process);
        Self {
            pid: process.pid,
            start_time: process.start_time,
            name: task.name,
            is_runner: task.is_runner,
            is_automated_browser: task.is_automated_browser,
        }
    }
}

#[cfg(test)]
mod tests {
    use crate::TinySession;

    #[test]
    fn a_running_script_is_named_and_a_gone_process_is_left_out() {
        let session = TinySession::new();
        let mut child = std::process::Command::new("/usr/bin/perl")
            .args(["-w", "/dev/stdin", "serve"])
            .stdin(std::process::Stdio::piped())
            .spawn()
            .unwrap();
        let read = session.process_tasks(vec![child.id(), u32::MAX]);
        child.kill().unwrap();
        child.wait().unwrap();
        assert_eq!(read.iter().map(|t| t.pid).collect::<Vec<_>>(), [child.id()]);
        assert!(read[0].start_time > 0);
        if cfg!(target_os = "macos") {
            assert_eq!(read[0].name.as_deref(), Some("stdin serve"));
        }
    }
}
