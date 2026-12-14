//! What the Docker operations hand to Swift. Sizes are bytes; the words in
//! `created` and `status` are Docker's own.

use std::path::Path;

use tiny_core::docker::{EngineState, Inventory, ObjectId, Outcome, Report, Runtime};

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDockerRuntime {
    DockerDesktop,
    OrbStack,
    Colima { profile: String },
    RancherDesktop,
    Other,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDockerScan {
    Ready {
        report: FfiDockerReport,
    },
    /// No `docker` command. `disk_bytes` is a runtime's disk left on this
    /// Mac, when there is one.
    NotInstalled {
        disk_bytes: Option<u64>,
    },
    NotRunning {
        runtime: FfiDockerRuntime,
        disk_bytes: Option<u64>,
    },
    /// The context points away from this Mac; nothing was read.
    Remote {
        host: String,
    },
    Error {
        reason: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerReport {
    /// Names this scan to `docker_remove`.
    pub generation: u64,
    pub runtime: FfiDockerRuntime,
    pub images: Vec<FfiDockerImage>,
    pub containers: Vec<FfiDockerContainer>,
    pub volumes: Vec<FfiDockerVolume>,
    pub cache: FfiDockerBuildCache,
    /// Docker's own totals. Adding image rows up does not give them.
    pub images_bytes: u64,
    pub containers_bytes: u64,
    pub volumes_bytes: u64,
    pub build_cache_bytes: u64,
    /// The runtime's disk on this Mac.
    pub disk_bytes: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerImage {
    pub id: String,
    pub tags: Vec<String>,
    /// Set without a tag for an image pulled by digest.
    pub repository: Option<String>,
    pub unique_bytes: u64,
    pub shared_bytes: u64,
    pub created: String,
    /// Ids of the containers made from it.
    pub containers: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerContainer {
    pub id: String,
    pub name: String,
    pub image: String,
    pub status: String,
    /// Only a stopped container can be picked.
    pub stopped: bool,
    pub bytes: u64,
    pub project: Option<String>,
    /// Names of the volumes it mounts.
    pub volumes: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerVolume {
    pub name: String,
    pub bytes: Option<u64>,
    pub anonymous: bool,
    /// Ids of the containers that mount it.
    pub containers: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerBuildCache {
    /// Unused for 7 days or more: what `BuildCache` removes. A ceiling.
    pub stale_records: u64,
    pub stale_bytes: u64,
    pub recent_records: u64,
    pub recent_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDockerObject {
    Container { id: String },
    Image { id: String },
    Volume { name: String },
    BuildCache,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDockerOutcome {
    Removed,
    /// Docker's first line of why not.
    Failed {
        reason: String,
    },
    /// It changed since the scan, so it was left alone.
    Changed,
    NotAttempted,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerResult {
    pub object: FfiDockerObject,
    pub outcome: FfiDockerOutcome,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerRemoval {
    pub results: Vec<FfiDockerResult>,
    /// How much smaller Docker's total is; `None` when it could not be read.
    pub freed_bytes: Option<u64>,
    /// The runtime's disk on this Mac before and after. It can shrink late,
    /// or only once the build cache goes.
    pub disk_before_bytes: Option<u64>,
    pub disk_after_bytes: Option<u64>,
}

impl From<&Runtime> for FfiDockerRuntime {
    fn from(runtime: &Runtime) -> Self {
        match runtime {
            Runtime::DockerDesktop => Self::DockerDesktop,
            Runtime::OrbStack => Self::OrbStack,
            Runtime::Colima { profile } => Self::Colima {
                profile: profile.clone(),
            },
            Runtime::RancherDesktop => Self::RancherDesktop,
            Runtime::Other => Self::Other,
        }
    }
}

impl FfiDockerScan {
    pub(super) fn unavailable(state: EngineState, home: Option<&Path>) -> Self {
        match state {
            EngineState::NotInstalled => Self::NotInstalled {
                disk_bytes: home.and_then(leftover_disk),
            },
            EngineState::NotRunning { runtime } => Self::NotRunning {
                disk_bytes: home.and_then(|home| runtime.disk_bytes(home)),
                runtime: (&runtime).into(),
            },
            EngineState::Remote { host } => Self::Remote { host },
            EngineState::Error { reason } => Self::Error { reason },
        }
    }
}

/// The disks runtimes leave behind once their `docker` command is gone.
fn leftover_disk(home: &Path) -> Option<u64> {
    [
        Runtime::DockerDesktop,
        Runtime::OrbStack,
        Runtime::Colima {
            profile: "default".into(),
        },
    ]
    .iter()
    .filter_map(|runtime| runtime.disk_bytes(home))
    .reduce(|total, bytes| total + bytes)
}

impl FfiDockerReport {
    pub(super) fn new(generation: u64, inventory: &Inventory, disk_bytes: Option<u64>) -> Self {
        Self {
            generation,
            runtime: (&inventory.engine.runtime).into(),
            images: inventory
                .images
                .iter()
                .map(|image| FfiDockerImage {
                    id: image.id.clone(),
                    tags: image.tags.clone(),
                    repository: image.repository.clone(),
                    unique_bytes: image.unique_bytes,
                    shared_bytes: image.shared_bytes,
                    created: image.created.clone(),
                    containers: image.containers.clone(),
                })
                .collect(),
            containers: inventory
                .containers
                .iter()
                .map(|container| FfiDockerContainer {
                    id: container.id.clone(),
                    name: container.name.clone(),
                    image: container.image.clone(),
                    status: container.status.clone(),
                    stopped: container.is_stopped(),
                    bytes: container.bytes,
                    project: container.project.clone(),
                    volumes: container.volumes.clone(),
                })
                .collect(),
            volumes: inventory
                .volumes
                .iter()
                .map(|volume| FfiDockerVolume {
                    name: volume.name.clone(),
                    bytes: volume.bytes,
                    anonymous: volume.anonymous,
                    containers: volume.containers.clone(),
                })
                .collect(),
            cache: FfiDockerBuildCache {
                stale_records: inventory.cache.stale_records as u64,
                stale_bytes: inventory.cache.stale_bytes,
                recent_records: inventory.cache.recent_records as u64,
                recent_bytes: inventory.cache.recent_bytes,
            },
            images_bytes: inventory.sizes.images,
            containers_bytes: inventory.sizes.containers,
            volumes_bytes: inventory.sizes.volumes,
            build_cache_bytes: inventory.sizes.build_cache,
            disk_bytes,
        }
    }
}

impl From<FfiDockerObject> for ObjectId {
    fn from(object: FfiDockerObject) -> Self {
        match object {
            FfiDockerObject::Container { id } => Self::Container(id),
            FfiDockerObject::Image { id } => Self::Image(id),
            FfiDockerObject::Volume { name } => Self::Volume(name),
            FfiDockerObject::BuildCache => Self::BuildCache,
        }
    }
}

impl From<&ObjectId> for FfiDockerObject {
    fn from(id: &ObjectId) -> Self {
        match id {
            ObjectId::Container(id) => Self::Container { id: id.clone() },
            ObjectId::Image(id) => Self::Image { id: id.clone() },
            ObjectId::Volume(name) => Self::Volume { name: name.clone() },
            ObjectId::BuildCache => Self::BuildCache,
        }
    }
}

impl From<&Outcome> for FfiDockerOutcome {
    fn from(outcome: &Outcome) -> Self {
        match outcome {
            Outcome::Removed => Self::Removed,
            Outcome::Failed(reason) => Self::Failed {
                reason: reason.clone(),
            },
            Outcome::Changed => Self::Changed,
            Outcome::NotAttempted => Self::NotAttempted,
        }
    }
}

impl FfiDockerRemoval {
    pub(super) fn new(
        report: Report,
        disk_before_bytes: Option<u64>,
        disk_after_bytes: Option<u64>,
    ) -> Self {
        Self {
            results: report
                .results
                .iter()
                .map(|(id, outcome)| FfiDockerResult {
                    object: id.into(),
                    outcome: outcome.into(),
                })
                .collect(),
            freed_bytes: report.freed_bytes,
            disk_before_bytes,
            disk_after_bytes,
        }
    }
}
