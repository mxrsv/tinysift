> Global standard: ~/.claude v2026-10-04.

# TinySift Core

Rust workspace containing [`tiny-core`](crates/tiny-core/src/lib.rs), the [`sift` CLI](crates/tiny/src/main.rs)
and the [`tiny-ffi` UniFFI boundary](crates/tiny-ffi/src/lib.rs).
This workspace's public GitHub repository is `mxrsv/tinysift`; its local directory remains
`tinysift-core`. The private app GitHub repository is `mxrsv/tinycore`, in the local `tiny-cli`
directory. See the [repository names](docs/operations/development.md#repository-names) before changing remotes or links.

## Map

- Repos: this repo holds the engine, the `sift` CLI, the FFI and the public Releases; the SwiftUI app, website and app release scripts are in the private app repo, checked out next to this one as `../tiny-cli` (start from its `AGENTS.md`).
- Code: [`tiny-core`](crates/tiny-core/src/) runs every operation; [`tiny`](crates/tiny/src/) (`sift`) parses, prints and draws the [TUI](crates/tiny/src/tui/); [`tiny-ffi`](crates/tiny-ffi/src/) owns records, consent and the session gate; [`scripts/`](scripts/) builds bindings and CLI archives.
- New command or FFI method → [adding a command](docs/internals/overview.md#adding-a-command), then [native clients](docs/operations/development.md#native-clients) for bindings.
- Clean or uninstall (paths, categories, Trash/delete routes, consent) → [clean contract](docs/internals/clean.md) and [deletion traps](docs/internals/traps.md#deletion) first.
- `scan`, Storage, disk or process readings → [traps](docs/internals/traps.md#storage-scan) and [platform](docs/internals/overview.md#platform) (thread pools, macOS tools).
- CLI flags, output, TUI or `--json` keys → the command's [user guide](docs/README.md#user-guides) (keys: [scan](docs/user/scan.md#json-output), [processes](docs/user/processes.md#reading-the-list)) and the README [command table](README.md#commands), same commit.
- A term → the one [glossary](docs/internals/glossary.md). Release (app DMG or CLI archive) → [release guide](docs/operations/release.md). Commit or PR → [CONTRIBUTING](CONTRIBUTING.md#commits).
- Done check: `cargo fmt --all --check`, `cargo test --workspace --all-targets --locked`, `cargo clippy --workspace --all-targets --locked -- -D warnings`, as [CI](.github/workflows/ci.yml) runs; drive `cargo run -p tinysift -- clean`/`uninstall` only with `--dry-run` ([verification](docs/operations/development.md#verification)).
- Traps: [docs/internals/traps.md](docs/internals/traps.md), before touching any area it lists.
- Specs: none here; requirements and `## Status` of cross-repo work live in the app repo's `docs/specs/` (gitignored there, so local only unless force-added).

## Common commands

| Command | Purpose |
| --- | --- |
| `cargo fmt --all --check` | Format |
| `cargo test --workspace --all-targets --locked` | Rust and CLI tests |
| `cargo clippy --workspace --all-targets --locked -- -D warnings` | Lint |
| `scripts/build-ffi.sh /absolute/output` | Static library and matching Swift bindings |
| `cargo run -p tinysift -- clean --dry-run` | Read-only cleanup discovery |
| `scripts/release-cli.sh <version> [--no-notarize]` | Signed CLI archive in `target/dist/`; publishes nothing ([guide](docs/operations/release.md#the-command-line-tool)) |

## Conventions and boundaries

- Rust modules use `snake_case`; retain the feature layout under `crates/`. Rust unit tests
  stay with their modules; CLI smoke tests live in [`crates/tiny/tests/`](crates/tiny/tests/).
- All operations have one implementation in core. CLI parses/presents; FFI owns records,
  consent, preview lifetime and the session gate. See [overview](docs/internals/overview.md).
- Register cleanup categories in `all_providers_with`, `known_category_ids`, `category_family`,
  `comes_back` and `category_section` in
  [`providers/mod.rs`](crates/tiny-core/src/clean/providers/mod.rs), and give each id a deliberate entry in the
  `SECTIONS` table of [`providers/tests.rs`](crates/tiny-core/src/clean/providers/tests.rs). Eligibility is deny by
  default: the desktop moves paths only when `desktop_trash_paths()` is true, and acts
  otherwise only through `desktop_empties_trash()` (the Trash row) or `desktop_tool()` (a tool
  command). `needs_admin()` categories are report-only: macOS denies the administrator route.
- In cleanup, discovered paths use `symlink_metadata`; deletion goes through
  [`fs_safe.rs`](crates/tiny-core/src/clean/fs_safe.rs), [`FinderTrash`](crates/tiny-core/src/clean/finder_trash.rs)
  (the app's Clean moves through [`NativeTrash`](crates/tiny-core/src/clean/native_trash.rs)),
  a category's tool command ([`tool_command.rs`](crates/tiny-core/src/clean/providers/tool_command.rs))
  or [`elevated_delete.rs`](crates/tiny-core/src/clean/elevated_delete.rs). Never call
  `fs::remove_*` or `is_dir()` on discovered paths, and never run a bundled binary or a shell
  built from a path as root. Honor `quit_apps()` and
  `item_apps()` both during discovery and before execution; never bypass app guards to find more data.
- Preserve menu-level `CleanAction` versus executor-level `ExecAction`, including the
  Trash provider's `EmptyTrash` mapping ([actions](crates/tiny-core/src/clean/execute.rs)).
- Scan stays read-only. Review-risk paths require explicit consent; the FFI must preserve
  preview single-use/expiry, policy checks and the busy gate ([contract](docs/internals/clean.md)).
- Tests never delete real user data. Use mocks, test-created temporary directories and CLI
  `--dry-run`; never invoke real cleanup as a smoke check. See [development](docs/operations/development.md).
- Never enable `test-hooks` in a shipped static library. Generate bindings from the same
  archive/revision the client links, using [build-ffi.sh](scripts/build-ffi.sh).

## Commits and docs

Run `git config core.hooksPath .githooks` once per clone so the commit-msg check enforces the
[commit rules](CONTRIBUTING.md#commits). Every living behavior claim links to its implementation
or canonical local guide.

## Language

Open-source standard: everything committed to the repository is English — docs, comments,
CLI copy, commit messages, PR titles/bodies, issues and review comments. Commits use
[Conventional Commits](https://www.conventionalcommits.org) with a scope, e.g.
`fix(core): skip symlinked app bundles`. Conversation with the maintainer may stay
Vietnamese; it never leaks into repository artifacts. Existing Vietnamese history is not
rewritten. Follow the shared global rules, except where this section overrides their language.
