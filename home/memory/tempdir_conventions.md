---
name: Temp directory conventions
description: Rules for creating and using temporary directories in all languages; project directory is source code only
type: user
---

## Core Rule

**The project directory is for SOURCE CODE ONLY.** All runtime data, test data, and build artifacts go to the OS temp directory. Never write runtime or test output into the project tree.

## Required Pattern

The ONLY acceptable temp directory structure:

```
${TMPDIR:-$HOME/.local/tmp}/{project_org}/{internal_name}/            # $PROJECT_TMP_DIR, the one stable project root
${TMPDIR:-$HOME/.local/tmp}/{project_org}/{internal_name}/runs/{internal_name}-XXXXXX/   # one disposable run
```

- `${TMPDIR:-$HOME/.local/tmp}` — always use the env var with this fallback; never hardcode `/tmp`
- `{project_org}/{internal_name}/` — `$PROJECT_TMP_DIR`: ONE stable root per project, never a per-run project root; identifiable and cleanable by project
- `runs/{internal_name}-XXXXXX` (or `runs/{run-id}/`) — a disposable per-run directory, always under `$PROJECT_TMP_DIR/runs/`: let `mktemp` fill the six trailing `X` itself; the 8-character `/dev/urandom` suffix is for container, instance and VM names (`--name`), never for directories. Remove it when the run ends, except that a failed API snapshot comparison keeps its run directory for review
- Everything else a project keeps lives in fixed subdirectories of `$PROJECT_TMP_DIR`, never in the checkout: `go/bin/` (debug binaries), `go/release/` (production binaries), `go/mod/` and `go/build/` (Go caches), `rust/bin/`, `rust/release/`, `rust/cargo/`, `rust/rustup/`, `rust/sccache/` (Rust), `blood/pkgs/`, `blood/bin/` and `blood/release/` (Blood), `android/build/` and `android/gradle/` (Android)
- Build output, caches and generated files are never created in the checkout (`binaries/`, `releases/`, `build/`, `dist/`, `out/`, `tmp/`, `temp/` do not exist in a project). Exception: a toolchain output directory that the language's own conventions file names (`dist/` for Node/TypeScript and Python) is used as that file says, always gitignored and never committed; Go, Rust and Blood have none. Only CI may stage in its disposable job workspace under `binaries/`: the upload-only release assets and the files one job hands to a later job; it removes them after upload and never commits them

**One `/tmp` exception — a test that runs a binary as another user** (`chown`/`setuid` to `nobody` or a service account): a root container's `$HOME` is `0700`, so a run directory under it is unreachable. Stage the executable and working directory with `mktemp -d /tmp/{internal_name}-XXXXXX` in the container's own `/tmp`, mode `0755`, no credential or test secret, removed when the test ends. Write `/tmp` explicitly, never `$TMPDIR`: Go uses `os.MkdirTemp("/tmp", ...)` (not `t.TempDir()`), Rust `tempfile::Builder::tempdir_in("/tmp")` (not `tempfile::tempdir()`). Every other run file stays under `$PROJECT_TMP_DIR`.

`{internal_name}` is used (not `{project_name}`) because it is stable across ordinary project renames.

## Hook Session Marker Exception

Hooks may keep small coordination markers in a deterministic session namespace when a later hook must reconstruct the same path from `session_id`, or when one session can cover multiple projects and no single project namespace applies. Use only:

```
${TMPDIR:-/tmp}/claude-hooks/{purpose}/{session_id}/
```

Create marker directories with mode `0700`; store only the minimum marker data; remove a session directory by its exact `session_id` at its relevant lifecycle boundary when available, and otherwise prune stale sessions only inside the hook's own `{purpose}` namespace. This exception is only for hook coordination state — build, test, runtime, download, and other project artifacts still use the project-scoped `{project_org}/{internal_name}/runs/{internal_name}-XXXXXX/` structure above.

## FORBIDDEN

| Pattern | Why |
|---------|-----|
| `/tmp/myfile` | Bare root tmp (the other-user test above excepted) — unidentifiable, collides |
| `/tmp/{project_name}` | Missing org prefix |
| `mktemp -d` (bare) | No org/project structure; a run dir is `mktemp -d "$PROJECT_TMP_DIR/runs/{internal_name}-XXXXXX"` |
| `{org}/{internal_name}-XXXXXX` directly under the org dir | Per-run project root; runs live under `{internal_name}/runs/` |
| `binaries/`, `releases/`, `build/`, `dist/`, `out/` in the checkout | Build output is `$PROJECT_TMP_DIR/{language}/bin` or `release` (a language-named output directory above excepted) |
| `/tmp/test-data/` | Generic path — not namespaced |
| Hardcoded org name | Must be detected, never hardcoded |
| Writing test/runtime data into project dir | Project dir = source code only |

## Creating Temp Directories — Per Language

### Shell / Bash

```bash
mkdir -p "${TMPDIR:-$HOME/.local/tmp}/${PROJECT_ORG}/${INTERNAL_NAME}/runs"
TEMP_DIR=$(mktemp -d "${TMPDIR:-$HOME/.local/tmp}/${PROJECT_ORG}/${INTERNAL_NAME}/runs/${INTERNAL_NAME}-XXXXXX")
```

### Go

```go
root := os.Getenv("TMPDIR")
if root == "" {
    root = filepath.Join(os.Getenv("HOME"), ".local", "tmp")
}
runs := filepath.Join(root, projectOrg, internalName, "runs")
os.MkdirAll(runs, 0755)
dir, err := os.MkdirTemp(runs, internalName+"-")
```

Never call `os.TempDir()` alone — always nest under `{project_org}/{internal_name}/runs/` (with the `$HOME/.local/tmp` fallback above).

### Rust

```rust
let root = std::env::var_os("TMPDIR")
    .map(std::path::PathBuf::from)
    .or_else(|| std::env::var_os("HOME").map(|home| std::path::PathBuf::from(home).join(".local/tmp")))
    .ok_or_else(|| std::io::Error::new(std::io::ErrorKind::NotFound, "HOME is not set"))?;
let base = root.join(&project_org).join(&internal_name).join("runs");
std::fs::create_dir_all(&base)?;
// tempfile crate:
let dir = tempfile::Builder::new()
    .prefix(&format!("{}-", internal_name))
    .tempdir_in(&base)?;
```

Or without the `tempfile` crate:

```rust
let base = root.join(&project_org).join(&internal_name).join("runs");
std::fs::create_dir_all(&base)?;
let dir = base.join(format!("{}-{}", internal_name, random_suffix()));
std::fs::create_dir_all(&dir)?;
```

Never call `std::env::temp_dir()` alone — always nest under `{project_org}/{internal_name}/runs/` (with the `$HOME/.local/tmp` fallback above).

### Python

```python
import os
import tempfile

root = os.environ.get("TMPDIR") or os.path.join(os.path.expanduser("~"), ".local", "tmp")
base = os.path.join(root, project_org, internal_name, "runs")
os.makedirs(base, exist_ok=True)
temp_dir = tempfile.mkdtemp(prefix=f"{internal_name}-", dir=base)
```

Never call `tempfile.mkdtemp()` alone — always pass `dir=` to nest under `{project_org}/{internal_name}/runs/`.

## Directory Permissions

Temp directories must be created with mode `0700` (owner-only access) when they may contain sensitive data (tokens, private keys, intermediate build artifacts with embedded secrets). Use `0755` only for non-sensitive build output that other processes legitimately need to read.

| Contents | Mode |
|----------|------|
| Sensitive data (keys, tokens, credentials) | `0700` |
| Non-sensitive build output | `0755` |

In Go, `os.MkdirTemp` creates with `0700` by default — do not change this for sensitive dirs. In shell, `mktemp -d` creates with `0700` by default — same rule applies.

## OS Temp Directories

| OS | Default | Env var |
|----|---------|---------|
| Linux | `$HOME/.local/tmp` (when `$TMPDIR` is unset) | `$TMPDIR` |
| macOS | `/var/folders/…/T/` | `$TMPDIR` |
| Windows | `%LocalAppData%\Temp` | `%TEMP%` |
| FreeBSD | `$HOME/.local/tmp` (when `$TMPDIR` is unset) | `$TMPDIR` |

Always use `${TMPDIR:-$HOME/.local/tmp}` (shell) or the equivalent env lookup with that fallback — never hardcode `/tmp`. Configure the same absolute `TMPDIR` on every CI agent (Jenkins included); the fallback is the agent's `$HOME/.local/tmp`.

## Directory Structure Inside the Temp Root

| Purpose | Pattern |
|---------|---------|
| Dev / test runtime | `{tempdir}/{project_org}/{internal_name}/runs/{internal_name}-XXXXXX/` |
| Config volume | `{tempdir}/{project_org}/{internal_name}/runs/{internal_name}-XXXXXX/volumes/config/` |
| Data volume | `{tempdir}/{project_org}/{internal_name}/runs/{internal_name}-XXXXXX/volumes/data/` |
| DB volume | `{tempdir}/{project_org}/{internal_name}/runs/{internal_name}-XXXXXX/volumes/db/` |
| Screenshots / downloads | `{tempdir}/{project_org}/{internal_name}/runs/{internal_name}-XXXXXX/` with filename |

## Cleanup

Create artifacts under the required namespaced structure. Before cleanup, inspect each target and remove only the exact file or directory identified as temporary or generated cache data. Never remove a temp root, organization root, home directory, shared cache root, or a broad wildcard such as `/tmp/*`.

```bash
# Inspect the exact run directory before removing it.
ls -la -- "$TEMP_DIR"

# Remove the exact disposable directory returned by mktemp earlier in this task.
rm -r -- "$TEMP_DIR"

# Remove one specifically identified temporary file.
rm -- "$TEMP_FILE"
```

## AI-Specific Rules

- **NEVER** create or modify files in the project directory during testing — all runtime output goes to the temp dir
- **Coverage files are test output** — never write `coverage.out` or any coverage artifact to `$PWD`/the project tree. Where it goes depends on context:
  - **Single container invocation** (Makefile `sh -c "…"`): use `mkdir -p "${TMPDIR:-$HOME/.local/tmp}/$(PROJECT_ORG)/$(INTERNAL_NAME)/runs"` then `COVDIR=$(mktemp -d "${TMPDIR:-$HOME/.local/tmp}/$(PROJECT_ORG)/$(INTERNAL_NAME)/runs/$(INTERNAL_NAME)-XXXXXX")` (inside the Makefile `sh -c` the shell `${TMPDIR…}` is written `\$${TMPDIR:-$(HOME)/.local/tmp}`) — `$(PROJECT_ORG)` and `$(INTERNAL_NAME)` expand at Make-time, so the full structure is available. Go: run `TMPDIR="$COVDIR" go test … -args -test.gocoverdir="$COVDIR/data"` and convert with `go tool covdata textfmt -i="$COVDIR/data" -o="$COVDIR/coverage.out"` (never `-coverprofile`).
  - **CI `container:` job** (all steps share one container instance): `mkdir -p "${TMPDIR:-$HOME/.local/tmp}/${{ github.repository_owner }}/${{ env.INTERNAL_NAME }}/runs"`, `COVDIR=$(mktemp -d "${TMPDIR:-$HOME/.local/tmp}/${{ github.repository_owner }}/${{ env.INTERNAL_NAME }}/runs/${{ env.INTERNAL_NAME }}-XXXXXX")`, then `echo "COVDIR=$COVDIR" >> "$GITHUB_ENV"` so subsequent steps can read it.
  - **Multi-step `docker run` pattern** (step 1 writes via one `docker run`, step 2 reads via a separate `docker run`): a container's own temp path is NOT shared across separate container invocations — write to the workspace-mounted path (e.g. `coverage.out` inside `-w /app`) so it persists between the two runs. The runner workspace is ephemeral and exempt.
  - **On the host (outside any container)**: follow the full tempdir convention — `${TMPDIR:-$HOME/.local/tmp}/{project_org}/{internal_name}/runs/{internal_name}-XXXXXX/coverage.out`.
- **`$PWD` not `$(pwd)` in docker `-v` flags** — `$(pwd)` is a shell command substitution that Claude Code's static analyzer cannot resolve, triggering a permission prompt on every invocation. `$PWD` is statically analyzable and identical in value. In Makefiles, `$(PWD)` is the correct Makefile variable form.
- For Docker Compose testing rules, see `~/.claude/memory/dockerfile_conventions.md § AI Docker Compose rules`
