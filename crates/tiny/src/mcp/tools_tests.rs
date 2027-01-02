use tiny_core::clean::discover::{CategoryGroup, DiscoveryReport};
use tiny_core::processes::{Listener, SystemUsage};

use super::*;
use crate::render::clean::destination_tests;

/// The whole promise of `sift mcp`: a tool added here needs the maintainer's
/// word, and none may say it changes anything.
#[test]
fn there_are_five_tools_and_all_only_read() {
    let list = list();
    let names: Vec<&str> = list
        .as_array()
        .unwrap()
        .iter()
        .map(|tool| tool["name"].as_str().unwrap())
        .collect();
    assert_eq!(
        names,
        [
            "disk_space",
            "largest_folders",
            "cleanable_space",
            "listening_ports",
            "top_processes"
        ]
    );
    for tool in list.as_array().unwrap() {
        assert!(is_known(tool["name"].as_str().unwrap()));
        assert_eq!(tool["annotations"]["readOnlyHint"], true);
        assert_eq!(tool["annotations"]["destructiveHint"], false);
        assert_eq!(tool["inputSchema"]["additionalProperties"], false);
    }
}

#[test]
fn wrong_arguments_are_refused_before_anything_is_read() {
    let go = AtomicBool::new(false);
    for (name, arguments) in [
        (DISK_SPACE, json!({ "path": "/" })),
        (LARGEST_FOLDERS, json!({ "limit": 0 })),
        (LARGEST_FOLDERS, json!({ "limit": 51 })),
        (LARGEST_FOLDERS, json!({ "path": "Documents" })),
        (LARGEST_FOLDERS, json!({ "path": 3 })),
        (CLEANABLE_SPACE, json!({ "include_review": "yes" })),
        (CLEANABLE_SPACE, json!({ "category": "trash" })),
        (LISTENING_PORTS, json!({ "port": 0 })),
        (LISTENING_PORTS, json!({ "port": 65536 })),
        (TOP_PROCESSES, json!({ "sort": "name" })),
        (TOP_PROCESSES, json!({ "pid": 1 })),
    ] {
        assert!(call(name, &arguments, &go).is_err(), "{name} {arguments}");
    }
}

#[test]
fn a_cancelled_scan_does_not_start() {
    let cancelled = AtomicBool::new(true);
    let ran = alone(&cancelled, || Ok(()));
    assert!(ran.is_err());
}

#[test]
fn a_folder_is_absolute_or_in_the_home() {
    let home = Some(Path::new("/Users/me"));
    let at = |path| folder(path, home).map(|path| path.display().to_string());
    assert_eq!(at(None).unwrap(), "/Users/me");
    assert_eq!(at(Some("~")).unwrap(), "/Users/me");
    assert_eq!(at(Some("~/code/")).unwrap(), "/Users/me/code");
    assert_eq!(at(Some("~//etc")).unwrap(), "/Users/me/etc");
    assert_eq!(at(Some("/opt/./x/")).unwrap(), "/opt/x");
    assert!(at(Some("~other/x")).is_err());
    assert!(at(Some("")).is_err());
}

fn node(name: &str, bytes: u64, is_directory: bool) -> SpaceNode {
    SpaceNode {
        name: name.into(),
        path: format!("/Users/me/{name}"),
        bytes,
        age_seconds: 0,
        is_directory,
        children: Vec::new(),
        omitted_count: 0,
        omitted_bytes: 0,
        unreadable: false,
        depth_limited: false,
    }
}

#[test]
fn folders_are_named_and_files_only_counted() {
    let mut root = node("", 1_000, true);
    root.path = "/Users/me".into();
    let mut locked = node("Library", 500, true);
    locked.unreadable = true;
    let mut empty_locked = node("Photos", 40, true);
    empty_locked.unreadable = true;
    root.children = vec![
        locked,
        node("tax-return.pdf", 250, false),
        node("code\n", 150, true),
        node("music", 60, true),
        empty_locked,
    ];
    let report = SpaceReport {
        root,
        files_scanned: 9,
        skipped_paths: vec!["/Users/me/Library/private".into()],
        skipped_count: 1,
        depth_limited_count: 0,
        other_volume_count: 0,
        incomplete: true,
        cancelled: false,
    };
    let answer = folders_answer(&report, 2, Some(Path::new("/Users/me")));
    assert_eq!(answer["path"], "~");
    assert_eq!(answer["at_least"], true);
    assert_eq!(answer["folders"][0]["path"], "~/Library");
    assert_eq!(answer["folders"][0]["at_least"], true);
    assert_eq!(answer["folders"][1]["path"], "~/code\u{fffd}");
    assert_eq!(answer["folders"].as_array().unwrap().len(), 2);
    assert_eq!(answer["loose_files"]["bytes"], 250);
    let rest = &answer["smaller_folders_not_listed"];
    assert_eq!(rest["count"], 2);
    assert_eq!(rest["bytes"], 100);
    assert_eq!(rest["at_least"], true);
    // Everything listed or folded adds up to the folder.
    assert_eq!(500 + 150 + 250 + 100, report.root.bytes);
    let text = answer.to_string();
    for private in ["tax-return", "Library/private", "/Users/me"] {
        assert!(!text.contains(private), "{private} in {text}");
    }
}

#[test]
fn cleanable_space_totals_what_sift_removes_and_names_no_path() {
    let sized = |id: &str, bytes: u64| CategoryGroup {
        total_size: bytes,
        ..destination_tests::group(id)
    };
    let found = CliDiscovery {
        report: DiscoveryReport {
            groups: vec![
                sized("user-logs", 10),
                sized("conda-cache", 30),
                sized("ollama-models", 500),
            ],
            skipped_running: vec![("vscode".into(), "Code".into())],
        },
        diagnostics: vec![
            "user-logs: 2 paths could not be fully read".into(),
            "docker: scan failed: login token=hunter2".into(),
            "yarn: unavailable: yarn was not found".into(),
            "chat-caches: left out while Slack is running".into(),
        ],
        failed: true,
        failed_categories: vec![
            ("user-logs".into(), "2 paths could not be fully read".into()),
            ("docker".into(), "scan failed: login token=hunter2".into()),
        ],
    };
    let answer = clean_answer(&found, &destination_tests::routes(), &[]);
    assert_eq!(answer["total_bytes"], 40);
    assert_eq!(answer["incomplete"], true);
    let of = |index: usize| {
        let category = &answer["categories"][index];
        (
            category["id"].as_str().unwrap(),
            category["removal"].as_str().unwrap(),
            category["at_least"].as_bool().unwrap(),
        )
    };
    let listed = "only listed, sift does not remove it";
    assert_eq!(of(0), ("ollama-models", listed, false));
    assert_eq!(of(1), ("conda-cache", "deleted for good, no Trash", false));
    assert_eq!(of(2), ("user-logs", "moved to the Trash", true));
    assert_eq!(answer["skipped_while_app_runs"][0]["running_app"], "Code");
    assert_eq!(
        answer["notes"],
        json!([
            "user-logs: 2 paths could not be fully read",
            "chat-caches: left out while Slack is running",
            "docker: could not be scanned; `sift clean --dry-run --include-review` says why",
        ])
    );
    let text = answer.to_string();
    assert!(!text.contains("hunter2") && !text.contains("/x/"), "{text}");
}

#[test]
fn an_installed_tool_with_no_answer_is_not_passed_off_as_no_cache() {
    let found = CliDiscovery {
        report: DiscoveryReport {
            groups: vec![destination_tests::group("npm")],
            skipped_running: vec![("pnpm".into(), "pnpm".into())],
        },
        diagnostics: vec!["yarn: 1 paths refused by safety checks".into()],
        failed: false,
        failed_categories: Vec::new(),
    };
    let notes = clean_notes(&found, &["npm", "pnpm", "yarn", "bun-cache"]);
    assert_eq!(notes.len(), 2, "{notes:?}");
    assert!(notes[1].starts_with("bun-cache: nothing found"));
}

fn process(pid: u32, name: &str, exe: Option<&str>, cpu: f32, memory: Option<u64>) -> ProcessInfo {
    ProcessInfo {
        pid,
        name: name.into(),
        user: Some("someone".into()),
        uid: Some(501),
        is_current_user: true,
        parent_pid: None,
        start_time: 0,
        cpu_percent: memory.map(|_| cpu),
        cpu_measured: memory.is_some(),
        memory_bytes: memory.map(|bytes| bytes * 2),
        footprint_bytes: memory,
        cpu_time_ns: None,
        responsible: None,
        exe: exe.map(PathBuf::from),
    }
}

#[test]
fn helpers_count_for_their_app_and_no_private_field_is_returned() {
    let app = "/Applications/Browser.app/Contents";
    let helper = format!("{app}/Frameworks/Helper.app/Contents/MacOS/Helper");
    let snapshot = ProcessSnapshot {
        processes: vec![
            process(
                1,
                "Browser",
                Some(&format!("{app}/MacOS/Browser")),
                1.0,
                Some(100),
            ),
            process(2, "Helper", Some(&helper), 2.04, Some(300)),
            process(3, "node", Some("/Users/me/secret/node"), 90.0, Some(50)),
            process(4, "root-daemon", None, 0.0, None),
        ],
        sampled_at: 0,
        cpu_measured: true,
        system_usage: SystemUsage::default(),
    };
    let by_memory = processes_answer(&snapshot, Sort::Memory, 10);
    assert_eq!(
        by_memory["apps"],
        json!([
            {
                "name": "Browser", "processes": 2, "pid": null, "cpu_percent": 3.0,
                "memory_bytes": 400, "memory": "400 B",
            },
            {
                "name": "node", "processes": 1, "pid": 3, "cpu_percent": 90.0,
                "memory_bytes": 50, "memory": "50 B",
            },
        ])
    );
    assert_eq!(by_memory["not_measured"], 1);
    let by_cpu = processes_answer(&snapshot, Sort::Cpu, 1);
    assert_eq!(by_cpu["apps"].as_array().unwrap().len(), 1);
    assert_eq!(by_cpu["apps"][0]["name"], "node");
    for text in [by_memory.to_string(), by_cpu.to_string()] {
        assert!(!text.contains("secret") && !text.contains("someone"));
    }
}

#[test]
fn a_port_names_its_owner_and_who_can_reach_it() {
    let listener = |port, pid, address: &str, refusal| Listener {
        port,
        address: address.into(),
        pid,
        process: Some(process(
            pid,
            "node",
            Some("/Users/me/secret/node"),
            0.0,
            None,
        )),
        refusal,
        actionable: false,
    };
    let found = Listeners {
        listeners: vec![
            listener(3000, 7, "127.0.0.1", None),
            listener(3000, 7, "[::1]", None),
            listener(3000, 8, "127.0.0.1", None),
            listener(3000, 8, "192.168.1.4", None),
            listener(5432, 9, "*", Some(Refusal::IdentityUncertain)),
        ],
        visibility_caveat: "caveat".into(),
        sampled_at: 0,
    };
    let answer = ports_answer(&found, Some(3000));
    let row = |index: usize| {
        let row = &answer["listeners"][index];
        (row["pid"].as_u64(), row["reachable_from"].as_str())
    };
    assert_eq!(answer["listeners"].as_array().unwrap().len(), 2);
    assert_eq!(row(0), (Some(7), Some("this Mac")));
    assert_eq!(row(1), (Some(8), Some("network")));
    assert_eq!(answer["listeners"][0]["process"], "node");
    assert_eq!(answer["note"], "caveat");
    let all = ports_answer(&found, None);
    // Its PID may already belong to another process.
    assert_eq!(all["listeners"][2]["process"], Value::Null);
    let text = all.to_string();
    assert!(!text.contains("secret") && !text.contains("192.168"));
    assert_eq!(ports_answer(&found, Some(1))["listeners"], json!([]));
}

#[test]
fn only_a_loopback_address_is_this_mac() {
    for address in ["127.0.0.1", "127.0.0.53", "[::1]", "[::ffff:127.0.0.1]"] {
        assert!(only_this_mac(address), "{address}");
    }
    for address in ["*", "0.0.0.0", "[::]", "10.0.0.2", "[fe80::1]", "what"] {
        assert!(!only_this_mac(address), "{address}");
    }
}
