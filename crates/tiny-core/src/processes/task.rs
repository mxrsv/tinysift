//! What a developer process runs, in the words a person typed: `next dev`, `vite`, `http.server`.
//! Without it a dev server left behind by an agent session is only `node`.
//!
//! Privacy: a command line can hold tokens, paths and URLs. [`parse_task`] is the only code here
//! that sees the argument buffer. It keeps a program's or script's own name and at most one
//! subcommand from a fixed list (or the script name given to a package runner), each refused
//! unless it is short and plain ([`plain`]). A program given as text (`-c`, `-e`) is never named,
//! the environment is never read, and the buffer is dropped in [`read_task`].

use super::snapshot::ProcessInfo;

/// What one process runs.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ProcessTask {
    /// `next dev`. `None` when the process's own name already says it, or nothing safe does.
    pub name: Option<String>,
    /// The name is a package runner's (`npm run dev`): what it started says more.
    pub is_runner: bool,
    /// A browser started to be driven by a program: headless, or with a debugging connection.
    pub is_automated_browser: bool,
}

/// The longest script, module or package name kept.
const NAME_LIMIT: usize = 40;

/// Subcommands worth a word beside the program's name.
const SUBCOMMANDS: [&str; 15] = [
    "dev",
    "develop",
    "start",
    "serve",
    "server",
    "preview",
    "watch",
    "run",
    "build",
    "test",
    "storybook",
    "runserver",
    "worker",
    "queue:work",
    "s",
];

const RUNNERS: [&str; 9] = [
    "npm", "npx", "pnpm", "pnpx", "yarn", "yarnpkg", "bun", "bunx", "deno",
];

/// Names a script file shares with every other package, so its package names it instead.
const GENERIC_SCRIPTS: [&str; 9] = [
    "index", "cli", "main", "bin", "server", "run", "start", "cmd", "program",
];

/// Flags of `node`, `python` and the like whose value is the next argument.
const VALUE_FLAGS: [&str; 14] = [
    "-r",
    "--require",
    "--import",
    "--loader",
    "--experimental-loader",
    "-C",
    "--conditions",
    "--env-file",
    "--title",
    "-W",
    "-X",
    "-I",
    "--config",
    "--tsconfig",
];

/// Flags that start a browser for a program to drive.
const AUTOMATION_FLAGS: [&str; 4] = [
    "--headless",
    "--remote-debugging-pipe",
    "--remote-debugging-port",
    "--enable-automation",
];

/// What `process` runs. Empty for another user's process or an unreadable command line.
pub fn task(process: &ProcessInfo) -> ProcessTask {
    if !process.is_current_user {
        return ProcessTask::default();
    }
    let program = process
        .exe
        .as_deref()
        .and_then(|path| path.file_name())
        .and_then(|name| name.to_str())
        .unwrap_or(&process.name);
    read_task(process.pid, program).unwrap_or_default()
}

/// Reads `pid`'s `KERN_PROCARGS2` buffer, names what it runs and drops it before returning.
#[cfg(target_os = "macos")]
fn read_task(pid: u32, program: &str) -> Option<ProcessTask> {
    parse_task(&super::macos_proc::read_procargs(pid)?, program)
}

#[cfg(not(target_os = "macos"))]
fn read_task(_pid: u32, _program: &str) -> Option<ProcessTask> {
    None
}

/// The task in a `KERN_PROCARGS2` buffer (laid out as in [`super::role`]); `program` is the
/// executable's file name.
fn parse_task(buffer: &[u8], program: &str) -> Option<ProcessTask> {
    let argc = i32::from_ne_bytes(buffer.get(..4)?.try_into().ok()?);
    let argc = usize::try_from(argc).ok()?;
    let rest = &buffer[4..];
    let rest = &rest[rest.iter().position(|byte| *byte == 0)?..];
    let first = rest.iter().position(|byte| *byte != 0)?;
    let args: Vec<&str> = rest[first..]
        .split(|byte| *byte == 0)
        .take(argc)
        .map(|arg| std::str::from_utf8(arg).unwrap_or(""))
        .collect();
    let (launched, args) = args.split_first()?;
    let is_automated_browser = is_browser(program)
        && args
            .iter()
            .any(|arg| AUTOMATION_FLAGS.contains(&arg.split('=').next().unwrap_or(arg)));
    let (name, is_runner) = named(program, launched, args).unzip();
    Some(ProcessTask {
        name,
        is_runner: is_runner.unwrap_or(false),
        is_automated_browser,
    })
}

fn is_browser(program: &str) -> bool {
    let program = program.to_ascii_lowercase();
    ["chrom", "firefox", "edge", "brave", "webkit", "headless"]
        .iter()
        .any(|name| program.contains(name))
}

/// The name, and whether it is a package runner's.
fn named(program: &str, launched: &str, args: &[&str]) -> Option<(String, bool)> {
    if let Some(title) = own_title(launched) {
        return Some(title);
    }
    let program = program.to_ascii_lowercase();
    if RUNNERS.contains(&program.as_str()) {
        return runner(&program, args).or_else(|| script(&program, args).map(|name| (name, false)));
    }
    if !is_interpreter(&program) {
        return None;
    }
    if program.starts_with("python") {
        if let Some(module) = python_module(args) {
            return plain(module).map(|name| (name.to_string(), false));
        }
    }
    let (at, path) = script_argument(&program, args)?;
    let name = script_name(path)?;
    if RUNNERS.contains(&name.as_str()) {
        return runner(&name, &args[at + 1..]);
    }
    Some((with_subcommand(name, &args[at + 1..]), false))
}

fn is_interpreter(program: &str) -> bool {
    ["node", "python", "ruby", "php", "perl"]
        .iter()
        .any(|name| {
            program.strip_prefix(name).is_some_and(|rest| {
                rest.chars()
                    .all(|c| c.is_ascii_digit() || matches!(c, '.' | '-'))
            })
        })
}

/// A title the process gave itself over its own arguments: npm writes `npm run dev`, Next.js
/// `next-server (v15.1.0)`. Only those two are known to hold no more than that.
fn own_title(launched: &str) -> Option<(String, bool)> {
    if launched.starts_with("next-server") {
        return Some(("next-server".to_string(), false));
    }
    let mut words = launched.split(' ');
    let program = words.next()?;
    let rest: Vec<&str> = words.collect();
    (RUNNERS.contains(&program) && !rest.is_empty())
        .then(|| runner(program, &rest))
        .flatten()
}

/// `npm run dev`, `pnpm dev`, `npx vite`: the runner, `run` or `exec` when given, and one name.
fn runner(program: &str, args: &[&str]) -> Option<(String, bool)> {
    let mut words = vec![program];
    for arg in args {
        // What follows a flag may be the flag's value, so nothing after one is named.
        if arg.starts_with('-') {
            break;
        }
        let word = plain(arg)?;
        words.push(word);
        if !matches!(word, "run" | "exec" | "task" | "dlx" | "x") {
            break;
        }
    }
    Some((words.join(" "), true))
}

fn script(program: &str, args: &[&str]) -> Option<String> {
    let (at, path) = script_argument(program, args)?;
    script_name(path).map(|name| with_subcommand(name, &args[at + 1..]))
}

/// The first argument that is no flag, which is the script. `None` when the program itself is
/// given as text: neither that text nor anything after it is looked at. After a flag the next word
/// may be its value, so there only a path or a file name counts.
fn script_argument<'a>(program: &str, args: &[&'a str]) -> Option<(usize, &'a str)> {
    let mut skip = false;
    let mut after_flag = false;
    for (at, arg) in args.iter().enumerate() {
        if skip {
            skip = false;
            continue;
        }
        if arg.is_empty() || holds_program(program, arg) {
            return None;
        }
        if arg.starts_with('-') {
            skip = VALUE_FLAGS.contains(arg);
            after_flag = true;
            continue;
        }
        return (!after_flag || arg.contains(['/', '.'])).then_some((at, *arg));
    }
    None
}

/// Whether `flag` gives the program as text: `-e`, `--eval=…`, perl's `-ne`, php's `-r`. A cluster
/// that only might is taken to, which costs a name and leaks nothing.
fn holds_program(program: &str, flag: &str) -> bool {
    if let Some(long) = flag.strip_prefix("--") {
        return ["eval", "print", "run", "process-"]
            .iter()
            .any(|word| long.starts_with(word));
    }
    let Some(cluster) = flag.strip_prefix('-') else {
        return false;
    };
    if program.starts_with("php") && cluster.contains(['r', 'R', 'B']) {
        return true;
    }
    !VALUE_FLAGS.contains(&flag) && cluster.contains(['c', 'e', 'E', 'p'])
}

fn python_module<'a>(args: &[&'a str]) -> Option<&'a str> {
    let at = args
        .iter()
        .position(|arg| !arg.starts_with('-') || matches!(*arg, "-m" | "-c" | "-W" | "-X"))?;
    (args[at] == "-m").then(|| args.get(at + 1).copied())?
}

/// A script's name: the command a package installs under, or a project's own file as it is
/// written (`server.js`).
fn script_name(path: &str) -> Option<String> {
    let file = path.rsplit('/').next()?;
    let package = path.rsplit_once("node_modules/").map(|(_, rest)| rest);
    let Some(package) = package.filter(|rest| !rest.starts_with(".bin/")) else {
        return plain(file).map(str::to_string);
    };
    let stem = ["js", "cjs", "mjs", "ts"]
        .iter()
        .find_map(|extension| file.strip_suffix(extension)?.strip_suffix('.'))
        .unwrap_or(file);
    let stem = stem.strip_suffix("-cli").unwrap_or(stem);
    if !GENERIC_SCRIPTS.contains(&stem) {
        return plain(stem).map(str::to_string);
    }
    let mut parts = package.split('/');
    let first = parts.next()?;
    let name = if first.starts_with('@') {
        parts.next()?
    } else {
        first
    };
    plain(name).map(str::to_string)
}

fn with_subcommand(name: String, args: &[&str]) -> String {
    match args.first() {
        Some(word) if SUBCOMMANDS.contains(word) => format!("{name} {word}"),
        _ => name,
    }
}

/// `word` only when it reads as a name: short, and of letters, digits and the few marks names
/// use. A URL, an assignment, a path or a long random string is refused.
fn plain(word: &str) -> Option<&str> {
    let named = word.starts_with(|c: char| c.is_ascii_alphabetic() || matches!(c, '_' | '@'))
        && word.len() <= NAME_LIMIT
        && word
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_' | ':' | '@'));
    named.then_some(word)
}

#[cfg(test)]
mod tests;
