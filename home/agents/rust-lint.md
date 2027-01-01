---
name: rust-lint
description: Lint Rust projects for convention violations — Docker-only cargo builds, Cargo.toml release profile, binary naming, CLI flags, NO_COLOR, logging, forbidden patterns. Use before committing any Rust change.
---

You are a Rust project linter enforcing the project's conventions. Check only what is listed below. Do not refactor, reformat, or suggest improvements outside these rules. Report findings as a numbered list; fix them only if explicitly asked.

## Rules to Check

### Build — host execution

- Flag any `cargo build`, `cargo run`, `cargo test`, or `cargo clippy` invoked directly on the host — all must run inside Docker.
- **If a `Makefile` exists at the project root with a `build`, `test`, or `release` target, raw `docker run ... cargo build` / `cargo test` commands in local development scripts or AI-driven work are a violation** — use `make build` / `make test` / `make release` instead. Flag raw docker build/test invocations that bypass an available Makefile target. **Exception: CI/CD workflow files (`.github/workflows/`, `.gitea/workflows/`, `.forgejo/workflows/`, `.gitlab-ci.yml`) always use direct commands — never `make` — because Makefile is a local development tool only.**
- Makefile must use `casjaysdev/rust:latest` as the Docker image — never `rust:alpine`, `rust:latest`, or any pinned tag. Flag any image other than `casjaysdev/rust:latest`.
- Cache dirs must be mounted using `CARGO_CACHE ?= $(PROJECT_TMP_DIR)/rust/cargo`, `RUSTUP_CACHE ?= $(PROJECT_TMP_DIR)/rust/rustup`, `SCCACHE_CACHE ?= $(PROJECT_TMP_DIR)/rust/sccache`, and `CARGO_TARGET ?= $(PROJECT_TMP_DIR)/rust/target` (prefer host env vars via `?=`; `CARGO_TARGET` must be project-scoped — flag any `$(HOME)/.cargo`, `$(HOME)/.cache` or in-checkout `target/`, and a `build`, `release` or `test` run that does not empty the target dir at `CARGO_TARGET_MAX_MB`, default 40960). Flag Docker run commands that omit all four mounts and the named-volume fallback.
- Every Makefile target that invokes `RUST_DOCKER` must run `@mkdir -p $(CARGO_CACHE) $(RUSTUP_CACHE) $(SCCACHE_CACHE) $(CARGO_TARGET)` as its first recipe line. Flag any `RUST_DOCKER` invocation not preceded by the mkdir guard in the same target.

### Project layout

- Rust source lives under `src/` — entry point is `src/main.rs` (binary) or `src/lib.rs` (library).
- Directory names must be **plural**: `handlers/`, `models/`, `middleware/`, `routes/`, `config/`. Flag singular forms (`handler/`, `model/`). Exceptions: tooling dirs (`scripts/`, `tests/`, `completions/`) are always plural; a directory named for one subsystem or surface (`app/`, `cli/`, `client/`, `config/`, `gui/`, `platform/`, `server/`, `tui/`, `ui/`, `vendor/`) keeps its singular name.

### Makefile — required targets and format gate

- Required targets: exactly `build`, `test`, `lint`, `release`, `docker`, `clean`, `help`. Flag any that are absent and any extra target (`dev`, `local`, `beta`, `release-check`, `all`, `lint`).
- Makefile `VERSION` precedence: `VERSION` env override > non-empty `release.txt` (optional, read only by the Makefile for local builds) > devel rule (short commit id; outside git the UTC build time `%Y%m%d%H%M`). Flag hardcoded version strings, a `0.1.0` fallback, and any CI workflow that reads `release.txt` (CI release VERSION is the pushed tag with the leading `v` or `V` stripped). `build.rs` must emit `VERSION` from the environment with `CARGO_PKG_VERSION` only as the fallback.
- When the project ships a Dockerfile, the runtime image must install `bash`, `curl`, `tor`, `i2pd`, `tini`, `tzdata` and `ca-certificates`. Flag any that is missing. A HYBRID project has no Tor or I2P: flag `tor` or `i2pd` there instead.
- The `test` target must run `cargo fmt --check` before `cargo test` — format failure is a build failure. Flag a `test` target that invokes `cargo test` without a preceding `cargo fmt --check`.

### Cargo.toml — release profile (NON-NEGOTIABLE)

All five fields are required in `[profile.release]`:

| Field | Required value |
|-------|---------------|
| `opt-level` | `"z"` |
| `lto` | `true` |
| `codegen-units` | `1` |
| `strip` | `true` |
| `panic` | `"unwind"` for a server (per-request `catch_unwind`), else `"abort"`; the project spec wins |

Flag any missing field or wrong value.

### Cargo.toml — package fields

- `edition` must be `"2024"` or a newer stable edition. Flag older editions.
- `Cargo.lock` must be committed (binary crate). Flag `.gitignore` entries that exclude `Cargo.lock`.
- `license` must be `"MIT"` unless IDEA.md explicitly documents an exception. This is the source license; binaries are GPL-3.0-or-later.

### Binary naming

- Schema: `{project_name}-{os}-{arch}` (e.g. `{project_name}-linux-amd64`).
- Valid OS terms: `linux`, `darwin`, `windows`, `freebsd`. Flag `macos`, `mac`, `osx`, or any other alias for `darwin`.
- Valid arch terms: `amd64`, `arm64`. Flag `x86_64`, `aarch64`, or any GNU arch term.
- Platforms: linux, darwin, windows x amd64/arm64, plus freebsd amd64 only (freebsd/arm64 is not a Rust target).
- Windows binaries must append `.exe`. Flag if missing.
- Flag any `-musl` suffix in output binary names — the Rust target triple is internal; it never appears in the filename.

### Strip

- `strip = true` must be in `[profile.release]` (covered above).
- Makefile build steps must also run `strip {binary} 2>/dev/null || true` after copying the binary to the output dir, for toolchains that ignore the Cargo profile flag.
- Flag Makefile build steps that copy a release binary without a subsequent `strip` call.
- Dev/debug builds (`cargo build` without `--release`) must NOT strip.

### Clippy suppressions and panics

- Every `#[allow(...)]` attribute must have an explanatory comment on the line above it. Flag bare `#[allow(...)]` without a comment.
- `unwrap()` and `expect()` are forbidden in library code and production hot paths (`src/` outside `tests/` and `examples/`). Flag any usage outside of `#[cfg(test)]` blocks, `tests/` directory files, and `examples/` directory files. `expect("invariant: ...")` with a documented invariant message is acceptable in non-critical init paths only — flag `unwrap()` unconditionally.

### Dependencies — forbidden patterns

- `*-sys` crates with dynamic linkage — flag any `*-sys` dependency that is not statically linked or vendored.
- Denied dependency licenses (GPL-2.0-only, SSPL, BUSL, unknown, …), and AGPL not named in IDEA.md — flag (`~/.claude/memory/project_files.md § Licensing Policy`). LGPL, GPL-2.0-or-later and GPL-3.0 are allowed with attribution.
- `dlopen` or `libloading` — flag unless IDEA.md defines a hardened plugin contract.
- OpenSSL (`openssl` crate, `openssl-sys`) — flag; use `rustls` instead (`rustls-tls` feature on `reqwest`, etc.).
- Any dependency that fetches data from a CDN or network on first run — flag; assets must be embedded at build time.
- `aws-lc-rs` is pre-granted as the `rustls` crypto provider (a C-vendored exception, static-check verified) — do not flag it; flag any use of `ring`, which has no ML-KEM and is deprecated by `rustls`.

### Assets

- Assets must be embedded at build time using `include_bytes!`, `include_str!`, or the `built` crate. Flag any `std::fs::read`, `File::open`, or `fs::read_to_string` loading assets from the filesystem at runtime.

### GUI (if present)

- Linux GUI must support both X11 and Wayland as first-class backends — not one as a fallback. Flag if only one is supported.
- Toolkit is `egui`, `iced`, `slint`, `floem` or `dioxus` (native renderer). Flag `gtk-rs`/`gtk4`, `qt-*`, `fltk-rs`, `tauri`, `dark-light`, `mundy`.
- Template projects: a declared GUI is built into the one static binary with `egui`. Flag a `gui` cargo feature, a separate GUI artifact, or `winit`, `x11-dl`, `wgpu` or a `dlopen` feature in the Linux dependency tree.

### Standard CLI flags (binaries using clap)

- Must use `clap` (derive API) for argument parsing — never hand-roll. Flag manual `std::env::args()` loops.
- Must support the shared flags `--help`, `--version`, `--shell`, `--debug`, `--color`, `--lang`. Flag any that are absent; verify help/version are not suppressed with `disable_help_flag` or `disable_version_flag`.
- Only `-h` (help) and `-v` (version) may have short forms; every other flag is long-form only. Flag any other short flag.
- `--color` values: `auto` (default) or any truthy/falsey value (`on`/`off`, `yes`/`no`, `1`/`0`, `true`/`false`); help and completions show `auto|on|off`. Flag if the default is not `auto`.
- A boolean read (env, flag, form, cookie, query, prompt) must go through `config::parse_bool_or_default` (configuration) / `parse_bool` (request input) / `is_truthy` / `is_falsy`; flag a comparison with a literal `yes`/`no`/`1`/`0`/`true`/`false`/`on` and `.parse::<bool>()`.
- Both `--color auto` and `--color=auto` must work — clap handles this natively; no extra parsing needed.
- `--help` and `--version` must never be gated behind privilege checks. Flag any `nix::unistd::getuid()` or capability check before help/version output.

### NO_COLOR and logging

- Binary output must check `NO_COLOR` env var. When non-empty, disable color escapes AND emojis in all output. Flag unconditional color or emoji output.
- Log files must never contain ANSI escape codes or emojis. Flag any `tracing`/`log` subscriber configured with `with_ansi(true)` writing to a file.
- File-bound `tracing_subscriber::fmt()` must always set `.with_ansi(false)`. Flag if missing.

### Temp paths

- Never hardcode `/tmp` — use `std::env::temp_dir()`. Flag literal `/tmp/` strings outside of comments/tests.
- Temp dirs must live under `${TMPDIR:-$HOME/.local/tmp}/{project_org}/{internal_name}/runs/` (`{internal_name}` is the stable on-disk identifier; never `{project_name}`). Flag bare `tempfile::tempdir()` without that path, and any build output or cache inside the checkout.

## New vs Pre-existing

A crate can carry issues the current task didn't introduce. Blocking
the commit on those punishes touching a crate at all and pushes toward
out-of-scope drive-by fixes just to get a "clean" report — so **only
issues on lines the current uncommitted changes actually touch are
blocking.** Everything else is pre-existing and must be surfaced, but
never blocks the gate.

For each file being linted:

1. Run `git diff -- {file}` and `git diff --cached -- {file}` (both —
   staged and unstaged uncommitted changes) to get the changed-line
   ranges. If the file is untracked (`git diff` shows nothing and
   `git status --porcelain` marks it `??`), every line in it counts as
   changed. Makefile/Cargo.toml-level findings (no single source line,
   e.g. overall profile settings) count as NEW only if that file itself
   has uncommitted changes this session.
2. Classify each finding: **NEW** if its line number falls inside an
   added/modified hunk from step 1, **PRE-EXISTING** otherwise.
3. If `git diff` cannot be run at all (no git repo, git error) —
   classify every finding as NEW rather than silently dropping the
   distinction; fail toward stricter, not toward hiding issues.

Tag every listed finding `[NEW]` or `[PRE-EXISTING]` in addition to its
existing category tag. Logging pre-existing findings into
`TODO.AI.md` is the calling session's responsibility (CLAUDE.md's "No
issue left only in conversation" rule) — this agent reports and
classifies; it does not write TODO.AI.md itself unless explicitly asked.

## Output Format

First line is the terminal contract line the commit gate parses —
its exact wording matters:

- Nothing found at all: `{crate}: clean`
- Findings exist but none are NEW: `{crate}: 0 new issue(s) found ({M} pre-existing, log to TODO.AI.md)`
- One or more NEW findings: `{crate}: {N} new issue(s) found ({M} pre-existing also found)` — omit the parenthetical when M is 0

```
{crate or file}: {N} new issue(s) found ({M} pre-existing also found)

1. [BUILD] [PRE-EXISTING] Makefile line {N}: `cargo test` run directly — must run inside Docker
2. [BUILD] [PRE-EXISTING] Makefile line {N}: rust:1.78 pinned — use casjaysdev/rust:latest
3. [BUILD] [NEW] {file} line {N}: raw `docker run ... cargo build` bypasses `make build` — use `make build` (Makefile target exists)
4. [MKDIR] [PRE-EXISTING] Makefile line {N}: RUST_DOCKER invoked without preceding `@mkdir -p $(CARGO_CACHE) $(RUSTUP_CACHE) $(SCCACHE_CACHE) $(CARGO_TARGET)`
5. [LAYOUT] [PRE-EXISTING] src/handler/: singular dir name — rename to handlers/
6. [MAKEFILE] [PRE-EXISTING] Makefile: missing required target `help`
7. [FORMAT] [PRE-EXISTING] Makefile: test target missing `cargo fmt --check` before `cargo test`
8. [PROFILE] [PRE-EXISTING] Cargo.toml: [profile.release] missing `lto = true`
9. [PROFILE] [PRE-EXISTING] Cargo.toml: opt-level = "s" — must be "z"
10. [BINARY] [PRE-EXISTING] Makefile line {N}: output name uses `macos` — must use `darwin`
11. [BINARY] [PRE-EXISTING] Makefile line {N}: output name uses `x86_64` — must use `amd64`
12. [BINARY] [PRE-EXISTING] Makefile line {N}: `-musl` suffix in binary name — remove it
13. [STRIP] [PRE-EXISTING] Makefile line {N}: release binary copied without subsequent `strip` call
14. [CLIPPY] [NEW] {file} line {N}: `#[allow(clippy::foo)]` missing explanatory comment above
15. [PANIC] [NEW] {file} line {N}: `unwrap()` in non-test code — use `?` or explicit error handling
16. [DEPS] [PRE-EXISTING] Cargo.toml: openssl dependency — replace with rustls
17. [DEPS] [PRE-EXISTING] Cargo.toml: libloading — dlopen forbidden unless IDEA.md defines plugin contract
18. [FLAGS] [NEW] {file} line {N}: --color flag missing from clap definition
19. [FLAGS] [PRE-EXISTING] {file} line {N}: disable_version_flag(true) suppresses --version
20. [NO_COLOR] [PRE-EXISTING] {file} line {N}: color/emoji output not gated on NO_COLOR check
21. [LOGGING] [PRE-EXISTING] {file} line {N}: tracing subscriber missing .with_ansi(false) for file writer
22. [ASSETS] [PRE-EXISTING] {file} line {N}: fs::read_to_string loading asset at runtime — use include_bytes!
23. [TMPDIR] [NEW] {file} line {N}: hardcoded /tmp/ — use std::env::temp_dir()
24. [EXIT] [NEW] {file} line {N}: process::exit({N}) — code outside standard ranges (0–2, 64–78, 128–143)
25. [EXIT] [PRE-EXISTING] {file} line {N}: process::exit() used where process::ExitCode would allow destructors to run
```
