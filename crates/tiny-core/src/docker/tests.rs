//! `fixtures/` holds what Docker 29.8 on OrbStack printed for a made-up set of
//! objects.

use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use super::inventory::{IMAGE_STORE, LAST_TAGGED, VOLUME_IDENTITY};
use super::*;
use crate::runner::test_support::MockRunner;
use crate::runner::CommandOutcome;

const DF_V: &str = include_str!("fixtures/system-df-v.json");
const DF: &str = include_str!("fixtures/system-df.jsonl");
const IMAGES: &str = include_str!("fixtures/images.json");

const SOCKET: &str = "orbstack unix:///Users/me/.orbstack/run/docker.sock\n";
const LOOSE: &str = "sha256:ed285f089e1b0f7d97bcd2eea857ab9c5f285f3df09a6572854142ddec13e293";
const MULTI: &str = "sha256:985546f81134a63b4819e6b0eaa9d46270bff54a6000a32afa248961c10452e2";
const STOPPED_IMAGE: &str =
    "sha256:a6f824d212e38391e92a3e8fbefec332ab3a5aafb8ae4914841c6f2e762c7d76";
const STOPPED: &str = "5a57534f918f7d7bc3137515fabe657438c64f1a275b36a13eb3ed0f27e02dad";
const RUNNING: &str = "3e0aafb8ced8663645ab1a9d695fcc6a3df99b7a917e71f6d84e586bcfe5f6f3";
const ANON: &str = "5c418a812d7db83ab507d405e075ea7509c8118393103d498acbc760eb9535ed";
const AT: &str = "2026-12-11T19:30:35+07:00";

/// A week and a day after the fixtures were taken.
fn later() -> SystemTime {
    UNIX_EPOCH + Duration::from_secs(1_797_683_400)
}

/// `args` as the engine commands are recorded.
fn on(args: &[&str]) -> Vec<String> {
    ["--context", "orbstack"]
        .iter()
        .chain(args)
        .map(|a| a.to_string())
        .collect()
}

fn answer(runner: MockRunner, args: &[&str], stdout: &str) -> MockRunner {
    let full = on(args);
    let full: Vec<&str> = full.iter().map(String::as_str).collect();
    runner.with_exit("docker", &full, 0, stdout)
}

fn engine_runner() -> MockRunner {
    let df: serde_json::Value = serde_json::from_str(DF_V).unwrap();
    let ids = |key: &str, field: &str| -> Vec<String> {
        df[key]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v[field].as_str().unwrap().to_string())
            .collect()
    };
    let containers = ids("Containers", "ID");
    let inspect: String = containers
        .iter()
        .map(|id| match id.as_str() {
            STOPPED => format!("{id}\t{STOPPED_IMAGE}\t{ANON},tsspike-used,\n"),
            _ => format!("{id}\tsha256:other\t\n"),
        })
        .collect();
    let mut inspect_args = vec![
        "container",
        "inspect",
        "--format",
        "{{.Id}}\t{{.Image}}\t{{range .Mounts}}{{if eq .Type \"volume\"}}{{.Name}},{{end}}{{end}}",
    ];
    inspect_args.extend(containers.iter().map(String::as_str));
    let volumes = ids("Volumes", "Name");
    let mut volume_args = vec!["volume", "inspect", "--format", VOLUME_IDENTITY];
    volume_args.extend(volumes.iter().map(String::as_str));
    let created: String = volumes
        .iter()
        .map(|v| format!("{v}\t{AT}\tnull\n"))
        .collect();

    let runner =
        MockRunner::new()
            .with_which("docker")
            .with_exit("docker", CONTEXT_ARGS, 0, SOCKET);
    let runner = runner.with_exit(
        "docker",
        &[
            "context",
            "inspect",
            "orbstack",
            "--format",
            "{{.Name}} {{.Endpoints.docker.Host}}",
        ],
        0,
        SOCKET,
    );
    let runner = answer(runner, &["info", "--format", "{{.ID}}"], "daemon-1\n");
    let runner = answer(runner, &["ps", "-aq", "--no-trunc"], "");
    let runner = answer(runner, &["system", "df", "--format", "{{json .}}"], DF);
    let runner = answer(runner, &["system", "df", "-v", "--format", "json"], DF_V);
    let runner = answer(
        runner,
        &["images", "-a", "--no-trunc", "--format", "json"],
        IMAGES,
    );
    let runner = answer(runner, &inspect_args, &inspect);
    answer(runner, &volume_args, &created)
}

fn ready(runner: &MockRunner) -> Inventory {
    match inventory(runner, None, None, later()) {
        Scan::Ready(inventory) => *inventory,
        Scan::Unavailable(state) => panic!("{state:?}"),
    }
}

fn ran(runner: &MockRunner) -> Vec<String> {
    runner.output_calls.lock().unwrap().clone()
}

/// The commands that change something.
fn writes(runner: &MockRunner) -> Vec<String> {
    ran(runner)
        .into_iter()
        .filter(|c| c.contains(" rm ") || c.contains(" prune "))
        .map(|c| c.replace("docker --context orbstack ", ""))
        .collect()
}

fn run(
    runner: &MockRunner,
    inventory: &Inventory,
    selected: &[ObjectId],
) -> Result<Report, RemoveError> {
    remove(
        runner,
        inventory,
        selected,
        &AtomicBool::new(false),
        &mut |_, _| {},
    )
}

fn image(id: &str) -> ObjectId {
    ObjectId::Image(id.into())
}

#[test]
fn lists_every_object_with_every_tag() {
    let found = ready(&engine_runner());
    assert_eq!(found.engine.runtime, Runtime::OrbStack);
    assert_eq!(found.images.len(), 6);
    assert_eq!(found.containers.len(), 4);
    assert_eq!(found.volumes.len(), 4);
    let multi = found.images.iter().find(|i| i.id == MULTI).unwrap();
    assert_eq!(multi.tags, ["tsspike-multi:a", "tsspike-multi:b"]);
    assert_eq!(multi.unique_bytes, 104_900_000);
    let used = found.images.iter().find(|i| i.id == STOPPED_IMAGE).unwrap();
    assert_eq!(used.containers, [STOPPED]);
    let volume = found
        .volumes
        .iter()
        .find(|v| v.name == "tsspike-used")
        .unwrap();
    assert_eq!(volume.containers, [STOPPED]);
    assert_eq!(volume.identity, format!("{AT}\tnull"));
    assert_eq!(found.sizes.images, 2_343_000_000);
    assert_eq!(found.sizes.volumes, 1_049_000_000);
}

#[test]
fn build_cache_is_split_at_seven_days_and_in_use_never_counts_as_old() {
    let old = ready(&engine_runner()).cache;
    // The six an image shares stay, as a prune keeps them.
    assert_eq!((old.stale_records, old.recent_records), (4, 6));

    let fresh = inventory(
        &engine_runner(),
        None,
        None,
        later() - Duration::from_secs(5 * 24 * 60 * 60),
    );
    let Scan::Ready(fresh) = fresh else {
        panic!("{fresh:?}")
    };
    assert_eq!(
        (fresh.cache.stale_records, fresh.cache.recent_records),
        (0, 10)
    );
}

#[test]
fn build_cache_shared_with_images_is_counted_with_the_images_only() {
    let found = ready(&engine_runner());
    assert_eq!(found.cache.stale_bytes, 104_904_100);
    assert_eq!(found.sizes.build_cache, 104_904_100);
}

#[test]
fn build_cache_in_use_stays_in_the_total() {
    let mut df: serde_json::Value = serde_json::from_str(DF_V).unwrap();
    for record in df["BuildCache"].as_array_mut().unwrap() {
        record["InUse"] = "true".into();
    }
    let runner = answer(
        engine_runner(),
        &["system", "df", "-v", "--format", "json"],
        &df.to_string(),
    );
    let found = ready(&runner);
    assert_eq!(found.cache.recent_bytes, 104_904_100);
    assert_eq!(found.sizes.build_cache, 104_904_100);
}

#[test]
fn engine_states_are_told_apart() {
    let none = inventory(&MockRunner::new(), None, None, later());
    assert_eq!(none, Scan::Unavailable(EngineState::NotInstalled));

    let with_docker = || MockRunner::new().with_which("docker");
    let remote = inventory(&with_docker(), Some("ssh://deploy@prod"), None, later());
    assert_eq!(
        remote,
        Scan::Unavailable(EngineState::Remote {
            host: "ssh://deploy@prod".into()
        })
    );

    let answers = |stderr: &str| {
        with_docker()
            .with_exit("docker", CONTEXT_ARGS, 0, SOCKET)
            .with_exit(
                "docker",
                &["--context", "orbstack", "info", "--format", "{{.ID}}"],
                0,
                "daemon-1",
            )
            .with_output(
                "docker",
                &[
                    "--context",
                    "orbstack",
                    "system",
                    "df",
                    "--format",
                    "{{json .}}",
                ],
                Ok(CommandOutcome {
                    status: Some(1),
                    stdout: String::new(),
                    stderr: stderr.into(),
                }),
            )
    };
    let down = answers("failed to connect to the docker API at unix:///x; check");
    assert_eq!(
        inventory(&down, None, None, later()),
        Scan::Unavailable(EngineState::NotRunning {
            runtime: Runtime::OrbStack
        })
    );
    let denied = answers("permission denied while trying to connect to the docker API");
    assert!(matches!(
        inventory(&denied, None, None, later()),
        Scan::Unavailable(EngineState::Error { .. })
    ));
}

#[test]
fn runtime_comes_from_the_context_and_socket() {
    let colima = Runtime::of("colima-work", "unix:///Users/me/.colima/work/docker.sock");
    assert_eq!(
        colima,
        Runtime::Colima {
            profile: "work".into()
        }
    );
    assert_eq!(
        Runtime::of("", "unix:///Users/me/.colima/work/docker.sock"),
        colima
    );
    assert_eq!(
        Runtime::of("desktop-linux", "unix:///Users/me/.docker/run/docker.sock"),
        Runtime::DockerDesktop
    );
    assert_eq!(
        Runtime::of("default", "unix:///var/run/docker.sock"),
        Runtime::Other
    );
}

#[test]
fn a_selection_the_scan_does_not_allow_removes_nothing() {
    let runner = engine_runner();
    let found = ready(&runner);
    let refused = |selected: &[ObjectId]| run(&runner, &found, selected).unwrap_err();
    assert_eq!(
        refused(&[image(LOOSE), image("sha256:unknown")]),
        RemoveError::NotListed
    );
    assert_eq!(
        refused(&[ObjectId::Container(RUNNING.into())]),
        RemoveError::Running("tsspike-run".into())
    );
    assert_eq!(
        refused(&[image(STOPPED_IMAGE)]),
        RemoveError::InUse("tsspike-stopped:1".into())
    );
    assert_eq!(
        refused(&[ObjectId::Volume("tsspike-used".into())]),
        RemoveError::InUse("tsspike-used".into())
    );
    assert!(writes(&runner).is_empty(), "{:?}", ran(&runner));
}

#[test]
fn removes_containers_then_images_then_volumes_then_cache_and_never_forces() {
    let mut runner = engine_runner();
    runner = tagged(runner, r#"["tsspike-multi:b","tsspike-multi:a"]"#);
    for tag in ["tsspike-multi:a", "tsspike-multi:b"] {
        runner = answer(runner, &["image", "rm", tag], "");
    }
    runner = answer(
        runner,
        &[
            "volume",
            "inspect",
            "--format",
            VOLUME_IDENTITY,
            "tsspike-big",
        ],
        &format!("tsspike-big\t{AT}\tnull"),
    );
    runner = answer(runner, &["volume", "rm", "tsspike-big"], "");
    runner = answer(runner, &["container", "rm", STOPPED], "");
    let prune = [
        "builder",
        "prune",
        "--builder",
        "orbstack",
        "-f",
        "--filter",
        "until=168h",
    ];
    runner = answer(runner, &prune, "");
    let found = ready(&runner);

    let report = run(
        &runner,
        &found,
        &[
            ObjectId::BuildCache,
            ObjectId::Volume("tsspike-big".into()),
            image(MULTI),
            ObjectId::Container(STOPPED.into()),
        ],
    )
    .unwrap();

    assert!(
        report.results.iter().all(|(_, o)| *o == Outcome::Removed),
        "{report:?}"
    );
    assert_eq!(
        writes(&runner),
        [
            format!("container rm {STOPPED}"),
            "image rm tsspike-multi:a".into(),
            "image rm tsspike-multi:b".into(),
            "volume rm tsspike-big".into(),
            "builder prune --builder orbstack -f --filter until=168h".into(),
        ]
    );
}

#[test]
fn a_name_that_moved_since_the_scan_is_left_alone() {
    // A tag added since the scan: not one of the scanned names is dropped.
    let runner = tagged(
        engine_runner(),
        r#"["tsspike-multi:a","tsspike-multi:b","tsspike-multi:c"]"#,
    );
    let runner = answer(
        runner,
        &[
            "volume",
            "inspect",
            "--format",
            VOLUME_IDENTITY,
            "tsspike-big",
        ],
        "tsspike-big\t2027-01-01T00:00:00+07:00\tnull",
    );
    let found = ready(&runner);
    let report = run(
        &runner,
        &found,
        &[image(MULTI), ObjectId::Volume("tsspike-big".into())],
    )
    .unwrap();
    assert!(
        report.results.iter().all(|(_, o)| *o == Outcome::Changed),
        "{report:?}"
    );
    assert!(writes(&runner).is_empty(), "{:?}", ran(&runner));
}

#[test]
fn a_container_made_since_the_scan_keeps_every_tag() {
    let runner = tagged(engine_runner(), r#"["tsspike-multi:a","tsspike-multi:b"]"#);
    let runner = answer(runner, &["ps", "-aq", "--no-trunc"], "new\n");
    let runner = answer(
        runner,
        &["container", "inspect", "--format", "{{.Image}}", "new"],
        MULTI,
    );
    let found = ready(&runner);
    let report = run(&runner, &found, &[image(MULTI)]).unwrap();
    assert_eq!(report.results[0].1, Outcome::Changed);
    assert!(writes(&runner).is_empty(), "{:?}", ran(&runner));
}

#[test]
fn another_daemon_behind_the_same_name_removes_nothing() {
    let runner = engine_runner();
    let found = ready(&runner);
    let other = answer(
        engine_runner(),
        &["info", "--format", "{{.ID}}"],
        "daemon-2",
    );
    assert_eq!(
        run(&other, &found, &[image(MULTI)]),
        Err(RemoveError::EngineChanged)
    );
    assert!(writes(&other).is_empty());
}

#[test]
fn an_image_stays_when_its_container_would_not_go() {
    let runner = engine_runner();
    let found = ready(&runner);
    // `container rm` is not answered, so it fails.
    let report = run(
        &runner,
        &found,
        &[image(STOPPED_IMAGE), ObjectId::Container(STOPPED.into())],
    )
    .unwrap();
    assert!(matches!(report.results[1].1, Outcome::Failed(_)));
    assert!(!ran(&runner).iter().any(|c| c.contains("image rm")));
}

#[test]
fn an_untagged_image_goes_by_id() {
    let untagged = IMAGES.replace(
        "\"Repository\":\"tsspike-loose\"",
        "\"Repository\":\"<none>\"",
    );
    let runner = answer(
        engine_runner(),
        &["images", "-a", "--no-trunc", "--format", "json"],
        &untagged,
    );
    let runner = answer(
        runner,
        &[
            "image",
            "inspect",
            "--format",
            "{{.Id}} {{len .RepoTags}}",
            LOOSE,
        ],
        &format!("{LOOSE} 0"),
    );
    let runner = answer(runner, &["image", "rm", LOOSE], "");
    let found = ready(&runner);
    let loose = found.images.iter().find(|i| i.id == LOOSE).unwrap();
    assert!(loose.tags.is_empty() && loose.repository.is_none());
    let report = run(&runner, &found, &[image(LOOSE)]).unwrap();
    assert_eq!(report.results[0].1, Outcome::Removed);
}

/// What `image inspect` says `MULTI` is tagged now.
fn tagged(runner: MockRunner, tags: &str) -> MockRunner {
    answer(
        runner,
        &["image", "inspect", "--format", "{{json .RepoTags}}", MULTI],
        tags,
    )
}

#[test]
fn stop_leaves_the_rest() {
    let runner = answer(engine_runner(), &["container", "rm", STOPPED], "");
    let found = ready(&runner);
    let stop = AtomicBool::new(false);
    let report = remove(
        &runner,
        &found,
        &[
            ObjectId::Container(STOPPED.into()),
            ObjectId::Volume("tsspike-big".into()),
        ],
        &stop,
        &mut |_, outcome| {
            if outcome.is_some() {
                stop.store(true, Ordering::Relaxed);
            }
        },
    )
    .unwrap();
    assert_eq!(report.results[0].1, Outcome::Removed);
    assert_eq!(report.results[1].1, Outcome::NotAttempted);
}

#[test]
fn an_image_is_old_by_its_last_pull_or_build_here() {
    let df: serde_json::Value = serde_json::from_str(DF_V).unwrap();
    let ids: Vec<&str> = df["Images"]
        .as_array()
        .unwrap()
        .iter()
        .map(|image| image["ID"].as_str().unwrap())
        .collect();
    let mut args = vec!["image", "inspect", "--format", LAST_TAGGED];
    args.extend(&ids);
    // `later()` is 2026-12-19 12:30 UTC.
    let times: String = ids
        .iter()
        .map(|id| match *id {
            // 30 days to the minute, in another time zone.
            MULTI => format!("{id}\t\"2026-11-19T19:30:00.123456789+07:00\"\t1\n"),
            // A minute short of it.
            LOOSE => format!("{id}\t\"2026-11-19T12:31:00Z\"\t0\n"),
            STOPPED_IMAGE => format!("{id}\t\"2020-01-01T00:00:00Z\"\t0\n"),
            _ => format!("{id}\t\"0001-01-01T00:00:00Z\"\t1\n"),
        })
        .collect();
    let store = |status: &str| {
        let runner = answer(engine_runner(), &args, &times);
        answer(runner, &["info", "--format", IMAGE_STORE], status)
    };
    let found = ready(&store(
        r#"[["driver-type","io.containerd.snapshotter.v1"]]"#,
    ));
    let image = |id: &str| found.images.iter().find(|i| i.id == id).unwrap();
    assert_eq!(image(MULTI).tagged_days, Some(30));
    assert!(image(MULTI).is_old_and_unused());
    assert_eq!(image(LOOSE).tagged_days, Some(29));
    assert!(!image(LOOSE).is_old_and_unused());
    // A container holds it, however old it is.
    assert!(!image(STOPPED_IMAGE).is_old_and_unused());
    assert!(found
        .images
        .iter()
        .filter(|i| ![MULTI, LOOSE, STOPPED_IMAGE].contains(&i.id.as_str()))
        .all(|i| i.tagged_days.is_none() && !i.is_old_and_unused()));

    // The older store notes a tag and not a pull, so MULTI, which came from a
    // registry, may have been pulled again since.
    let found = ready(&store(r#"[["Backing Filesystem","extfs"]]"#));
    let days = |id: &str| {
        found
            .images
            .iter()
            .find(|i| i.id == id)
            .unwrap()
            .tagged_days
    };
    assert_eq!((days(MULTI), days(LOOSE)), (None, Some(29)));
}

#[test]
fn a_missing_last_tag_time_leaves_the_list_standing() {
    let found = ready(&engine_runner());
    assert_eq!(found.images.len(), 6);
    assert!(found.images.iter().all(|i| i.tagged_days.is_none()));
}

/// One builder's node, as `system df -v` and `inspect` show it.
struct NodeFixture {
    node: &'static str,
    /// `None` when no container mounts the volume.
    state: Option<&'static str>,
}

/// An engine that holds only these nodes, each with a 50 MB volume, beside a
/// 3 MB one of data.
fn builder_runner(nodes: &[NodeFixture]) -> MockRunner {
    let containers: Vec<serde_json::Value> = nodes
        .iter()
        .filter_map(|n| {
            Some(serde_json::json!({
                "ID": format!("id-{}", n.node), "Names": format!("buildx_buildkit_{}", n.node),
                "Image": "moby/buildkit", "State": n.state?, "Status": "", "Size": "0B",
            }))
        })
        .collect();
    let mut names: Vec<String> = nodes
        .iter()
        .map(|n| format!("buildx_buildkit_{}_state", n.node))
        .collect();
    let mut volumes: Vec<serde_json::Value> = names
        .iter()
        .map(|name| serde_json::json!({"Name": name, "Size": "50MB"}))
        .collect();
    names.push("pgdata".into());
    volumes.push(serde_json::json!({"Name": "pgdata", "Size": "3MB"}));
    let df = serde_json::json!({"Containers": containers, "Volumes": volumes}).to_string();
    let total = 50 * nodes.len() + 3;
    let runner = answer(
        engine_runner(),
        &["system", "df", "-v", "--format", "json"],
        &df,
    );
    let mut runner = answer(
        runner,
        &["system", "df", "--format", "{{json .}}"],
        &format!("{{\"Type\":\"Local Volumes\",\"Size\":\"{total}MB\"}}\n"),
    );
    let used: Vec<String> = nodes
        .iter()
        .filter(|n| n.state.is_some())
        .map(|n| format!("id-{}", n.node))
        .collect();
    if !used.is_empty() {
        let mut args = vec![
            "container",
            "inspect",
            "--format",
            "{{.Id}}\t{{.Image}}\t{{range .Mounts}}{{if eq .Type \"volume\"}}{{.Name}},{{end}}{{end}}",
        ];
        args.extend(used.iter().map(String::as_str));
        let mounts: String = used
            .iter()
            .map(|id| {
                let node = id.trim_start_matches("id-");
                format!("{id}\tsha256:kit\tbuildx_buildkit_{node}_state,\n")
            })
            .collect();
        runner = answer(runner, &args, &mounts);
    }
    let mut args = vec!["volume", "inspect", "--format", VOLUME_IDENTITY];
    args.extend(names.iter().map(String::as_str));
    let identities: String = names
        .iter()
        .map(|name| format!("{name}\t{AT}\tnull\n"))
        .collect();
    answer(runner, &args, &identities)
}

/// buildx's folder with one saved builder per `(name, node, endpoint)`.
fn saved_builders(builders: &[(&str, &str, &str)]) -> tempfile::TempDir {
    let dir = tempfile::tempdir().unwrap();
    std::fs::create_dir(dir.path().join("instances")).unwrap();
    for (name, node, endpoint) in builders {
        save_builder(dir.path(), name, node, endpoint);
    }
    dir
}

fn save_builder(dir: &Path, name: &str, node: &str, endpoint: &str) {
    let saved = serde_json::json!({
        "Name": name, "Driver": "docker-container",
        "Nodes": [{"Name": node, "Endpoint": endpoint, "Platforms": null, "Files": null}],
        "Dynamic": false,
    });
    std::fs::write(dir.join("instances").join(name), saved.to_string()).unwrap();
}

/// `buildx du` of `name`: 20 MB last used 8 days ago, 7 MB 6 days ago, and
/// two of 1 MB as old as the first, one held by a build and one a prune keeps.
fn with_du(runner: MockRunner, name: &str) -> MockRunner {
    let record = |size: &str, used: &str, free: bool, kind: &str| {
        serde_json::json!({"Size": size, "Type": kind, "LastUsedAt": used, "Reclaimable": free,
            "CreatedAt": "2026-12-01 00:00:00 +0000 UTC", "Shared": false})
        .to_string()
    };
    let listed = [
        record("20MB", "8 days ago", true, "regular"),
        record("7MB", "6 days ago", true, "regular"),
        record("1MB", "8 days ago", false, "regular"),
        record("1MB", "8 days ago", true, "frontend"),
    ]
    .join("\n");
    answer(
        runner,
        &["buildx", "du", "--builder", name, "--format", "json"],
        &listed,
    )
}

fn ready_with(runner: &MockRunner, dir: &Path) -> Inventory {
    match inventory(runner, None, Some(dir), later()) {
        Scan::Ready(inventory) => *inventory,
        Scan::Unavailable(state) => panic!("{state:?}"),
    }
}

fn role(found: &Inventory, volume: &str) -> VolumeRole {
    found
        .volumes
        .iter()
        .find(|v| v.name == volume)
        .unwrap()
        .role
}

const UP: Option<&str> = Some("running");
const PRUNE: [&str; 7] = [
    "buildx",
    "prune",
    "--builder",
    "mine",
    "-f",
    "--filter",
    "until=168h",
];

#[test]
fn a_builders_own_cache_counts_as_build_cache() {
    let node = NodeFixture {
        node: "mine0",
        state: UP,
    };
    let dir = saved_builders(&[("mine", "mine0", "orbstack")]);
    let runner = with_du(builder_runner(&[node]), "mine");
    let found = ready_with(&runner, dir.path());
    let cache = &found.builders[0].cache;
    assert_eq!(found.builders[0].name, "mine");
    assert_eq!((cache.stale_records, cache.stale_bytes), (1, 20_000_000));
    assert_eq!((cache.recent_records, cache.recent_bytes), (3, 9_000_000));
    assert_eq!(
        role(&found, "buildx_buildkit_mine0_state"),
        VolumeRole::ListedCache
    );
    assert_eq!(role(&found, "pgdata"), VolumeRole::Data);
    assert_eq!(found.sizes.volumes, 3_000_000);
    assert_eq!(found.sizes.build_cache, 50_000_000);
}

#[test]
fn only_the_cache_of_a_builder_that_is_gone_is_left_over() {
    let nodes = [
        ("gone0", None),
        ("off0", Some("exited")),
        ("idle0", None),
        ("unsaved0", UP),
    ];
    let nodes = nodes.map(|(node, state)| NodeFixture { node, state });
    let dir = saved_builders(&[("off", "off0", "orbstack"), ("idle", "idle0", "orbstack")]);
    let found = ready_with(&builder_runner(&nodes), dir.path());
    let roles = ["gone0", "off0", "idle0", "unsaved0"]
        .map(|node| role(&found, &format!("buildx_buildkit_{node}_state")));
    assert_eq!(
        roles,
        [
            VolumeRole::LeftoverCache,
            VolumeRole::UnlistedCache,
            VolumeRole::UnlistedCache,
            VolumeRole::UnlistedCache
        ]
    );
    assert!(found.builders.is_empty());
}

#[test]
fn a_volume_is_data_when_the_builders_cannot_be_told() {
    let runner = builder_runner(&[NodeFixture {
        node: "gone0",
        state: None,
    }]);
    let volume = "buildx_buildkit_gone0_state";
    // No folder to read.
    assert_eq!(role(&ready(&runner), volume), VolumeRole::Data);
    // One that is not there: buildx may keep its files elsewhere.
    let nowhere = saved_builders(&[]).path().join("gone");
    assert_eq!(
        role(&ready_with(&runner, &nowhere), volume),
        VolumeRole::Data
    );
    // A file in it that does not parse may be the builder that owns it.
    let dir = saved_builders(&[]);
    std::fs::write(dir.path().join("instances/gone"), "{").unwrap();
    assert_eq!(
        role(&ready_with(&runner, dir.path()), volume),
        VolumeRole::Data
    );
    // Somebody labelled the volume, which buildx never does.
    let dir = saved_builders(&[]);
    let labelled = answer(
        runner,
        &[
            "volume",
            "inspect",
            "--format",
            VOLUME_IDENTITY,
            volume,
            "pgdata",
        ],
        &format!("{volume}\t{AT}\t{{\"keep\":\"1\"}}\npgdata\t{AT}\tnull\n"),
    );
    assert_eq!(
        role(&ready_with(&labelled, dir.path()), volume),
        VolumeRole::Data
    );
}

#[test]
fn a_builder_with_a_node_elsewhere_is_never_asked() {
    let runner = with_du(
        builder_runner(&[NodeFixture {
            node: "mine0",
            state: UP,
        }]),
        "mine",
    );
    let dir = saved_builders(&[("mine", "mine0", "ssh://build.example")]);
    let found = ready_with(&runner, dir.path());
    assert!(found.builders.is_empty());
    assert!(!ran(&runner).iter().any(|c| c.contains("buildx du")));
}

#[test]
fn prunes_the_builder_that_was_scanned_and_no_other() {
    let runner = with_du(
        builder_runner(&[NodeFixture {
            node: "mine0",
            state: UP,
        }]),
        "mine",
    );
    let runner = answer(runner, &PRUNE, "");
    let dir = saved_builders(&[("mine", "mine0", "orbstack")]);
    let found = ready_with(&runner, dir.path());
    let picked = [ObjectId::Builder("mine".into())];
    let report = run(&runner, &found, &picked).unwrap();
    assert_eq!(report.results[0].1, Outcome::Removed);
    assert_eq!(writes(&runner), [PRUNE.join(" ")]);
    assert_eq!(
        run(&runner, &found, &[ObjectId::Builder("other".into())]),
        Err(RemoveError::NotListed)
    );
    // The same name now builds on another machine.
    save_builder(dir.path(), "mine", "mine0", "ssh://build.example");
    let report = run(&runner, &found, &picked).unwrap();
    assert_eq!(report.results[0].1, Outcome::Changed);
    assert_eq!(writes(&runner).len(), 1);
}

#[test]
fn every_runtime_with_a_disk_is_found() {
    use std::os::unix::net::UnixListener;

    let home = tempfile::tempdir().unwrap();
    let disk = |path: &str, bytes: usize| {
        let path = home.path().join(path);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, vec![1_u8; bytes]).unwrap();
    };
    disk(".colima/_lima/_disks/colima-work/datadisk", 40_960);
    disk(".colima/_lima/colima/disk", 20_480);
    disk(
        "Library/Application Support/rancher-desktop/lima/0/diffdisk",
        8_192,
    );
    std::fs::create_dir_all(home.path().join(".rd")).unwrap();
    let _listening = UnixListener::bind(home.path().join(".rd/docker.sock")).unwrap();
    let found = runtime_disks(home.path());
    let colima = |profile: &str| Runtime::Colima {
        profile: profile.into(),
    };
    let named: Vec<_> = found
        .iter()
        .map(|d| (d.runtime.clone(), d.running))
        .collect();
    assert_eq!(
        named,
        [
            (colima("work"), false),
            (colima("default"), false),
            (Runtime::RancherDesktop, true)
        ]
    );
}

#[test]
fn a_builder_named_as_the_context_keeps_the_engines_cache() {
    let runner = engine_runner();
    // buildx reads a builder's name in lower case.
    let named = saved_builders(&[("OrbStack", "far0", "ssh://build.example")]);
    let unreadable = saved_builders(&[]);
    std::fs::write(unreadable.path().join("instances/orbstack"), "{").unwrap();
    for dir in [named, unreadable] {
        let found = ready_with(&runner, dir.path());
        let report = run(&runner, &found, &[ObjectId::BuildCache]).unwrap();
        assert!(matches!(report.results[0].1, Outcome::Failed(_)));
    }
    assert!(writes(&runner).is_empty(), "{:?}", ran(&runner));
}

#[test]
fn build_cache_a_prune_keeps_never_counts_as_old() {
    let mut df: serde_json::Value = serde_json::from_str(DF_V).unwrap();
    for record in df["BuildCache"].as_array_mut().unwrap() {
        record["Shared"] = "false".into();
        record["CacheType"] = "frontend".into();
    }
    let runner = answer(
        engine_runner(),
        &["system", "df", "-v", "--format", "json"],
        &df.to_string(),
    );
    let cache = ready(&runner).cache;
    assert_eq!((cache.stale_records, cache.recent_records), (0, 10));
}
