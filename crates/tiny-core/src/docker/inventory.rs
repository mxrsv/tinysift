//! The read-only listing. Sizes come from `system df -v`, which names only one
//! tag per image, so tags come from `images`, and each container's exact image
//! and volumes from `container inspect`.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::Deserialize;

use super::builders::{Builder, Builders, VolumeRole};
use super::{is_unreachable, parse_human_size, Engine, EngineState, SCAN_TIMEOUT};
use crate::runner::CommandRunner;

/// `volume inspect` of what tells one volume from another.
pub(super) const VOLUME_IDENTITY: &str = "{{.Name}}\t{{.CreatedAt}}\t{{json .Labels}}";

/// `image inspect` of when an image got its last tag on this Mac.
pub(super) const LAST_TAGGED: &str =
    "{{.Id}}\t{{json .Metadata.LastTagTime}}\t{{len .RepoDigests}}";

/// `info` of where the engine keeps its images.
pub(super) const IMAGE_STORE: &str = "{{json .DriverStatus}}";

/// Build cache unused this long is what a removal takes.
pub(super) const CACHE_AGE: Duration = Duration::from_secs(168 * 60 * 60);

/// An image no container uses is old this many days after its last pull or
/// build here.
const OLD_IMAGE_DAYS: u64 = 30;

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
    /// Whole days since it was last pulled or built on this Mac, or given
    /// another tag. `created` is its publisher's date and says nothing of
    /// that. `docker run` leaves this alone, so an old image can still be one
    /// in use. `None` where the engine does not say ([`last_tagged`]).
    pub tagged_days: Option<u64>,
    /// Ids of the containers made from it.
    pub containers: Vec<String>,
}

impl Image {
    /// Tagged, in no container, and not pulled or built for 30 days. Only a
    /// suggestion: nothing says the image will not be run again.
    pub fn is_old_and_unused(&self) -> bool {
        !self.tags.is_empty()
            && self.containers.is_empty()
            && self.tagged_days.is_some_and(|days| days >= OLD_IMAGE_DAYS)
    }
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
    pub role: VolumeRole,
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

impl BuildCache {
    pub(super) fn add(&mut self, bytes: u64, stale: bool) {
        if stale {
            self.stale_records += 1;
            self.stale_bytes += bytes;
        } else {
            self.recent_records += 1;
            self.recent_bytes += bytes;
        }
    }
}

/// Docker's own totals (`system df`). Adding rows up does not give them:
/// images share layers. `build_cache` leaves out what the images already
/// count, so a layer that only moves from an image to the cache frees nothing.
/// In an [`Inventory`] it also holds the volumes that are a builder's cache,
/// which `volumes` then leaves out.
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
    /// The cache of the engine's own builder.
    pub cache: BuildCache,
    /// The other builders on this engine whose cache could be read.
    pub builders: Vec<Builder>,
    pub sizes: DockerSizes,
    /// buildx's folder, read again before a builder is pruned.
    pub(super) buildx_dir: Option<PathBuf>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Scan {
    Ready(Box<Inventory>),
    Unavailable(EngineState),
}

/// Lists everything the engine on this Mac holds. Reads only. `buildx_dir` is
/// buildx's own folder; without it every builder's cache is a plain volume.
pub fn inventory(
    runner: &dyn CommandRunner,
    docker_host: Option<&str>,
    buildx_dir: Option<&Path>,
    now: SystemTime,
) -> Scan {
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
        read_all(runner, engine, buildx_dir, now)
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
pub(super) struct Df {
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
    #[serde(default)]
    cache_type: String,
    in_use: String,
    #[serde(default)]
    shared: String,
    #[serde(default)]
    created_at: String,
    #[serde(default)]
    last_used_at: String,
}

impl DfCache {
    /// Its bytes, or 0 when an image has them too and counts them.
    fn own_bytes(&self) -> u64 {
        own_bytes(&self.size, self.shared == "true")
    }
}

pub(super) fn own_bytes(size: &str, shared: bool) -> u64 {
    match shared {
        true => 0,
        false => parse_human_size(size).unwrap_or(0),
    }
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
}

fn read_all(
    runner: &dyn CommandRunner,
    engine: Engine,
    buildx_dir: Option<&Path>,
    now: SystemTime,
) -> Result<Inventory, String> {
    let docker = |args: &[&str]| engine.docker(runner, args, SCAN_TIMEOUT);
    let (mut sizes, df) = read_sizes(runner, &engine)?;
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

    let listed = df.images.unwrap_or_default();
    let tagged = last_tagged(runner, &engine, &listed);
    let images = listed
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
                tagged_days: tagged
                    .get(&image.id)
                    .and_then(|at| u64::try_from(unix_now(now) - at).ok())
                    .map(|seconds| seconds / 86_400),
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
    let builders = Builders::read(runner, &engine, buildx_dir, &containers, now);
    let volumes: Vec<Volume> = listed
        .into_iter()
        // One that is gone by now answered no inspect.
        .filter_map(|v| {
            let identity = created.get(&v.name)?.clone();
            let users: Vec<&Container> = containers
                .iter()
                .filter(|c| c.volumes.contains(&v.name))
                .collect();
            let names: Vec<&str> = users.iter().map(|c| c.name.as_str()).collect();
            let labels = identity.split_once('\t').map_or("", |(_, labels)| labels);
            Some(Volume {
                bytes: parse_human_size(&v.size),
                anonymous: label(&v.labels, "com.docker.volume.anonymous").is_some(),
                role: builders.role(&v.name, labels, &names),
                containers: users.iter().map(|c| c.id.clone()).collect(),
                identity,
                name: v.name,
            })
        })
        .collect();
    let moved: u64 = volumes
        .iter()
        .filter(|v| v.role != VolumeRole::Data)
        .filter_map(|v| v.bytes)
        .sum();
    // Docker rounds its total, so the parts can add up to a little more.
    let moved = moved.min(sizes.volumes);
    sizes.volumes -= moved;
    sizes.build_cache += moved;

    Ok(Inventory {
        images,
        containers,
        volumes,
        cache: bucket(df.build_cache.unwrap_or_default(), now),
        builders: builders.read,
        sizes,
        buildx_dir: buildx_dir.map(Path::to_path_buf),
        engine,
    })
}

/// When each image was last pulled, built or tagged here, as Unix seconds.
/// One the engine keeps no time for is left out, and so are all of them when
/// it does not answer: the list stands without this.
///
/// Docker's older image store does not note a pull: a pulled image has no
/// time, or that of a tag added to it since. There only an image that came
/// from no registry is dated.
fn last_tagged(
    runner: &dyn CommandRunner,
    engine: &Engine,
    images: &[DfImage],
) -> HashMap<String, i64> {
    if images.is_empty() {
        return HashMap::new();
    }
    let notes_pulls = engine
        .docker(runner, &["info", "--format", IMAGE_STORE], SCAN_TIMEOUT)
        .is_ok_and(|status| status.contains("io.containerd.snapshotter"));
    let mut args = vec!["image", "inspect", "--format", LAST_TAGGED];
    args.extend(images.iter().map(|image| image.id.as_str()));
    engine
        .inspect(runner, &args)
        .unwrap_or_default()
        .lines()
        .filter_map(|line| {
            let mut parts = line.split('\t');
            let (id, at, digests) = (parts.next()?, parts.next()?, parts.next()?);
            let at = rfc3339_seconds(at.trim_matches('"'))?;
            // The engine's zero time is the year 1.
            (at > 0 && (notes_pulls || digests == "0")).then(|| (id.to_string(), at))
        })
        .collect()
}

/// The totals, and the `-v` listing they are read with: only that one tells
/// which build cache an image shares.
pub(super) fn read_sizes(
    runner: &dyn CommandRunner,
    engine: &Engine,
) -> Result<(DockerSizes, Df), String> {
    let docker = |args: &[&str]| engine.docker(runner, args, SCAN_TIMEOUT);
    // One after the other: Engine 20.10 refuses a second read while one runs.
    let totals = docker(&["system", "df", "--format", "{{json .}}"])?;
    let listed = docker(&["system", "df", "-v", "--format", "json"])?;
    let df: Df = serde_json::from_str(listed.trim()).map_err(unreadable)?;
    let mut sizes = DockerSizes {
        build_cache: df
            .build_cache
            .iter()
            .flatten()
            .map(DfCache::own_bytes)
            .sum(),
        ..DockerSizes::default()
    };
    for total in lines::<TypeTotal>(&totals)? {
        let bytes = parse_human_size(&total.size).unwrap_or(0);
        match total.r#type.as_str() {
            "Images" => sizes.images = bytes,
            "Containers" => sizes.containers = bytes,
            "Local Volumes" => sizes.volumes = bytes,
            _ => {}
        }
    }
    Ok((sizes, df))
}

fn unreadable(error: serde_json::Error) -> String {
    format!("docker printed something this version cannot read: {error}")
}

/// One JSON object per line.
pub(super) fn lines<T: for<'de> Deserialize<'de>>(text: &str) -> Result<Vec<T>, String> {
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

/// A record in use, one whose last use cannot be read, and one a prune keeps
/// whatever its age all count as recent.
fn bucket(records: Vec<DfCache>, now: SystemTime) -> BuildCache {
    let mut cache = BuildCache::default();
    for record in records {
        let at = match record.last_used_at.is_empty() {
            true => &record.created_at,
            false => &record.last_used_at,
        };
        let goes =
            record.in_use != "true" && record.shared != "true" && !is_kept_type(&record.cache_type);
        cache.add(record.own_bytes(), goes && is_stale(at, now));
    }
    cache
}

/// The record types a prune without `--all` leaves; it leaves what an image
/// shares too.
pub(super) fn is_kept_type(kind: &str) -> bool {
    matches!(kind, "frontend" | "internal")
}

/// Whether `at`, one of Docker's build cache times, is 7 days back or more.
pub(super) fn is_stale(at: &str, now: SystemTime) -> bool {
    unix_seconds(at).is_some_and(|at| unix_now(now) - at >= CACHE_AGE.as_secs() as i64)
}

fn unix_now(now: SystemTime) -> i64 {
    now.duration_since(UNIX_EPOCH)
        .map_or(0, |since| since.as_secs() as i64)
}

/// `2026-12-11 12:30:33.140925148 +0000 UTC` as Unix seconds. Docker prints
/// build cache times in UTC; any other offset is not read.
fn unix_seconds(text: &str) -> Option<i64> {
    let mut parts = text.split(' ');
    let (date, time) = (parts.next()?, parts.next()?);
    (parts.next()? == "+0000").then(|| civil_seconds(date, time))?
}

/// `2026-12-11T19:30:35.140925148+07:00`, or with a `Z`, as Unix seconds.
fn rfc3339_seconds(text: &str) -> Option<i64> {
    let (date, rest) = text.split_once('T')?;
    if let Some(time) = rest.strip_suffix('Z') {
        return civil_seconds(date, time);
    }
    let (time, offset) = rest.split_at_checked(rest.find(['+', '-'])?)?;
    let (hours, minutes) = offset.get(1..)?.split_once(':')?;
    let ahead = hours.parse::<i64>().ok()? * 3_600 + minutes.parse::<i64>().ok()? * 60;
    let local = civil_seconds(date, time)?;
    Some(match offset.starts_with('+') {
        true => local - ahead,
        false => local + ahead,
    })
}

/// `2026-12-11` and `12:30:33.140925148`, both UTC, as Unix seconds.
fn civil_seconds(date: &str, time: &str) -> Option<i64> {
    let mut date = date.split('-').map(|p| p.parse::<i64>().ok());
    let mut time = time
        .split(':')
        .map(|p| p.split('.').next().and_then(|p| p.parse::<i64>().ok()));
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
