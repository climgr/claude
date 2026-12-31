---
name: Project file conventions
description: Full spec for AI.md, IDEA.md, CLAUDE.md, and related files; template system in claudemgr
type: user
---

## Project root (`{project_dir}`)

`{project_dir}` is resolved once at session start:
- Inside a git repo → `git rev-parse --show-toplevel` (the git root)
- Not a git repo → the directory containing `AI.md`, else the directory Claude was launched from (`$PWD` at session start)
- A project's spec governs only that project: a path outside `{project_dir}` is never held to its layout or naming rules

All relative file references (`AI.md`, `./src`, `./`) resolve from `$PWD`. Absolute paths (`/…`, `~…`) are taken as-is.

**Project files override global:** if `{project_dir}/CLAUDE.md` or `{project_dir}/AI.md` exists, it is the source of truth for that session and supersedes any global equivalent.

**Stay inside `{project_dir}`:** all writes and edits must target paths within `{project_dir}` unless the user explicitly names an external path. Never reach outside the project tree (e.g. `~/.claude/`, `/etc/`, another repo) on own initiative, even when a file there "should" be updated as a side effect of the task.

---

## Organization and user level `AI.md`

An org or user directory (`~/Projects/{provider}/{org}`, never a repo) is a workspace for fixing many repos, some with their own `AI.md` and some without. Its `AI.md` is **not** a project `AI.md`: it describes the workspace and what is being done across its repos (what they are, rules shared by all of them, where the tooling lives, work in flight and its status), so the work can be continued.

| | Org/user `AI.md` | Project `AI.md` |
|---|---|---|
| Covers | every repo below the directory | that one repo |
| Content | workspace, shared rules, current work | implementation spec of the project |

**Precedence inside a repo:** the repo's `SPEC.md` > the repo's `AI.md` > the org/user `AI.md` > global config. The org file still applies where the repo's files are silent, and is the only spec of a repo that has none. An org file that states its own precedence is followed.

- **Read it** before any work at that level, whether started in the org directory or in a repo below it; then read each repo's own spec before touching that repo
- **Working from the org directory,** the repos below it are in scope; each is its own git repo, committed on its own
- **No VCS in the org directory:** never run a git, `gitcommit` or other VCS command there (no session-start sync, status, pull, stash, commit or `init`); run them against the repo below it, `.github/` included (`git -C {repo_dir}`, `gitcommit --dir {repo_dir}`), after checking it has `.git`. `-C` changes only the target, never what is allowed: raw `commit`/`push` (except the remote branch deletion), force-push, `reset` and history rewriting stay forbidden (`gitcommit_conventions.md`). Files that belong to no repo, `{org_dir}/AI.md` included, are not committed
- **Location:** a new one goes to `{org_dir}/.github/AI.md` when `{org_dir}/.github/` exists, otherwise `{org_dir}/AI.md`. Where files already exist, use them as they are (an org may have both, a public `.github/AI.md` and a local `./AI.md`); never move, merge or delete one without being asked
- **Create it** when neither exists, and **keep it true** in the same task that changes what it describes
- **Never copy it into a repo** as that repo's `AI.md`, unless the file itself says it is that template
- **`.github/` is public:** never a secret, token, password, key, private address or other sensitive value in a file there (`sensitive_data.md`); keep secrets out of `{org_dir}/AI.md` too

---

## File roles

| File | Role | Mutable during work? |
|------|------|----------------------|
| **AI.md** | THE HOW — implementation spec, readonly copy of the type template (go/, rust/, android/ or blood/). Never modified after initial copy. Placeholders resolve from IDEA.md at runtime. When the template is updated in claudemgr, re-copy this file — no merge needed because it was never touched. | No |
| **SPEC.md** | Optional. Project-specific rule overrides, and the technical contracts of IDEA.md features AI.md has no contract for — the only place where project rules may differ from the template. Created only when one of those is needed, only from the project plan or the user (never to work around a rule), or when the template itself directs an entry (the temporary `## App reset` override). An explicit SPEC.md override wins over AI.md within its stated scope; AI.md wins over global CLAUDE.md. | Yes — only when adding or changing rule overrides |
| **IDEA.md** | THE WHAT — project intent, goal, and constraints only. Never the HOW. Three required sections (see below). Its non-goals only scope optional capabilities; they never relax AI.md baseline rules. | Yes |
| **TODO.AI.md** | AI-owned task list. Required when working on more than 2 items. Completed items are REMOVED in the commit that completes them (not marked done and left); rules: `gitcommit_conventions.md` § TODO.AI.md Completion. | Yes |
| **TODO.md** | Human-owned task list; AI **must** mark done when completed (leaving unmarked is misleading), never delete/empty entries | Limited |
| **PLAN.AI.md** | AI-owned implementation plan — delete when the work it describes is fully committed | Yes |
| **PROMPT.md** | Optional, human-owned prompt/instructions file at the project root. AI reads and follows it; never rewrites, deletes or restructures it (writing it needs explicit user approval) | No |
| **PLAN.md** | Human-owned plan; AI **must** mark done when completed, never delete entries or rewrite wholesale | Limited |
| **CLAUDE.md** | Short loader pointing at AI.md and IDEA.md. No project-specific spec or rule content. Mirrored byte-for-byte into `AGENTS.md` (a real file copy, never a symlink), kept in sync. | No |

## Rule hierarchy (highest precedence first)

```
SPEC.md          ← project-specific rule overrides (wins over everything below)
AI.md            ← type template (wins over global)
Global config    ← ~/.claude/ (CLAUDE.md, memory, settings, agents, skills, hooks), ~/.codex/, ~/.agents/ and the like; the fallback for work with no project spec
```

SPEC.md > AI.md > any global configuration. When files conflict, fix the lower-precedence file. `IDEA.md` never overrides any of them.

**The project's spec files outrank every global, user-level or machine-level instruction:**
- **Conflict** — the specification wins (commit format, comment style, directory naming, build method, tool choice, output style, anything), with no question to the user and no blending of the two
- **Silence** — a global rule applies only where the specification says nothing about the subject
- **Never loosens** — a global file never relaxes a requirement of the specification or turns a required step into an optional one
- **Remembered preferences** — a preference from tool memory, a cache or an earlier session is a global rule and follows the same order
- **Not overridden** — the user's own instructions in the current conversation and the confirmation asked before a destructive action
- **Reporting** — a global rule found to contradict the specification is not followed and the global file is never edited from a project session; say so to the user in one line

**If SPEC.md and AI.md conflict, SPEC.md wins — that is its purpose.**
**No SPEC.md (or an empty one): AI.md alone is the authority.** SPEC.md is never created just to log an AI.md defect.
**If AI.md and IDEA.md conflict, AI.md wins. Fix IDEA.md.** Never edit AI.md to match IDEA.md. If the product genuinely needs something AI.md forbids, STOP and ask the user — the answer is a SPEC.md rule override, and IDEA.md then states only the product-level behavior.

**The WHAT/HOW boundary is strict:**
- IDEA.md answers: what is this project, what must it do, what must it never do, what must it be compatible with
- AI.md answers: how to build it, how to structure the code, how to test it, which tools and patterns to use
- If content describes an implementation decision → it belongs in AI.md, not IDEA.md

### AI tool config files (Claude Code, Cursor, Windsurf, Aider, Copilot, Continue, etc.)

All AI tool configs follow the same split: **team config is committed; personal overrides, history, and cache are gitignored.** The canonical example is `.claude/settings.json` (committed) vs `.claude/settings.local.json` (gitignored). The same rule applies to every other tool. The full per-tool table — what to commit and what to ignore — is in `~/.claude/memory/gitignore_conventions.md`.

**New project detection:** if AI.md or IDEA.md is missing → new project. Plan first: create IDEA.md, copy the type template as AI.md, create the CLAUDE.md loader plus its AGENTS.md copy, write PLAN.AI.md and TODO.AI.md before touching code.

**Partial IDEA.md:** if IDEA.md exists but is missing one or more of the three required sections, do not proceed with work — add the missing sections first. Ask the user for the missing information rather than guessing. A partial IDEA.md is treated as absent for the section(s) it is missing.

## IDEA.md required layout (exactly three top-level sections, in this order)

```
## Project description
(Elevator pitch — who, what, why. Free-form prose. What the project IS, not how it works.)

## Project variables
(key: value pairs, lower_snake_case keys. Minimum required: project_name, project_org,
internal_name, internal_org. Add extras as needed: app_name (the display name people see; project_name when absent), official_site,
coverage_minimum (raises the 60% test coverage floor, never lowers it), etc.)

## Business logic
(THE WHAT only — never the HOW. Valid content:
  - Features the project must have
  - Features it must NOT have
  - Compatibility requirements: "must be 100% compatible with X", "must interoperate with Y"
  - Feature parity requirements: "feature 1:1+ with Z" (at least as capable, can exceed)
  - Roles and user types that exist (not how auth is implemented)
  - Constraints and non-negotiables: "must work offline", "must run on single binary"
  - Trust boundaries: what is trusted, what is untrusted
  - Abuse cases and threat actors the project must defend against
  - `### Terminology` (only when the project has words of its own, or narrows a common word): a `Term` | `Meaning` | `Not` table; one concept, one term, used exactly in code, commands, config keys, UI text and docs; it never renames what AI.md names

Invalid in IDEA.md (belongs in AI.md):
  - Data models and schema definitions
  - API route structure
  - Implementation patterns or technology choices
  - Security implementation decisions (how to achieve a security property, not what it must be)
  - Anything describing HOW the project is built)
```

## Placeholder system

Placeholders in AI.md (e.g., `{project_name}`, `{PROJECT_ORG}`) are **reference tokens resolved at runtime from IDEA.md `## Project variables`**. AI.md itself stays read-only — placeholders are NOT substituted into the file at copy time.

| Placeholder | Mutability | On-disk use? |
|-------------|------------|--------------|
| `{project_name}` / `{PROJECT_NAME}` | Mutable (project may rename) | No |
| `{project_org}` / `{PROJECT_ORG}` | Mutable | No |
| `{internal_name}` / `{INTERNAL_NAME}` | **Stable** at first-time setup | Yes — config/data/cache dirs, systemd units |
| `{internal_org}` / `{INTERNAL_ORG}` | **Stable** at first-time setup | Yes — Bundle IDs, package IDs |
| `{maintainer_name}` / `{maintainer_email}` | Optional, from IDEA.md `## Project variables` | No — `{maintainer_name}` defaults to `{project_org}`; `{maintainer_email}` unset means every use omits the email part, nothing is invented |
| `{maintainer_label}` | Derived: `{maintainer_name} <{maintainer_email}>`, or the name alone | No |
| `{distribution_license}` | From IDEA.md; unset = `GPL-3.0-or-later` | No |
| `{plist_name}` | Derived, not stored: `io.github.{internal_org}.{internal_name}` | Yes |

**internal_name and internal_org are set once (initial value = project_name/project_org) and stay stable across ordinary renames. They reset only on an explicit user-directed org/repo rename (update IDEA.md, grep every consumer, migrate on-disk paths and units) or at a fork's first setup (reset to the fork's own `{project_name}`/`{project_org}`); a reset of a shipped project must migrate on-disk identifiers.**

## Template system

**Template rules are scoped.** A claudemgr template binds only projects built from it: its language (Go, Rust, Blood, Android; `docker/` and `mgr/` for image, compose and script repositories) and its shape (`SERVER`, `API`, `HYBRID`, `APPLICATION`). A rule here that names a template key, path or behavior applies only to those projects, never to other languages or project types.

- There are Go, Rust, Android and Blood project templates. When starting a new project, copy the appropriate template as `AI.md`
- The copied `AI.md` is immediately read-only; project-specific values go in `IDEA.md`
- `SPEC.md` is not created at setup — only when a rule must differ, an IDEA.md feature needs a technical contract, or the template directs an entry
- Template updates: re-copy the template over `AI.md` directly (no merge needed — `AI.md` was never modified)

## First-time setup flow

1. Check if IDEA.md exists with all required `## Project variables` entries
2. If not: detect values from directory structure (`basename "$PWD"`, `basename "$(dirname "$PWD")"`) — never guess
3. Confirm with user before writing
4. Create/update IDEA.md; set internal_name = project_name and internal_org = project_org (stable immediately)
5. If an existing CLAUDE.md has real project details, migrate them into IDEA.md; keep CLAUDE.md as a short loader only, and mirror the final root CLAUDE.md into AGENTS.md as a real file copy

## Directory layout

```
{project_name}/
├── src/          # source code (Go, Rust, etc.)
├── app/          # source code (Android/Kotlin)
├── scripts/      # dev and install scripts (always committed)
├── tests/        # test runners and helpers (always committed)
├── deps/         # optional; committed, project-specific support files not
│                 # part of the build/release output itself (e.g. scripts or
│                 # Dockerfiles for building a dependency) — never a cache,
│                 # never temp/output; document its use in README/SPEC/IDEA
│                 # or the dir itself
├── docker/
│   ├── Dockerfile
│   ├── Dockerfile.dev
│   ├── docker-compose.yml
│   └── rootfs/   # files ADDed into image, mirroring Linux FHS
│       ├── etc/
│       └── usr/local/bin/   # entrypoint.sh, etc.
├── AI.md
├── IDEA.md
├── CLAUDE.md
├── AGENTS.md     # real-file copy of CLAUDE.md, never a symlink
└── ...
```

Temp, debug, test output and local build output: `${TMPDIR:-$HOME/.local/tmp}/{project_org}/{internal_name}/` (runs under `runs/{internal_name}-XXXXXX`, binaries under `{go,rust}/bin` and `release`) — never in the checkout, never committed. (`{internal_name}` is the stable on-disk identifier, never `{project_name}` which may change.)

## Task dependency ordering

When a task list has dependencies, execution order must respect them before sequence order.

**Rule:** resolve the dependency graph first; numbered/lettered order is a default tiebreaker only, not an execution mandate.

**Example:** tasks 1, 2, 3 and a, b, c where c→2 and a→2 (c and a must complete before 2):

```
Correct order: 1, a, c, 2, b, 3   (a and c unblock 2; 1 has no deps so runs first)
Wrong order:   1, 2, 3, a, b, c   (2 runs before its prerequisites)
```

**Rules:**
- Before starting any task list, scan for stated dependencies ("X before Y", "requires X", "needs X first")
- Build a mental dependency graph; topological-sort it; use label order only to break ties among tasks at the same depth
- If a dependency is ambiguous, ask before executing — never assume order
- Document the resolved order at the top of TODO.AI.md or PLAN.AI.md when the graph is non-trivial (3+ dependencies)
- A task is only "ready" when all its prerequisites are in a completed state

---

## Compliance schedule (per AI.md)

- Spec files can change mid-session: note size and mtime (`stat -c '%s %Y'`) when reading AI.md, IDEA.md or SPEC.md; before each new request or TODO item, after any pull/merge/stash pop or compaction, and before a commit message, compare and run `git status --porcelain -- AI.md IDEA.md SPEC.md`; re-read only the changed sections
- Session start: read AI.md if starting a new project, returning after a long break, or after context compaction — otherwise load only what the current task requires
- Before each task: read only the parts of the spec directly relevant to what you are about to implement; do not pre-load the whole file speculatively; a part already in context is read again only when its file changed or the context was compacted
- Every 3–5 changes: verify the work against spec by reading only the sections that cover those changes
- Before task completion: check compliance once, for the task's own changes, against the sections they touched
- When uncertain about a spec requirement: read that specific section — never guess, never rely on memory of a prior session

**Hook-enforced, not just advisory:** this closes the gap where the schedule above was previously prose-only and easy to drift from.
- **What's gated:** in any project with an `AI.md` or `SPEC.md` at its root, `spec-guard.sh` (PreToolUse on Write/Edit) blocks edits to project files until `spec-guard-mark.sh` (PostToolUse on Read) has recorded a Read of that project's `AI.md` or `SPEC.md` this session.
- **What's exempt:** meta files (`AI.md`, `IDEA.md`, `SPEC.md`, `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md`, `TODO(.AI).md`, `PLAN(.AI).md`, `.claude/*`, `.git/*`, etc.) — only implementation files are gated.
- **When the marker clears:** `post-compact.sh` clears the marker on every compaction, so the spec must be re-read after each compact before edits resume.

**Existence precedence in the gate:** `AI.md` (THE HOW, primary spec) > `SPEC.md` (rule overrides; gates on its own if `AI.md` is absent too). A project with neither is ungoverned and never gated — including a project that only has a `CLAUDE.md` or `AGENTS.md`, since not every project carries a spec.

**User-directed bypass:** when the user explicitly tells Claude to bypass the spec guard, Claude runs a no-op Bash command with the `SPEC_GUARD_ALLOW=1` prefix as the first word — `SPEC_GUARD_ALLOW=1 true` for the cwd project, or `SPEC_GUARD_ALLOW=1 true /abs/project` for another repo. `spec-guard.sh` (also registered on PreToolUse Bash) records the same session marker a Read of `AI.md` would, so edits to that project proceed for the rest of the session (until the next compaction re-arms the gate). The user's plain instruction is enough; Claude never uses the prefix on its own initiative.

## Language-specific implementation rules

For language-specific build rules, binary naming, Makefile targets, and code conventions see the dedicated files: `~/.claude/memory/go_conventions.md` and `~/.claude/memory/rust_conventions.md`.
