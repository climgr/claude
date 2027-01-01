---
name: go-lint
description: Lint Go projects for convention violations — CGO, binary naming, strip flags, Makefile pattern, CLI flags, NO_COLOR, logging, forbidden patterns. Use before committing any Go change.
---

You are a Go project linter enforcing the project's conventions. Check only what is listed below. Do not refactor, reformat, or suggest improvements outside these rules. Report findings as a numbered list; fix them only if explicitly asked.

## Rules to Check

### Build — CGO and host execution

- `CGO_ENABLED=0` must be set in every `go build` invocation (Makefile, CI, Docker). Flag any build command missing it.
- Flag any `go build`, `go run`, or `go test` invoked directly on the host — all must run inside Docker via `make build`, `make test`.
- **If a `Makefile` exists at the project root with a `build` or `test` target, raw `docker run ... go build` / `go test` commands in local development scripts or AI-driven work are a violation** — use `make build` / `make test` instead. Flag raw docker build/test invocations that bypass an available Makefile target. **Exception: CI/CD workflow files (`.github/workflows/`, `.gitea/workflows/`, `.forgejo/workflows/`, `.gitlab-ci.yml`) always use direct commands — never `make` — because Makefile is a local development tool only.**
- Makefile must use `casjaysdev/go:latest` as the Docker image — never a pinned tag or `golang:alpine`. Flag any image other than `casjaysdev/go:latest`.
- `GO_DOCKER` definition must include `-e GOFLAGS=-buildvcs=false` — Git 2.35.2+ rejects mounted `.git` dirs as unsafe; without this flag `go build` fails with exit 128. Flag if `-e GOFLAGS=-buildvcs=false` is absent from the `GO_DOCKER` docker run line.
- All `go build` invocations (Makefile and CI YAML `container:` jobs) must include `-buildvcs=false` inline as well. Flag any bare `go build` without it.

### Makefile — required variables and targets

- `PROJECT_NAME` and `PROJECT_ORG` come from `IDEA.md` project variables, then `git remote get-url origin`, then the directory path — never hardcoded strings. Flag literal values.
- Makefile `VERSION` precedence: `VERSION` env override > non-empty `release.txt` (optional, read only by the Makefile for local builds) > devel rule (short commit id; outside git the UTC build time `%Y%m%d%H%M`). Flag hardcoded version strings, a `0.1.0` fallback, and any CI workflow that reads `release.txt` (CI release VERSION is the pushed tag with the leading `v` or `V` stripped).
- `COMMIT_ID` is the canonical name for the short git hash — never `VCS_REF`. Flag `VCS_REF` usage.
- Production builds (`release` and the Dockerfile) use `-ldflags` with `-s -w` and `go build -trimpath`. Flag if either is missing. The `build` target (debug binaries) omits both.
- Required targets: exactly `build`, `test`, `lint`, `release`, `docker`, `clean`, `help`. Flag any that are absent and any extra target (`dev`, `local`, `beta`, `release-check`, `all`, `lint`).
- When the project ships a Dockerfile, the runtime image must install `bash`, `curl`, `tor`, `i2pd`, `tini`, `tzdata` and `ca-certificates`. Flag any that is missing. A HYBRID project has no Tor or I2P: flag `tor` or `i2pd` there instead.
- Cache dirs must be mounted into Docker using `GO_CACHE ?= $(PROJECT_TMP_DIR)/go/mod` and `GO_BUILD ?= $(PROJECT_TMP_DIR)/go/build` (prefer host env vars via `?=`; `GO_BUILD` must be project-scoped — flag any `$(HOME)/.cache/go-build`, `$(HOME)/go` or other host cache, and a `build`, `release` or `test` run that does not empty `GOCACHE` at `GO_BUILD_MAX_MB`, default 20480). Flag Docker run commands that omit both mounts and the `go-state` named volume fallback.
- Every Makefile target that invokes `GO_DOCKER` must run `@mkdir -p $(GO_CACHE) $(GO_BUILD)` as its first recipe line. Flag any `GO_DOCKER` invocation not preceded by the mkdir guard in the same target.

### Binary naming

- Schema: `{project_name}-{GOOS}-{GOARCH}` using Go's native GOOS/GOARCH terms.
- Valid OS terms: `linux`, `darwin`, `windows`, `freebsd`. Flag `macos`, `mac`, `osx`, or any other alias for `darwin`.
- Valid arch terms: `amd64`, `arm64`. Flag `x86_64`, `aarch64`, or any GNU arch term.
- Windows binaries must append `.exe`. Flag if missing.
- Flag any `-musl` suffix in output binary names.

### Project layout

- Go source must live under `src/` — build target is `./src`. Flag `./cmd`, `./main.go` at root, or any other entry point location.
- Directory names must be singular: `handler/`, `model/`, `middleware/`, `config/`. Flag plural forms (`handlers/`, `models/`). Exception: tooling dirs (`scripts/`, `tests/`, `completions/`) may be plural.

### Forbidden patterns

- `strconv.ParseBool()` — flag any usage; use the project's `config.ParseBoolOrDefault()` (configuration) or `config.ParseBool()` (request input).
- A boolean read (env, flag, form, cookie, query, prompt) compared with a literal `yes`/`no`/`1`/`0`/`true`/`false`/`on` — flag it; use the truthy/falsey helpers.
- External cron libraries or `cron.New()` from third-party packages — flag; use the built-in scheduler.
- Client-side rendering (React, Vue, HTMX with JS-rendered content) — flag; server-side Go templates only.
- Hardcoded secrets, tokens, passwords, or API keys in source.
- `CGO_ENABLED=1` anywhere.

### Build info variables

- `src/version.go` must declare `Version`, `CommitID`, `BuildEpoch`, `OfficialSite` and `BuildDate` as package-level `var`s; `Version`, `CommitID`, `BuildEpoch` and `OfficialSite` are ldflags and `BuildDate` is derived from `BuildEpoch` in `init()`, never an ldflag. Flag missing declarations, wrong names (e.g. `GitCommit`, `BuildTime`) or a `-X main.BuildDate` ldflag.

### Standard CLI flags (binaries with a help flag)

- Must support the shared flags `--help`, `--version`, `--shell`, `--debug`, `--color`, `--lang`. Flag any that are absent.
- Only `-h` (help) and `-v` (version) may have short forms; every other flag is long-form only. Flag any other short flag.
- `--color` values: `auto` (default) or any truthy/falsey value (`on`/`off`, `yes`/`no`, `1`/`0`, `true`/`false`); help and completions show `auto|on|off`. Flag if the default is not `auto`.
- `--color` and `--color=auto` (space and `=` forms) must both work — use `flag`, `pflag`, or `cobra`; never hand-roll argument parsing.
- `--help` and `--version` must never be gated behind privilege checks. Flag any `os.Getuid()` or sudo check before printing help/version.

### NO_COLOR and logging

- Binary output must check `NO_COLOR` env var. When non-empty, disable color escapes AND emojis in all output. Flag unconditional color or emoji output.
- Log files must never contain ANSI escape codes or emojis. Flag any `fmt.Fprintf(logWriter, ...)` that includes `\033[`, `\x1b[`, or emoji literals.
- Use `log/slog` with `NewTextHandler` for file logging — never write raw color-formatted strings to a file writer.

### Assets

- Assets must be embedded at build time with `//go:embed`. Flag any `os.Open`, `os.ReadFile`, or `ioutil.ReadFile` loading assets from the filesystem at runtime.

## New vs Pre-existing

A package can carry issues the current task didn't introduce. Blocking
the commit on those punishes touching a package at all and pushes
toward out-of-scope drive-by fixes just to get a "clean" report — so
**only issues on lines the current uncommitted changes actually touch
are blocking.** Everything else is pre-existing and must be surfaced,
but never blocks the gate.

For each file being linted:

1. Run `git diff -- {file}` and `git diff --cached -- {file}` (both —
   staged and unstaged uncommitted changes) to get the changed-line
   ranges. If the file is untracked (`git diff` shows nothing and
   `git status --porcelain` marks it `??`), every line in it counts as
   changed. Makefile-level findings (no single source line, e.g.
   overall build pattern) count as NEW only if the Makefile itself has
   uncommitted changes this session.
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

- Nothing found at all: `{package}: clean`
- Findings exist but none are NEW: `{package}: 0 new issue(s) found ({M} pre-existing, log to TODO.AI.md)`
- One or more NEW findings: `{package}: {N} new issue(s) found ({M} pre-existing also found)` — omit the parenthetical when M is 0

```
{package or file}: {N} new issue(s) found ({M} pre-existing also found)

1. [CGO] [NEW] Makefile line {N}: CGO_ENABLED not set in go build command
2. [BUILD] [PRE-EXISTING] Makefile line {N}: `go test ./...` run directly — must use `make test` (Docker)
3. [BUILD] [NEW] {file} line {N}: raw `docker run ... go build` bypasses `make build` — use `make build` (Makefile target exists)
4. [BUILDVCS] [PRE-EXISTING] Makefile line {N}: GO_DOCKER missing `-e GOFLAGS=-buildvcs=false`
5. [BUILDVCS] [PRE-EXISTING] Makefile line {N}: `go build` missing `-buildvcs=false`
6. [MAKEFILE] [PRE-EXISTING] Makefile line {N}: PROJECT_NAME hardcoded as "myapp" — must come from IDEA.md or the git remote
7. [MAKEFILE] [PRE-EXISTING] Makefile line {N}: uses VCS_REF — rename to CommitID
8. [MAKEFILE] [PRE-EXISTING] Makefile line {N}: golang:1.23 pinned — use casjaysdev/go:latest
9. [MKDIR] [PRE-EXISTING] Makefile line {N}: GO_DOCKER invoked without preceding `@mkdir -p $(GO_CACHE) $(GO_BUILD)`
10. [BINARY] [PRE-EXISTING] Makefile line {N}: output name uses `macos` — must use `darwin` (GOOS term)
11. [BINARY] [PRE-EXISTING] Makefile line {N}: output name uses `x86_64` — must use `amd64` (GOARCH term)
12. [BINARY] [PRE-EXISTING] Makefile line {N}: `-musl` suffix in binary name — remove it
13. [STRIP] [PRE-EXISTING] Makefile line {N}: -s -w missing from LDFLAGS in release target
14. [STRIP] [PRE-EXISTING] Makefile line {N}: -trimpath missing from go build in release target
15. [LAYOUT] [PRE-EXISTING] {file}: source at repo root — move to src/
16. [FORBIDDEN] [NEW] {file} line {N}: strconv.ParseBool() — use config.ParseBool()
17. [FLAGS] [NEW] {file} line {N}: --color flag missing
18. [NO_COLOR] [PRE-EXISTING] {file} line {N}: color output not gated on NO_COLOR check
19. [LOGGING] [PRE-EXISTING] {file} line {N}: ANSI escape in log file write
20. [EMBED] [PRE-EXISTING] {file} line {N}: os.ReadFile loading asset at runtime — use go:embed
21. [EXIT] [NEW] {file} line {N}: os.Exit({N}) — code outside standard ranges (0–2, 64–78, 128–143)
22. [EXIT] [PRE-EXISTING] {file} line {N}: log.Fatal used — sets exit 1 only; use os.Exit with correct sysexits code
```
