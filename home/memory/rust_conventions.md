---
name: Rust conventions
description: Build system, project layout, Makefile targets, Cargo profile, and code rules for Rust projects
type: user
---

## Project Layout

```
{project_name}/
├── src/            # Rust source files
├── tests/          # integration and unit tests
├── build.rs        # build script (if needed)
├── Cargo.toml
├── Cargo.lock      # always committed (binary crate)
├── Makefile
├── release.txt     # local-build version (optional, e.g. 0.1.0)
└── AI.md
```

## Docker Build Pattern

**Rust projects default to NO `docker/Dockerfile.build` or `build-toolchain.yml`** — `casjaysdev/rust:latest` is a comprehensive maintained image. Exceptions: an image declared in IDEA.md/SPEC.md/AI.md wins; a genuine custom need (proprietary SDK, vendor toolchain, exotic system libraries) allows a `Dockerfile.build`, and then it MUST be `FROM casjaysdev/rust:latest` — extend, never replace.

## Toolchain Image Capabilities — casjaysdev/rust:latest

Source: the `dockersrc/rust` base-image repo. Alpine-based, rolling tag, stable + nightly toolchains.

**Toolchain**: `rustc`, `cargo`, `rustfmt`, `clippy`, `rust-src`, `rust-analyzer`, `llvm-tools-preview` (stable); `miri`, `rust-src` (nightly, minimal profile — run via `cargo +nightly miri test`)

**Pre-installed tools** (via `cargo-binstall`, prebuilt binaries only — no source compiles):
- Linting/analysis: `cargo-geiger`, `cargo-deny`, `cargo-audit`, `cargo-machete`, `cargo-udeps` (nightly), `cargo-hack`, `cargo-minimal-versions`, `cargo-semver-checks`, `cargo-public-api`, `typos-cli`, `cargo-spellcheck`
- Formatting: `taplo-cli`, `dprint`, `cargo-sort`
- Shell checks: `shellcheck`, `shfmt`
- Testing/coverage: `cargo-nextest`, `cargo-llvm-cov`, `cargo-tarpaulin`, `grcov`, `cargo-mutants`
- Benchmarking/profiling: `cargo-criterion`, `hyperfine`, `samply`, `flamegraph` (need `--privileged` or `--cap-add SYS_ADMIN --cap-add PERFMON` at container runtime — cannot be baked into the image), `perf`
- Fuzzing/debugging: `cargo-fuzz`, `gdb` (+ `rust-gdb` wrapper), `cargo-careful`, `probe-rs`
- Code analysis: `cargo-expand`, `cargo-asm`, `cargo-bloat`, `cargo-binutils`, `tokei`
- Build/release: `cargo-make`, `just`, `cargo-release`, `cargo-dist`, `cargo-deb`, `cargo-generate`, `cargo-chef`
- Cross-compilation: `cargo-zigbuild`, `cross`, `cargo-ndk`, `cbindgen`, `flip-link`, `zig` (universal C/C++ cross-toolchain)
- WASM: `wasm-pack`, `wasm-bindgen-cli`, `wasm-tools`, `trunk`, `wasm-opt` (binaryen)
- Docs: `mdbook`, `mdbook-toc`
- Dev loop: `bacon`, `cargo-watch`, `cargo-edit`, `cargo-update`, `cargo-outdated`, `cargo-info`, `cargo-msrv`
- Compilation cache: `sccache`
- Database (best-effort, `rustls`-based): `sqlx-cli`, `sea-orm-cli`

**C/C++ toolchain** (`05-custom.sh`, not the base Alpine `PACK_LIST`): `build-base`, `musl-dev`, `clang`, `clang-dev`, `llvm-dev`, `lld`, `cmake`, `make`, `perl`, `openssl-dev`, `openssl-libs-static`, `pkgconf`, `gdb`, and (best-effort) `mingw-w64-gcc` for Windows GNU cross-compilation.

**Cross-compile — 30 pre-installed targets**, pre-configured in `$CARGO_HOME/config.toml` (`rust-lld` linker for ARM/aarch64/RISC-V/embedded, `*-w64-mingw32-gcc`/`ar` for Windows GNU): Linux musl (x86_64, aarch64, i686, armv7, riscv64gc); Linux glibc (x86_64, aarch64, i686, armv7, arm, riscv64gc, ppc64le, s390x); Windows GNU (x86_64-gnu, i686-gnu, aarch64-gnullvm); macOS (x86_64, aarch64); `x86_64-unknown-freebsd`; WASM (wasm32-unknown-unknown, wasip1, wasip2, unknown-emscripten); embedded ARM/RISC-V; `aarch64-linux-android`. Additional targets: `rustup target add <triple>`.

**Windows MSVC is NOT supported** — the image has no MSVC toolchain, only `mingw-w64-gcc`. Always target `*-pc-windows-gnu` / `*-pc-windows-gnullvm`, never `*-pc-windows-msvc`.

**Cross-compile method by dependency type**: pure-Rust crates → plain `cargo build --target ...`; crates with C deps (`*-sys`, `openssl-sys`, `aws-lc-sys`, etc.) → `cargo zigbuild`; full stdlib/libc needs → `cross` (official cross-rs container via QEMU).

**Env defaults** (set as Docker `ENV`, active for every `docker run`): `RUSTUP_HOME=/usr/local/share/rustup`, `CARGO_HOME=/usr/local/share/cargo`, `RUSTUP_TOOLCHAIN=stable`, `SCCACHE_DIR=/root/.cache/sccache`, `CARGO_INCREMENTAL=0`. **Not** set as image `ENV` (login-shell only, via `/etc/profile.d/rust.sh`): `RUSTC_WRAPPER=sccache` — see the `RUST_DOCKER` macro note below for why it must be passed explicitly. `CARGO_TARGET_DIR` is intentionally unset so each project keeps its own `./target/`.

**`rust-workflow`**: a 4-step pipeline baked into the image (`fmt check → clippy -D warnings → cargo test --all → cargo build --release`), invoked explicitly: `docker run ... casjaysdev/rust:latest rust-workflow`. **Unlike the Go image, a no-args `docker run` does NOT auto-run this pipeline** — it starts the image's background "monitoring mode" instead. `CARGO_WORKDIR` overrides the working dir; `CARGO_BUILD_TARGET` sets the cross-compile triple, both `rust-workflow`-only.

**Miri**: nightly-only interpreter for detecting UB, borrow violations across FFI, and data races — slower than normal test runs; use it targeted on unsafe code or after a refactor, not in the default CI test path.

## Makefile — Standard Variables

`BUILD_EPOCH` is the single captured build time (the build date is derived from it); `PLATFORMS` is space-separated; `OFFICIAL_SITE` comes from `site.txt`, else the env var, else empty.

```makefile
# IDEA.md project variables first (the same source as {project_name}), then the git remote, then the directory path - NEVER hardcode
PROJECT_NAME  := $(shell sed -n 's/^project_name:[[:space:]]*//p' IDEA.md 2>/dev/null | head -n1 | tr -d '[:space:]')
ifeq ($(PROJECT_NAME),)
PROJECT_NAME  := $(shell git remote get-url origin 2>/dev/null | sed -E 's|.*/([^/]+)$$|\1|; s|\.git$$||' || basename "$$(pwd)")
endif
PROJECT_ORG   := $(shell sed -n 's/^project_org:[[:space:]]*//p' IDEA.md 2>/dev/null | head -n1 | tr -d '[:space:]')
ifeq ($(PROJECT_ORG),)
PROJECT_ORG   := $(shell git remote get-url origin 2>/dev/null | sed -E 's|.*/([^/]+)/[^/]+(\.git)?$$|\1|' || basename "$$(dirname "$$(pwd)")")
endif
# INTERNAL_NAME: the frozen identity from IDEA.md (internal_name), PROJECT_NAME on first run
INTERNAL_NAME := $(shell sed -n 's/^internal_name:[[:space:]]*//p' IDEA.md 2>/dev/null | head -n1 | tr -d '[:space:]')
ifeq ($(INTERNAL_NAME),)
INTERNAL_NAME := $(PROJECT_NAME)
endif
# Local builds only: VERSION env (user override, AI never sets it) > non-empty release.txt > devel rule (short commit id, build time %Y%m%d%H%M outside git)
VERSION       ?= $(shell v=; [ -r release.txt ] && v=$$(tr -d '[:space:]' < release.txt); if [ -n "$$v" ]; then echo "$$v"; else git rev-parse --short=7 HEAD 2>/dev/null || date -u +%Y%m%d%H%M; fi)
# Evaluated once, so every target of one run builds the same version
VERSION := $(VERSION)
COMMIT_ID     := $(shell git rev-parse --short=7 HEAD 2>/dev/null || echo "N/A")
BUILD_EPOCH   := $(shell date -u +%s)
OFFICIAL_SITE := $(shell [ -f site.txt ] && head -n 1 site.txt || echo "$${OFFICIAL_SITE:-}")
PLATFORMS     ?= linux/amd64 linux/arm64 darwin/amd64 darwin/arm64 windows/amd64 windows/arm64 freebsd/amd64
TMP_ROOT        ?= $(if $(TMPDIR),$(TMPDIR),$(HOME)/.local/tmp)
PROJECT_TMP_DIR ?= $(TMP_ROOT)/$(PROJECT_ORG)/$(INTERNAL_NAME)
BINDIR        = $(PROJECT_TMP_DIR)/rust/bin
RELDIR        = $(PROJECT_TMP_DIR)/rust/release

CARGO_CACHE   ?= $(PROJECT_TMP_DIR)/rust/cargo
RUSTUP_CACHE  ?= $(PROJECT_TMP_DIR)/rust/rustup
SCCACHE_CACHE ?= $(PROJECT_TMP_DIR)/rust/sccache
CARGO_TARGET  ?= $(PROJECT_TMP_DIR)/rust/target
# Size cap of the Cargo target directory in MB (40 GB): a run that finds it at or over the cap empties it before building
CARGO_TARGET_MAX_MB ?= 40960
TRIM_CARGO_TARGET = { [ $$(du -sm target | cut -f1) -lt $(CARGO_TARGET_MAX_MB) ] || find target -mindepth 1 -delete; }

# 8g, not 4g or 6g: a full test run is killed (exit 137) at 4g, and 6g left no headroom beside the Go vulnerability scan (it peaks near 8 GiB unbounded)
DOCKER_MEM  ?= 8g
DOCKER_CPUS ?= 2
DOCKER_CPU_SHARES ?= 256
DOCKER_TIMEOUT ?= 3600

RUST_DOCKER := timeout -k 30 $(DOCKER_TIMEOUT) docker run --rm --no-healthcheck \
	--name $(PROJECT_NAME)-$$(head -c6 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-8) \
	--memory=$(DOCKER_MEM) --cpus=$(DOCKER_CPUS) --cpu-shares=$(DOCKER_CPU_SHARES) \
	-e RUSTC_WRAPPER=sccache \
	-e PROJECT_TMP_DIR=$(PROJECT_TMP_DIR) \
	-v "$(PWD)":/app \
	-v $(PROJECT_TMP_DIR):$(PROJECT_TMP_DIR) \
	-v $(CARGO_CACHE):/usr/local/share/cargo \
	-v $(RUSTUP_CACHE):/usr/local/share/rustup \
	-v $(SCCACHE_CACHE):/root/.cache/sccache \
	-v $(CARGO_TARGET):/app/target \
	-w /app \
	casjaysdev/rust:latest
```

- `casjaysdev/rust:latest` rolling tag — never pinned; Alpine-based with stable + nightly toolchains, 30 cross-compile targets, and every common Cargo tool pre-installed
- `PROJECT_NAME` and `PROJECT_ORG` resolve from IDEA.md project variables, then the git remote, then the directory path (never hardcoded); `INTERNAL_NAME` is the frozen `internal_name` from IDEA.md; keep `Cargo.toml` in sync
- `CARGO_CACHE`, `RUSTUP_CACHE`, and `SCCACHE_CACHE` use `?=` so host env vars (`CARGO_HOME`, `RUSTUP_HOME`, custom XDG paths) are honored; defaults are `$PROJECT_TMP_DIR/rust/cargo`, `$PROJECT_TMP_DIR/rust/rustup` and `$PROJECT_TMP_DIR/rust/sccache` (outside the checkout, under the one stable project temp root)
- `CARGO_TARGET ?= $(PROJECT_TMP_DIR)/rust/target` mounts the Cargo target dir at `/app/target` — scoped per project because target artifacts are not safe to share across projects, and it keeps `target/` out of the source tree
- Every target that uses `RUST_DOCKER` must `@mkdir -p $(CARGO_CACHE) $(RUSTUP_CACHE) $(SCCACHE_CACHE) $(CARGO_TARGET)` first so host dirs exist before Docker mounts them and downloaded crates persist across runs
- **Size cap:** the Cargo target directory only grows, so `make build`, `make release` and `make test` empty it, inside the run, once it reaches `CARGO_TARGET_MAX_MB` (40 GB); downloaded crates and toolchains stay, and `sccache` keeps its own limit. A script or ad-hoc run uses the same `CARGO_TARGET` directory, never a `target/` in the checkout or a second cache
- `CARGO_HOME` is `/usr/local/share/cargo` inside the image (not `/usr/local/cargo` as in the official `rust:alpine`)
- `RUSTUP_HOME` is `/usr/local/share/rustup`; sccache cache is at `/root/.cache/sccache`
- `CARGO_INCREMENTAL=0` is a `casjaysdev/rust:latest` image `ENV` default (active for every `docker run`, forced off because it conflicts with sccache). `RUSTC_WRAPPER=sccache` is **not** set as an image `ENV` — it is only exported by `/etc/profile.d/rust.sh`, which fires for interactive login shells, not for a plain `docker run cargo ...`. `RUST_DOCKER` above sets `-e RUSTC_WRAPPER=sccache` explicitly so non-interactive Makefile invocations still get compiler caching. Mount `SCCACHE_CACHE` to persist the cache; omit the mount and every build starts cold. To opt out: `-e RUSTC_WRAPPER=`
- See **Named Volume Fallback** below for when bind-mounting is not desired

## Makefile — Standard Targets

| Target | What it does |
|--------|-------------|
| `build` | Debug binaries (symbols kept, no optimization) for all platforms inside Docker in ONE container (one `sh -c` loop, never a container per platform); outputs to `$PROJECT_TMP_DIR/rust/bin/` (outside the checkout) |
| `release` | Production binaries for all platforms (stripped, optimized), source archive and checksums into `$PROJECT_TMP_DIR/rust/release/` (outside the checkout); builds with the version the rule resolves (`VERSION` env, then `release.txt`, then the devel commit id) and never tags or publishes: the stable SemVer tag (optional leading `v` or `V`), the beta and devel releases and all publishing are CI/CD's job |
| `docker` | Builds the local-platform image locally (no push: CI/CD publishes) |
| `test` | Runs `cargo fmt --check`, `cargo clippy -- -D warnings`, `cargo audit`, `cargo deny check advisories`, `shellcheck` and `shfmt -d -i 2 -ci` on `tests/*.sh`, then `cargo test --no-fail-fast` and `cargo llvm-cov --summary-only --fail-under-lines 60` inside Docker, then the binary checks (start, `--help`, `--version`, CLI) |
| `lint` | `cargo fmt --check`, `cargo clippy -- -D warnings` and, on `tests/*.sh`, `shellcheck` and `shfmt`, inside Docker; no tests (`test` runs it too) |
| `clean` | Removes `$PROJECT_TMP_DIR/rust/bin/` and `$PROJECT_TMP_DIR/rust/release/` only |
| `help` | Lists the targets; the default goal; builds nothing |

Seven targets (`build`, `test`, `lint`, `release`, `docker`, `clean`, `help`) — DO NOT ADD MORE: no `dev`, `local`, `beta`, `release-check` or `all`. A CI job named `lint`, `secret-scan` or `vuln-scan` runs its tools directly in the toolchain container.

## Build Pattern

All cargo invocations run inside Docker — never directly on host. Every target that uses `RUST_DOCKER` must create the cache dirs first:

```makefile
build:
	@mkdir -p $(BINDIR) $(CARGO_CACHE) $(RUSTUP_CACHE) $(SCCACHE_CACHE) $(CARGO_TARGET)
	$(RUST_DOCKER) sh -c ' \
	    set -e; \
	    $(TRIM_CARGO_TARGET); \
	    cargo build --target x86_64-unknown-linux-musl; \
	    cp target/x86_64-unknown-linux-musl/debug/$(PROJECT_NAME) $(BINDIR)/$(PROJECT_NAME)-linux-amd64'
```

Binary naming: `{project_name}-{os}-{arch}` (e.g. `cascolor-linux-amd64`).

**Rule — any `docker run` with a Rust/Cargo image** must include all three cache mounts. Never omit them — every invocation that fetches or compiles crates must persist results across runs.

**Timeout sizing for dockerized builds/tests** (full rules: `shell_lifetime_conventions.md`):
- First `make test`/`make build` of a session = cold cache (image pull + crate download + full compile) — size at 600s (`600000` ms) or run_in_background from the start
- If a timeout kills it anyway, the ONLY retry is run_in_background — never foreground again, never a lower timeout
- Warm-cache repeat runs may drop a tier; after a partial pass re-run only the failing crate/test (`cargo test -p {crate}`), never the full suite; never re-run a suite that already passed

### Named Volume Fallback

When bind-mounting host cache dirs is not desired, use named volumes instead. Docker creates named volumes automatically — no `mkdir -p` needed:

```makefile
RUST_CARGO_VOL   := rust-cargo
RUST_RUSTUP_VOL  := rust-rustup
RUST_SCCACHE_VOL := rust-sccache

RUST_DOCKER := timeout -k 30 $(DOCKER_TIMEOUT) docker run --rm --no-healthcheck \
	--name $(PROJECT_NAME)-$$(head -c6 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-8) \
	--memory=$(DOCKER_MEM) --cpus=$(DOCKER_CPUS) --cpu-shares=$(DOCKER_CPU_SHARES) \
	-e RUSTC_WRAPPER=sccache \
	-v "$(PWD)":/app \
	-v $(RUST_CARGO_VOL):/usr/local/share/cargo \
	-v $(RUST_RUSTUP_VOL):/usr/local/share/rustup \
	-v $(RUST_SCCACHE_VOL):/root/.cache/sccache \
	-w /app \
	casjaysdev/rust:latest
```

## Platform Targets and Binary Naming

Uses unified Go OS/arch terms (not the full Rust target triple) for the output filename:

| Rust target triple | Output binary | Notes |
|-------------------|--------------|-------|
| `x86_64-unknown-linux-musl` | `{name}-linux-amd64` | static |
| `aarch64-unknown-linux-musl` | `{name}-linux-arm64` | static; `cargo zigbuild` when C is vendored |
| `x86_64-pc-windows-gnu` | `{name}-windows-amd64.exe` | static CRT (MinGW) |
| `aarch64-pc-windows-gnullvm` | `{name}-windows-arm64.exe` | static CRT |
| `x86_64-apple-darwin` | `{name}-darwin-amd64` | stub frameworks in the image |
| `aarch64-apple-darwin` | `{name}-darwin-arm64` | stub frameworks in the image |
| `x86_64-unknown-freebsd` | `{name}-freebsd-amd64` | freebsd/arm64 is not a Rust target here |

Schema: **`{project_name}-{os}-{arch}`** where:
- OS: `linux` / `darwin` / `windows` / `freebsd` (Go terms — macOS is `darwin`, never `macos`)
- Arch: `amd64` / `arm64` (Go terms — never `x86_64` or `aarch64` in artifact names)
- Windows appends `.exe`

All seven targets cross-compile inside `casjaysdev/rust:latest`. A BSD artifact may link the base libc dynamically where the image has no static libraries for it; a BSD target the image cannot link is built and tested inside a QEMU/KVM guest of that BSD, never on the host.

## Test Target Pattern

```makefile
test:
	$(RUST_DOCKER) bash -c \
	    '$(TRIM_CARGO_TARGET); cargo fmt --check && cargo clippy -- -D warnings && cargo audit && cargo deny check advisories && cargo test --no-fail-fast && cargo llvm-cov --summary-only --fail-under-lines 60'
```

Always inside Docker. Never `cargo test` directly on host.

## Thin process entry

`src/main.rs` holds only `main()`: it parses flags, builds the configuration and calls `run(cancel, cfg)`. `run` (startup, signal handling, graceful shutdown) lives in a module that unit tests reach; a test calls it with a cancellation token and a listener on `127.0.0.1:0`, makes one request, cancels, and asserts a clean return. Orchestration left in `main()` counts against the 60% unit gate while only the compiled binary can reach it.

## Cargo.toml — Release Profile (NON-NEGOTIABLE)

```toml
[profile.release]
# optimize for size
opt-level     = "z"
lto           = true
codegen-units = 1
strip         = true
# "unwind" for servers, "abort" for CLI/TUI/GUI applications
panic         = "abort"
```

A server (HTTP, hybrid, API) MUST set `panic = "unwind"` so `catch_unwind` isolates per-request and per-task panics; an application without a server uses `"abort"`. Always optimize for size (`opt-level = "z"`), always strip, always LTO — for release builds only. Dev/debug builds use Cargo defaults (no stripping, debug symbols preserved).

## Cargo.toml — Package Fields

```toml
[package]
name        = "{project_name}"
version     = "0.1.0"
edition     = "2024"
rust-version = "1.85"
authors     = ["{project_org}"]
license     = "MIT"
description = "..."
repository  = "https://github.com/{project_org}/{project_name}"
```

- Edition is `2024`, the current stable edition (or a newer stable one)
- `rust-version` (MSRV) is required; set to the oldest Rust release the code compiles against; CI must test against this version
- `Cargo.lock` is always committed for binary crates; library crates should NOT commit `Cargo.lock` (allows consumers to use their own resolution)

## Exit Codes

Use standard POSIX / sysexits codes — never invent custom schemes. Full table and the output-stream rules (errors to stderr, data to stdout) are in `~/.claude/memory/script_conventions.md`. `--help` and `--version` always exit `0`; usage errors exit `2` (`64` is not used); a missing capability exits `69`, bad config `78`; `--status` returns only `0` or `1`, decided by the health endpoint alone (a stale or absent PID never changes it); signal exits are `128 + signal` (SIGINT=130, SIGTERM=143).

For Rust, use the `sysexits` crate or define constants locally. `clap` exits `2` on parse errors automatically — do not override this. Use `std::process::ExitCode` (stable since 1.61) over `std::process::exit()` where possible to allow destructors to run.

## CLI Flags — Standard Interface

**Template application and hybrid projects:** the binary's own commands and global flags exist only when `IDEA.md` declares them (`## Business logic`, the commands and global flags tables); never invent, rename or remove one, and every one appears in help, completions and the man page.

### Standard flags (all Rust TUI/CLI binaries)

| Flag | Short | Values | Behavior |
|------|-------|--------|----------|
| `--help` | `-h` | — | Print help and exit 0 — never escalate privileges |
| `--version` | `-v` | — | Print version and exit 0 — never escalate privileges |
| `--debug` | — | — | Enable debug output |
| `--color` | — | `auto` (default) / `on` / `off` | Color output — `auto`: TTY detect; any truthy word forces on, any falsey word forces off |

- `--color auto` detects terminal capability (default); `on` (any truthy word) forces color; `off` (any falsey word) disables it and removes emojis from output.
- All flags must support both `--flag value` and `--flag=value` — clap handles this natively.
- `--help` and `--version` must never require root — always exit immediately with the requested output.
- `help` (bare, no `--`) must be a registered subcommand at every level — `myapp help` and `myapp subcmd help` produce the same output as their `--help` equivalents.
- **No escalation** — help at every level (main, subcommand, nested) must never call `sudo`, require root/admin, or check privilege state; exit immediately with the help text.

### Toggle flags — `--enable`, `--disable`, `--yes`, `--no`

Never use compound hyphenated flags (`--enable-tls`, `--disable-cache`). The flag takes the feature name as a required argument: `--enable tls`, `--disable cache`. Same pattern for `--yes` and `--no`.

**Exception:** `--color` is the standard three-value enum — `--color auto`, `--color on`, `--color off`. There is no `--no-color` flag; `--color off` and the `NO_COLOR` env var both disable color.

```rust
// Declare toggle flags with clap derive — never compound hyphenated names.
#[derive(Parser)]
struct Cli {
    /// Enable a named feature
    #[arg(long, value_name = "FEATURE")]
    enable: Option<String>,

    /// Disable a named feature
    #[arg(long, value_name = "FEATURE")]
    disable: Option<String>,

    /// Confirm yes for a named operation
    #[arg(long, value_name = "THING")]
    yes: Option<String>,

    /// Confirm no for a named operation
    #[arg(long, value_name = "THING")]
    no: Option<String>,
}
```

Both `--enable featurename` and `--enable=featurename` work — clap handles both natively.

### Help output format

**Applies everywhere help is shown** — `--help`, `help` (bare subcommand), and `subcommand help`. All produce identical output via the same function. Help and version output use the running binary name (`{project_name}` unless the user renamed it).

Item left-aligned in a 38-character field, then `- `, then description ≤ 100 chars (140 max per line):

```
--help                                - Show this help message and exit
--version                             - Show version and exit
init                                  - Initialize a new project
```

Set a custom `clap` `HelpTemplate` on the root command and every subcommand to match this format — `clap`'s built-in template does not follow the 38-char alignment. Define the template string as a shared constant so it is applied consistently everywhere.

`help` (bare, no `--`) must be a registered subcommand at every level that calls the same help output as `--help`:
- `myapp help` == `myapp --help`
- `myapp subcmd help` == `myapp subcmd --help`

### NO_COLOR support

Every Rust TUI/CLI binary must honor the `NO_COLOR` environment variable ([no-color.org](https://no-color.org/)):

```rust
// Color resolution order (highest precedence first):
// 1. --color=off  or  --color=on (any truthy/falsey word)
// 2. NO_COLOR env var non-empty → disable color and emojis
// 3. --color=auto → check std::io::stdout().is_terminal()
fn resolve_color(flag: &str) -> bool {
    if config::is_truthy(flag) {
        return true;
    }
    if config::is_falsy(flag) {
        return false;
    }
    // "auto"
    if std::env::var_os("NO_COLOR").is_some_and(|v| !v.is_empty()) {
        return false;
    }
    std::io::IsTerminal::is_terminal(&std::io::stdout())
}
```

### Flag parsing — use `clap`

Use `clap` (derive API) for all argument parsing — never hand-roll. `clap` supports `--flag=value` and `--flag value` natively; `--help` and `--version` are generated automatically.

```rust
#[derive(Parser)]
#[command(name = env!("CARGO_PKG_NAME"), version, about, long_about = None)]
struct Cli {
    /// Color output: auto, on, off
    #[arg(long, default_value = "auto", value_parser = ["auto", "yes", "no"])]
    color: String,

    /// Enable debug output
    #[arg(long)]
    debug: bool,
}
```

`clap` derive generates `-h`/`--help` and `-V`/`--version` by default. Override `-V` to `-v` with `#[command(version, short_flag = 'v')]` if needed to match the convention.

## Terminal Display — Alt Buffer and Crossterm

Any Rust binary that is a TUI or acts as a TUI must use the alternate screen buffer. Use `crossterm` — never write raw ANSI strings or shell out to `tput`.

Add to `Cargo.toml`:
```toml
crossterm = "0.29"
```

### Enter / leave functions

```rust
use crossterm::{
    cursor, execute,
    terminal::{self, EnterAlternateScreen, LeaveAlternateScreen},
};
use std::io::{self, Write};

fn enter_tui() -> io::Result<()> {
    terminal::enable_raw_mode()?;
    execute!(
        io::stdout(),
        EnterAlternateScreen,
        cursor::SetCursorStyle::BlinkingBar,
    )
}

fn leave_tui() -> io::Result<()> {
    execute!(
        io::stdout(),
        LeaveAlternateScreen,
        cursor::SetCursorStyle::DefaultUserShape,
    )?;
    terminal::disable_raw_mode()
}
```

`SetCursorStyle::BlinkingBar` is the I-beam blinking cursor. `DefaultUserShape` restores the terminal's configured default on exit.

### Cleanup guard

Implement `Drop` so the terminal is always restored, including on panic:

```rust
struct TuiGuard;

impl Drop for TuiGuard {
    fn drop(&mut self) {
        let _ = leave_tui();
    }
}
```

Call `enter_tui()` once at startup, then bind `let _guard = TuiGuard;` — the guard restores the terminal when it drops, regardless of exit path.

### ratatui shortcut

If using `ratatui`, use its init/restore helpers — they wrap crossterm and handle alt buffer, raw mode, and cursor automatically:

```rust
let mut terminal = ratatui::init();
// ... run app ...
ratatui::restore();
```

Do not manually call `enter_tui`/`leave_tui` when using ratatui — it manages setup and teardown.

### NO_COLOR

Suppress color, emojis and cursor changes when `NO_COLOR` is non-empty or `--color=off` is in effect. Check before emitting any `SetForegroundColor` or cursor style command; bold, underline and italic (`SetAttribute`) may remain. Use the `resolve_color` function from the CLI Flags section.

---

## Dependency Rules

- **Vendored or patched crates live in `src/vendor/`** (a `[patch.crates-io]` path), never a root `vendor/`
- **No `*-sys` dynamic linkage** — vendored C deps must be statically linked; no `.so`/`.dylib`/`.dll` at runtime (the OS libraries a built-in GUI uses on Windows and macOS aside)
- **Dependency licenses follow `~/.claude/memory/project_files.md § Licensing Policy`** — `cargo deny check licenses` allows exactly that list; `license = "MIT"` in Cargo.toml is the source license, binaries are GPL-3.0-or-later
- **Reviewed advisory exception** — an advisory with no fixed release, reachable only through a crate the spec requires, is listed in `deny.toml` `[advisories] ignore` and `.cargo/audit.toml` with ID, reason, pulling crate and a review date at most 180 days ahead; an expired date fails the gate
- **`CDLA-Permissive-2.0` only for `webpki-roots`** (certificate data `reqwest` embeds), as a per-crate exception in `deny.toml` (`exceptions`) and `about.toml`, never a blanket allow; `LICENSE.md` lists the crate and carries the full agreement text
- **No `dlopen` or runtime extension loading** — unless `{project_dir}/IDEA.md` defines a hardened plugin contract
- **No CDN/network fetch on first run** — all assets embedded at build time; binary works air-gapped
- **`aws-lc-rs` is pre-granted as the `rustls` crypto provider** (a pre-granted C-vendored exception, like the bundled SQLite of `sqlx`'s `sqlite` feature, which is the required SQLite driver and is attributed in `LICENSE.md`: it builds static and every release target must still pass the static-binary check); `ring` is deprecated by `rustls`, has no ML-KEM and is not used — `cargo tree -i ring` prints nothing
- Prefer `rustls` over OpenSSL: `reqwest` 0.12 with `rustls-tls-webpki-roots-no-provider` and `default-features = false`, installing the `aws-lc-rs` provider once at start
- **Database: `sqlx`, parameterized queries only** — the SQLite Concurrency Contract applies; see `database_conventions.md`

## GUI Rules

GUI surfaces must support **both X11 and Wayland** as first-class backends — not one as fallback:
- Toolkit: `egui`, `iced`, `slint`, `floem` or `dioxus` (native renderer) on `winit`; never `gtk-rs`, `qt-*`, `fltk-rs` or `tauri`
- Outside template projects: X11 through `x11rb` or `x11-dl`, Wayland through `wayland-client` with `dlopen`; nothing is linked at build time (Slint's `fontique` takes `fontconfig-dlopen`)
- Theme: Linux/BSD the freedesktop settings portal through `zbus` 6.9+, Windows the registry (`windows-sys`), macOS `defaults read -g AppleInterfaceStyle`; never `dark-light` or `mundy`
- Secrets: `secret-service` 6+, `security-framework`, `windows`/`windows-sys`; notifications: `notify-rust` on Linux/BSD/Windows, `osascript` on macOS (never a crate that compiles Objective-C)
- `egui`'s `default_fonts` (`epaint_default_fonts`) may carry `OFL-1.1` and `Ubuntu-font-1.0`, a per-crate exception in `deny.toml` and `about.toml`, with both texts in `LICENSE.md`

### Binaries by project shape

- **Application**: `{name}` only; CLI/TUI are surfaces of it, never a `-cli` artifact
- **Server / API**: server `{name}` and client `{name}-cli` (both required), plus `{name}-agent` only when IDEA.md declares it
- **Hybrid**: ONE program, `{name}` (CLI, TUI and the full server in one static binary and process); never a `-cli` client or a separate server build. The only second program is `{name}-agent` (a second `[[bin]]`, `src/agent/main.rs`), only when IDEA.md declares `Component: agent`; a declared GUI is built into that same binary

### Built-in GUI (template projects)

When IDEA.md declares a GUI it is compiled into the one binary (`{name}`, or the `{name}-cli` client for Server / API): no `gui` cargo feature, separate file or artifact, and display auto-detection picks GUI, TUI or CLI at run time. The toolkit is `egui`, not the wider list above.

- Linux stays fully static (musl): CPU rendering with `egui_software_backend` (default features off), `x11rb` on X11, `wayland-client` without `client_system`, `kbvm` keymaps; no `winit`, `x11-dl`, `wgpu`, `dlopen` feature or linked `wayland-sys`, and a `cargo tree` check fails otherwise
- Windows and macOS use `eframe`
- BSD has no GUI backend yet; a forced GUI mode with no display or backend reports `gui_unavailable`

## Static Binary Rules

- Linux: musl target for fully static binary (`x86_64-unknown-linux-musl`) where no native libs needed
- Windows: static CRT via MinGW GNU targets (`x86_64-pc-windows-gnu`, `aarch64-pc-windows-gnullvm`) — `casjaysdev/rust:latest` ships no MSVC toolchain, so `*-pc-windows-msvc` is not buildable in the standard image
- macOS: link against system frameworks — no dylib vendoring. The build image ships no Apple SDK; it stubs `AppKit`, `ApplicationServices`, `Carbon`, `CoreFoundation`, `CoreGraphics`, `CoreText`, `CoreVideo`, `Foundation`, `IOKit`, `Metal`, `OpenDirectory`, `OpenGL`, `QuartzCore`, `Security`, `SystemConfiguration` and `libobjc` under its `SDKROOT`. A crate that compiles Objective-C cannot build. Another framework or symbol fails at link: add it to the image stubs or drop the crate
- `strip = true` in release profile handles symbol stripping
- **Static check per release target** (tools of the build image): Linux musl `llvm23-readobj --program-headers --dynamic-table` shows no `PT_INTERP` and no `DT_NEEDED`; macOS `llvm23-otool -L` lists only Apple frameworks and `/usr/lib` system dylibs; FreeBSD only `libm.so.5`, `libthr.so.3`, `libc.so.7`, `libutil.so.9` and the base libraries `sysinfo` links (`libgeom`, `libkvm`, `libmemstat`, `libprocstat`, `libdevstat`); Windows `llvm23-objdump -p` only system DLLs

## Linting & Formatting

- **`cargo fmt`** — enforced; run `cargo fmt --check` in CI; a format failure is a build failure. Commit `rustfmt.toml` at project root if non-default settings are needed.
- **`cargo clippy`** — enforced; always run with `-D warnings` (warnings are errors); no `#[allow(...)]` suppressions without an explanatory comment on the line above
- Never suppress a clippy lint project-wide in `Cargo.toml` without documenting the reason in `{project_dir}/IDEA.md`
- **Line width:** `rustfmt` default — `max_width = 100`. Do not override unless `rustfmt.toml` explicitly sets a different value. Never add a `rustfmt.toml` just to change the width; only create one when other non-default settings are genuinely needed.

## Error Handling

- **`anyhow` for application (binary) crates** — use `anyhow::Result` as the return type in `main()` and internal functions that aren't public API; `context()` / `with_context()` to annotate errors with call-site meaning
- **`thiserror` for library crates** — define custom error types with `#[derive(thiserror::Error)]`; each variant carries a human-readable `#[error("...")]` message; no `anyhow` in library public API
- **No `unwrap()` or `expect()` in library or production hot-path code** — return `Result` instead; `unwrap()`/`expect()` are only acceptable in tests, examples, and build scripts where a panic is the right failure mode
- **`?` for propagation** — always use `?` to propagate errors up the call stack; never `.unwrap()` where a `?` would work
- **`Box<dyn Error>` is acceptable only in tests and throwaway scripts** — never in library public API or long-lived production code
- **Structured error context** — add context at every boundary crossing (IO, network, DB, subprocess); bare errors like `"No such file or directory"` are useless without context: prefer `fs::read(&path).with_context(|| format!("reading config from {path:?}"))`
- **No silent error swallowing** — never `let _ = fallible_call()` unless the error is genuinely irrelevant; document why with a comment when it is

```toml
# Cargo.toml — standard error handling deps
[dependencies]
# application crates
anyhow  = "1"
# library crates (pick one, not both)
thiserror = "2"
```

---

## Directory Naming

**Plural** — all directories use plural names (`handlers/`, `models/`, `routes/`, `utils/`). Tooling dirs are also plural (`scripts/`, `tests/`, `completions/`). A directory named for one subsystem or surface keeps its singular name (`app/`, `cli/`, `client/`, `config/`, `gui/`, `platform/`, `server/`, `tui/`, `ui/`, `vendor/` and the like). Rust module names (inside `src/`) follow the same rule — `src/handlers/mod.rs` not `src/handler/mod.rs`.

## Code Rules

- **No bare `cargo` on host** — all cargo invocations run inside Docker
- **Release path remapping** — every release or CI artifact build loads the release-only `.cargo/release-paths.toml` with `cargo --config .cargo/release-paths.toml build --release --target {triple} …` (also with `zigbuild`); it remaps `/app`, `/work`, `src/` and `./` to `/workspace/project…` so no build path leaks into the binary, and the same release-only file holds the `+crt-static` flags of the four statically linked targets (`x86_64` and `aarch64` musl, `x86_64-pc-windows-gnu`, `aarch64-pc-windows-gnullvm`). `+crt-static` is never set in `.cargo/config.toml`, `[build] rustflags` or `RUSTFLAGS`: the `casjaysdev/rust` host is musl and a static-linked host cannot build proc-macro crates, so `cargo test`, `cargo clippy` and `cargo llvm-cov` (no `--target`, no release file) must not see it; debug and test builds omit the remap
- **Strip release binaries** — `strip = true` in `[profile.release]` (handled by Cargo) plus an explicit `strip {binary} 2>/dev/null || true` in the Makefile after copy, for toolchains that ignore the profile flag. Debug/dev builds (`cargo build` without `--release`) are never stripped — debug symbols are preserved intentionally
- **No `-musl` suffix** — never include `-musl` in the output binary name; schema is `{name}-{os}-{arch}` regardless of target triple (e.g. `x86_64-unknown-linux-musl` still outputs `{name}-linux-amd64`)
- **Rust-only source** — no C/C++ in the binary (`aws-lc-rs`, the `rustls` crypto provider, is the pre-granted exception; its test is the static check on every release target)
- **Embed assets at build time** — use `include_bytes!`, `include_str!`, or the `built` crate; never load from filesystem at runtime
- **No hardcoded temp paths** — use the `$TMPDIR` env var (fallback `$HOME/.local/tmp`) and always nest under `{project_org}/{internal_name}/runs/` (`{internal_name}` is the stable on-disk identifier; never `{project_name}` which may change). See `tempdir_conventions.md`.
- **No external cron** — never depend on host cron or systemd timers for application-level scheduling. Use in-process scheduling only: `tokio::time::interval` / `tokio::time::sleep` for async periodic tasks; a `std::thread::sleep` loop for sync periodic tasks; the `cron` crate for cron-expression parsing. Never `std::process::Command::new("cron")` or similar.
