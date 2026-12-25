//! What the Docker operations hand to Swift. Sizes are bytes; the words in
//! `created` and `status` are Docker's own.

use std::path::Path;

use tiny_core::docker::{
    runtime_disks, BuildCache, EngineState, Inventory, ObjectId, Outcome, Report, Runtime,
    RuntimeDisk, VolumeRole,
};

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
        /// The other runtimes with a disk on this Mac, largest first.
        others: Vec<FfiDockerDisk>,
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
pub struct FfiDockerDisk {
    pub runtime: FfiDockerRuntime,
    pub bytes: u64,
    pub running: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerReport {
    /// Names this scan to `docker_remove`.
    pub generation: u64,
    /// The daemon's own id: what was picked on one engine means nothing on
    /// another.
    pub engine: String,
    pub runtime: FfiDockerRuntime,
    pub images: Vec<FfiDockerImage>,
    pub containers: Vec<FfiDockerContainer>,
    pub volumes: Vec<FfiDockerVolume>,
    /// The engine's own build cache, then that of each other builder on it.
    pub cache: FfiDockerBuildCache,
    pub builders: Vec<FfiDockerBuilder>,
    /// Whether `builders` is every builder saved on this Mac.
    pub all_builders: bool,
    /// Docker's own totals, with the volumes that are a builder's cache under
    /// build cache. Adding image rows up does not give them.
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
    /// Whole days since its last pull, build or tag on this Mac; `None` where
    /// the engine does not say.
    pub tagged_days: Option<u64>,
    /// Tagged, in no container, and not pulled or built for 30 days.
    pub old_and_unused: bool,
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
    pub role: FfiDockerVolumeRole,
}

/// What a volume is to the builders that keep their cache in one.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDockerVolumeRole {
    Data,
    /// Counted in `FfiDockerReport.builders`.
    ListedCache,
    /// A builder's cache that could not be listed.
    UnlistedCache,
    /// The cache of a builder that is gone.
    LeftoverCache,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerBuilder {
    pub name: String,
    pub cache: FfiDockerBuildCache,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDockerBuildCache {
    /// Unused for 7 days or more: what `BuildCache` and `Builder` remove. A ceiling.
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
    Builder { name: String },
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
                others: home
                    .map(runtime_disks)
                    .unwrap_or_default()
                    .iter()
                    .filter(|disk| disk.runtime != runtime)
                    .map(Into::into)
                    .collect(),
                runtime: (&runtime).into(),
            },
            EngineState::Remote { host } => Self::Remote { host },
            EngineState::Error { reason } => Self::Error { reason },
        }
    }
}

/// The disks runtimes leave behind once their `docker` command is gone.
fn leftover_disk(home: &Path) -> Option<u64> {
    runtime_disks(home)
        .iter()
        .map(|disk| disk.bytes)
        .reduce(|total, bytes| total + bytes)
}

impl From<&RuntimeDisk> for FfiDockerDisk {
    fn from(disk: &RuntimeDisk) -> Self {
        Self {
            runtime: (&disk.runtime).into(),
            bytes: disk.bytes,
            running: disk.running,
        }
    }
}

impl From<VolumeRole> for FfiDockerVolumeRole {
    fn from(role: VolumeRole) -> Self {
        match role {
            VolumeRole::Data => Self::Data,
            VolumeRole::ListedCache => Self::ListedCache,
            VolumeRole::UnlistedCache => Self::UnlistedCache,
            VolumeRole::LeftoverCache => Self::LeftoverCache,
        }
    }
}

impl From<&BuildCache> for FfiDockerBuildCache {
    fn from(cache: &BuildCache) -> Self {
        Self {
            stale_records: cache.stale_records as u64,
            stale_bytes: cache.stale_bytes,
            recent_records: cache.recent_records as u64,
            recent_bytes: cache.recent_bytes,
        }
    }
}

impl FfiDockerReport {
    pub(super) fn new(generation: u64, inventory: &Inventory, disk_bytes: Option<u64>) -> Self {
        Self {
            generation,
            engine: inventory.engine.daemon().to_string(),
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
                    tagged_days: image.tagged_days,
                    old_and_unused: image.is_old_and_unused(),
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
                    role: volume.role.into(),
                })
                .collect(),
            cache: (&inventory.cache).into(),
            builders: inventory
                .builders
                .iter()
                .map(|builder| FfiDockerBuilder {
                    name: builder.name.clone(),
                    cache: (&builder.cache).into(),
                })
                .collect(),
            all_builders: inventory.all_builders,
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
            FfiDockerObject::Builder { name } => Self::Builder(name),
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
            ObjectId::Builder(name) => Self::Builder { name: name.clone() },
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
