//! The cache of `docker buildx` builders that run in a container of their own
//! (the `docker-container` driver). `system df` counts none of it as build
//! cache: it sits in a volume named after the builder's node, so without this
//! it reads as somebody's data.
//!
//! Which builders exist comes from buildx's own files, not from `buildx ls`,
//! which connects to every builder, one on another machine included.

use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

use serde::Deserialize;

use super::inventory::{is_stale, lines, own_bytes, BuildCache, Container};
use super::Engine;
use crate::runner::CommandRunner;

/// Bound for one builder's listing: it answers from its own database.
const BUILDER_TIMEOUT: Duration = Duration::from_secs(20);

/// A builder as buildx saved it.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "PascalCase")]
pub(super) struct Saved {
    name: String,
    driver: String,
    #[serde(default)]
    nodes: Option<Vec<Node>>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "PascalCase")]
struct Node {
    name: String,
    /// A context's name or a socket.
    endpoint: String,
}

impl Saved {
    fn nodes(&self) -> &[Node] {
        self.nodes.as_deref().unwrap_or_default()
    }

    /// Whether every node is a container on `engine`. One node elsewhere rules
    /// the builder out: buildx lists and prunes all of them together.
    fn is_on(&self, engine: &Engine) -> bool {
        self.driver == "docker-container"
            && !self.nodes().is_empty()
            && self.nodes().iter().all(|node| {
                engine.context.as_deref() == Some(node.endpoint.as_str())
                    || node.endpoint == engine.host
            })
    }
}

/// A builder whose cache was read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Builder {
    pub name: String,
    pub cache: BuildCache,
    /// What a removal compares with, so a name that now stands for other
    /// nodes is left alone.
    saved: Saved,
}

/// What a volume is to the builders.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VolumeRole {
    /// Nothing says it is build cache.
    Data,
    /// The cache of one of [`Builders::read`], counted there.
    ListedCache,
    /// A builder's cache that could not be listed: it is stopped, or its
    /// buildx is too old.
    UnlistedCache,
    /// The cache of a builder that is gone, which no build reads again.
    LeftoverCache,
}

#[derive(Debug, Default)]
pub(super) struct Builders {
    /// Every builder saved on this Mac; `None` when that cannot be told.
    saved: Option<Vec<Saved>>,
    pub(super) read: Vec<Builder>,
}

impl Builders {
    /// Reads the cache of every builder that runs on `engine`. One that does
    /// not answer is left out.
    pub(super) fn read(
        runner: &dyn CommandRunner,
        engine: &Engine,
        dir: Option<&Path>,
        containers: &[Container],
        now: SystemTime,
    ) -> Self {
        let saved = dir.and_then(saved);
        let running = |node: &Node| {
            containers
                .iter()
                .any(|c| c.name == container_name(&node.name) && c.state == "running")
        };
        let read = saved
            .iter()
            .flatten()
            .filter(|builder| builder.is_on(engine) && builder.nodes().iter().all(running))
            .filter_map(|builder| {
                Some(Builder {
                    name: builder.name.clone(),
                    cache: cache(runner, engine, &builder.name, now).ok()?,
                    saved: builder.clone(),
                })
            })
            .collect();
        Self { saved, read }
    }

    /// Whether `read` leaves out no saved builder.
    pub(super) fn is_all(&self) -> bool {
        self.saved
            .as_ref()
            .is_some_and(|saved| saved.len() == self.read.len())
    }

    /// `labels` and `users` are the volume's own labels as JSON and the names
    /// of the containers that mount it.
    pub(super) fn role(&self, volume: &str, labels: &str, users: &[&str]) -> VolumeRole {
        let node = volume
            .strip_prefix(PREFIX)
            .and_then(|name| name.strip_suffix("_state"));
        let (Some(saved), Some(node)) = (&self.saved, node) else {
            return VolumeRole::Data;
        };
        // buildx labels nothing, and mounts the volume in one container only.
        if !matches!(labels, "null" | "{}")
            || users.iter().any(|user| *user != container_name(node))
        {
            return VolumeRole::Data;
        }
        let holds = |builder: &Saved| {
            builder.driver == "docker-container" && builder.nodes().iter().any(|n| n.name == node)
        };
        if self.read.iter().any(|builder| holds(&builder.saved)) {
            VolumeRole::ListedCache
        } else if saved.iter().any(holds) || !users.is_empty() {
            VolumeRole::UnlistedCache
        } else {
            VolumeRole::LeftoverCache
        }
    }
}

impl Builder {
    /// Whether buildx still means the same nodes by this name.
    pub(super) fn is_unchanged(&self, dir: Option<&Path>) -> bool {
        dir.and_then(saved)
            .is_some_and(|saved| saved.contains(&self.saved))
    }
}

const PREFIX: &str = "buildx_buildkit_";

fn container_name(node: &str) -> String {
    format!("{PREFIX}{node}")
}

/// Whether a saved builder has this context's name. buildx would then take
/// the name for that builder, wherever its nodes are.
pub(super) fn hides_context(dir: Option<&Path>, context: &str) -> bool {
    dir.and_then(saved)
        .is_some_and(|saved| saved.iter().any(|builder| builder.name == context))
}

/// The builders saved in `dir`, buildx's own folder. `None` when it is not
/// there or any of it cannot be read, since a builder missed here would make
/// its cache look left over.
fn saved(dir: &Path) -> Option<Vec<Saved>> {
    if !dir.is_dir() {
        return None;
    }
    let entries = match std::fs::read_dir(dir.join("instances")) {
        Ok(entries) => entries,
        Err(error) if error.kind() == ErrorKind::NotFound => return Some(Vec::new()),
        Err(_) => return None,
    };
    let mut files: Vec<PathBuf> = Vec::new();
    for entry in entries {
        let entry = entry.ok()?;
        // buildx refuses a name that starts with a dot: `.DS_Store`, or a
        // file it is still writing.
        if !entry.file_name().to_string_lossy().starts_with('.') {
            files.push(entry.path());
        }
    }
    files.sort();
    files
        .iter()
        .map(|file| serde_json::from_slice(&std::fs::read(file).ok()?).ok())
        .collect()
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct Record {
    size: String,
    #[serde(default)]
    r#type: String,
    /// False while a build holds it.
    reclaimable: bool,
    #[serde(default)]
    created_at: String,
    /// In words (`3 days ago`), unlike `system df`'s.
    #[serde(default)]
    last_used_at: String,
}

fn cache(
    runner: &dyn CommandRunner,
    engine: &Engine,
    name: &str,
    now: SystemTime,
) -> Result<BuildCache, String> {
    let args = ["buildx", "du", "--builder", name, "--format", "json"];
    let listed = engine.docker(runner, &args, BUILDER_TIMEOUT)?;
    let mut cache = BuildCache::default();
    for record in lines::<Record>(&listed)? {
        let old = match record.last_used_at.as_str() {
            "" => is_stale(&record.created_at, now),
            words => is_week_old(words),
        };
        // A prune keeps these two without `--all`.
        let kept = matches!(record.r#type.as_str(), "frontend" | "internal");
        let bytes = own_bytes(&record.size, false);
        cache.add(bytes, record.reclaimable && !kept && old);
    }
    Ok(cache)
}

/// Docker's words for an age of 7 days or more. It counts whole days up to
/// two weeks, then weeks, months and years.
fn is_week_old(words: &str) -> bool {
    let mut words = words.split(' ');
    let count = words.next().and_then(|n| n.parse::<u64>().ok());
    match (count, words.next()) {
        (Some(days), Some("day" | "days")) => days >= 7,
        (Some(_), Some("weeks" | "months" | "years")) => true,
        _ => false,
    }
}
