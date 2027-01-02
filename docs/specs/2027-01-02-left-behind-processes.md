# The Agents sheet shows what ended sessions left running

Started: 2027-01-02 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

A person who ended an AI agent session sees the dev servers and test browsers it left running, with the memory each holds, and can quit them.

- Demand evidence: the owner chose it from a comparison with other Mac apps and approved a picture of it (2027-01-02). No outside report is linked.
- Post-ship check: over the owner's next week of agent sessions, nothing listed is something the owner started by hand. One such line stops the
  feature for review.

## Today

| What happens | Where |
| --- | --- |
| A session that ended is listed by name and time only; what it started and left running is not tied to it | `EndedSession` in [`StatsFacts.swift`](../../macos/Sources/Tiny/StatsFacts.swift) |
| A left server is one `node` among others in the process list | [`AgentSessions.swift`](../../macos/Sources/Tiny/AgentSessions.swift) |

## Out of scope

- Quitting anything without being asked, and Force Quit.
- Guessing: a process whose parent is gone is not listed for that alone.
- Sessions that ended before TinySift started. Nothing is written to disk.
- `sift`.

## Decisions

| ID | Decision | Check |
| --- | --- | --- |
| D1 | Build the approved picture, off in a release (owner, 2027-01-02). | `LeftBehindTests`, scene `agents-sheet-left-behind` |
| D2 | List only a process seen inside a session while that session ran, by PID plus start time, and what it started since. | `LeftBehindTests` |
| D3 | Every Quit asks first, and the newest list is checked again when the question is answered. | `LeftBehindTests` |

## Behavior

1. **Remembering.** Each process list adds the processes below every running session
   ([`LeftBehindTracker`](../../macos/Sources/Tiny/LeftBehind.swift)). While nothing is open, a list is read once a minute for this
   (`leftBehindTick`), or the app history's own read serves.
2. **Left behind.** A process counts once it has outlived its session by 20 seconds. One line is one tree: a server and its workers.
3. **Never listed.** What core refuses to end, a process of a running session or above one, a service the whole login shares (`tmux`,
   `ssh-agent`, `sccache` and others), and an app installed in an Applications folder, unless a program drives it (a browser started
   headless or with remote debugging). What runs below any of these is left out with it.
4. **Names.** `next dev` instead of `node`: core reads the command line once and returns a script's own name and a known subcommand, never another
   argument ([`task.rs`](../../crates/tiny-core/src/processes/task.rs)).
5. **Quit.** The top process is asked first. What it started is asked only once it has exited; one still running may be saving, so its
   own children are left alone and the notice says so.

## Known limits

- A process that detaches before TinySift's first look at it is not listed. Lists are 25 seconds apart while the window or popover is open and a
  minute apart otherwise.
- The check when the question is answered uses the newest list, up to 25 seconds old. Core then checks each process's start time itself.
- A worker started while the question is open is not asked; it is listed on its own if it outlives its server.
- A server a person started inside an agent's own terminal command counts as the session's.
