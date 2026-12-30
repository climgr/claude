---
name: blood-conventions
description: Blood language projects — templates, build image, commands, layout, targets, tests and security status
---

# Blood Conventions

Blood is pre-alpha: syntax, APIs, manifests and targets change. Use only what the pinned compiler documents and never carry over Rust syntax, crates, Cargo files or `async`/`await`.

## Templates

`~/Projects/github/claudemgr/blood/` — `SERVER.md`, `API.md`, `HYBRID.md`, `APPLICATION.md`, copied to a project's `AI.md`. Its `text` code blocks are pseudocode, not compilable Blood.

## Toolchain

Image `casjaysdev/blood:latest`, never the host and no `docker/Dockerfile.build`. The compiler is pinned by `toolchain` in `package.blood` or `workspace.blood`.

| Command | Purpose |
|---------|---------|
| `blood check` | source and package boundaries |
| `blood lint` | lint (`--fix --dry-run` previews fixes) |
| `blood test` | tests |
| `blood build <entry> --dev -o <path>` | development executable |
| `blood build <entry> --release --target <target> -o <path>` | release executable |
| `blood pkg add` / `lock` / `update` | dependencies, recorded in `package.lock` |

Gate: `blood check`, `blood lint`, `blood test`, all in the image (`make test`).

- Package cache: `BLOOD_PKG_CACHE ?= $(PROJECT_TMP_DIR)/blood/cache`, mounted at `/blood-cache`; never mount over the compiler or standard library
- Output goes to `$PROJECT_TMP_DIR/blood/{bin,release}` with an explicit `-o`; produced binaries run only in a container or VM

## Layout

- Sources `*.blood` in `src/`, lowercase snake_case; tests beside the code as `*_tests.blood`
- Directory names plural (`handlers/`, `models/`, `routes/`); a directory named for one subsystem or surface (`config/`, `gui/`, `tui/`, `ui/`) stays singular
- Application, server and test logic is Blood; shell only orchestrates builds; native FFI only when declared and reviewed

## Binaries by project shape

- **Server / API**: server `{project_name}` and client `{project_name}-cli`, plus `{project_name}-agent` only when IDEA.md declares it
- **Hybrid**: ONE executable, `{project_name}` (CLI, TUI and the full server); never a `-cli` client. The only second program is `{project_name}-agent` (`src/agent/main.blood`), only when IDEA.md declares `Component: agent`; a declared GUI is a separate artifact of the same program

## Targets and linkage

Linux x64 and arm64 are required. Other documented targets (macOS, Windows experimental, WebAssembly, musl) are published only when CI built and smoke-tested them. Never promise static linkage the target guide does not support; record required runtime libraries and assets.

## Tests

No numeric line coverage exists: keep a route and behavior inventory with explicit tests for success, failure and access control.

## Security

Blood TLS and cryptography are unaudited pre-alpha: say so in release and security material, never claim an audit. There is no dependency vulnerability scanner; review each package's source and license by hand.
