//! End-to-end `sift mcp`: one process, one client, real tools on a fixture home.

use std::io::{BufRead, BufReader, Write};
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};

use serde_json::{json, Value};

struct Client {
    child: Child,
    to: ChildStdin,
    from: BufReader<ChildStdout>,
}

impl Client {
    fn start(home: &std::path::Path) -> Self {
        let mut child = Command::new(assert_cmd::cargo::cargo_bin("tinysift"))
            .arg("mcp")
            .env("HOME", home)
            .env("API_TOKEN", "hunter2")
            .current_dir(home)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        Self {
            to: child.stdin.take().unwrap(),
            from: BufReader::new(child.stdout.take().unwrap()),
            child,
        }
    }

    fn ask(&mut self, method: &str, params: Value) -> Value {
        let message = json!({ "jsonrpc": "2.0", "id": 1, "method": method, "params": params });
        writeln!(self.to, "{message}").unwrap();
        let mut line = String::new();
        self.from.read_line(&mut line).unwrap();
        // The environment never reaches an answer.
        assert!(!line.contains("hunter2"), "{line}");
        serde_json::from_str(&line).unwrap()
    }

    fn call(&mut self, name: &str, arguments: Value) -> Value {
        let params = json!({ "name": name, "arguments": arguments });
        let answer = self.ask("tools/call", params);
        assert_eq!(answer["result"]["isError"], false, "{answer}");
        let text = answer["result"]["content"][0]["text"].as_str().unwrap();
        serde_json::from_str(text).unwrap()
    }
}

#[cfg(target_os = "macos")]
fn folder_of(pid: u32) -> std::path::PathBuf {
    tiny_core::processes::working_directory(pid).unwrap().into()
}

#[cfg(not(target_os = "macos"))]
fn folder_of(pid: u32) -> std::path::PathBuf {
    std::fs::read_link(format!("/proc/{pid}/cwd")).unwrap()
}

#[test]
fn a_client_asks_and_nothing_on_disk_changes() {
    let home = tempfile::tempdir().unwrap();
    // macOS hands out a temp folder behind a symlink, which the walk refuses.
    let home = home.path().canonicalize().unwrap();
    let log = home.join("Library/Logs/fixture.log");
    std::fs::create_dir_all(log.parent().unwrap()).unwrap();
    std::fs::write(&log, vec![b'x'; 20_000]).unwrap();
    std::fs::write(home.join("private-name.txt"), b"private words").unwrap();

    let mut client = Client::start(&home);
    let hello = client.ask(
        "initialize",
        json!({ "protocolVersion": "2025-06-18", "capabilities": {} }),
    );
    assert_eq!(hello["result"]["protocolVersion"], "2025-06-18");
    // A repository's own npm or yarn settings must not reach the tools it runs.
    let account = tiny_core::clean::trash_plan::account_home().unwrap();
    assert_eq!(
        folder_of(client.child.id()),
        account.canonicalize().unwrap()
    );
    let tools = client.ask("tools/list", json!({}));
    assert_eq!(tools["result"]["tools"].as_array().unwrap().len(), 5);

    let folders = client.call("largest_folders", json!({ "path": home }));
    assert_eq!(folders["folders"].as_array().unwrap().len(), 1);
    assert_eq!(folders["loose_files"]["count"], 1);
    assert!(!folders.to_string().contains("private-name"));

    let found = client.call("cleanable_space", json!({}));
    let categories = found["categories"].as_array().unwrap();
    let logs = categories.iter().find(|c| c["id"] == "user-logs").unwrap();
    assert!(logs["bytes"].as_u64().unwrap() >= 20_000, "{logs}");
    assert!(!found.to_string().contains("fixture.log"));
    let left_out = found["review_not_included"].as_str().unwrap();
    assert!(left_out.contains("include_review"), "{left_out}");

    let top = client.call("top_processes", json!({ "sort": "memory", "limit": 3 }));
    assert!(!top["apps"].as_array().unwrap().is_empty());

    let Client { mut child, to, .. } = client;
    drop(to);
    assert!(child.wait().unwrap().success());
    assert_eq!(std::fs::read(&log).unwrap().len(), 20_000);
}

#[cfg(target_os = "macos")]
#[test]
fn a_port_this_test_opened_is_found() {
    let home = tempfile::tempdir().unwrap();
    let socket = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = socket.local_addr().unwrap().port();
    let mut client = Client::start(home.path());
    let found = client.call("listening_ports", json!({ "port": port }));
    let row = &found["listeners"][0];
    assert_eq!(row["pid"], std::process::id());
    assert_eq!(row["reachable_from"], "this Mac");
    assert_eq!(row["owned_by_user"], true);
    let disk = client.call("disk_space", json!({}));
    assert!(disk["available_bytes"].as_u64().unwrap() < disk["total_bytes"].as_u64().unwrap());
}
