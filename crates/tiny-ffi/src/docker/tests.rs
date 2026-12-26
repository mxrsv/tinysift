//! A fake `docker` with one tagged image and one volume.

use std::sync::Mutex;
use std::time::Duration;

use tiny_core::runner::{CommandError, CommandOutcome, CommandOutput};

use super::*;

#[derive(Default)]
struct FakeDocker {
    /// The daemon's id; a test changes it to stand for another engine.
    daemon: Mutex<String>,
    calls: Mutex<Vec<String>>,
}

impl FakeDocker {
    fn new() -> Self {
        let fake = Self::default();
        *fake.daemon.lock().unwrap() = "daemon-1".into();
        fake
    }

    fn removals(&self) -> Vec<String> {
        let calls = self.calls.lock().unwrap();
        calls
            .iter()
            .filter(|c| c.contains(" rm "))
            .cloned()
            .collect()
    }
}

impl CommandRunner for FakeDocker {
    fn which(&self, _bin: &str) -> bool {
        true
    }

    fn run(&self, _bin: &str, _args: &[&str]) -> CommandOutput {
        unreachable!("every Docker command is bounded")
    }

    fn output(
        &self,
        _bin: &str,
        args: &[&str],
        _timeout: Duration,
    ) -> Result<CommandOutcome, CommandError> {
        let line = args.join(" ");
        self.calls.lock().unwrap().push(line.clone());
        let stdout = if line.starts_with("context inspect") {
            "orbstack unix:///tmp/d.sock".into()
        } else if line.contains("info --format") {
            self.daemon.lock().unwrap().clone()
        } else if line.contains("system df -v") {
            r#"{"Images":[{"ID":"sha256:a","CreatedSince":"1 day ago","UniqueSize":"2MB","SharedSize":"0B"}],"Containers":[],"Volumes":[{"Name":"data","Size":"1MB","Labels":""}],"BuildCache":[]}"#.into()
        } else if line.contains("system df") {
            r#"{"Type":"Images","Size":"2MB"}"#.into()
        } else if line.contains("images -a") {
            r#"{"ID":"sha256:a","Repository":"app","Tag":"1"}"#.into()
        } else if line.contains("volume inspect") {
            "data\t2026-01-01T00:00:00Z\tnull".into()
        } else {
            String::new()
        };
        Ok(CommandOutcome {
            status: Some(0),
            stdout,
            stderr: String::new(),
        })
    }
}

#[derive(Default)]
struct Heard(Mutex<Vec<String>>);

impl DockerRemovalListener for Heard {
    fn on_started(&self, object: FfiDockerObject) {
        self.0.lock().unwrap().push(format!("start {object:?}"));
    }

    fn on_finished(&self, _object: FfiDockerObject, outcome: FfiDockerOutcome) {
        self.0.lock().unwrap().push(format!("end {outcome:?}"));
    }
}

fn scan(session: &TinySession, docker: &FakeDocker) -> FfiDockerReport {
    match session.scan_docker(docker, None, None, None, SystemTime::now()) {
        Ok(FfiDockerScan::Ready { report }) => report,
        other => panic!("{other:?}"),
    }
}

fn remove(
    session: &TinySession,
    docker: &FakeDocker,
    generation: u64,
    objects: Vec<FfiDockerObject>,
) -> Result<FfiDockerRemoval, FfiError> {
    session.remove_docker(
        docker,
        None,
        generation,
        objects,
        &CancellationToken::new(),
        &Heard::default(),
    )
}

fn volume() -> Vec<FfiDockerObject> {
    vec![FfiDockerObject::Volume {
        name: "data".into(),
    }]
}

#[test]
fn a_removal_takes_the_named_scan_once() {
    let (session, docker) = (TinySession::new(), FakeDocker::new());
    let first = scan(&session, &docker);
    let second = scan(&session, &docker);
    assert!(matches!(
        remove(&session, &docker, first.generation, volume()),
        Err(FfiError::PreviewInvalid { .. })
    ));
    let heard = Heard::default();
    let removal = session
        .remove_docker(
            &docker,
            None,
            second.generation,
            volume(),
            &CancellationToken::new(),
            &heard,
        )
        .unwrap();
    assert_eq!(removal.results[0].outcome, FfiDockerOutcome::Removed);
    assert_eq!(heard.0.lock().unwrap().len(), 2);
    assert!(matches!(
        remove(&session, &docker, second.generation, volume()),
        Err(FfiError::PreviewInvalid { .. })
    ));
    assert_eq!(docker.removals().len(), 1);
}

#[test]
fn a_refused_selection_removes_nothing_and_keeps_the_scan() {
    let (session, docker) = (TinySession::new(), FakeDocker::new());
    let report = scan(&session, &docker);
    let unknown = vec![FfiDockerObject::Volume {
        name: "other".into(),
    }];
    assert!(matches!(
        remove(&session, &docker, report.generation, unknown),
        Err(FfiError::InvalidInput { .. })
    ));
    assert!(docker.removals().is_empty());
    assert!(remove(&session, &docker, report.generation, volume()).is_ok());
}

#[test]
fn another_engine_removes_nothing_and_spends_the_scan() {
    let (session, docker) = (TinySession::new(), FakeDocker::new());
    let report = scan(&session, &docker);
    *docker.daemon.lock().unwrap() = "daemon-2".into();
    assert!(matches!(
        remove(&session, &docker, report.generation, volume()),
        Err(FfiError::PreviewInvalid { .. })
    ));
    *docker.daemon.lock().unwrap() = "daemon-1".into();
    assert!(remove(&session, &docker, report.generation, volume()).is_err());
    assert!(docker.removals().is_empty());
}

#[test]
fn the_gate_holds_a_removal_off_a_scan_and_a_write() {
    let (session, docker) = (TinySession::new(), FakeDocker::new());
    let report = scan(&session, &docker);
    let scanning = session.begin_scan(ScanSlot::Docker).unwrap();
    assert!(matches!(
        remove(&session, &docker, report.generation, volume()),
        Err(FfiError::Busy)
    ));
    drop(scanning);
    let _write = session.begin().unwrap();
    assert!(matches!(
        session.scan_docker(&docker, None, None, None, SystemTime::now()),
        Err(FfiError::Busy)
    ));
}

/// Colima off, with a disk of Docker Desktop's beside it.
struct Off;

impl CommandRunner for Off {
    fn which(&self, _bin: &str) -> bool {
        true
    }

    fn run(&self, _bin: &str, _args: &[&str]) -> CommandOutput {
        unreachable!("every Docker command is bounded")
    }

    fn output(
        &self,
        _bin: &str,
        args: &[&str],
        _timeout: Duration,
    ) -> Result<CommandOutcome, CommandError> {
        let context = args.starts_with(&["context", "inspect"]);
        Ok(CommandOutcome {
            status: Some(if context { 0 } else { 1 }),
            stdout: "colima unix:///Users/me/.colima/default/docker.sock".into(),
            stderr: "Cannot connect to the Docker daemon".into(),
        })
    }
}

#[test]
fn an_engine_that_is_off_names_the_other_disks() {
    let home = std::env::temp_dir().join(format!("tiny-ffi-docker-{}", std::process::id()));
    let disk = |path: &str| {
        let path = home.join(path);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, [1_u8; 8192]).unwrap();
    };
    disk(".colima/_lima/_disks/colima/datadisk");
    disk("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw");
    let scan = TinySession::new()
        .scan_docker(&Off, None, None, Some(&home), SystemTime::now())
        .unwrap();
    std::fs::remove_dir_all(&home).unwrap();
    let FfiDockerScan::NotRunning {
        runtime,
        disk_bytes,
        others,
    } = scan
    else {
        panic!("{scan:?}")
    };
    assert_eq!(
        runtime,
        FfiDockerRuntime::Colima {
            profile: "default".into()
        }
    );
    assert!(disk_bytes.is_some_and(|bytes| bytes > 0));
    assert_eq!(others.len(), 1, "{others:?}");
    assert_eq!(others[0].runtime, FfiDockerRuntime::DockerDesktop);
    assert!(!others[0].running);
}
