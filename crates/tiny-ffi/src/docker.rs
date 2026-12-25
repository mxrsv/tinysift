//! The Docker page's operations over core's `docker`: one read-only scan, and
//! the removal of objects picked from it.
//!
//! Each scan that reaches an engine is stored under a new `generation`,
//! replacing the previous one; any other answer drops it. `docker_remove`
//! takes the generation and the picked objects, so consent is only ever what
//! that scan listed. It lasts `PREVIEW_TTL` and one run: a selection refused
//! before the first command leaves it usable. The scan holds its own gate
//! slot and the removal the write gate.

use std::path::{Path, PathBuf};
use std::sync::{Arc, MutexGuard, PoisonError};
use std::time::{Instant, SystemTime};

use tiny_core::docker::{self, Inventory, RemoveError, Runtime, Scan};
use tiny_core::runner::CommandRunner;

use crate::clean::{app_runner, PREVIEW_TTL};
use crate::session::{CancellationToken, ScanSlot};
use crate::{FfiError, TinySession};

mod records;
#[cfg(test)]
mod tests;

pub use records::*;

/// Session-held Docker state: the last scan that reached an engine.
#[derive(Default)]
pub(crate) struct DockerState {
    generation: u64,
    scan: Option<StoredScan>,
}

struct StoredScan {
    generation: u64,
    at: Instant,
    inventory: Inventory,
}

/// Hears each object of a removal as its turn comes and as it ends. Called on
/// the thread that runs the removal.
#[uniffi::export(with_foreign)]
pub trait DockerRemovalListener: Send + Sync {
    fn on_started(&self, object: FfiDockerObject);
    fn on_finished(&self, object: FfiDockerObject, outcome: FfiDockerOutcome);
}

#[uniffi::export]
impl TinySession {
    /// Lists the images, containers, volumes and build cache of the Docker
    /// engine on this Mac. Read-only. `Busy` while a write or another Docker
    /// scan runs.
    pub fn docker_scan(&self) -> Result<FfiDockerScan, FfiError> {
        let home = self.clean_home().ok();
        let runner = app_runner();
        self.scan_docker(
            runner.as_ref(),
            docker_host().as_deref(),
            buildx_dir(home.as_deref()).as_deref(),
            home.as_deref(),
            SystemTime::now(),
        )
    }

    /// Removes `objects` from the engine the scan `generation` read, one at a
    /// time: containers, images, volumes, then the old build caches. Raising
    /// `token` lets the current command finish and leaves the rest.
    /// `PreviewInvalid` when the scan was replaced, spent or older than
    /// `PREVIEW_TTL`, or Docker now leads to another engine; `InvalidInput`
    /// for a selection that scan does not allow. Nothing is removed then.
    pub fn docker_remove(
        &self,
        generation: u64,
        objects: Vec<FfiDockerObject>,
        token: Arc<CancellationToken>,
        listener: Arc<dyn DockerRemovalListener>,
    ) -> Result<FfiDockerRemoval, FfiError> {
        let home = self.clean_home().ok();
        let runner = app_runner();
        self.remove_docker(
            runner.as_ref(),
            home.as_deref(),
            generation,
            objects,
            &token,
            listener.as_ref(),
        )
    }
}

/// `DOCKER_HOST`, which wins over the context as it does for `docker`.
fn docker_host() -> Option<String> {
    std::env::var("DOCKER_HOST").ok()
}

/// buildx's own folder, found as buildx finds it.
fn buildx_dir(home: Option<&Path>) -> Option<PathBuf> {
    let set = |name: &str| {
        std::env::var_os(name)
            .filter(|dir| !dir.is_empty())
            .map(PathBuf::from)
    };
    set("BUILDX_CONFIG")
        .or_else(|| set("DOCKER_CONFIG").map(|dir| dir.join("buildx")))
        .or_else(|| home.map(|home| home.join(".docker/buildx")))
}

impl TinySession {
    fn docker_state(&self) -> MutexGuard<'_, DockerState> {
        self.docker.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// `docker_scan` with its runner, environment, home and clock passed in
    /// (the test seam).
    pub(crate) fn scan_docker(
        &self,
        runner: &dyn CommandRunner,
        docker_host: Option<&str>,
        buildx_dir: Option<&Path>,
        home: Option<&Path>,
        now: SystemTime,
    ) -> Result<FfiDockerScan, FfiError> {
        let _gate = self.begin_scan(ScanSlot::Docker)?;
        let scan = docker::inventory(runner, docker_host, buildx_dir, now);
        let mut state = self.docker_state();
        state.scan = None;
        Ok(match scan {
            Scan::Ready(inventory) => {
                state.generation += 1;
                let generation = state.generation;
                let disk = home.and_then(|home| inventory.engine.runtime.disk_bytes(home));
                let report = FfiDockerReport::new(generation, &inventory, disk);
                state.scan = Some(StoredScan {
                    generation,
                    at: Instant::now(),
                    inventory: *inventory,
                });
                FfiDockerScan::Ready { report }
            }
            Scan::Unavailable(engine) => FfiDockerScan::unavailable(engine, home),
        })
    }

    /// `docker_remove` with its runner and home passed in (the test seam).
    pub(crate) fn remove_docker(
        &self,
        runner: &dyn CommandRunner,
        home: Option<&Path>,
        generation: u64,
        objects: Vec<FfiDockerObject>,
        token: &CancellationToken,
        listener: &dyn DockerRemovalListener,
    ) -> Result<FfiDockerRemoval, FfiError> {
        let _gate = self.begin()?;
        let invalid = |detail: &str| FfiError::PreviewInvalid {
            detail: detail.into(),
        };
        let stored = self
            .docker_state()
            .scan
            .take_if(|scan| scan.generation == generation)
            .ok_or_else(|| invalid("the Docker scan was replaced or used; scan again"))?;
        if stored.at.elapsed() > PREVIEW_TTL {
            return Err(invalid("the Docker scan expired; scan again"));
        }
        token.check()?;
        let runtime: &Runtime = &stored.inventory.engine.runtime;
        let disk = || home.and_then(|home| runtime.disk_bytes(home));
        let disk_before = disk();
        let selected: Vec<docker::ObjectId> = objects.into_iter().map(Into::into).collect();
        let outcome = docker::remove(
            runner,
            &stored.inventory,
            &selected,
            token.flag(),
            &mut |id, outcome| match outcome {
                None => listener.on_started(id.into()),
                Some(outcome) => listener.on_finished(id.into(), outcome.into()),
            },
        );
        match outcome {
            Ok(report) => Ok(FfiDockerRemoval::new(report, disk_before, disk())),
            Err(RemoveError::EngineChanged) => {
                Err(invalid("Docker now leads to another engine; scan again"))
            }
            Err(refused) => {
                // Nothing ran, so the same scan still stands.
                self.docker_state().scan = Some(stored);
                Err(FfiError::InvalidInput {
                    detail: refused.to_string(),
                })
            }
        }
    }
}
