# {PROJECT_NAME} Specification

**Name**: {project_name}

**About this file:** `BASE.md` is the generic fallback template. When applied to a project, this file is copied into the project as `AI.md`. Throughout this document, all references to `AI.md` refer to that resulting file in a real project. Replace this with a language-specific template from the claudemgr template repos (shapes: `SERVER.md`, `API.md`, `HYBRID.md`, `APPLICATION.md`, e.g. `~/Projects/github/claudemgr/go/SERVER.md`) once the project's language and shape are known.

**Note:** `{PROJECT_NAME}` and `{project_name}` in this file are reference tokens, not setup-time text replacements. Their values are resolved from `IDEA.md ## Project variables` while `AI.md` remains read-only.

---

# PROJECT DESCRIPTION

**See `IDEA.md` for project-specific details.**

---

# SOURCE OF TRUTH AND IDEA.md PRECEDENCE

**See `IDEA.md` for features, data models, and business rules.**

IDEA.md is the project PLAN. AI.md (this file) is the SOURCE OF TRUTH.

| File | Role | Update When |
|------|------|-------------|
| **AI.md** | SOURCE OF TRUTH — implementation rules | Optional→required policy changes only |
| **IDEA.md** | PROJECT PLAN — must follow AI.md | Features change, project variables change |

**Rule:** If IDEA.md conflicts with AI.md, AI.md wins. Fix IDEA.md.

## IDEA.md Required Layout

**Every IDEA.md MUST have exactly these three top-level sections, in this order:**

```markdown
## Project description

(Full project description — what the project is, who uses it, what problem it solves.)

## Project variables

(All project variables in `key: value` form. Required keys at minimum: `project_name`,
`project_org`, `internal_name`, `internal_org`. Add more as the project needs — `app_name` (the display name people see, e.g. `Jokes API`; `project_name` when absent),
`official_site`, `maintainer_name`, `maintainer_email`, `module_path`, `language`,
`coverage_minimum` (raises the 60% test coverage floor, never lowers it), etc.)

Example:

    project_name:  mytool
    project_org:   acme
    # STABLE — set at first-time setup; change only on an explicit rename or fork reset
    internal_name: mytool
    # STABLE — set at first-time setup; change only on an explicit rename or fork reset
    internal_org:  acme
    # primary implementation language
    language:      go
    # OPTIONAL — only when the user supplies the real URL; omit the key otherwise
    official_site: https://mytool.example.com

## Business logic

(Full business spec — the WHAT, not the HOW. Features, data models, user flows,
permission rules, business invariants, platform targets, input modes, accessibility,
security assumptions, and any exceptions.)
```

**Rules for `## Project variables`:**
- One variable per line: `key: value`
- Keys are **lower_snake_case** only
- Never guess values: use commands and existing files
- If a placeholder referenced by AI.md has no entry in `## Project variables`, setup MUST stop and ask instead of inventing a value
- `internal_name` and `internal_org` stay stable across ordinary project renames — warn the user loudly when setting them for the first time. They reset only on an explicit user-directed org/repo rename (update IDEA.md, grep every consumer, migrate on-disk paths and units) or at a fork's first setup (reset to the fork's own `{project_name}`/`{project_org}`)

**Rules for `## Business logic`:**
- It MUST define the actual product scope for THIS project — not generic boilerplate
- It MUST state which surfaces exist: GUI, TUI, CLI, server, library, or a subset
- It MUST define user flows, stored data, trust boundaries, abuse cases, and platform constraints
- Language-specific exceptions and deviations from AI.md rules MUST be documented here
- `### Terminology` is REQUIRED when the project has words of its own, or gives a common word a narrower meaning; otherwise omitted. Table: `Term`, `Meaning` (one sentence), `Not` (words never used for it). One concept, one term, used exactly in code, commands, config keys, English UI text and docs. It never changes or renames what AI.md names

---

# PART 0: CRITICAL RULES - READ FIRST

## THIS IS A STRICT SPECIFICATION — NOT GUIDELINES

- Every item in this specification MUST be followed exactly unless explicitly marked optional
- This is not a suggestion document
- There are no silent exceptions
- If the spec says X, do X — not "improved X"
- If a requirement is clear but seems suboptimal, follow it and flag it; if it stays ambiguous or contradictory after reading its owning section and IDEA.md/SPEC.md, stop the affected work and ask; never silently rewrite intent

## ⚠️ CRITICAL: File Paths and Project Root

- All paths are relative to the project root unless explicitly noted
- Do not scatter top-level files unnecessarily
- Runtime-generated files are not committed
- AI must not move the project root or invent sibling repositories
- **Never edit files outside the project root to work around a problem inside it** — no host system files (`/etc/*`, shell rc files, systemd units), no sibling/other repositories, no global tool configs. A failing build, missing dependency, or broken tool inside the project is fixed in the project's own code/config/Docker image, never by reaching outside it. The only exception is an external path the user explicitly names for that specific task

## ⚠️ CRITICAL: AI.md is the Source of Truth

- `AI.md` is read-only during routine work
- `IDEA.md` is where project-specific values and product rules live
- Loader files (`CLAUDE.md`, `.claude/CLAUDE.md`) stay short and point back to `AI.md`
- `AGENTS.md` at the project root is a real-file copy of `CLAUDE.md`'s exact content, kept in sync whenever `CLAUDE.md` changes — never a symlink (not portable across all platforms/filesystems)
- If a loader file and `AI.md` disagree, `AI.md` wins
- `.claude/memory/` holds durable, project-specific knowledge discovered during
  development — decisions, gotchas, conventions unique to this codebase — distinct
  from `AI.md` (spec) and the loader files above. Committed to the repo, not
  gitignored. One markdown file per topic, YAML frontmatter (`name`, `description`,
  `type: project`), indexed by `.claude/memory/MEMORY.md`, read on demand. Same
  credential-masking rule as everywhere else. `~/.claude/**` (global) stays
  read-only, deployed only via `climgr/claude`'s `install.sh`; `.claude/memory/`
  here is read/write in this repo directly

## ⚠️ CRITICAL: Language is Determined by IDEA.md

This is a generic template. The implementation language, toolchain, and build system are defined by `IDEA.md ## Project variables` (`language:` key). Before writing any code:

1. Read `IDEA.md` to determine the language
2. Check whether a language-specific template (`SERVER.md`, `API.md`, `HYBRID.md`, or `APPLICATION.md`) exists in `~/Projects/github/claudemgr/{language}/` and recommend upgrading AI.md to the one matching the project's shape
3. Apply the global `~/.claude/CLAUDE.md` language constraints for the detected language
4. If `language:` is missing from IDEA.md, ask — never assume

## ⚠️ CRITICAL: Single Coherent Product

The deliverable is **one self-contained artifact** (binary, package, library, or service — defined by IDEA.md). The artifact must function correctly on first run with zero external setup beyond documented prerequisites.

## ⚠️ CRITICAL: Docker for All Builds

The language toolchain MUST NOT run on the host machine. All builds, tests, lint, and format checks execute inside a project-provided Docker container using the standard maintained image for the language (`casjaysdev/go:latest`, `casjaysdev/rust:latest`, `node:alpine`, `python:alpine`, etc.). Host role: edit files, run version control, orchestrate Docker.

## ⚠️ CRITICAL: Keep Documentation in Sync

Update these when their subject changes:
- `IDEA.md` when features or variables change
- `README.md` when install, usage, or packaging changes
- `LICENSE.md` when dependencies or attribution changes
- CI/CD docs or scripts when release mechanics change

## Licensing & Features

| Rule | Description |
|------|-------------|
| **Source MIT, binaries GPL** | Source code is MIT; every built binary is GPL-3.0-or-later (`distribution_license` in IDEA.md when different) |
| **3rd party attribution** | All third-party licenses are listed in `LICENSE.md` |
| **Dependency licenses** | MIT, BSD, Apache-2.0, ISC, MPL-2.0, Zlib, LGPL, GPL-2.0-or-later, GPL-3.0 allowed with attribution; AGPL only when IDEA.md names it; GPL-2.0-only, source-available and unknown denied. Separate manuals, datasets and assets may keep their own licenses when every condition is met |
| **Free & open source** | No paid tiers, enterprise gating, or artificial feature segmentation |
| **No activation gates** | No license keys, phone-home unlocks, or paywalled code paths |

**NEVER implement:**
- upgrade/paywall prompts for core functionality
- telemetry-based licensing enforcement
- artificial limits used for monetization

---

# PART 1: PROJECT FILES & GOVERNANCE

## Project Files

| File | Purpose | Update When |
|------|---------|-------------|
| **AI.md** | Implementation spec (HOW) — SOURCE OF TRUTH | Optional→required rule changes only |
| **IDEA.md** | Project plan (WHAT) | Features or variables change |
| **TODO.AI.md** | Task tracking (AI-owned) | Tasks added/completed |
| **TODO.md** | Task tracking (human-owned) | AI may mark done; never delete/empty |
| **PLAN.AI.md** | Implementation plan (AI-owned) | Planning new work |
| **PLAN.md** | Implementation plan (human-owned) | AI may mark done; never rewrite wholesale |
| **README.md** | User-facing install/usage docs | Usage changes |
| **LICENSE.md** | Project + dependency licenses | Dependency set changes |
| **release.txt** | Optional local-build version (Makefile only; CI never reads it) | Local version override changes |
| **site.txt** | Optional official site/homepage URL, only when the user supplies it | Official site changes |

## Mandatory Compliance Schedule

| When | Action | Purpose |
|------|--------|---------|
| Before each task | Read only the spec parts relevant to what you are about to implement; a part already in context and unchanged is not read again | Prevent token waste |
| Every 3–5 changes | Stop and verify against spec | Catch drift early |
| Before task completion | Check, once, the task's own changes against the parts they touched | Ensure correctness |
| When uncertain | Read that specific section — never guess | Accuracy without waste |

## Self-Validation Loop

**AI MUST verify its own work with real tools before reporting a task as done.**

| Change type | How to verify |
|-------------|---------------|
| Logic / library | Run the test suite inside the container; compare output against expected |
| CLI binary | Run in container; exercise flags including `--help`/`--version`; check stdout, stderr, exit code |
| Build | Build the artifact inside Docker; confirm exit 0 and artifact is produced |
| Bug fix | Reproduce the bug first, then verify the fix makes it disappear |
| Configuration | Start with the new config; verify defaults; verify validation rejects bad input |
| CI/CD | Run the workflow (push to `main` or manual dispatch; no branch is pushed for it); verify each job's exit status |
| Documentation | Render locally; verify links and code samples work |

**Iteration rules:**
- A failed check is data, not failure — adjust and re-run until green
- Never report "done" while any verification is still red
- If a check reveals the change is wrong in a way that can't be patched, revert and re-plan

## Loader Files

| Tool | Primary Loader | Alternate Loader |
|------|----------------|------------------|
| Claude Code | `CLAUDE.md` | `.claude/CLAUDE.md` |
| Other agents (Codex, Copilot, etc.) | `AGENTS.md` | - |

**Loader rule:** loader files stay short. Long-form content belongs in `IDEA.md` (product) and `AI.md` (implementation policy). `AGENTS.md` is always generated/reconciled as an exact real-file copy of root `CLAUDE.md` — never a symlink (not portable across all platforms/filesystems).

## Reuse Before Creating

**Before writing new code for anything — a function, a variable/constant, or a UI component/style — check whether an equivalent already exists in the project and reuse or extend it. Only create something new when nothing existing covers the need.** This is a general project-wide rule, not restricted to any one feature.

- **Functions:** search for an existing one with the same or similar behavior before writing a new one; two near-identical functions differing only by a hardcoded value should be one function taking that value as a parameter.
- **Variables & Constants:** check existing constants, config keys, and enum values for one that already means the same thing before adding a new one.
- **Components / Styling:** check for an existing UI component, style class, or theme token before building a near-duplicate or hardcoding a new value. The concrete mechanism (CSS custom properties + classes for a web UI, a shared theme struct for TUI/CLI/desktop) is defined once the project's actual shape is known — see the `{lang|type}/{TYPE}.md` template that replaces this file, or `~/.claude/memory/ui_ux_conventions.md`.

Any feature that exports or imports data (audit logs, data exports, config/settings export, generated lists, etc.) uses the platform's native, no-JS-required mechanism for choosing the file path/name — a plain link/GET response with `Content-Disposition: attachment` for a web UI, a native OS save/open dialog for a desktop/mobile app — never a JS-only or custom in-app-only path. Full web-specific rules: `~/.claude/memory/ui_ux_conventions.md` → Import/Export.

---

# PART 2: APPLICATION MODEL

## Product Model

The artifact type, surfaces, and architecture are defined in `IDEA.md ## Business logic`. This template does not prescribe a specific model — IDEA.md does. Before implementing anything:

1. Read `IDEA.md ## Business logic` to determine: artifact type (binary, library, service, package), target surfaces (GUI, TUI, CLI, API, web), deployment model (self-hosted, cloud, embedded), and platform targets
2. Apply the single-coherent-product rule: shared core logic with thin surface adapters where multiple surfaces exist
3. If the artifact type is unclear or not stated in IDEA.md, ask — never assume

## Architectural Principles

Regardless of language or artifact type:

- **Single responsibility** — one coherent product; no unrelated subsystems bundled together
- **Shared core** — business logic lives in a shared layer, not duplicated per surface
- **Thin adapters** — UI/API/CLI layers are adapters over shared business rules
- **Self-contained** — the artifact runs on first use with zero config required (sensible defaults); user config is optional and additive
- **No runtime fetch** — all required assets are bundled or embedded at build time; no CDN/network fetch on first run

## Binary / Artifact Naming

Distribution artifacts follow:

```
{project_name}-{platform}-{arch}{.ext}
```

| Token | Values |
|-------|--------|
| `{platform}` | `linux`, `darwin`, `windows`, `freebsd` (macOS is always `darwin`, never `macos`) |
| `{arch}` | `amd64`, `arm64` (never `x86_64` or `aarch64`) |
| `{.ext}` | `.exe` on Windows; empty elsewhere |

Local/dev artifact name: `{project_name}` (no platform/arch suffix).

## Release Checksums

Checksums ship as two aggregate manifests only: `sha256.txt` and `sha512.txt`, each covering the full release asset set (binaries, `version.txt`, source archive, SBOM). Per-artifact sidecar checksum files (`{artifact}.sha256`) are forbidden. The manifests are computed LAST — after every other asset is staged — over a single pre-captured file list, so both manifests cover the identical set and never hash each other.

---

# PART 3: BUILD, TOOLCHAIN, AND PACKAGING

## Docker Rule (Mandatory)

Docker is **REQUIRED**. The language toolchain MUST NOT run on the host.

### Required Docker Assets

```text
docker/
├── Dockerfile              # multi-stage runtime image: language builder stage + minimal runtime stage
├── Dockerfile.dev          # optional devel image (baked MODE=development, tagged :devel)
├── docker-compose.yml      # production/human runtime
├── docker-compose.dev.yml  # human development only (debug/devel)
├── docker-compose.test.yml # automated testing
├── rootfs/                 # build-time overlay, mirrors the container filesystem
│   └── usr/local/bin/entrypoint.sh  # minimal: env defaults, then exec of the application
└── README.md               # how to build, run tests, run the app
```

All compose files live in `docker/`; a Dockerfile or compose file in the project root is a violation. The Go and Rust templates (`SERVER.md`, `API.md`, `HYBRID.md`) use exactly this layout.

See `~/.claude/memory/dockerfile_conventions.md` for the required layout, fields, and rules for all three compose files.

### Mandatory Image Properties

- Builder stage and toolchain runs use the standard maintained language image (`casjaysdev/go:latest`, `casjaysdev/rust:latest`, `node:alpine`) — rolling, never pinned to a version tag
- Runtime user per `~/.claude/memory/dockerfile_conventions.md § Runtime User`
- Language toolchain caches persist across runs (host directories or named volumes, per the language conventions)
- `CGO_ENABLED=0` for Go; static linking for Rust; equivalent for other languages

### Forbidden

- Running the language toolchain directly on the host
- Treating Docker as "CI-only" or "release-only"
- `--privileged` or `--net=host` without documented justification
- `docker run` without `--rm` for build/test containers, or without `--name "{project_name}-XXXXXXXX"` (8 random lowercase hex characters, so concurrent runs never collide); also flag `-it` on batch commands (breaks CI)

## Build Rules

- Release builds strip debug symbols and produce minimal artifacts
- Cross-compilation targets at minimum: `linux/amd64`, `linux/arm64`
- The final artifact MUST be a single statically linked binary (or equivalent self-contained package) per target
- All runtime assets embedded at build time — never fetched at runtime
- A static/self-contained check runs as part of CI

## Makefile

The project MUST have a `Makefile` with at minimum these targets:

| Target | Purpose |
|--------|---------|
| `make build` | Build the artifact inside Docker |
| `make test` | Run the test suite inside Docker |
| `make lint` | Run the linter inside Docker |
| `make clean` | Remove build artifacts |
| `make dev` | Quick single-platform build into a temp dir for local testing |
| `make release` | Build release artifacts for all targets |

**Go and Rust:** the `SERVER.md`, `API.md` and `HYBRID.md` templates define exactly six targets instead — `build`, `test`, `release`, `docker`, `clean`, `help` — and forbid adding more. There `test` runs lint, the vulnerability scan, unit tests with coverage and the binary checks; `release` never tags or publishes; `clean` removes only `$PROJECT_TMP_DIR/{go|rust}/bin/` and `$PROJECT_TMP_DIR/{go|rust}/release/`. See `~/.claude/memory/makefile_conventions.md`.

---

# PART 4: PRIVILEGE ESCALATION & SYSTEM INTEGRATION

## Core Rule

Privilege escalation is allowed but **optional** and only when the user explicitly requests it.

## NEVER Do

- Never auto-run `sudo`, `pkexec`, UAC elevation, or similar without explicit user request
- Never silently switch from user-scope to system-scope install
- Never require elevation for normal app launch, per-user config, or per-user updates

## Default Scope Rule

Default to **user scope**: user config, user data, user cache, per-user integrations.

## Path Rule

On-disk paths use the stable pair `{internal_org}` and `{internal_name}` only — never the mutable `{project_org}` / `{project_name}`. This protects user data across project/org renames.

User-scope paths:

| Purpose | Linux | macOS | Windows |
|---------|-------|-------|---------|
| Config | `~/.config/{internal_org}/{internal_name}/` | `~/Library/Application Support/{internal_org}/{internal_name}/` | `%AppData%\{internal_org}\{internal_name}\` |
| Data | `~/.local/share/{internal_org}/{internal_name}/` | `~/Library/Application Support/{internal_org}/{internal_name}/` | `%LocalAppData%\{internal_org}\{internal_name}\` |
| Cache | `~/.cache/{internal_org}/{internal_name}/` | `~/Library/Caches/{internal_org}/{internal_name}/` | `%LocalAppData%\{internal_org}\{internal_name}\cache\` |
| Logs | `~/.local/log/{internal_org}/{internal_name}/` | `~/Library/Logs/{internal_org}/{internal_name}/` | `%LocalAppData%\{internal_org}\{internal_name}\logs\` |

System-scope and BSD paths are defined by the shape template.

The default listen address is `[::]` (dual-stack), falling back to `0.0.0.0` on IPv4-only hosts.

systemd unit hardening rules (`ProtectSystem=true`, `/etc` stays writable) live in the shape template.

Config canon: `server.yml` (the base), `server.d/*.yml` drop-ins that override it and `secrets.yml`, all `0600`, with `server.d/` itself `0700`; merge order is defaults, `server.yml`, `server.d/` in byte-wise filename order, then `secrets.yml`, every-start environment variables, then CLI flags. A missing, null, empty or invalid value falls through to the next lower layer; a change is written to the file that supplies the key. Private-path permissions are enforced before config is read.

---

# PART 5: VERSION, SITE, AND BUILD METADATA

## Version Precedence

**CI/CD** never reads `release.txt` or the `VERSION` environment variable:

1. Release (tag push): the pushed tag with a leading `v` or `V` stripped (a `-beta` tag is never a release)
2. Devel: the short commit id
3. Beta: the `-beta` tag (`YYYYMMDDHHMMSS-beta` or `MAJOR.MINOR.PATCH-beta`) with a leading `v` or `V` stripped

**Local builds** (Makefile only):

1. `VERSION` environment variable, only when the user sets it; AI never sets it
2. `release.txt`, when present and non-empty
3. Otherwise the devel rule: the short commit id, or outside a git checkout the UTC build time (`date -u +%Y%m%d%H%M`)

## `release.txt` (Optional)

- Optional single-line file at project root holding the local-build version (semantic versioning, `MAJOR.MINOR.PATCH`, unless IDEA.md documents another scheme)
- Empty or missing means the devel rule
- Read only by the Makefile; version strings are never invented by scripts or CI
- When present, it must match the tag pushed for a release

## `site.txt` (Optional)

- Single-line file containing the official homepage URL, created only when the user supplies the real URL — never guessed or invented
- Unset means unset: with no official site, `official_site` is absent from IDEA.md, there is no `site.txt`, `OFFICIAL_SITE` is empty in the Makefile, Docker build args and CI, and the embedded value is the empty string
- Embedded into the binary at build time via `-ldflags` or equivalent

## Build Metadata Injection

**Single time source:** every build captures one build epoch — `date -u +%s` — exactly once per build. Any human-readable build date is DERIVED from that epoch; it is never captured separately.

Inject at build time (via `-ldflags`, `build.rs`, `build.js`, or equivalent):

| Variable | Default | Source |
|----------|---------|--------|
| `Version` | `devel` | Version precedence above |
| `CommitID` | `unknown` | `git rev-parse --short=7 HEAD` |
| `BuildEpoch` | `0` | `date -u +%s` (captured once per build) |
| `OfficialSite` | `` | `site.txt` (if present); empty otherwise |

The artifact embeds version, commit id, and build epoch. Version strings follow the precedence above — hardcoded version literals anywhere in code, scripts, or CI are violations.

---

# PART 6: SECURITY & PRIVACY

## Security Defaults

- **Fail closed** — when in doubt, deny and explain; never silently allow
- **Least privilege** — request only permissions actually needed; drop them as soon as no longer needed
- **No security through obscurity** — assume the attacker knows your code; security must hold even so
- **Defense in depth** — layer authentication, authorization, input validation, output encoding, rate limiting independently
- **Parameterized queries** — never interpolate user input into SQL, shell commands, or template strings
- **Constant-time comparison** — for all credential/token comparison operations
- **No hardcoded secrets** — credentials live in `secrets.yml` (mode `0600`, never committed), whose key list is closed: a project's SPEC.md declares any credential key it adds beyond that list; init-only environment variables seed it once on first run, then are ignored
- **API tokens** — API credentials live in a single `tokens` table, hashed at rest, one prefix per holder, presented only as `Authorization: Bearer {token}`; the operator token is the built-in admin token kept in `secrets.yml`
- **Database and cache connections** — connection settings arrive via the init-only `DATABASE_URL` / `CACHE_URL` variables, or the separate `DB_*` / `CACHE_*` ones (the URL wins); mechanics are in the shape template
- **Internationalization** — all user-facing text is translated; no hardcoded strings
- **Health** — expose `healthz` with fixed output; suppress successful health requests from request logs
- **Web surfaces** — the contact/report form and security disclosure follow the shape template

## Rate Limiting

All auth endpoints (login, password reset, OTP, token refresh) must have always-on, sliding-window rate limiting with lockout. Anonymous submit forms need CAPTCHA on every submission, with a no-JS fallback.

## Audit Logging

Security-relevant events (auth success/failure, permission changes, admin actions, data exports) must be logged. Logs are append-only and never contain raw credentials.

## Dependency Security

Run `govulncheck` (Go) / `cargo audit` (Rust) / `npm audit` (Node) / equivalent before adding any dependency and before committing. Never ship a critical/high CVE in direct dependencies.

## Password Hashing

**Argon2id only** — never a new bcrypt, scrypt, MD5 or SHA password hash; a legacy bcrypt hash is only verified, then rehashed to Argon2id.

---

# PART 7: TESTING & QUALITY

## Test Requirements

- Every non-trivial function has at least one test
- Tests cover the happy path, edge cases, and error paths
- New behavior requires a test that fails before and passes after the fix
- Tests run inside Docker — never on the host toolchain
- Any test or debug step that affects the host (`reboot`, `systemctl`, `iptables`, `mount`, package installs, network changes) runs inside a container, VM, chroot or network namespace — Incus for service/reboot/kernel tests — never on the host
- All runtime and test data lives under `${TMPDIR:-$HOME/.local/tmp}/{project_org}/{internal_name}/` (runs under `runs/{run-id}/`) — never in the project directory, which holds source only
- AI never runs `docker/docker-compose.yml` or `docker/docker-compose.dev.yml` (human use only) and never mounts project-directory paths at runtime; automated testing goes through the project's `tests/` scripts (`tests/run_tests.sh`, `tests/docker.sh`, `tests/incus.sh`), with `docker/docker-compose.test.yml` copied to a temp dir only as a fallback when no script exists

## Quality Gates

All of these must be green before committing:

| Check | Tool |
|-------|------|
| Formatting | Language formatter (`gofmt`, `rustfmt`, `prettier`, etc.) |
| Linting | Language linter (`golangci-lint`, `clippy`, `eslint`, etc.) |
| Tests | Language test runner (`go test`, `cargo test`, `jest`, etc.) |
| Security | Vulnerability scanner (`govulncheck`, `cargo audit`, `npm audit`, etc.) |
| Build | Artifact builds without error |

**Zero tolerance** — lint warnings are treated as errors in CI.

---

# PART 8: CI/CD, RELEASES, AND AUTOMATION

## CI Requirements

The project MUST have CI that runs on every push and pull request:

- Format check
- Lint
- Test suite
- Build (all target platforms)
- Security/vulnerability scan
- Static-binary self-check (confirm artifact has no unexpected dynamic dependencies)
- Secret scan (truffleHog) — host-runner job; `verified` findings always block, `unknown` only in push/PR range scans; allowlist via inline `trufflehog:ignore`, never gitleaks; `.github/trufflehog-exclude.txt` lists only files the project does not author, `.env.example` / `.env.sample` and fixtures directories
- All five CI providers ship the same gates (the one exception is `docs.yml`, a GitHub-only GitHub Pages deploy); dependency updates via Renovate with `pinDigests: true`

## One Canonical Release Flow

All release channels (stable, beta, devel) run the identical pipeline skeleton:

build → stage assets → `version.txt` → source archive → SBOM → checksum manifests LAST → provenance attestation (only where the platform supports it, e.g. GitHub) → publish

Channels differ ONLY in context, never in steps:

| Channel | Trigger | Tag / version identity | Prerelease | Retention |
|---------|---------|------------------------|------------|-----------|
| Stable | Version tag | Tag is the version | No | Permanent |
| Beta | Push of a `-beta` tag (`YYYYMMDDHHMMSS-beta` or `MAJOR.MINOR.PATCH-beta`) | Timestamp-beta tag | Yes | Limited |
| Devel | Schedule and push to `main` | Rolling `devel` tag, deleted and recreated each run; version = short commit id | Yes | Rolling |

Never fork the pipeline logic per channel — one skeleton, parameterized by context.

On GitLab the rolling `devel` release job needs `GITLAB_TOKEN`: NOT auto-set; a project access token with the `api` scope, added as a MASKED CI/CD variable, used to delete the previous `devel` release and tag through the Releases API.

There is no `devel` or `dev` branch: devel builds come from `main` only (there is no `master` and no `beta` branch; a beta is a pushed `YYYYMMDDHHMMSS-beta` tag). A pull request runs CI only and never publishes an image or a release; merging is a push to the target branch and triggers that branch's workflows. A stable release is a tag push, never a merge, and release builds use the pushed tag.

Every workflow (CI and every release channel) must also support an on-demand manual run in addition to its normal trigger, so it can be re-run without a dummy commit — `workflow_dispatch` on GitHub/Gitea/Forgejo; GitLab and Jenkins pipelines are already manually runnable from their own UI with no extra config.

## Release Checklist

Before tagging a release:

- [ ] All CI checks green on main
- [ ] Release tag pushed (`{version}`, optional leading `v` or `V`); if `release.txt` is present it matches the tag
- [ ] `IDEA.md` up to date with any new features
- [ ] `README.md` up to date with any usage changes
- [ ] `LICENSE.md` up to date with any new dependencies
- [ ] Artifacts built for all target platforms
- [ ] SBOM generated
- [ ] `sha256.txt` and `sha512.txt` manifests generated LAST over the full asset set
- [ ] Release notes written

## GitHub Actions

Third-party Actions must be pinned to a full commit SHA — never a tag (`uses: actions/checkout@v4` is forbidden; `uses: actions/checkout@{sha}` is required).

---

# PART 9: DOCUMENTATION & LICENSE

## README.md

Must contain at minimum:

- Project description (one paragraph)
- Installation instructions
- Basic usage with examples
- Configuration reference (or link to one)
- License statement

## LICENSE.md

Must contain:

- `# 1. Source Code` — MIT license text
- `# 2. Built Binaries` — GPL-3.0-or-later statement, source location and GPL-3.0 text
- `# 3. Attributions` — every third-party dependency with its license, and any AGPL exception

## In-Code Documentation

- All exported/public symbols have documentation comments
- Complex logic has inline explanation comments
- No commented-out code — use git history

---

# PART 10: CHECKLISTS

## New Project Checklist

- [ ] `IDEA.md` created with all required sections and variables
- [ ] `AI.md` in place (this file, or a language-specific upgrade)
- [ ] `CLAUDE.md` is a short loader pointing at `AI.md` and `IDEA.md`
- [ ] `AGENTS.md` exists at project root as an exact copy of `CLAUDE.md` (real file, not a symlink)
- [ ] `.claude/memory/` directory exists (with an empty `MEMORY.md` index if no entries yet) and is committed, not gitignored
- [ ] `README.md` created
- [ ] `LICENSE.md` created (MIT source, GPL-3.0-or-later binaries, attributions)
- [ ] `.gitignore` created
- [ ] `release.txt` is empty, missing, or holds the local-build version (optional; CI never reads it)
- [ ] `docker/Dockerfile` created and builds successfully
- [ ] `docker/docker-compose.yml`, `docker-compose.dev.yml`, `docker-compose.test.yml` created
- [ ] `docker/rootfs/usr/local/bin/entrypoint.sh` created
- [ ] `Makefile` created with required targets
- [ ] CI workflow created
- [ ] `TODO.AI.md` generated with PART references on every item

## Pre-Commit Checklist

The main instance runs this checklist once, after reviewing the full diff. Subagents never run tests, lint, builds, or the commit; they edit their scoped files and report back.

- [ ] Format check passes
- [ ] Lint passes (zero warnings)
- [ ] Tests pass
- [ ] Build succeeds
- [ ] No secrets, tokens, or credentials in diff
- [ ] No hardcoded machine-specific values
- [ ] No TODO/FIXME/HACK in committed code
- [ ] No commented-out code
- [ ] No bare `@mentions` in commit message body (write names without `@` or wrap in backticks — bare `@username` creates a GitHub contributor notification)
- [ ] Documentation updated if behavior changed

## Pre-Release Checklist

- [ ] All CI checks green
- [ ] Release tag pushed; `release.txt`, if present, matches it
- [ ] Artifacts built for all targets
- [ ] SBOM generated
- [ ] `sha256.txt` and `sha512.txt` manifests generated LAST
- [ ] Release notes written

---

# PART 11: IDEA.md REFERENCE

## Minimal IDEA.md

```markdown
## Project description

{project_name} is a … (one sentence elevator pitch).

(Full description: what it does, who uses it, what problem it solves.)

## Project variables

project_name:  {project_name}
project_org:   {project_org}
# STABLE
internal_name: {internal_name}
# STABLE
internal_org:  {internal_org}
# e.g. go, rust, typescript, python
language:      {language}
# optional
official_site: {official_site}

## Business logic

### Surfaces

(Which of these exist: GUI / TUI / CLI / REST API / gRPC / library / other)

### Core features

(Bullet list of what the product does)

### Data model

(What data is stored, where, in what format)

### User flows

(Step-by-step descriptions of how users interact with the product)

### Trust boundaries

(What is trusted: authenticated session, signed payload, internal network, etc.)

### Platform targets

(Which OS/arch combinations are supported)

### Security assumptions and exceptions

(Any intentional deviations from default security rules, with justification)

### Terminology

(Only when the project has terms of its own; otherwise omit.)

| Term | Meaning | Not |
|------|---------|-----|
```
