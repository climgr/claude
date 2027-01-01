---
name: Go conventions
description: Build system, project layout, Makefile targets, and code rules for Go projects
type: user
---

## Project Layout

```
{project_name}/
├── src/            # all Go source files (package main lives here)
├── docker/
│   ├── Dockerfile
│   └── rootfs/
├── scripts/
├── tests/
├── go.mod
├── go.sum
├── Makefile
├── release.txt     # local-build version (optional, e.g. 0.1.0)
└── AI.md
```

Source always under `src/` — never at repo root. `package main` entry point is `./src`.

## Makefile — Standard Variables

```makefile
# IDEA.md project variables first (the same source as {project_name}), then the git remote, then the directory path - NEVER hardcode
PROJECT_NAME := $(shell sed -n 's/^project_name:[[:space:]]*//p' IDEA.md 2>/dev/null | head -n1 | tr -d '[:space:]')
ifeq ($(PROJECT_NAME),)
PROJECT_NAME := $(shell git remote get-url origin 2>/dev/null | sed -E 's|.*/([^/]+)$$|\1|; s|\.git$$||' || basename "$$(pwd)")
endif
PROJECT_ORG := $(shell sed -n 's/^project_org:[[:space:]]*//p' IDEA.md 2>/dev/null | head -n1 | tr -d '[:space:]')
ifeq ($(PROJECT_ORG),)
PROJECT_ORG := $(shell git remote get-url origin 2>/dev/null | sed -E 's|.*/([^/]+)/[^/]+(\.git)?$$|\1|' || basename "$$(dirname "$$(pwd)")")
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
BUILD_EPOCH   := $(shell date -u +%s)
BUILD_DATE    := $(shell date -u -d @$(BUILD_EPOCH) +"%Y-%m-%dT%H:%M:%SZ")
COMMIT_ID     := $(shell git rev-parse --short=7 HEAD 2>/dev/null || echo "N/A")
OFFICIAL_SITE := $(shell [ -f site.txt ] && head -n 1 site.txt || echo "$${OFFICIAL_SITE:-}")
PLATFORMS     ?= linux/amd64 linux/arm64 darwin/amd64 darwin/arm64 windows/amd64 windows/arm64 freebsd/amd64 freebsd/arm64

LDFLAGS := -s -w \
	-X 'main.Version=$(VERSION)' \
	-X 'main.CommitID=$(COMMIT_ID)' \
	-X 'main.BuildEpoch=$(BUILD_EPOCH)' \
	-X 'main.OfficialSite=$(OFFICIAL_SITE)'

# lowercased: an OCI repository component must be lowercase
REGISTRY  ?= ghcr.io/$(shell printf '%s' '$(PROJECT_ORG)/$(INTERNAL_NAME)' | tr '[:upper:]' '[:lower:]')
# Debug builds keep symbols and DWARF, with no optimization or inlining
DEBUG_LDFLAGS := \
	-X 'main.Version=$(VERSION)' \
	-X 'main.CommitID=$(COMMIT_ID)' \
	-X 'main.BuildEpoch=$(BUILD_EPOCH)' \
	-X 'main.OfficialSite=$(OFFICIAL_SITE)'
DEBUG_GCFLAGS := all=-N -l

# Everything generated lives outside the checkout under one stable project temp root
TMP_ROOT        ?= $(if $(TMPDIR),$(TMPDIR),$(HOME)/.local/tmp)
PROJECT_TMP_DIR ?= $(TMP_ROOT)/$(PROJECT_ORG)/$(INTERNAL_NAME)
BINDIR    = $(PROJECT_TMP_DIR)/go/bin
RELDIR    = $(PROJECT_TMP_DIR)/go/release
GO_CACHE  ?= $(PROJECT_TMP_DIR)/go/mod
GO_BUILD  ?= $(PROJECT_TMP_DIR)/go/build
# Size cap of the compile cache in MB (20 GB): a run that finds it at or over the cap empties it before building
GO_BUILD_MAX_MB ?= 20480
TRIM_GO_BUILD = { [ $$(du -sm $$GOCACHE | cut -f1) -lt $(GO_BUILD_MAX_MB) ] || go clean -cache; }

# 8g, not 4g or 6g: a full test run is killed (exit 137) at 4g, and 6g left no headroom beside the Go vulnerability scan (it peaks near 8 GiB unbounded)
DOCKER_MEM  ?= 8g
DOCKER_CPUS ?= 2
DOCKER_CPU_SHARES ?= 256
DOCKER_TIMEOUT ?= 3600

GO_DOCKER := timeout -k 30 $(DOCKER_TIMEOUT) docker run --rm --no-healthcheck \
	--name $(PROJECT_NAME)-$$(head -c6 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-8) \
	--memory=$(DOCKER_MEM) --cpus=$(DOCKER_CPUS) --cpu-shares=$(DOCKER_CPU_SHARES) \
	-v $(PWD):/app \
	-v $(PROJECT_TMP_DIR):$(PROJECT_TMP_DIR) \
	-v $(GO_CACHE):/usr/local/share/go/pkg/mod \
	-v $(GO_BUILD):/usr/local/share/go/cache \
	-w /app \
	-e PROJECT_TMP_DIR=$(PROJECT_TMP_DIR) \
	-e GOMODCACHE=/usr/local/share/go/pkg/mod \
	-e GOCACHE=/usr/local/share/go/cache \
	-e CGO_ENABLED=0 \
	-e GOFLAGS=-buildvcs=false \
	casjaysdev/go:latest
```

## Makefile — Standard Targets

| Target | What it does |
|--------|-------------|
| `build` | Debug binaries (symbols kept, no optimization) for all 8 platforms into `$PROJECT_TMP_DIR/go/bin/` (outside the checkout); tidy, download and every platform run in ONE container (one `sh -c` loop, never a container per platform) |
| `release` | Production binaries for all 8 platforms (stripped, optimized), source archive and checksums into `$PROJECT_TMP_DIR/go/release/` (outside the checkout); builds with the version the rule resolves (`VERSION` env, then `release.txt`, then the devel commit id) and never tags or publishes: the stable SemVer tag (optional leading `v` or `V`), the beta and devel releases and all publishing are CI/CD's job |
| `docker` | Builds the local platform only via `docker buildx build --load` (no push, no multi-arch: multi-arch publishing is CI/CD's job) |
| `test` | Runs lints, `go vet ./...`, `govulncheck ./...` (with `GOMEMLIMIT=4GiB`, a soft heap limit), `shellcheck` and `shfmt -d -i 2 -ci` on `tests/*.sh`, the CSS lint test, then `TMPDIR="$COVDIR" go test -v -cover ./... -args -test.gocoverdir="$COVDIR/data"` inside Docker; the total comes from `go tool covdata textfmt` then `go tool cover -func` (never `-coverprofile`), gate at 60% |
| `lint` | `go vet`, `staticcheck` and, on `tests/*.sh`, `shellcheck` and `shfmt`, inside Docker; no tests (`test` runs it too) |
| `clean` | Removes `$PROJECT_TMP_DIR/go/bin/` and `$PROJECT_TMP_DIR/go/release/` only |
| `help` | Lists the targets; the default goal; builds nothing |

Seven targets (`build`, `test`, `lint`, `release`, `docker`, `clean`, `help`) — DO NOT ADD MORE: no `dev`, `local`, `beta`, `release-check` or `all`. A CI job named `lint`, `secret-scan` or `vuln-scan` runs its tools directly in the toolchain container.

## Build Targets and Binary Naming

8 platforms — uses Go's native GOOS/GOARCH terms directly:

| GOOS | GOARCH | Output binary |
|------|--------|--------------|
| `linux` | `amd64` | `{name}-linux-amd64` |
| `linux` | `arm64` | `{name}-linux-arm64` |
| `darwin` | `amd64` | `{name}-darwin-amd64` |
| `darwin` | `arm64` | `{name}-darwin-arm64` |
| `windows` | `amd64` | `{name}-windows-amd64.exe` |
| `windows` | `arm64` | `{name}-windows-arm64.exe` |
| `freebsd` | `amd64` | `{name}-freebsd-amd64` |
| `freebsd` | `arm64` | `{name}-freebsd-arm64` |

Schema: **`{project_name}-{GOOS}-{GOARCH}`** — windows appends `.exe`. macOS is always `darwin`, never `macos`. The local-platform binary (no suffix) is also built: `{project_name}` (or `{project_name}.exe` on Windows host).

## Toolchain Image Capabilities — `casjaysdev/go:latest`

Source: the `dockersrc/go` base-image repo. Image defaults (Docker `ENV`, already set — never re-declare in templates except as a safety net): `CGO_ENABLED=0`, `GOFLAGS=-buildvcs=false`, `GOTOOLCHAIN=auto`, `GOTELEMETRY=off`, `GOPROXY=https://proxy.golang.org,direct`.

Pre-installed tools:

- Latest stable Go toolchain (`go`, `gofmt`)
- `golangci-lint`, `staticcheck`, `gofumpt`, `goimports` — linting and formatting
- `govulncheck` — vulnerability scanner
- `go-licenses` — dependency license reporter
- `cyclonedx-gomod` — CycloneDX SBOM generator
- `goreleaser` — release automation
- `gotestsum` — structured test runner
- `gopls` — official Go language server
- `dlv` (Delve) — source-level debugger
- `ko` — build container images from Go source without a Dockerfile
- `air` — live-reload dev server
- `buf`, `protoc` — protobuf toolchain; `protoc-gen-go`, `protoc-gen-go-grpc`
- `goose` — present in the image; not used by template projects, which carry no migrations
- `wire` — compile-time dependency injection
- `mockgen` (uber/mock) — interface mock generator
- `stringer` — `String()` method generator for iota types
- `benchstat` — statistically sound benchmark comparison
- `gops` — live Go process diagnostics

**Default entrypoint behavior** (only relevant to a bare `docker run casjaysdev/go:latest` with no command — templates never rely on this, they always invoke explicit `go`/tool commands via `GO_DOCKER`): with no arguments the container runs `go mod tidy → gofmt -w . → go vet ./... → govulncheck ./... → go test ./... → go build ./...` against `/app`. `GO_MODE=prod` (or `production`) strips release binaries (`-trimpath -ldflags=-s -w`) in that default workflow; templates apply the same stripping explicitly via `LDFLAGS` (see "Build Info Variables" below) so `GO_MODE` is not needed for Makefile-driven builds.

## Docker Build Pattern

**Go projects default to NO `docker/Dockerfile.build` or `build-toolchain.yml`** — `casjaysdev/go:latest` is a comprehensive maintained image. Exceptions: an image declared in IDEA.md/SPEC.md/AI.md wins; a genuine custom need (proprietary SDK, vendor toolchain, exotic system libraries) allows a `Dockerfile.build`, and then it MUST be `FROM casjaysdev/go:latest` — extend, never replace.

```makefile
TMP_ROOT        ?= $(if $(TMPDIR),$(TMPDIR),$(HOME)/.local/tmp)
PROJECT_TMP_DIR ?= $(TMP_ROOT)/$(PROJECT_ORG)/$(INTERNAL_NAME)
GO_CACHE  ?= $(PROJECT_TMP_DIR)/go/mod
GO_BUILD  ?= $(PROJECT_TMP_DIR)/go/build

GO_DOCKER := timeout -k 30 $(DOCKER_TIMEOUT) docker run --rm --no-healthcheck \
	--name $(PROJECT_NAME)-$$(head -c6 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-8) \
	--memory=$(DOCKER_MEM) --cpus=$(DOCKER_CPUS) --cpu-shares=$(DOCKER_CPU_SHARES) \
	-v $(PWD):/app \
	-v $(PROJECT_TMP_DIR):$(PROJECT_TMP_DIR) \
	-v $(GO_CACHE):/usr/local/share/go/pkg/mod \
	-v $(GO_BUILD):/usr/local/share/go/cache \
	-w /app \
	-e PROJECT_TMP_DIR=$(PROJECT_TMP_DIR) \
	-e GOMODCACHE=/usr/local/share/go/pkg/mod \
	-e GOCACHE=/usr/local/share/go/cache \
	-e CGO_ENABLED=0 \
	-e GOFLAGS=-buildvcs=false \
	casjaysdev/go:latest
```

- `DOCKER_CPU_SHARES ?= 256` and `DOCKER_TIMEOUT ?= 3600` (seconds) are declared beside `DOCKER_MEM`/`DOCKER_CPUS`; `--no-healthcheck` keeps the image's service HEALTHCHECK from polling a one-shot build container
- Always `casjaysdev/go:latest` (rolling tag — never pinned)
- `CGO_ENABLED=0` and `GOFLAGS=-buildvcs=false` are `casjaysdev/go:latest` image defaults (Docker `ENV`); set explicitly in `GO_DOCKER` for clarity and as a safety net if the image ever changes. `GOTELEMETRY=off`, `GOTOOLCHAIN=auto`, and `GOPROXY=https://proxy.golang.org,direct` are also image defaults — do not set them in templates.
- **Never pin the Go toolchain in a build step** — no workflow, Makefile, Dockerfile or script sets `GOTOOLCHAIN` to a version, for the build or for one tool: the image default `auto` and `go.mod` decide which Go runs. A tool that fails on the current Go is fixed by updating the tool (the image), and the failure is recorded in `TODO.AI.md` until then
- `-e GOFLAGS=-buildvcs=false` — **required reason**: when `-v $PWD:/app` mounts `.git` into the container, Git 2.35.2+ rejects it as an "unsafe directory" because the host file owner (UID 1000) differs from the container user (root, UID 0). `go build` calls git internally to stamp VCS info and fails with "exit status 128". `GOFLAGS=-buildvcs=false` suppresses VCS stamping globally for all `go build` and `go test` calls inside the container. This is safe because version info is already embedded via `-X main.Version=...` LDFLAGS.
- `GO_CACHE` and `GO_BUILD` use `?=` so a host-set `GO_CACHE`/`GO_BUILD` (custom XDG or toolchain path) overrides the defaults; defaults are `$PROJECT_TMP_DIR/go/mod` and `$PROJECT_TMP_DIR/go/build` (outside the checkout, under the one stable project temp root) — the compile cache is project-scoped because it is not safe for concurrent writes across projects (see `execution_hierarchy.md`)
- Every target that uses `GO_DOCKER` must `@mkdir -p $(GO_CACHE) $(GO_BUILD)` first so host dirs exist before Docker mounts them
- **Size cap:** the compile cache only grows, so `make build`, `make release` and `make test` empty it (`go clean -cache`, inside the run) once it reaches `GO_BUILD_MAX_MB` (20 GB). A script or ad-hoc run uses the same `GO_BUILD` directory, never `~/.cache/go-build`, `/root/.cache/go-build` or any other host cache, which nothing trims
- Project source is mounted at `/app`; build output goes to `$PROJECT_TMP_DIR/go/bin` and `$PROJECT_TMP_DIR/go/release`, which `GO_DOCKER` mounts at the same path (the mount is the project temp root, never the checkout)
- See **Module Cache** section for the named-volume fallback (`go-state`) when bind-mounting is not desired

**Timeout sizing for dockerized builds/tests** (full rules: `shell_lifetime_conventions.md`):
- First `make test`/`make build` of a session = cold cache (image pull + module download + full compile) — size at 600s (`600000` ms) or run_in_background from the start
- If a timeout kills it anyway, the ONLY retry is run_in_background — never foreground again, never a lower timeout
- Warm-cache repeat runs may drop a tier; after a partial pass re-run only the failing package (`go test ./pkg/...`), never the full suite; never re-run a suite that already passed

## Target Patterns

Every target that uses `GO_DOCKER` must create the cache dirs as its first step:

```makefile
build:
	@mkdir -p $(BINDIR) $(GO_CACHE) $(GO_BUILD)
	$(GO_DOCKER) sh -c '$(TRIM_GO_BUILD); go build -buildvcs=false -gcflags "$(DEBUG_GCFLAGS)" -ldflags "$(DEBUG_LDFLAGS)" -o $(BINDIR)/$(PROJECT_NAME) ./src'

release:
	@mkdir -p $(RELDIR) $(GO_CACHE) $(GO_BUILD)
	$(GO_DOCKER) sh -c '$(TRIM_GO_BUILD); go build -buildvcs=false -trimpath -ldflags "$(LDFLAGS)" -o $(RELDIR)/$(PROJECT_NAME) ./src'

test:
	@mkdir -p $(GO_CACHE) $(GO_BUILD)
	$(GO_DOCKER) sh -c '$(TRIM_GO_BUILD); go vet ./... && staticcheck ./... && GOMEMLIMIT=4GiB govulncheck ./...'
	$(GO_DOCKER) go test -v -cover ./...
```

The full `test` target also runs `shellcheck` and `shfmt -d -i 2 -ci` on `tests/*.sh`, fails under 60% total coverage (coverage files under `$PROJECT_TMP_DIR/runs/`, see `tempdir_conventions.md`), then runs the binary checks (`./tests/run_tests.sh`).


**Rule — any direct `docker run` with a Go toolchain image** (not via `GO_DOCKER` macro) must include the source and cache mounts:

```makefile
some-target:
	@mkdir -p $(GO_CACHE) $(GO_BUILD)
	@timeout -k 30 $(DOCKER_TIMEOUT) docker run --rm --no-healthcheck \
		--name $(PROJECT_NAME)-$$(head -c6 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-8) \
		--memory=$(DOCKER_MEM) --cpus=$(DOCKER_CPUS) --cpu-shares=$(DOCKER_CPU_SHARES) \
		-v $(PWD):/app \
		-v $(GO_CACHE):/usr/local/share/go/pkg/mod \
		-v $(GO_BUILD):/usr/local/share/go/cache \
		-w /app \
		casjaysdev/go:latest \
		go ...
```

Never omit the cache mounts — every invocation that downloads or compiles modules must persist results across runs.

## Build Info Variables

Declare in `src/version.go` (the process entry `src/main.go` holds only `main()`, see "Thin process entry") as package-level vars set by ldflags:

```go
var (
    Version      = "devel"
    CommitID     = "N/A"
    BuildEpoch   = "0"
    OfficialSite = ""
    BuildDate    = "N/A"
)
```

`BuildEpoch` and `OfficialSite` are ldflags; `BuildDate` is NOT an ldflag — derive it from `BuildEpoch` in `init()`.

Never use `VCS_REF` as an alias — `CommitID` is the canonical name.

## Registry

Always `ghcr.io/{project_org}/{internal_name}`, lowercased — a release is tagged `:{VERSION}`, `:latest`, `:YYMM` and `:{commit_id}`; a push to `main` gets `:{commit_id}` only, a `*-beta` tag adds `:beta`, and `:devel` comes from the separate `build-devel` job in `docker.yml` (built from `Dockerfile.dev`).

Docker target uses `docker buildx build --load` for the local platform only — no `--push`, no multi-arch; pushing and multi-arch publishing are CI/CD's responsibility, not the Makefile's. `PLATFORMS` (space-separated, all 8 OS/arch pairs: linux, darwin, windows, freebsd x amd64, arm64) drives the binary `build` target, not `docker`.

## Minimum Go Version

Set `go` directive in `go.mod` to the minimum required version. New projects start with the current stable release. Never set it lower than needed just to broaden compatibility — use the version that matches the features the code actually uses.

```
go 1.22
```

Update when a feature from a newer version is adopted.

## Forbidden Libraries

| Never use | Use instead |
|-----------|-------------|
| `github.com/mattn/go-sqlite3` (CGO) | `modernc.org/sqlite` |
| `github.com/tursodatabase/go-libsql` (CGO) | `github.com/tursodatabase/libsql-client-go` |
| `github.com/lib/pq` | `github.com/jackc/pgx/v5` |
| `github.com/ooni/go-libtor` (CGO) | `github.com/cretz/bine` + external Tor |
| `github.com/dgrijalva/jwt-go` | `github.com/golang-jwt/jwt/v5` |
| `github.com/gorilla/mux` (archived) | `github.com/go-chi/chi/v5` |
| `github.com/go-redis/redis` | `github.com/redis/go-redis/v9` |
| any CGO library | a pure Go alternative |

## Dependency Version Policy

Never hardcode specific version numbers in spec or template files — they go stale immediately. Use `{version}` as a placeholder everywhere a module version appears in documentation, spec files, or examples. Actual versions are resolved at project creation time with `go get module@latest` and managed by `go mod tidy`.

## Linting & Vetting

- **`go vet`** runs as part of the `test` target (before `go test`); CI fails on any vet warning
- **`golangci-lint`** is required for all projects; config lives at `{project_dir}/.golangci.yml`; CI runs it in `ci.yml`; minimum enabled linters: `errcheck`, `govet`, `staticcheck`, `unused`, `gosimple`
- Never suppress a lint warning with a `//nolint` directive without an explanatory comment on the line above stating why

## Formatting & Line Width

- **`gofmt`** (or `goimports`) is the canonical formatter — always run before committing; no manual style debates
- **`gofmt` does not enforce a line length** — the Go community has no official limit; do not wrap lines artificially
- For `golangci-lint`, set `lll.line-length: 120` in `.golangci.yml` as a soft guide — CI warns but does not fail on lines between 120–180; lines over 180 are always a violation
- Long lines that are the result of `gofmt` formatting (e.g. function signatures, struct literals) are acceptable; only hand-written prose-style comments should be kept under 120

## Error Handling

- Wrap errors with context using `fmt.Errorf("operation: %w", err)` — always wrap, never discard
- Sentinel errors are defined as `var ErrFoo = errors.New("foo")` at package level; use `errors.Is` / `errors.As` to check, never string comparison
- Custom error types implement the `error` interface; use when the caller needs to inspect error fields
- Never use `log.Fatal` as a substitute for a proper exit code — `log.Fatal` calls `os.Exit(1)` with no cleanup

## Code Rules

- **CGO_ENABLED=0** — always; pure Go, no C, no exceptions
- **Strip release binaries** — always pass `-s -w` (and `-trimpath`) for the `release` and `docker` targets; `-s` strips the symbol table, `-w` strips DWARF debug info. The `build` target (debug binaries) omits `-s -w` to preserve debug symbols
- **No `-musl` suffix** — never include `-musl` in the output binary name; the binary naming schema is `{name}-{GOOS}-{GOARCH}` regardless of libc used to build
- **No `go build` on host** — always via `make build`, `make test` (Docker internally)
- **No external cron** — never depend on host cron or systemd timers for application-level scheduling. Use in-process scheduling only: `time.Ticker` or `time.Sleep` loop for simple periodic tasks; `go-co-op/gocron/v2` for multiple jobs or cron-expression scheduling.
- **No `strconv.ParseBool()`** — use `config.ParseBoolOrDefault()` for configuration input and `config.ParseBool()` for request input; no literal boolean comparisons (`boolean_conventions.md`)
- **No client-side rendering** — server-side Go templates only
- **Single static binary** — `go:embed` for assets; zero runtime file deps
- **Go embed** — assets bundled at build time; binary works air-gapped

## Thin process entry

`src/main.go` holds only `main()`: it parses flags, builds the configuration (copying `Version`, `CommitID`, `BuildEpoch`, `OfficialSite` from `src/version.go`) and calls `run(ctx, cfg) error`. `run` (startup, signal handling, graceful shutdown) lives in a package under `src/` that unit tests reach and that never imports `main`; a test calls it with a cancelable context and a listener on `127.0.0.1:0`, makes one request, cancels, and asserts a clean return. Orchestration left in `main()` counts against the 60% unit gate while only the compiled binary can reach it.

## Binaries by project shape

- **Application**: `{project_name}` only; CLI/TUI are surfaces of it, never a `-cli` artifact
- **Server / API**: server `{project_name}` and client `{project_name}-cli` (both required), plus `{project_name}-agent` only when IDEA.md declares it
- **Hybrid**: ONE program, `{project_name}` (CLI, TUI and the full server in one static binary and process); never a `-cli` client, a `src/client/` or a separate server build. The only second program is `{project_name}-agent` (`src/agent/`), only when IDEA.md declares `Component: agent`; a declared GUI is built into that same binary
- An agent is its own `{project_name}-agent` executable, never a mode of another binary

## Built-in GUI (template projects)

When IDEA.md declares a GUI it is compiled into the one binary (`{project_name}`, or the `{project_name}-cli` client for Server / API): no separate GUI file, build tag or artifact, and display auto-detection picks GUI, TUI or CLI at run time. The toolkit is `gogpu/ui`.

- Linux stays fully static with `CGO_ENABLED=0`: X11 through `jezek/xgb`, Wayland through `go-wayland`, CPU rendering; the Linux files never import `gogpu/gogpu` or `goffi`, and a check fails when `go list -deps` for Linux names `goffi`
- Windows and macOS use the `gogpu/gogpu` window layer (`//go:build windows || darwin`)
- BSD has no GUI backend yet; a forced GUI mode with no display or backend reports `gui_unavailable`

## Exit Codes

Use standard POSIX / sysexits codes via `os.Exit(N)` — never invent custom schemes. Full table and the output-stream rules (errors to stderr, data to stdout) are in `~/.claude/memory/script_conventions.md`. `--help` and `--version` always exit `0`; usage errors exit `2` (`64` is not used); a missing capability exits `69`, bad config `78`; signal exits are `128 + signal` (SIGINT=130, SIGTERM=143). `--status` returns only `0` or `1`, and the code follows the health endpoint alone (a stale or absent PID never changes it).

For Go, import `golang.org/x/sys/unix` or define sysexits constants locally — the stdlib does not export them. Never use `log.Fatal` as a substitute for a proper exit code.

## CLI Flags — Standard Interface

**Template application and hybrid projects:** the binary's own commands and global flags exist only when `IDEA.md` declares them (`## Business logic`, the commands and global flags tables); never invent, rename or remove one, and every one appears in help, completions and the man page.

### Standard flags (all Go TUI/CLI binaries)

| Flag | Short | Values | Behavior |
|------|-------|--------|----------|
| `--help` | `-h` | — | Print help and exit 0 — never escalate privileges |
| `--version` | `-v` | — | Print version and exit 0 — never escalate privileges |
| `--debug` | — | — | Enable debug output |
| `--color` | — | `auto` (default) / `on` / `off` | Color output — `auto`: TTY detect; any truthy word forces on, any falsey word forces off |

- `--color auto` detects terminal capability (default); `on` (any truthy word) forces color; `off` (any falsey word) disables it and removes emojis from output.
- All flags must support both `--flag value` and `--flag=value` — cobra/pflag handles this natively.
- `--help` and `--version` must never require root — always exit immediately with the requested output.
- `help` (bare, no `--`) must be a recognized command at every level — `myapp help` and `myapp subcmd help` produce the same output as their `--help` equivalents.
- **No escalation** — help at every level (main, subcommand, nested) must never call `sudo`, require root/admin, or check privilege state; exit immediately with the help text.

### Toggle flags — `--enable`, `--disable`, `--yes`, `--no`

Never use compound hyphenated flags (`--enable-tls`, `--disable-cache`). Instead the flag takes the feature name as a required argument: `--enable tls`, `--disable cache`. Use the same pattern for `--yes` and `--no`. This keeps the flag set small and routes all toggle intent through one handler.

**Exception:** `--color` is the standard three-value enum — `--color auto`, `--color on`, `--color off`. There is no `--no-color` flag; `--color off` and the `NO_COLOR` env var both disable color.

```go
// Declare flags that take the thing-to-toggle as an argument.
// Never: --enable-tls, --disable-cache, --yes-overwrite
// Always: --enable tls, --disable cache, --yes overwrite
rootCmd.Flags().StringVar(&enableFeature,  "enable",  "", "Enable a named feature")
rootCmd.Flags().StringVar(&disableFeature, "disable", "", "Disable a named feature")
rootCmd.Flags().StringVar(&yesTarget,      "yes",     "", "Confirm yes for a named operation")
rootCmd.Flags().StringVar(&noTarget,       "no",      "", "Confirm no for a named operation")
```

Both `--enable featurename` and `--enable=featurename` work — cobra/pflag handles both natively.

### Help output format

**Applies everywhere help is shown** — `--help`, `help` (bare subcommand), and `subcommand help`. All produce identical output via the same function. Help and version output use the running binary name (`{project_name}` unless the user renamed it).

Item left-aligned in a 38-character field, then `- `, then description ≤ 100 chars (140 max per line):

```
--help                                - Show this help message and exit
--version                             - Show version and exit
init                                  - Initialize a new project
```

Implement a shared `printHelp(usage string, sections []HelpSection)` helper (or equivalent) that all commands and subcommands call — never duplicate the formatting logic. With `cobra` or `flag`, override the usage function to emit this format; never rely on default auto-generated help.

`help` (bare, no `--`) must be registered as a command/alias at every level and call the same help function as `--help`:
- `myapp help` == `myapp --help`
- `myapp subcmd help` == `myapp subcmd --help`

### NO_COLOR support

Every Go TUI/CLI binary must honor the `NO_COLOR` environment variable ([no-color.org](https://no-color.org/)):

```go
// Color resolution order (highest precedence first):
// 1. --color=off  or  --color=on (any truthy/falsey word)
// 2. NO_COLOR env var non-empty → disable color and emojis
// 3. --color=auto → check os.Stdout isatty
func resolveColor(flag string) bool {
    switch {
    case config.IsTruthy(flag):
        return true
    case config.IsFalsy(flag):
        return false
    // "auto"
    default:
        if os.Getenv("NO_COLOR") != "" {
            return false
        }
        return isatty(os.Stdout.Fd())
    }
}
```

### Flag parsing — use `flag` stdlib or `pflag`

Use the standard `flag` package or `pflag` (cobra/viper) — never hand-roll argument parsing. `pflag` supports `--flag=value` and `--flag value` natively.

Recommended for multi-command CLIs: `cobra` + `viper`. Recommended for single-command binaries: stdlib `flag`.

```go
// cobra example — color flag on root command
rootCmd.PersistentFlags().String("color", "auto", "Color output: auto, on, off")
```

## Terminal Display — Alt Buffer and ANSI Escapes

Any Go binary that is a TUI or acts as a TUI must use the alternate screen buffer. Use raw ANSI escape sequences written to `os.Stdout` — never shell out to `tput`.

### Constants

```go
const (
    // enter alternate screen buffer
    AltBufEnter   = "\033[?1049h"
    // leave alternate screen buffer
    AltBufLeave   = "\033[?1049l"
    // blinking I-beam (preferred)
    CursorBlink   = "\033[5 q"
    // restore terminal default cursor
    CursorRestore = "\033[0 q"
    CursorHide    = "\033[?25l"
    CursorShow    = "\033[?25h"
    ClearScreen   = "\033[2J\033[H"
)
```

### Enter / leave pattern

```go
func enterTUI() {
    fmt.Fprint(os.Stdout, AltBufEnter+CursorBlink)
}

func leaveTUI() {
    fmt.Fprint(os.Stdout, AltBufLeave+CursorRestore)
}
```

Always call `leaveTUI()` via `defer` **and** from a signal handler so the terminal is restored on Ctrl-C:

```go
enterTUI()
defer leaveTUI()

sigs := make(chan os.Signal, 1)
signal.Notify(sigs, os.Interrupt, syscall.SIGTERM)
go func() {
    <-sigs
    leaveTUI()
    os.Exit(130)
}()
```

### bubbletea shortcut

Bubble Tea is imported as `charm.land/bubbletea/v2` (with `charm.land/bubbles/v2` and `charm.land/lipgloss/v2`). Set `AltScreen` on the view and it manages the alt buffer and cursor:

```go
func (m model) View() tea.View {
    v := tea.NewView(m.render())
    v.AltScreen = true
    return v
}
```

Do not manually call `enterTUI`/`leaveTUI` when using bubbletea — it handles setup and teardown internally.

### NO_COLOR

Suppress color, emojis and cursor sequences when `NO_COLOR` is non-empty or `--color=off` is in effect. Use the `resolveColor` function from the CLI Flags section — do not emit any color or cursor sequence when color is disabled. Bold, underline and italic may remain.

---

## Directory Naming

**Singular** — Go package names and their directories are singular (`handler/`, `model/`, `middleware/`, `route/`). The directory name equals the package name; plural breaks that contract. Tooling dirs are always plural (`scripts/`, `tests/`, `completions/`).

## Module Cache

`casjaysdev/go:latest` consolidates GOPATH, GOCACHE, and GOMODCACHE under `/usr/local/share/go`.

**Prefer host env vars over the named volume** — if `GOMODCACHE` or `GOCACHE` are set in the host environment, bind-mount those host paths instead of using the `go-state` named volume. This lets the user's existing cache be reused and respects custom XDG or toolchain layouts:

```makefile
TMP_ROOT        ?= $(if $(TMPDIR),$(TMPDIR),$(HOME)/.local/tmp)
PROJECT_TMP_DIR ?= $(TMP_ROOT)/$(PROJECT_ORG)/$(INTERNAL_NAME)
GO_CACHE  ?= $(PROJECT_TMP_DIR)/go/mod
GO_BUILD  ?= $(PROJECT_TMP_DIR)/go/build

GO_DOCKER := timeout -k 30 $(DOCKER_TIMEOUT) docker run --rm --no-healthcheck \
	--name $(PROJECT_NAME)-$$(head -c6 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-8) \
	--memory=$(DOCKER_MEM) --cpus=$(DOCKER_CPUS) --cpu-shares=$(DOCKER_CPU_SHARES) \
	-v $(PWD):/app \
	-v $(PROJECT_TMP_DIR):$(PROJECT_TMP_DIR) \
	-v $(GO_CACHE):/usr/local/share/go/pkg/mod \
	-v $(GO_BUILD):/usr/local/share/go/cache \
	-w /app \
	-e PROJECT_TMP_DIR=$(PROJECT_TMP_DIR) \
	-e GOMODCACHE=/usr/local/share/go/pkg/mod \
	-e GOCACHE=/usr/local/share/go/cache \
	-e CGO_ENABLED=0 \
	-e GOFLAGS=-buildvcs=false \
	casjaysdev/go:latest
```

Use `?=` so a host-set `GO_CACHE` or `GO_BUILD` env var (pointing at custom `GOMODCACHE`/`GOCACHE` paths) overrides the defaults. Run `@mkdir -p $(GO_CACHE) $(GO_BUILD)` at the top of every target that uses `GO_DOCKER` so the host dirs exist before Docker mounts them.

**Fallback — named volume** — when no host cache dirs are defined and bind-mounting is not desired, use the `go-state` named volume. Docker creates named volumes automatically — no `mkdir -p` needed:

```makefile
GO_VOL := go-state

GO_DOCKER := timeout -k 30 $(DOCKER_TIMEOUT) docker run --rm --no-healthcheck \
	--name $(PROJECT_NAME)-$$(head -c6 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-8) \
	--memory=$(DOCKER_MEM) --cpus=$(DOCKER_CPUS) --cpu-shares=$(DOCKER_CPU_SHARES) \
	-v $(PWD):/app \
	-v $(GO_VOL):/usr/local/share/go \
	-w /app \
	-e CGO_ENABLED=0 \
	-e GOFLAGS=-buildvcs=false \
	casjaysdev/go:latest
```

```
go-state (named volume)  →  /usr/local/share/go  in container
                              ├── pkg/mod/         (GOMODCACHE)
                              ├── cache/           (GOCACHE)
                              └── bin/             (installed tools)
```

The named volume is shared across all Go projects on the same machine — this is intentional. The module cache is content-addressed and safe to share. If isolation per project is needed, use `go-state-$(PROJECT_NAME)` as the volume name instead.

## Version Source

`release.txt` is the optional local-build version file — single line, semver (e.g. `0.1.0`). Only the Makefile reads it, for local builds, when present and non-empty; empty or missing means the devel rule (short commit id; outside git the UTC build time `%Y%m%d%H%M`), and an explicit `VERSION` env var (user only, AI never sets it) overrides it. CI never reads it. Never hardcode the version in the Makefile.
