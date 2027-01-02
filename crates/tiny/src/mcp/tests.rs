use std::io::{pipe, BufReader, PipeReader, PipeWriter};
use std::sync::mpsc;
use std::time::Duration;

use super::*;

/// A client talking to `serve` over pipes, with `call` in place of the tools.
struct Client {
    to: Option<PipeWriter>,
    from: BufReader<PipeReader>,
    server: Option<std::thread::JoinHandle<Result<()>>>,
}

impl Client {
    fn new(
        call: impl Fn(&str, &Value, &AtomicBool) -> std::result::Result<Value, String>
            + Send
            + Sync
            + 'static,
    ) -> Self {
        let (input, to) = pipe().unwrap();
        let (from, output) = pipe().unwrap();
        let server =
            std::thread::spawn(move || serve(BufReader::new(input), output, Arc::new(call)));
        Self {
            to: Some(to),
            from: BufReader::new(from),
            server: Some(server),
        }
    }

    fn send_line(&mut self, line: &str) {
        writeln!(self.to.as_mut().unwrap(), "{line}").unwrap();
    }

    fn send(&mut self, message: Value) {
        self.send_line(&message.to_string());
    }

    fn read(&mut self) -> Value {
        let mut line = String::new();
        self.from.read_line(&mut line).unwrap();
        serde_json::from_str(&line).unwrap()
    }

    fn ask(&mut self, message: Value) -> Value {
        self.send(message);
        self.read()
    }

    /// Closes stdin and waits for the server to end.
    fn close(mut self) {
        drop(self.to.take());
        self.server.take().unwrap().join().unwrap().unwrap();
    }
}

fn idle() -> Client {
    Client::new(|_, _, _| Ok(json!({ "ok": true })))
}

fn request(id: impl Into<Value>, method: &str, params: Value) -> Value {
    json!({ "jsonrpc": "2.0", "id": id.into(), "method": method, "params": params })
}

fn call(id: impl Into<Value>, tool: &str) -> Value {
    request(id, "tools/call", json!({ "name": tool }))
}

fn modern(version: &str) -> Value {
    json!({ "_meta": { META_VERSION: version, META_CAPABILITIES: {} } })
}

#[test]
fn the_handshake_keeps_a_known_version_and_offers_the_newest_for_others() {
    let mut client = idle();
    for (asked, given) in [
        ("2025-06-18", "2025-06-18"),
        ("2025-11-25", "2025-11-25"),
        ("2025-03-26", "2025-11-25"),
        ("2099-01-01", "2025-11-25"),
    ] {
        let params = json!({ "protocolVersion": asked, "capabilities": {} });
        let answer = client.ask(request(1, "initialize", params));
        assert_eq!(answer["id"], 1);
        assert_eq!(answer["result"]["protocolVersion"], given);
        assert_eq!(answer["result"]["capabilities"], json!({ "tools": {} }));
        assert_eq!(answer["result"]["serverInfo"]["name"], "tinysift");
    }
    client.send(json!({ "jsonrpc": "2.0", "method": "notifications/initialized" }));
    assert_eq!(
        client.ask(request(2, "ping", Value::Null))["result"],
        json!({})
    );
    let list = client.ask(request("a", "tools/list", Value::Null));
    assert_eq!(list["id"], "a");
    assert!(list["result"].get("resultType").is_none());
    client.close();
}

#[test]
fn a_modern_client_is_answered_without_a_handshake() {
    let mut client = idle();
    let found = client.ask(request("d", "server/discover", modern(MODERN)));
    assert_eq!(found["result"]["supportedVersions"], json!([MODERN]));
    assert_eq!(found["result"]["resultType"], "complete");
    assert_eq!(
        found["result"]["_meta"][META_SERVER]["version"],
        env!("CARGO_PKG_VERSION")
    );
    let list = client.ask(request(2, "tools/list", modern(MODERN)));
    for result in [&found["result"], &list["result"]] {
        assert_eq!(result["ttlMs"], LIST_TTL_MS);
        assert_eq!(result["cacheScope"], "public");
    }
    let mut params = modern(MODERN);
    params["name"] = json!("disk_space");
    let answer = client.ask(request(3, "tools/call", params));
    assert_eq!(answer["result"]["resultType"], "complete");
    assert_eq!(answer["result"]["isError"], false);

    let unknown = client.ask(request(4, "tools/list", modern("1900-01-01")));
    assert_eq!(unknown["error"]["code"], UNSUPPORTED_VERSION);
    assert_eq!(
        unknown["error"]["data"],
        json!({ "supported": [MODERN], "requested": "1900-01-01" })
    );
    let mut bare = modern(MODERN);
    bare["_meta"]
        .as_object_mut()
        .unwrap()
        .remove(META_CAPABILITIES);
    for (method, params) in [("tools/list", bare), ("server/discover", Value::Null)] {
        let answer = client.ask(request(5, method, params));
        assert_eq!(answer["error"]["code"], INVALID_PARAMS, "{method}");
    }
    // Gone from this version.
    let ping = client.ask(request(6, "ping", modern(MODERN)));
    assert_eq!(ping["error"]["code"], METHOD_NOT_FOUND);
    client.close();
}

#[test]
fn a_bad_message_gets_an_error_and_the_next_one_still_works() {
    let mut client = idle();
    client.send_line("{not json");
    assert_eq!(client.read()["error"]["code"], PARSE_ERROR);
    client.send_line("");
    for (message, code) in [
        (json!([]), INVALID_REQUEST),
        (json!({ "id": 1 }), INVALID_REQUEST),
        (json!({ "id": null, "method": "ping" }), INVALID_REQUEST),
        (json!({ "id": 1.5, "method": "ping" }), INVALID_REQUEST),
        (request(1, "resources/list", json!({})), METHOD_NOT_FOUND),
        (call(1, "quit_process"), INVALID_PARAMS),
        (request(1, "tools/call", Value::Null), INVALID_PARAMS),
        (
            request(
                1,
                "tools/call",
                json!({ "name": "disk_space", "arguments": [] }),
            ),
            INVALID_PARAMS,
        ),
    ] {
        let answer = client.ask(message.clone());
        assert_eq!(answer["error"]["code"], code, "{message}");
    }
    // Neither a response nor an unknown notification is answered.
    client.send(json!({ "jsonrpc": "2.0", "id": 9, "result": {} }));
    client.send(json!({ "jsonrpc": "2.0", "method": "notifications/whatever" }));
    assert_eq!(client.ask(request(7, "ping", json!({})))["id"], 7);
    client.close();
}

#[test]
fn a_tool_failure_is_told_to_the_model() {
    let mut client = Client::new(|_, _, _| Err("port must be from 1 to 65535.".into()));
    let result = client.ask(call(1, "listening_ports"))["result"].take();
    assert_eq!(result["isError"], true);
    assert_eq!(
        result["content"][0]["text"],
        "port must be from 1 to 65535."
    );
    client.close();
}

#[test]
fn a_panicking_tool_is_answered_and_the_server_goes_on() {
    let mut client = Client::new(|name, _, _| {
        assert_ne!(name, "disk_space", "on purpose");
        Ok(json!({}))
    });
    let broken = client.ask(call(1, "disk_space"));
    assert_eq!(broken["error"]["code"], INTERNAL_ERROR);
    assert_eq!(
        client.ask(call(2, "top_processes"))["result"]["isError"],
        false
    );
    client.close();
}

/// A tool that runs until it is cancelled, and says so on the channel.
fn until_cancelled() -> (Client, mpsc::Receiver<()>) {
    let (stopped, seen) = mpsc::channel();
    let client = Client::new(move |name, _, cancel| {
        if name == "largest_folders" {
            while !cancel.load(Ordering::Acquire) {
                std::thread::sleep(Duration::from_millis(1));
            }
            stopped.send(()).unwrap();
        }
        Ok(json!({}))
    });
    (client, seen)
}

const SOON: Duration = Duration::from_secs(10);

#[test]
fn a_long_scan_blocks_nothing_and_a_cancelled_one_is_never_answered() {
    let (mut client, stopped) = until_cancelled();
    client.send(call("scan", "largest_folders"));
    assert_eq!(client.ask(call(2, "listening_ports"))["id"], 2);
    let again = client.ask(call("scan", "disk_space"));
    assert_eq!(again["error"]["code"], INVALID_REQUEST);
    client.send(json!({
        "jsonrpc": "2.0",
        "method": "notifications/cancelled",
        "params": { "requestId": "scan" },
    }));
    stopped.recv_timeout(SOON).unwrap();
    // The next line is this answer, not the scan's.
    assert_eq!(client.ask(call(3, "disk_space"))["id"], 3);
    client.close();
}

#[test]
fn closing_stdin_stops_what_runs_and_ends_the_server() {
    let (mut client, stopped) = until_cancelled();
    client.send(call(1, "largest_folders"));
    assert_eq!(client.ask(call(2, "disk_space"))["id"], 2);
    client.close();
    stopped.recv_timeout(SOON).unwrap();
}

#[test]
fn calls_past_the_cap_are_told_to_wait() {
    let (mut client, _stopped) = until_cancelled();
    for id in 0..MAX_CALLS {
        client.send(call(id, "largest_folders"));
    }
    let refused = client.ask(call("more", "disk_space"));
    assert_eq!(refused["id"], "more");
    assert_eq!(refused["result"]["isError"], true);
    client.close();
}
