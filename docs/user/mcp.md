# Asking from an AI client

`sift mcp` lets Claude Code, Codex and other [MCP](https://modelcontextprotocol.io) clients ask about
this Mac: why the disk is full, what a cleanup could free, who holds port 3000, what is slowing the
machine down. It only answers. No tool deletes, moves or changes a file, or quits a process.

## Turning it on

Nothing runs until you add it to a client yourself. [Install `sift`](getting-started.md#install), then:

```bash
claude mcp add --scope user tinysift -- tinysift mcp     # Claude Code, in every project
codex mcp add tinysift -- tinysift mcp                   # Codex
```

Any other client takes the command `tinysift` with the argument `mcp`. The client starts the program,
talks to it over stdin and stdout, and ends it when it closes. It opens no network port, and it works from your home folder, so the
settings of the project you are in do not change what it runs.

To remove it: `claude mcp remove tinysift` or `codex mcp remove tinysift`.

## What leaves your Mac

`sift` sends nothing about your Mac anywhere itself, but the client passes each answer to the AI provider it uses, such
as Anthropic or OpenAI. An answer holds:

- sizes, counts and percentages;
- **folder names and paths**, with your home folder written as `~`;
- **names of processes and apps**, their process IDs and the ports they listen on;
- names of cleanup categories.

It never holds what is in a file, the name of a loose file, a command line's arguments or an environment
variable, since those can contain passwords
([how each answer is built](../../crates/tiny/src/mcp/tools.rs)).

## What it can answer

| Tool | Answers | Same as |
| --- | --- | --- |
| `disk_space` | Total, used and available space on the startup disk | |
| `largest_folders` | The largest folders inside one folder, your home by default (`path`, `limit`) | [`sift analyze`](analyze.md) |
| `cleanable_space` | Each cleanup category with its size, and whether it goes to the Trash (`include_review`) | [`sift clean --dry-run`](clean.md) |
| `listening_ports` | Which process listens on a port, and whether the network can reach it (`port`) | [`sift processes --port`](processes.md#ports) |
| `top_processes` | The apps using the most CPU or memory (`sort`, `limit`) | [`sift processes`](processes.md) |

Sizes, categories and limits are those of the commands beside them. What differs:

- `largest_folders` counts the files directly in the folder together instead of naming them.
- `cleanable_space` leaves categories `sift` only lists, such as Ollama models, out of its total.
- `cleanable_space` scans only the safe categories unless the client asks with `include_review`; until then the answer says
  that its total is not everything.
- `cleanable_space` asks npm, pnpm, yarn and Bun from your home folder, never from the project you are in.
  Some versions name their cache only inside a project; the answer then says so in `notes`.
- `top_processes` adds an app's helper processes to the app, and processes of one name together. Its
  memory figure is what macOS charges each process, compressed memory included; `sift processes` prints
  resident memory, so the two differ.

`at_least: true` marks a size with something unread below it. To clean, open TinySift or run `sift clean`
yourself.

## When something is slow or missing

Measuring a large home folder can take longer than the 60 seconds Codex waits by default. Give it more
time in `~/.codex/config.toml`:

```toml
[mcp_servers.tinysift]
command = "tinysift"
args = ["mcp"]
tool_timeout_sec = 300
```

macOS may ask whether your terminal or AI app can read folders such as Documents or Downloads. If you
refuse, those folders stay unread and the sizes above them are marked `at_least`.
