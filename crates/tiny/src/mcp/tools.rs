//! The tools of `sift mcp`. Each calls the same read-only engine function as
//! the command it names, and builds its answer field by field: an answer
//! reaches an AI provider, so it holds sizes, folder names and process names,
//! never file contents or names, command-line arguments, environment
//! variables, executable paths or the text of a failed tool.

use std::collections::{HashMap, HashSet};
use std::net::IpAddr;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, PoisonError};

use serde::de::DeserializeOwned;
use serde::Deserialize;
use serde_json::{json, Value};
use tiny_core::clean::discover::{discover_for_cli_with, CliDiscovery};
use tiny_core::clean::providers::all_providers;
use tiny_core::clean::trash_plan::account_home;
use tiny_core::processes::{
    self, Listeners, PidSampler, ProcessInfo, ProcessSnapshot, Refusal, Sampler,
};
use tiny_core::runner::{CommandRunner, RealRunner};
use tiny_core::space_lens::{self, SpaceNode, SpaceReport};
use tiny_core::sys::{startup_capacity_live, DiskCapacity};

use crate::cli::CleanOpts;
use crate::render::clean::Routes;
use crate::util::{format_bytes, printable, shown_path};

const DISK_SPACE: &str = "disk_space";
const LARGEST_FOLDERS: &str = "largest_folders";
const CLEANABLE_SPACE: &str = "cleanable_space";
const LISTENING_PORTS: &str = "listening_ports";
const TOP_PROCESSES: &str = "top_processes";

const MAX_LIMIT: usize = 50;
const DEFAULT_LIMIT: usize = 10;
/// `discover_for_cli`'s text for a category read in part: a count and fixed
/// words. Its other failures quote the tool or path that failed.
const READ_IN_PART: &str = "paths could not be fully read";

/// Categories whose cache folder the tool itself is asked for. Outside a
/// project it can fail (Bun before 1.4.5, a pnpm or yarn Corepack keeps per
/// project), which discovery reads as no cache at all.
const ASKED_TOOLS: [&str; 4] = ["npm", "pnpm", "yarn", "bun-cache"];

type Answer = Result<Value, String>;

/// One disk walk at a time: two at once take longer than one after the other.
static SCAN: Mutex<()> = Mutex::new(());

pub fn is_known(name: &str) -> bool {
    [
        DISK_SPACE,
        LARGEST_FOLDERS,
        CLEANABLE_SPACE,
        LISTENING_PORTS,
        TOP_PROCESSES,
    ]
    .contains(&name)
}

pub fn list() -> Value {
    let limit = |what: &str| {
        json!({
            "type": "integer", "minimum": 1, "maximum": MAX_LIMIT, "default": DEFAULT_LIMIT,
            "description": format!("How many {what} to return."),
        })
    };
    json!([
        tool(
            DISK_SPACE,
            "Disk space",
            "Total, used and available space on the startup disk. Instant.",
            json!({}),
        ),
        tool(
            LARGEST_FOLDERS,
            "Largest folders",
            "The largest folders directly inside one folder, measured on disk. Call it again on \
             a returned path to look deeper. A home folder can take a minute or more. Loose \
             files are counted together, not named.",
            json!({
                "path": {
                    "type": "string",
                    "description": "Absolute path, or one starting with ~/. Default: the home folder.",
                },
                "limit": limit("folders"),
            }),
        ),
        tool(
            CLEANABLE_SPACE,
            "Cleanable space",
            "What a cleanup could free, by category, as `sift clean --dry-run` finds it. Scans \
             caches and leftovers and removes nothing. Can take a minute. What is already in the \
             Trash is not counted.",
            json!({
                "include_review": {
                    "type": "boolean", "default": false,
                    "description": "Also list categories the user should look at before removing.",
                },
            }),
        ),
        tool(
            LISTENING_PORTS,
            "Listening ports",
            "Which processes listen on TCP ports, and whether each port can be reached from the \
             network or only from this Mac.",
            json!({
                "port": {
                    "type": "integer", "minimum": 1, "maximum": 65535,
                    "description": "Only this port, for example 3000. Default: every port.",
                },
            }),
        ),
        tool(
            TOP_PROCESSES,
            "Top processes",
            "The apps and processes using the most CPU or memory now. An app's helper processes \
             are added to it, and processes of one name are one entry. Takes about a second.",
            json!({
                "sort": { "type": "string", "enum": ["cpu", "memory"], "default": "cpu" },
                "limit": limit("apps"),
            }),
        ),
    ])
}

fn tool(name: &str, title: &str, description: &str, properties: Value) -> Value {
    json!({
        "name": name,
        "title": title,
        "description": description,
        "inputSchema": {
            "type": "object",
            "properties": properties,
            "additionalProperties": false,
        },
        "annotations": {
            "title": title,
            "readOnlyHint": true,
            "destructiveHint": false,
            "idempotentHint": true,
            "openWorldHint": false,
        },
    })
}

pub fn call(name: &str, arguments: &Value, cancel: &AtomicBool) -> Answer {
    match name {
        DISK_SPACE => {
            let NoArguments {} = parse(arguments)?;
            startup_capacity_live()
                .map(|capacity| disk_answer(&capacity))
                .ok_or_else(|| "The startup disk's capacity could not be read.".into())
        }
        LARGEST_FOLDERS => largest_folders(parse(arguments)?, cancel),
        CLEANABLE_SPACE => cleanable_space(parse(arguments)?, cancel),
        LISTENING_PORTS => listening_ports(parse(arguments)?),
        TOP_PROCESSES => top_processes(parse(arguments)?),
        _ => Err(format!("Unknown tool: {name}")),
    }
}

fn parse<T: DeserializeOwned>(arguments: &Value) -> Result<T, String> {
    T::deserialize(arguments).map_err(|error| format!("Invalid arguments: {error}"))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct NoArguments {}

fn limit_of(limit: Option<usize>) -> Result<usize, String> {
    match limit.unwrap_or(DEFAULT_LIMIT) {
        limit @ 1..=MAX_LIMIT => Ok(limit),
        _ => Err(format!("limit must be from 1 to {MAX_LIMIT}.")),
    }
}

/// Runs `scan` once no other scan runs, unless the call was cancelled meanwhile.
fn alone<T>(cancel: &AtomicBool, scan: impl FnOnce() -> Result<T, String>) -> Result<T, String> {
    let _turn = SCAN.lock().unwrap_or_else(PoisonError::into_inner);
    if cancel.load(Ordering::Acquire) {
        return Err("Cancelled.".into());
    }
    scan()
}

// Disk space

fn disk_answer(capacity: &DiskCapacity) -> Value {
    let used = capacity
        .total_bytes
        .saturating_sub(capacity.available_bytes);
    json!({
        "total_bytes": capacity.total_bytes,
        "total": format_bytes(capacity.total_bytes),
        "used_bytes": used,
        "used": format_bytes(used),
        "available_bytes": capacity.available_bytes,
        "available": format_bytes(capacity.available_bytes),
    })
}

// Largest folders

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct FoldersArguments {
    path: Option<String>,
    limit: Option<usize>,
}

fn largest_folders(arguments: FoldersArguments, cancel: &AtomicBool) -> Answer {
    let limit = limit_of(arguments.limit)?;
    let home = account_home();
    let root = folder(arguments.path.as_deref(), home.as_deref())?;
    let report = alone(cancel, || {
        space_lens::scan_every_entry(&root, Some(cancel))
            .map_err(|error| format!("Could not measure this folder: {error}"))
    })?;
    Ok(folders_answer(&report, limit, home.as_deref()))
}

/// The folder to measure. A relative path is refused: the client, not the
/// user, chose the directory this server runs in.
fn folder(path: Option<&str>, home: Option<&Path>) -> Result<PathBuf, String> {
    let in_home = |rest: &str| {
        home.map(|home| home.join(rest))
            .ok_or_else(|| "The home folder could not be found.".to_owned())
    };
    let path = match path {
        None | Some("~") => in_home("")?,
        Some(path) => match path.strip_prefix("~/") {
            Some(rest) => in_home(rest.trim_start_matches('/'))?,
            None => PathBuf::from(path),
        },
    };
    if !path.is_absolute() {
        return Err("path must be absolute or start with ~/.".into());
    }
    // Drops `.` and a trailing slash. `..` stays, for core to refuse.
    Ok(path.components().collect())
}

fn lower_bound(node: &SpaceNode) -> bool {
    node.unreadable || node.depth_limited
}

/// `report` must hold every entry of its root (`scan_every_entry`).
fn folders_answer(report: &SpaceReport, limit: usize, home: Option<&Path>) -> Value {
    let root = &report.root;
    let (folders, files): (Vec<_>, Vec<_>) =
        root.children.iter().partition(|node| node.is_directory);
    let (shown, hidden) = folders.split_at(folders.len().min(limit));
    let sum = |nodes: &mut dyn Iterator<Item = u64>| nodes.fold(0u64, u64::saturating_add);
    let file_bytes = sum(&mut files.iter().map(|node| node.bytes));
    let hidden_bytes = sum(&mut hidden.iter().map(|node| node.bytes));
    let listed: Vec<Value> = shown
        .iter()
        .map(|node| {
            json!({
                "path": printable(&shown_path(Path::new(&node.path), home)),
                "bytes": node.bytes,
                "size": format_bytes(node.bytes),
                "at_least": lower_bound(node),
            })
        })
        .collect();
    json!({
        "path": printable(&shown_path(Path::new(&root.path), home)),
        "bytes": root.bytes,
        "size": format_bytes(root.bytes),
        "at_least": report.incomplete,
        "folders": listed,
        "loose_files": {
            "count": files.len(),
            "bytes": file_bytes,
            "size": format_bytes(file_bytes),
        },
        "smaller_folders_not_listed": {
            "count": hidden.len(),
            "bytes": hidden_bytes,
            "size": format_bytes(hidden_bytes),
            "at_least": hidden.iter().any(|node| lower_bound(node)),
        },
        "unreadable_count": report.skipped_count,
        "other_volumes_not_counted": report.other_volume_count,
        "note": "at_least: true means something inside could not be read, so the size is a \
                 lower bound.",
    })
}

// Cleanable space

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CleanArguments {
    #[serde(default)]
    include_review: bool,
}

/// Without it a client reads the total as all this Mac could free.
const REVIEW_LEFT_OUT: &str = "The total is not everything: categories the user should look at \
     before removing were not scanned. Call again with include_review: true to add them.";

fn cleanable_space(arguments: CleanArguments, cancel: &AtomicBool) -> Answer {
    let opts = CleanOpts {
        dry_run: true,
        yes: false,
        hard: false,
        category: Vec::new(),
        include_review: arguments.include_review,
        include_destructive: false,
        review_paths: false,
        idle_days: 30,
    };
    let found = alone(cancel, || {
        discover_for_cli_with(&(&opts).into(), None, Some(cancel))
            .map_err(|_| "The cleanup scan could not start.".into())
    })?;
    let asked: Vec<&str> = all_providers(&(&opts).into())
        .iter()
        .filter(|provider| {
            arguments.include_review
                && ASKED_TOOLS.contains(&provider.id())
                && provider
                    .required_tool()
                    .is_some_and(|tool| RealRunner.which(tool))
        })
        .map(|provider| provider.id())
        .collect();
    let mut answer = clean_answer(&found, &Routes::of(&opts), &asked);
    if !arguments.include_review {
        answer["review_not_included"] = json!(REVIEW_LEFT_OUT);
    }
    Ok(answer)
}

/// `asked` are the `ASKED_TOOLS` this scan read whose tool is on this Mac.
fn clean_answer(found: &CliDiscovery, routes: &Routes, asked: &[&str]) -> Value {
    let partial: HashSet<&str> = found
        .failed_categories
        .iter()
        .map(|(id, _)| id.as_str())
        .collect();
    let mut groups: Vec<_> = found.report.groups.iter().collect();
    groups.sort_by_key(|group| std::cmp::Reverse(group.total_size));
    let mut total = 0u64;
    let categories: Vec<Value> = groups
        .into_iter()
        .map(|group| {
            let removal = if routes.for_good(group) {
                "deleted for good, no Trash"
            } else if routes.to_trash(group) {
                "moved to the Trash"
            } else {
                "only listed, sift does not remove it"
            };
            if routes.for_good(group) || routes.to_trash(group) {
                total = total.saturating_add(group.total_size);
            }
            json!({
                "id": group.id,
                "name": group.label,
                "bytes": group.total_size,
                "size": format_bytes(group.total_size),
                "at_least": partial.contains(group.id.as_str()),
                "items": group.items.len(),
                "safety": group.risk.badge(),
                "removal": removal,
            })
        })
        .collect();
    let skipped: Vec<Value> = found
        .report
        .skipped_running
        .iter()
        .map(|(id, app)| json!({ "id": id, "running_app": printable(app) }))
        .collect();
    json!({
        "total_bytes": total,
        "total": format_bytes(total),
        "incomplete": found.failed,
        "categories": categories,
        "skipped_while_app_runs": skipped,
        "notes": clean_notes(found, asked),
    })
}

/// What the scan left out. A failure's own text can quote a tool's output,
/// so only the category is named.
fn clean_notes(found: &CliDiscovery, asked: &[&str]) -> Vec<String> {
    let failed: HashSet<String> = found
        .failed_categories
        .iter()
        .filter(|(_, text)| !text.ends_with(READ_IN_PART))
        .map(|(id, text)| format!("{id}: {text}"))
        .collect();
    let mut notes: Vec<String> = found
        .diagnostics
        .iter()
        // A tool that is not installed has no cache to clean.
        .filter(|text| !failed.contains(*text) && !text.contains(": unavailable: "))
        .map(|text| printable(text))
        .collect();
    notes.extend(
        found
            .failed_categories
            .iter()
            .filter(|(_, text)| !text.ends_with(READ_IN_PART))
            .map(|(id, _)| {
                format!(
                    "{id}: could not be scanned; `sift clean --dry-run --include-review` says why"
                )
            }),
    );
    for id in asked {
        let listed = found.report.groups.iter().any(|group| group.id == *id);
        // Left out because its app runs: the answer already says so, and nothing was looked for.
        let skipped = found
            .report
            .skipped_running
            .iter()
            .any(|(skipped, _)| skipped == id);
        if !listed
            && !skipped
            && !notes
                .iter()
                .any(|note| note.starts_with(&format!("{id}: ")))
        {
            notes.push(format!(
                "{id}: nothing found, but the tool is installed and may name its cache only \
                 inside a project; `sift clean --dry-run --include-review` run there may list it"
            ));
        }
    }
    notes
}

// Listening ports

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PortsArguments {
    port: Option<u16>,
}

fn listening_ports(arguments: PortsArguments) -> Answer {
    if arguments.port == Some(0) {
        return Err("port must be from 1 to 65535.".into());
    }
    let found = processes::listeners_for_pids(&RealRunner, |pids| {
        PidSampler::new().sample_pids_snapshot(pids)
    })
    .map_err(|_| "The listening ports could not be read.".to_owned())?;
    Ok(ports_answer(&found, arguments.port))
}

fn ports_answer(found: &Listeners, port: Option<u16>) -> Value {
    // Sorted by port, then PID: the addresses of one owner are neighbours.
    let mut rows: Vec<Value> = Vec::new();
    for listener in &found.listeners {
        if port.is_some_and(|port| port != listener.port) {
            continue;
        }
        let network = !only_this_mac(&listener.address);
        if let Some(last) = rows.last_mut() {
            if last["port"] == listener.port && last["pid"] == listener.pid {
                if network {
                    last["reachable_from"] = json!("network");
                }
                continue;
            }
        }
        // A process that started after the lookup may hold a reused PID.
        let process = listener
            .process
            .as_ref()
            .filter(|_| listener.refusal != Some(Refusal::IdentityUncertain));
        rows.push(json!({
            "port": listener.port,
            "pid": listener.pid,
            "process": process.map(|process| printable(&process.name)),
            "app": process.and_then(app_bundle).map(|(_, name)| name),
            "owned_by_user": process.map(|process| process.is_current_user),
            "reachable_from": if network { "network" } else { "this Mac" },
        }));
    }
    json!({ "listeners": rows, "note": found.visibility_caveat })
}

/// Whether an `lsof` address (`127.0.0.1`, `[::1]`, `*`) takes connections
/// from this Mac alone. One that cannot be read counts as open.
fn only_this_mac(address: &str) -> bool {
    address
        .trim_start_matches('[')
        .trim_end_matches(']')
        .parse::<IpAddr>()
        .is_ok_and(|address| address.to_canonical().is_loopback())
}

// Top processes

#[derive(Deserialize, Clone, Copy, Default, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Sort {
    #[default]
    Cpu,
    Memory,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ProcessesArguments {
    #[serde(default)]
    sort: Sort,
    limit: Option<usize>,
}

fn top_processes(arguments: ProcessesArguments) -> Answer {
    let limit = limit_of(arguments.limit)?;
    let snapshot = Sampler::new().sample_measured();
    Ok(processes_answer(&snapshot, arguments.sort, limit))
}

#[derive(Default)]
struct App {
    name: String,
    pids: Vec<u32>,
    cpu: Option<f32>,
    memory: Option<u64>,
}

fn processes_answer(snapshot: &ProcessSnapshot, sort: Sort, limit: usize) -> Value {
    let mut apps: HashMap<String, App> = HashMap::new();
    let mut unmeasured = 0;
    for process in &snapshot.processes {
        let Some(memory) = process.footprint_bytes.or(process.memory_bytes) else {
            unmeasured += 1;
            continue;
        };
        let (key, name) =
            app_bundle(process).unwrap_or_else(|| (process.name.clone(), process.name.clone()));
        let app = apps.entry(key).or_default();
        app.name = name;
        app.pids.push(process.pid);
        app.memory = Some(app.memory.unwrap_or(0).saturating_add(memory));
        if let Some(cpu) = process.cpu_percent {
            app.cpu = Some(app.cpu.unwrap_or(0.0) + cpu);
        }
    }
    let mut apps: Vec<App> = apps.into_values().collect();
    apps.sort_by(|a, b| {
        let by_cpu = || b.cpu.unwrap_or(-1.0).total_cmp(&a.cpu.unwrap_or(-1.0));
        let by_memory = || b.memory.cmp(&a.memory);
        match sort {
            Sort::Cpu => by_cpu().then_with(by_memory),
            Sort::Memory => by_memory().then_with(by_cpu),
        }
        .then_with(|| a.name.cmp(&b.name))
    });
    let listed: Vec<Value> = apps
        .iter()
        .take(limit)
        .map(|app| {
            json!({
                "name": printable(&app.name),
                "processes": app.pids.len(),
                "pid": (app.pids.len() == 1).then(|| app.pids[0]),
                "cpu_percent": app.cpu.map(one_decimal),
                "memory_bytes": app.memory,
                "memory": app.memory.map(format_bytes),
            })
        })
        .collect();
    let machine = &snapshot.system_usage;
    json!({
        "apps": listed,
        "not_measured": unmeasured,
        "machine": {
            "cpu_percent": machine.cpu_percent.map(one_decimal),
            "logical_cores": machine.logical_cores,
            "memory_used": machine.memory_used_bytes.map(format_bytes),
            "memory_total": machine.memory_total_bytes.map(format_bytes),
        },
        "note": "An app's cpu_percent is per core, so 100 is one core fully used; the machine's is \
                 0 to 100 over all cores. not_measured counts processes \
                 this user may not read, mostly other users'.",
    })
}

fn one_decimal(value: f32) -> f64 {
    (f64::from(value) * 10.0).round() / 10.0
}

/// The outermost app bundle a process runs from, as its path and its name.
/// The path only tells two apps of one name apart; it is never returned.
fn app_bundle(process: &ProcessInfo) -> Option<(String, String)> {
    let exe = process.exe.as_deref()?;
    let bundle = exe
        .ancestors()
        .skip(1)
        .filter(|path| path.extension().is_some_and(|extension| extension == "app"))
        .last()?;
    let name = bundle.file_stem()?.to_string_lossy();
    Some((bundle.display().to_string(), printable(&name)))
}

#[cfg(test)]
#[path = "tools_tests.rs"]
mod tests;
