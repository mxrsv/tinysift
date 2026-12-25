//! Removes what the caller picked from one [`Inventory`]: containers, then
//! images, then volumes, then the old build cache of each builder, one object at a time.
//! Right before an image or a volume goes, Docker is asked whether the name
//! still means what the scan listed.

use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use super::builders::hides_context;
use super::inventory::{read_sizes, VOLUME_IDENTITY};
use super::{is_unreachable, Builder, Image, Inventory, SCAN_TIMEOUT};
use crate::clean::providers::tool_command::TOOL_COMMAND_TIMEOUT;
use crate::runner::CommandRunner;

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub enum ObjectId {
    Container(String),
    Image(String),
    Volume(String),
    /// The engine's own build cache unused for 7 days or more.
    BuildCache,
    /// The same of a builder that runs in its own container, by its name.
    Builder(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Outcome {
    Removed,
    /// Docker's first line of why not.
    Failed(String),
    /// The name no longer means what the scan listed.
    Changed,
    /// The run was stopped, or the engine went away, before its turn.
    NotAttempted,
}

/// A selection the scan does not allow; nothing was removed.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum RemoveError {
    #[error("the selection names something this scan did not list")]
    NotListed,
    #[error("{0} is running")]
    Running(String),
    #[error("{0} is used by a container that is not selected")]
    InUse(String),
    #[error("Docker now leads to another engine than the one scanned")]
    EngineChanged,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Report {
    /// In the order they were taken.
    pub results: Vec<(ObjectId, Outcome)>,
    /// How much smaller Docker's own total is after the run; `None` when it
    /// could not be read.
    pub freed_bytes: Option<u64>,
}

/// Removes `selected`, all of which `inventory` must list. `on_step` hears
/// each object with `None` as its turn comes and with its outcome when it
/// ends. Raising `stop` lets the current command finish and leaves the rest.
pub fn remove(
    runner: &dyn CommandRunner,
    inventory: &Inventory,
    selected: &[ObjectId],
    stop: &AtomicBool,
    on_step: &mut dyn FnMut(&ObjectId, Option<&Outcome>),
) -> Result<Report, RemoveError> {
    let order = ordered(inventory, selected)?;
    let engine = &inventory.engine;
    if !engine.is_unchanged(runner) {
        return Err(RemoveError::EngineChanged);
    }
    let before = read_sizes(runner, engine).ok();
    let mut results = Vec::new();
    let mut gone = false;
    for id in order {
        on_step(&id, None);
        let outcome = if gone || stop.load(Ordering::Relaxed) {
            Outcome::NotAttempted
        } else if users(inventory, &id).iter().any(|user| {
            let user = ObjectId::Container(user.clone());
            !results.contains(&(user, Outcome::Removed))
        }) {
            Outcome::Failed("a container that uses it was not removed".into())
        } else {
            take(runner, inventory, &id)
        };
        if let Outcome::Failed(reason) = &outcome {
            gone = is_unreachable(reason);
        }
        on_step(&id, Some(&outcome));
        results.push((id, outcome));
    }
    let freed_bytes = before
        .zip(read_sizes(runner, engine).ok())
        .map(|((before, _), (after, _))| before.total().saturating_sub(after.total()));
    Ok(Report {
        results,
        freed_bytes,
    })
}

/// Checks the whole selection before the first command, and puts it in
/// removal order.
fn ordered(inventory: &Inventory, selected: &[ObjectId]) -> Result<Vec<ObjectId>, RemoveError> {
    let picked = |id: &ObjectId| selected.contains(id);
    let users_picked = |users: &[String]| {
        users
            .iter()
            .all(|user| picked(&ObjectId::Container(user.clone())))
    };
    for id in selected {
        match id {
            ObjectId::Container(id) => {
                let container = inventory
                    .containers
                    .iter()
                    .find(|c| &c.id == id)
                    .ok_or(RemoveError::NotListed)?;
                if !container.is_stopped() {
                    return Err(RemoveError::Running(container.name.clone()));
                }
            }
            ObjectId::Image(id) => {
                let image = find_image(inventory, id).ok_or(RemoveError::NotListed)?;
                if !users_picked(&image.containers) {
                    return Err(RemoveError::InUse(image.tags.first().unwrap_or(id).clone()));
                }
            }
            ObjectId::Volume(name) => {
                let volume = inventory
                    .volumes
                    .iter()
                    .find(|v| &v.name == name)
                    .ok_or(RemoveError::NotListed)?;
                if !users_picked(&volume.containers) {
                    return Err(RemoveError::InUse(name.clone()));
                }
            }
            ObjectId::BuildCache => {
                if inventory.cache.stale_records == 0 {
                    return Err(RemoveError::NotListed);
                }
            }
            ObjectId::Builder(name) => {
                if find_builder(inventory, name).is_none_or(|b| b.cache.stale_records == 0) {
                    return Err(RemoveError::NotListed);
                }
            }
        }
    }
    let rank = |id: &ObjectId| match id {
        ObjectId::Container(_) => 0,
        ObjectId::Image(_) => 1,
        ObjectId::Volume(_) => 2,
        ObjectId::BuildCache | ObjectId::Builder(_) => 3,
    };
    let mut order: Vec<ObjectId> = Vec::new();
    for id in selected {
        if !order.contains(id) {
            order.push(id.clone());
        }
    }
    order.sort_by_key(rank);
    Ok(order)
}

/// The containers the scan saw using an image or a volume.
fn users<'a>(inventory: &'a Inventory, id: &ObjectId) -> &'a [String] {
    match id {
        ObjectId::Image(id) => find_image(inventory, id).map_or(&[], |i| &i.containers),
        ObjectId::Volume(name) => inventory
            .volumes
            .iter()
            .find(|v| &v.name == name)
            .map_or(&[], |v| &v.containers),
        ObjectId::Container(_) | ObjectId::BuildCache | ObjectId::Builder(_) => &[],
    }
}

/// Whether any container, listed by the scan or not, is made from `id`.
/// Docker drops every tag but the last without looking.
fn has_container(
    runner: &dyn CommandRunner,
    inventory: &Inventory,
    id: &str,
) -> Result<bool, String> {
    let engine = &inventory.engine;
    let all = engine.docker(runner, &["ps", "-aq", "--no-trunc"], SCAN_TIMEOUT)?;
    let containers: Vec<&str> = all.split_whitespace().collect();
    if containers.is_empty() {
        return Ok(false);
    }
    let mut args = vec!["container", "inspect", "--format", "{{.Image}}"];
    args.extend(containers);
    Ok(engine
        .inspect(runner, &args)?
        .lines()
        .any(|line| line == id))
}

fn find_image<'a>(inventory: &'a Inventory, id: &str) -> Option<&'a Image> {
    inventory.images.iter().find(|image| image.id == id)
}

fn find_builder<'a>(inventory: &'a Inventory, name: &str) -> Option<&'a Builder> {
    inventory.builders.iter().find(|b| b.name == name)
}

fn take(runner: &dyn CommandRunner, inventory: &Inventory, id: &ObjectId) -> Outcome {
    match try_take(runner, inventory, id) {
        Ok(outcome) => outcome,
        Err(reason) => Outcome::Failed(reason),
    }
}

fn try_take(
    runner: &dyn CommandRunner,
    inventory: &Inventory,
    id: &ObjectId,
) -> Result<Outcome, String> {
    let engine = &inventory.engine;
    let run = |args: &[&str], timeout: Duration| engine.docker(runner, args, timeout);
    let ask = |args: &[&str]| run(args, SCAN_TIMEOUT).map(|out| out.trim().to_string());
    let act = |args: &[&str]| run(args, TOOL_COMMAND_TIMEOUT).map(drop);
    match id {
        ObjectId::Container(id) => act(&["container", "rm", id])?,
        ObjectId::Image(id) => {
            let tags = find_image(inventory, id).map_or(&[][..], |image| &image.tags);
            if tags.is_empty() {
                // By id Docker would also drop a tag the image has gained.
                let now = ask(&[
                    "image",
                    "inspect",
                    "--format",
                    "{{.Id}} {{len .RepoTags}}",
                    id,
                ])?;
                if now != format!("{id} 0") {
                    return Ok(Outcome::Changed);
                }
                act(&["image", "rm", id])?;
            } else {
                // Every check comes before the first untag, so a refusal
                // leaves all the names in place.
                let now = ask(&["image", "inspect", "--format", "{{json .RepoTags}}", id])?;
                let mut now: Vec<String> = serde_json::from_str(&now).unwrap_or_default();
                now.sort();
                if now != *tags || has_container(runner, inventory, id)? {
                    return Ok(Outcome::Changed);
                }
                for tag in tags {
                    act(&["image", "rm", tag])?;
                }
            }
        }
        ObjectId::Volume(name) => {
            let listed = inventory.volumes.iter().find(|v| &v.name == name);
            let now = ask(&["volume", "inspect", "--format", VOLUME_IDENTITY, name])?;
            let now = now.split_once('\t').map(|(_, identity)| identity);
            if listed.is_none_or(|volume| now != Some(volume.identity.as_str())) {
                return Ok(Outcome::Changed);
            }
            act(&["volume", "rm", name])?;
        }
        // `-f` here only skips the prompt.
        ObjectId::BuildCache => {
            if hides_context(inventory.buildx_dir.as_deref(), engine.builder()) {
                return Err(format!(
                    "a builder may also be named {}, and Docker would clean that one",
                    engine.builder()
                ));
            }
            let prune = [
                "builder",
                "prune",
                "--builder",
                engine.builder(),
                "-f",
                "--filter",
                "until=168h",
            ];
            match act(&prune) {
                // Without the buildx plugin `builder` is the engine's own,
                // which takes no `--builder`.
                Err(reason) if reason.contains("unknown flag: --builder") => {
                    act(&["builder", "prune", "-f", "--filter", "until=168h"])?
                }
                other => other?,
            }
        }
        ObjectId::Builder(name) => {
            let dir = inventory.buildx_dir.as_deref();
            if find_builder(inventory, name).is_none_or(|b| !b.is_unchanged(dir)) {
                return Ok(Outcome::Changed);
            }
            act(&[
                "buildx",
                "prune",
                "--builder",
                name,
                "-f",
                "--filter",
                "until=168h",
            ])?;
        }
    }
    Ok(Outcome::Removed)
}
