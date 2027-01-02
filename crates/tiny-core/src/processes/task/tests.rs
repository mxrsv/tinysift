use super::*;

const SECRET: &str = "sk-test-123";

/// A `KERN_PROCARGS2` buffer as the kernel lays it out: argc, executable path, NUL padding,
/// arguments, environment.
fn buffer(args: &[&str], env: &[&str]) -> Vec<u8> {
    let mut bytes = i32::try_from(args.len()).unwrap().to_ne_bytes().to_vec();
    bytes.extend_from_slice(b"/opt/homebrew/bin/node\0\0\0\0");
    for item in args.iter().chain(env) {
        bytes.extend_from_slice(item.as_bytes());
        bytes.push(0);
    }
    bytes
}

fn run(program: &str, args: &[&str]) -> ProcessTask {
    let mut all = vec![program];
    all.extend_from_slice(args);
    parse_task(&buffer(&all, &["TOKEN=sk-test-123"]), program).unwrap()
}

fn name(program: &str, args: &[&str]) -> Option<String> {
    run(program, args).name
}

#[test]
fn dev_servers_read_as_the_person_typed_them() {
    let cases: [(&str, &[&str], &str); 15] = [
        (
            "node",
            &["/w/landing/node_modules/.bin/next", "dev", "-p", "3000"],
            "next dev",
        ),
        (
            "node",
            &["/w/node_modules/next/dist/bin/next", "dev"],
            "next dev",
        ),
        ("node", &["/w/node_modules/vite/bin/vite.js"], "vite"),
        (
            "node",
            &["--require", "/w/hook.cjs", "--inspect", "server.js"],
            "server.js",
        ),
        ("node", &["/w/node_modules/@playwright/mcp/cli.js"], "mcp"),
        (
            "node",
            &["/w/node_modules/nodemon/bin/nodemon.js", "app.js"],
            "nodemon",
        ),
        ("python3.13", &["-m", "http.server", "8000"], "http.server"),
        ("Python", &["manage.py", "runserver"], "manage.py runserver"),
        ("ruby", &["bin/rails", "server"], "rails server"),
        ("php", &["artisan", "serve"], "artisan serve"),
        ("bun", &["run", "dev"], "bun run dev"),
        ("bun", &["server.ts"], "bun server.ts"),
        ("deno", &["task", "dev"], "deno task dev"),
        (
            "node",
            &["/opt/lib/node_modules/npm/bin/npm-cli.js", "run", "dev"],
            "npm run dev",
        ),
        ("node", &["/opt/homebrew/bin/pnpm", "dev"], "pnpm dev"),
    ];
    for (program, args, expected) in cases {
        assert_eq!(name(program, args).as_deref(), Some(expected), "{args:?}");
    }
}

#[test]
fn a_title_the_process_wrote_over_its_arguments_is_read() {
    let npm = parse_task(&buffer(&["npm run dev", "", ""], &[]), "node").unwrap();
    assert_eq!(npm.name.as_deref(), Some("npm run dev"));
    assert!(npm.is_runner);
    let next = parse_task(&buffer(&["next-server (v15.1.0)", ""], &[]), "node").unwrap();
    assert_eq!(next.name.as_deref(), Some("next-server"));
    assert!(!next.is_runner);
}

#[test]
fn a_secret_in_the_command_line_never_reaches_the_output() {
    let url = format!("https://example.com/?token={SECRET}");
    let long = format!("{SECRET}{}", "a".repeat(NAME_LIMIT));
    let cases: [(&str, &[&str]); 16] = [
        ("node", &["-e", SECRET]),
        ("node", &["--eval", SECRET, "dev"]),
        ("node", &["--eval=run()", SECRET]),
        ("node", &["--print=run()", SECRET]),
        ("php", &["-r", "run();", SECRET]),
        ("perl", &["-ne", "print", SECRET]),
        ("python3", &["-Ic", "run()", SECRET]),
        ("node", &["--api-key", SECRET, "server.js"]),
        ("python3", &["-c", SECRET]),
        ("node", &["server.js", SECRET]),
        ("node", &["server.js", "--api-key", SECRET]),
        ("node", &[&url]),
        ("node", &[&long]),
        ("node", &["/opt/homebrew/bin/npm", "--token", SECRET, "run"]),
        ("npx", &["vite", SECRET]),
        ("bun", &["run", "--token", SECRET]),
    ];
    for (program, args) in cases {
        let task = run(program, args);
        assert!(!format!("{task:?}").contains(SECRET), "{args:?}: {task:?}");
    }
    let titled = parse_task(&buffer(&["npm exec --token sk-test-123"], &[]), "node").unwrap();
    assert!(!format!("{titled:?}").contains(SECRET));
}

#[test]
fn only_the_script_itself_is_named() {
    let cases: [(&str, &[&str], Option<&str>); 12] = [
        (
            "python3",
            &["-I", "server.py", "db.client.com"],
            Some("server.py"),
        ),
        (
            "python3",
            &["-u", "-X", "dev", "-m", "http.server"],
            Some("http.server"),
        ),
        ("python3", &["-", "/w/client-list.csv"], None),
        ("python3", &["-", "-m", "word"], None),
        ("perl", &["-W", "x.pl", "a.b"], Some("x.pl")),
        (
            "node",
            &["--watch-path", "./src", "server.js"],
            Some("server.js"),
        ),
        (
            "node",
            &["--max-old-space-size=4096", "server.js"],
            Some("server.js"),
        ),
        ("node", &["--unknown", "/w/client-list.csv"], None),
        (
            "node",
            &["--env-file", ".env", "server.js"],
            Some("server.js"),
        ),
        ("php", &["--file=/w/job.php", "client.com"], None),
        ("python3", &["/w/bun.py", "acme-corp"], Some("bun.py")),
        ("php", &["-t", "/w/public", "-S", "localhost:80"], None),
    ];
    for (program, args, expected) in cases {
        assert_eq!(name(program, args).as_deref(), expected, "{args:?}");
    }
    let yarn = run(
        "node",
        &["/opt/homebrew/Cellar/yarn/1/libexec/bin/yarn.js", "dev"],
    );
    assert_eq!(
        (yarn.name.as_deref(), yarn.is_runner),
        (Some("yarn dev"), true)
    );
}

#[test]
fn a_program_with_a_name_of_its_own_gets_none() {
    for program in ["postgres", "zsh", "esbuild", "nodemon", "Google Chrome"] {
        assert_eq!(name(program, &["dev"]), None, "{program}");
    }
}

#[test]
fn only_a_browser_started_for_a_program_is_automated() {
    let chrome = "Google Chrome";
    for flag in [
        "--headless",
        "--headless=new",
        "--remote-debugging-pipe",
        "--remote-debugging-port=9222",
        "--enable-automation",
    ] {
        assert!(run(chrome, &[flag]).is_automated_browser, "{flag}");
    }
    assert!(!run(chrome, &["--restart"]).is_automated_browser);
    assert!(!run(chrome, &["--headless-looking"]).is_automated_browser);
    assert!(!run("node", &["x.js", "--headless"]).is_automated_browser);
}

#[test]
fn a_short_or_empty_buffer_names_nothing() {
    for bytes in [
        &[][..],
        &[1, 0][..],
        &[1, 0, 0, 0][..],
        &[1, 0, 0, 0, b'a', 0][..],
    ] {
        assert_eq!(parse_task(bytes, "node"), None);
    }
}
