//! `sift login-items` only reads: it lists this Mac's real login items and
//! changes nothing, so the smoke test may run it for real.

use std::process::Command;

#[test]
fn login_items_json_is_one_report_without_apple_items() {
    let output = Command::new(assert_cmd::cargo::cargo_bin("tinysift"))
        .args(["login-items", "--json"])
        .output()
        .unwrap();
    assert!(output.status.success(), "{output:?}");
    let report: serde_json::Value = serde_json::from_slice(&output.stdout).unwrap();
    let items = report["items"].as_array().expect("an items array");
    assert!(report["openAtLoginAvailable"].is_boolean());
    for item in items {
        assert!(item["id"].is_string() && item["control"].is_string());
        if let Some(program) = item["program"].as_str() {
            for dir in ["/System/", "/usr/libexec/", "/usr/sbin/"] {
                assert!(!program.starts_with(dir), "Apple's own item listed: {item}");
            }
        }
    }
}
