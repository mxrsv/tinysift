//! The read-only listing. Sizes come from `system df -v`, which names only one
//! tag per image, so tags come from `images`, and each container's exact image
//! and volumes from `container inspect`.

use std::collections::HashMap;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::Deserialize;

use super::{is_unreachable, parse_human_size, Engine, EngineState, SCAN_TIMEOUT};
use crate::runner::CommandRunner;

/// `volume inspect` of what tells one volume from another.
pub(super) const VOLUME_IDENTITY: &str = "{{.Name}}\t{{.CreatedAt}}\t{{json .Labels}}";

/// Build cache unused this long is what a removal takes.
pub(super) const CACHE_AGE: Duration = Duration::from_secs(168 * 60 * 60);

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Image {
    /// `sha256:…`.
    pub id: String,
    /// Every `repository:tag` naming it; empty when it has no tag.
    pub tags: Vec<String>,
    /// Its repository, which an image pulled by digest has without a tag.
    /// With neither, it is a leftover of a rebuild.
    pub repository: Option<String>,
    /// Bytes only this image uses.
    pub unique_bytes: u64,
    /// Bytes it shares with other images.
    pub shared_bytes: u64,
    /// Docker's words for its age (`2 months ago`).
    pub created: String,
    /// Ids of the containers made from it.
    pub containers: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Container {
    pub id: String,
    pub name: String,
    /// The reference it was made from, as Docker prints it.
    pub image: String,
    pub image_id: String,
    /// Names of the volumes it mounts.
    pub volumes: Vec<String>,
    /// `running`, `paused`, `restarting`, `created`, `exited` or `dead`.
    pub state: String,
    /// `Exited (0) 2 weeks ago`.
    pub status: String,
    /// Its writable layer.
    pub bytes: u64,
    /// Its Compose project, when it has one.
    pub project: Option<String>,
}

impl Container {
    /// Docker removes only a stopped container without being forced.
    pub fn is_stopped(&self) -> bool {
        matches!(self.state.as_str(), "created" | "exited" | "dead")
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Volume {
    pub name: String,
    /// `None` when the engine does not say (a driver with no size).
    pub bytes: Option<u64>,
    /// Docker named it, no one else did.
    pub anonymous: bool,
    /// Creation time and labels: tells this volume from a later one of the
    /// same name.
    pub identity: String,
    /// Ids of the containers that mount it.
    pub containers: Vec<String>,
}

/// Records, in two buckets: what a removal takes and what it keeps. Bytes a
/// record shares with an image are the image's, so neither bucket counts them.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct BuildCache {
    /// Unused for 7 days or more. The bytes are a ceiling.
    pub stale_records: usize,
    pub stale_bytes: u64,
    pub recent_records: usize,
    pub recent_bytes: u64,
}

/// Docker's own totals (`system df`). Adding rows up does not give them:
/// images share layers. `build_cache` leaves out what the images already
/// count, so a layer that only moves from an image to the cache frees nothing.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct DockerSizes {
    pub images: u64,
    pub containers: u64,
    pub volumes: u64,
    pub build_cache: u64,
}

impl DockerSizes {
    pub fn total(&self) -> u64 {
        self.images + self.containers + self.volumes + self.build_cache
    }
}

/// One scan of one engine. A removal takes its consent from this value.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Inventory {
    pub engine: Engine,
    pub images: Vec<Image>,
    pub containers: Vec<Container>,
    pub volumes: Vec<Volume>,
    pub cache: BuildCache,
    pub sizes: DockerSizes,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Scan {
    Ready(Box<Inventory>),
    Unavailable(EngineState),
}

/// Lists everything the engine on this Mac holds. Reads only.
pub fn inventory(runner: &dyn CommandRunner, docker_host: Option<&str>, now: SystemTime) -> Scan {
    if !runner.which("docker") {
        return Scan::Unavailable(EngineState::NotInstalled);
    }
    let engine = match Engine::current(runner, docker_host) {
        Ok(engine) => engine,
        Err(state) => return Scan::Unavailable(state),
    };
    let read = engine.daemon_id(runner).and_then(|daemon| {
        let mut engine = engine.clone();
        engine.daemon = daemon;
        read_all(runner, engine, now)
    });
    match read {
        Ok(inventory) => Scan::Ready(Box::new(inventory)),
        Err(reason) if is_unreachable(&reason) => Scan::Unavailable(EngineState::NotRunning {
            runtime: engine.runtime,
        }),
        Err(reason) => Scan::Unavailable(EngineState::Error { reason }),
    }
}

#[derive(Deserialize)]
struct Df {
    #[serde(rename = "Images", default)]
    images: Option<Vec<DfImage>>,
    #[serde(rename = "Containers", default)]
    containers: Option<Vec<DfContainer>>,
    #[serde(rename = "Volumes", default)]
    volumes: Option<Vec<DfVolume>>,
    #[serde(rename = "BuildCache", default)]
    build_cache: Option<Vec<DfCache>>,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct DfImage {
    #[serde(rename = "ID")]
    id: String,
    created_since: String,
    unique_size: String,
    shared_size: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct DfContainer {
    #[serde(rename = "ID")]
    id: String,
    names: String,
    image: String,
    state: String,
    status: String,
    size: String,
    #[serde(default)]
    labels: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct DfVolume {
    name: String,
    size: String,
    #[serde(default)]
    labels: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct DfCache {
    size: String,
    in_use: String,
    #[serde(default)]
    shared: String,
    #[serde(default)]
    created_at: String,
    #[serde(default)]
    last_used_at: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct ImageRef {
    #[serde(rename = "ID")]
    id: String,
    repository: String,
    tag: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct TypeTotal {
    r#type: String,
    size: String,
    reclaimable: String,
}

fn read_all(
    runner: &dyn CommandRunner,
    engine: Engine,
    now: SystemTime,
) -> Result<Inventory, String> {
    let docker = |args: &[&str]| engine.docker(runner, args, SCAN_TIMEOUT);
    // Each walks every volume; asked together, the engine walks them once.
    let (sizes, df) = std::thread::scope(|scope| {
        let sizes = scope.spawn(|| read_sizes(runner, &engine));
        let df = docker(&["system", "df", "-v", "--format", "json"]);
        (sizes.join(), df)
    });
    let sizes = sizes.map_err(|_| "docker system df could not be read".to_string())??;
    let df: Df = serde_json::from_str(df?.trim()).map_err(unreadable)?;
    let refs: Vec<ImageRef> = lines(&docker(&[
        "images",
        "-a",
        "--no-trunc",
        "--format",
        "json",
    ])?)?;

    let listed = df.containers.unwrap_or_default();
    let mounts = if listed.is_empty() {
        HashMap::new()
    } else {
        let mut args = vec![
            "container",
            "inspect",
            "--format",
            "{{.Id}}\t{{.Image}}\t{{range .Mounts}}{{if eq .Type \"volume\"}}{{.Name}},{{end}}{{end}}",
        ];
        args.extend(listed.iter().map(|c| c.id.as_str()));
        inspected(&engine.inspect(runner, &args)?)
    };
    let containers: Vec<Container> = listed
        .into_iter()
        .filter(|c| mounts.contains_key(&c.id))
        .map(|c| {
            let (image_id, volumes) = mounts.get(&c.id).cloned().unwrap_or_default();
            Container {
                project: label(&c.labels, "com.docker.compose.project"),
                bytes: parse_human_size(&c.size).unwrap_or(0),
                id: c.id,
                name: c.names,
                image: c.image,
                image_id,
                volumes,
                state: c.state,
                status: c.status,
            }
        })
        .collect();

    let images = df
        .images
        .unwrap_or_default()
        .into_iter()
        .map(|image| {
            let mut tags: Vec<String> = refs
                .iter()
                .filter(|r| r.id == image.id && r.repository != "<none>" && r.tag != "<none>")
                .map(|r| format!("{}:{}", r.repository, r.tag))
                .collect();
            tags.sort();
            tags.dedup();
            Image {
                repository: refs
                    .iter()
                    .find(|r| r.id == image.id && r.repository != "<none>")
                    .map(|r| r.repository.clone()),
                containers: containers
                    .iter()
                    .filter(|c| c.image_id == image.id)
                    .map(|c| c.id.clone())
                    .collect(),
                unique_bytes: parse_human_size(&image.unique_size).unwrap_or(0),
                shared_bytes: parse_human_size(&image.shared_size).unwrap_or(0),
                created: image.created_since,
                id: image.id,
                tags,
            }
        })
        .collect();

    let listed = df.volumes.unwrap_or_default();
    let created = if listed.is_empty() {
        HashMap::new()
    } else {
        let mut args = vec!["volume", "inspect", "--format", VOLUME_IDENTITY];
        args.extend(listed.iter().map(|v| v.name.as_str()));
        engine
            .inspect(runner, &args)?
            .lines()
            .filter_map(|line| line.split_once('\t'))
            .map(|(name, identity)| (name.to_string(), identity.to_string()))
            .collect::<HashMap<_, _>>()
    };
    let volumes = listed
        .into_iter()
        // One that is gone by now answered no inspect.
        .filter(|v| created.contains_key(&v.name))
        .map(|v| Volume {
            bytes: parse_human_size(&v.size),
            anonymous: label(&v.labels, "com.docker.volume.anonymous").is_some(),
            identity: created.get(&v.name).cloned().unwrap_or_default(),
            containers: containers
                .iter()
                .filter(|c| c.volumes.contains(&v.name))
                .map(|c| c.id.clone())
                .collect(),
            name: v.name,
        })
        .collect();

    Ok(Inventory {
        images,
        containers,
        volumes,
        cache: bucket(df.build_cache.unwrap_or_default(), now),
        sizes,
        engine,
    })
}

pub(super) fn read_sizes(
    runner: &dyn CommandRunner,
    engine: &Engine,
) -> Result<DockerSizes, String> {
    let out = engine.docker(
        runner,
        &["system", "df", "--format", "{{json .}}"],
        SCAN_TIMEOUT,
    )?;
    let mut sizes = DockerSizes::default();
    for total in lines::<TypeTotal>(&out)? {
        // The cache's Size counts the layers it shares with images again; its
        // Reclaimable is the rest.
        let figure = match total.r#type.as_str() {
            "Build Cache" => total.reclaimable.split(" (").next().unwrap_or(""),
            _ => &total.size,
        };
        let bytes = parse_human_size(figure).unwrap_or(0);
        match total.r#type.as_str() {
            "Images" => sizes.images = bytes,
            "Containers" => sizes.containers = bytes,
            "Local Volumes" => sizes.volumes = bytes,
            "Build Cache" => sizes.build_cache = bytes,
            _ => {}
        }
    }
    Ok(sizes)
}

fn unreadable(error: serde_json::Error) -> String {
    format!("docker printed something this version cannot read: {error}")
}

/// One JSON object per line.
fn lines<T: for<'de> Deserialize<'de>>(text: &str) -> Result<Vec<T>, String> {
    text.lines()
        .filter(|line| !line.trim().is_empty())
        .map(|line| serde_json::from_str(line).map_err(unreadable))
        .collect()
}

/// `id → (image id, volume names)`.
fn inspected(text: &str) -> HashMap<String, (String, Vec<String>)> {
    text.lines()
        .filter_map(|line| {
            let mut parts = line.split('\t');
            let id = parts.next()?;
            let image = parts.next()?;
            let volumes = parts
                .next()
                .unwrap_or_default()
                .split(',')
                .filter(|name| !name.is_empty())
                .map(str::to_string)
                .collect();
            Some((id.to_string(), (image.to_string(), volumes)))
        })
        .collect()
}

/// The value of `key` in Docker's `a=1,b=2` label list.
fn label(labels: &str, key: &str) -> Option<String> {
    labels
        .split(',')
        .filter_map(|pair| pair.split_once('='))
        .find(|(name, _)| *name == key)
        .map(|(_, value)| value.to_string())
}

/// A record in use, or whose last use cannot be read, counts as recent.
fn bucket(records: Vec<DfCache>, now: SystemTime) -> BuildCache {
    let now = now
        .duration_since(UNIX_EPOCH)
        .map_or(0, |since| since.as_secs() as i64);
    let mut cache = BuildCache::default();
    for record in records {
        let bytes = match record.shared.as_str() {
            "true" => 0,
            _ => parse_human_size(&record.size).unwrap_or(0),
        };
        let at = match record.last_used_at.is_empty() {
            true => &record.created_at,
            false => &record.last_used_at,
        };
        let stale = record.in_use != "true"
            && unix_seconds(at).is_some_and(|at| now - at >= CACHE_AGE.as_secs() as i64);
        if stale {
            cache.stale_records += 1;
            cache.stale_bytes += bytes;
        } else {
            cache.recent_records += 1;
            cache.recent_bytes += bytes;
        }
    }
    cache
}

/// `2026-12-11 12:30:33.140925148 +0000 UTC` as Unix seconds. Docker prints
/// build cache times in UTC; any other offset is not read.
fn unix_seconds(text: &str) -> Option<i64> {
    let mut parts = text.split(' ');
    let mut date = parts.next()?.split('-').map(|p| p.parse::<i64>().ok());
    let mut time = parts
        .next()?
        .split(':')
        .map(|p| p.split('.').next().and_then(|p| p.parse::<i64>().ok()));
    if parts.next()? != "+0000" {
        return None;
    }
    let (year, month, day) = (date.next()??, date.next()??, date.next()??);
    let (hour, minute, second) = (time.next()??, time.next()??, time.next()??);
    // Days from 1970-01-01 in the proleptic Gregorian calendar.
    let year = year - i64::from(month <= 2);
    let era = year.div_euclid(400);
    let of_era = year - era * 400;
    let of_year = (153 * ((month + 9) % 12) + 2) / 5 + day - 1;
    let days = era * 146_097 + of_era * 365 + of_era / 4 - of_era / 100 + of_year - 719_468;
    Some(days * 86_400 + hour * 3_600 + minute * 60 + second)
}
