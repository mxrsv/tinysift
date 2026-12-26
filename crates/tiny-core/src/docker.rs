//! What the Docker engine on this Mac holds, object by object, and the removal
//! of the ones a caller picked from that list. Everything goes through the
//! `docker` CLI; the engine's disk is never touched as a file.
//!
//! Removal never forces: no `-f` on an `rm`, no `-v` on `container rm`, no
//! `system prune` and no volume prune, so Docker's own refusal to remove
//! something in use stands.

use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::time::Duration;

use crate::runner::{CommandError, CommandOutcome, CommandRunner};

mod builders;
mod inventory;
mod remove;

pub use builders::{Builder, VolumeRole};
pub use inventory::{
    inventory, BuildCache, Container, DockerSizes, Image, Inventory, Scan, Volume,
};
pub use remove::{remove, ObjectId, Outcome, RemoveError, Report};

/// Bound for one read of the engine. A sleeping engine (Docker Desktop's
/// Resource Saver) takes seconds to wake, and `system df -v` walks every
/// volume.
const SCAN_TIMEOUT: Duration = Duration::from_secs(60);

/// The context's name and the engine it talks to (`unix://…`, `ssh://…`).
pub(crate) const CONTEXT_ARGS: &[&str] = &[
    "context",
    "inspect",
    "--format",
    "{{.Name}} {{.Endpoints.docker.Host}}",
];

/// The app that serves the engine.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Runtime {
    DockerDesktop,
    OrbStack,
    Colima { profile: String },
    RancherDesktop,
    Other,
}

impl Runtime {
    fn of(context: &str, host: &str) -> Self {
        if context.starts_with("colima") || host.contains("/.colima/") {
            // Under `DOCKER_HOST` only the socket's folder names the profile.
            let profile = context.strip_prefix("colima-").or_else(|| {
                let (_, path) = host.split_once("/.colima/")?;
                path.split_once('/').map(|(profile, _)| profile)
            });
            let profile = profile.unwrap_or("default");
            Runtime::Colima {
                profile: profile.to_string(),
            }
        } else if context == "orbstack" || host.contains("/.orbstack/") {
            Runtime::OrbStack
        } else if context == "desktop-linux" || host.contains("/.docker/run/") {
            Runtime::DockerDesktop
        } else if context == "rancher-desktop" || host.contains("/.rd/") {
            Runtime::RancherDesktop
        } else {
            Runtime::Other
        }
    }

    /// Where its engine listens.
    fn socket(&self, home: &Path) -> Option<PathBuf> {
        Some(match self {
            Runtime::DockerDesktop => home.join(".docker/run/docker.sock"),
            Runtime::OrbStack => home.join(".orbstack/run/docker.sock"),
            Runtime::Colima { profile } => home.join(".colima").join(profile).join("docker.sock"),
            Runtime::RancherDesktop => home.join(".rd/docker.sock"),
            Runtime::Other => return None,
        })
    }

    /// Bytes the runtime's disk takes on this Mac (allocated blocks, not the
    /// sparse file's length), or `None` when its file is not where the runtime
    /// puts it.
    pub fn disk_bytes(&self, home: &Path) -> Option<u64> {
        use std::os::unix::fs::MetadataExt;

        let files: Vec<PathBuf> = match self {
            Runtime::DockerDesktop => {
                let vm = home.join("Library/Containers/com.docker.docker/Data/vms/0/data");
                vec![vm.join("Docker.raw"), vm.join("Docker.qcow2")]
            }
            Runtime::OrbStack => {
                let data = home.join("Library/Group Containers/HUAQ24HBR6.dev.orbstack/data");
                vec![data.join("data.img.raw"), data.join("data.img")]
            }
            Runtime::Colima { profile } => {
                let name = match profile.as_str() {
                    "default" => "colima".to_string(),
                    other => format!("colima-{other}"),
                };
                let lima = home.join(".colima/_lima");
                let vm = lima.join(&name);
                vec![
                    lima.join("_disks").join(&name).join("datadisk"),
                    vm.join("diffdisk"),
                    // Lima's newer name for it; a link where both are there.
                    vm.join("disk"),
                ]
            }
            Runtime::RancherDesktop => {
                let vm = home.join("Library/Application Support/rancher-desktop/lima/0");
                vec![vm.join("diffdisk"), vm.join("disk")]
            }
            Runtime::Other => Vec::new(),
        };
        files
            .iter()
            .filter_map(|file| std::fs::symlink_metadata(file).ok())
            .filter(|meta| meta.is_file())
            .map(|meta| meta.blocks() * 512)
            .reduce(|total, bytes| total + bytes)
    }
}

/// A runtime that keeps a disk on this Mac.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RuntimeDisk {
    pub runtime: Runtime,
    pub bytes: u64,
    /// Its engine's socket takes a connection.
    pub running: bool,
}

/// Every runtime with a disk on this Mac, largest first, whichever one Docker
/// points at. Reads file sizes and starts nothing.
pub fn runtime_disks(home: &Path) -> Vec<RuntimeDisk> {
    let mut runtimes = vec![
        Runtime::DockerDesktop,
        Runtime::OrbStack,
        Runtime::RancherDesktop,
    ];
    runtimes.extend(colima_profiles(home));
    let mut disks: Vec<RuntimeDisk> = runtimes
        .into_iter()
        .filter_map(|runtime| {
            let bytes = runtime.disk_bytes(home).filter(|bytes| *bytes > 0)?;
            let running = runtime
                .socket(home)
                .is_some_and(|socket| UnixStream::connect(socket).is_ok());
            Some(RuntimeDisk {
                runtime,
                bytes,
                running,
            })
        })
        .collect();
    disks.sort_by_key(|disk| std::cmp::Reverse(disk.bytes));
    disks
}

/// Each Colima profile has a virtual machine of its own, `colima` or
/// `colima-<profile>`, and its data disk can outlive that.
fn colima_profiles(home: &Path) -> Vec<Runtime> {
    let lima = home.join(".colima/_lima");
    let mut profiles: Vec<String> = [lima.join("_disks"), lima]
        .iter()
        .filter_map(|dir| std::fs::read_dir(dir).ok())
        .flatten()
        .flatten()
        .filter_map(|entry| {
            let name = entry.file_name().into_string().ok()?;
            match name.as_str() {
                "colima" => Some("default".to_string()),
                other => other.strip_prefix("colima-").map(str::to_string),
            }
        })
        .collect();
    profiles.sort();
    profiles.dedup();
    profiles
        .into_iter()
        .map(|profile| Runtime::Colima { profile })
        .collect()
}

/// Whether there is an engine to read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EngineState {
    /// No `docker` command.
    NotInstalled,
    /// The engine's socket does not answer.
    NotRunning { runtime: Runtime },
    /// The context points away from this Mac: nothing is read or removed.
    Remote { host: String },
    /// The engine answered with something else (permission denied, a
    /// timeout, a `docker` too old to print JSON).
    Error { reason: String },
}

/// One engine on this Mac, named once so every later command reaches the
/// same one even if the user switches context meanwhile.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Engine {
    pub runtime: Runtime,
    /// The context's name, or `None` when `DOCKER_HOST` chose the engine.
    context: Option<String>,
    host: String,
    /// The daemon's own id, filled in by a scan.
    daemon: String,
}

impl Engine {
    /// Tells this engine from another one, whatever the context is called.
    pub fn daemon(&self) -> &str {
        &self.daemon
    }

    /// The engine `DOCKER_HOST` or the current context points at, when it is a
    /// `unix://` socket.
    fn current(runner: &dyn CommandRunner, docker_host: Option<&str>) -> Result<Self, EngineState> {
        if let Some(host) = docker_host.filter(|host| !host.is_empty()) {
            return Self::local(None, host);
        }
        let out = read(runner, CONTEXT_ARGS).map_err(|reason| EngineState::Error { reason })?;
        let (context, host) = out
            .trim()
            .split_once(' ')
            .ok_or_else(|| EngineState::Error {
                reason: "docker context inspect named no engine".into(),
            })?;
        Self::local(Some(context.to_string()), host)
    }

    fn local(context: Option<String>, host: &str) -> Result<Self, EngineState> {
        if !host.starts_with("unix://") {
            return Err(EngineState::Remote {
                host: host.to_string(),
            });
        }
        Ok(Engine {
            runtime: Runtime::of(context.as_deref().unwrap_or(""), host),
            context,
            host: host.to_string(),
            daemon: String::new(),
        })
    }

    fn daemon_id(&self, runner: &dyn CommandRunner) -> Result<String, String> {
        let out = self.docker(runner, &["info", "--format", "{{.ID}}"], SCAN_TIMEOUT)?;
        Ok(out.trim().to_string())
    }

    /// Whether the context's name or the socket still leads to the daemon that
    /// was scanned: a context can be re-pointed and another runtime can take
    /// over `/var/run/docker.sock`.
    fn is_unchanged(&self, runner: &dyn CommandRunner) -> bool {
        let host = match &self.context {
            Some(context) => {
                let mut args = CONTEXT_ARGS.to_vec();
                args.insert(2, context);
                read(runner, &args)
                    .ok()
                    .and_then(|out| out.trim().split_once(' ').map(|(_, h)| h.to_string()))
            }
            None => Some(self.host.clone()),
        };
        host.as_deref() == Some(self.host.as_str())
            && !self.daemon.is_empty()
            && self.daemon_id(runner).as_ref() == Ok(&self.daemon)
    }

    /// The flags that send a command to this engine.
    fn target(&self) -> [&str; 2] {
        match &self.context {
            Some(context) => ["--context", context],
            None => ["--host", &self.host],
        }
    }

    /// The builder `system df` reads: the `docker` driver builder carries its
    /// context's name, and is `default` under `DOCKER_HOST`.
    fn builder(&self) -> &str {
        self.context.as_deref().unwrap_or("default")
    }

    /// Runs `docker args…` against this engine, returning its stdout, or the
    /// first line Docker printed on stderr.
    fn docker(
        &self,
        runner: &dyn CommandRunner,
        args: &[&str],
        timeout: Duration,
    ) -> Result<String, String> {
        finish(self.outcome(runner, args, timeout))
    }

    fn outcome(
        &self,
        runner: &dyn CommandRunner,
        args: &[&str],
        timeout: Duration,
    ) -> Result<CommandOutcome, CommandError> {
        let mut full = self.target().to_vec();
        full.extend_from_slice(args);
        runner.output("docker", &full, timeout)
    }

    /// Like `docker` for an `inspect` of many objects: one that vanished since
    /// it was listed fails the command, and the rest are still printed.
    fn inspect(&self, runner: &dyn CommandRunner, args: &[&str]) -> Result<String, String> {
        match self.outcome(runner, args, SCAN_TIMEOUT) {
            Ok(out) if !out.success() && out.stderr.to_ascii_lowercase().contains("no such ") => {
                Ok(out.stdout)
            }
            other => finish(other),
        }
    }
}

/// `Ok` only when Docker talks to an engine on this Mac: `DOCKER_HOST` when
/// set, else the current context's endpoint, is a `unix://` socket. A remote
/// engine would make a figure another machine's and a removal delete its
/// data. A context Docker cannot inspect is not local.
pub(crate) fn require_local_engine(
    runner: &dyn CommandRunner,
    docker_host: Option<&str>,
) -> Result<(), String> {
    match Engine::current(runner, docker_host) {
        Ok(_) => Ok(()),
        Err(EngineState::Remote { host }) => Err(format!(
            "Docker points at {host}, not this Mac, so nothing is listed or pruned"
        )),
        Err(EngineState::Error { reason }) => {
            Err(format!("docker context inspect failed: {reason}"))
        }
        Err(_) => Err("Docker has no engine on this Mac".into()),
    }
}

/// Reads one command's answer with no engine flags.
fn read(runner: &dyn CommandRunner, args: &[&str]) -> Result<String, String> {
    finish(runner.output("docker", args, SCAN_TIMEOUT))
}

fn finish(result: Result<CommandOutcome, CommandError>) -> Result<String, String> {
    let outcome = result.map_err(|error| error.to_string())?;
    if outcome.success() {
        return Ok(outcome.stdout);
    }
    Err(outcome
        .stderr
        .lines()
        .map(str::trim)
        .find(|line| !line.is_empty() && !line.starts_with("WARNING"))
        .unwrap_or("no error output")
        .to_string())
}

/// Docker's words for a socket nothing answers on, or a command it never
/// finished.
fn is_unreachable(reason: &str) -> bool {
    let reason = reason.to_ascii_lowercase();
    !reason.contains("permission denied")
        && (reason.contains("failed to connect to the docker api")
            || reason.contains("cannot connect to the docker daemon")
            || reason.contains("connection refused")
            || reason.contains("did not finish within"))
}

/// Parses `1.23GB` / `456MB` / `0B` / `100kB` into bytes. docker uses
/// powers of 1000 for "GB"/"MB"/etc per its CLI convention.
pub(crate) fn parse_human_size(s: &str) -> Option<u64> {
    let s = s.trim();
    if s.is_empty() {
        return None;
    }
    let (num_part, unit_part): (String, String) =
        s.chars().partition(|c| c.is_ascii_digit() || *c == '.');
    let num: f64 = num_part.parse().ok()?;
    let mult: f64 = match unit_part.trim() {
        "B" | "" => 1.0,
        "kB" | "KB" => 1_000.0,
        "MB" => 1_000_000.0,
        "GB" => 1_000_000_000.0,
        "TB" => 1_000_000_000_000.0,
        _ => return None,
    };
    Some((num * mult).round() as u64)
}

#[cfg(test)]
mod tests;
