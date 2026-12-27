#!/usr/bin/env bash
# shellcheck shell=bash
# - - - - - - - - - - - - - - - - - - - - - - - - -
##@Version           :  202612131633-git
# @@Author           :  Jason Hempstead
# @@Contact          :  git-admin@casjaysdev.pro
# @@License          :  WTFPL
# @@ReadME           :  no-subagent-gates.sh --help
# @@Copyright        :  Copyright: (c) 2026 Jason Hempstead, Casjays Developments
# @@Created          :  Wednesday, October 07, 2026 12:00 EDT
# @@File             :  no-subagent-gates.sh
# @@Description      :  PreToolUse hook: blocks make and test-runner commands when the top-level agent_id field is present, enforcing "agents never run tests, builds, or gates".
# @@Changelog        :  fish -n counts as a syntax check like bash -n. Project test and lint scripts count as evidence (and test scripts are blocked for subagents): tests/run_tests.sh, docker.sh, incus.sh, virt.sh, e2e.sh, any tests/**/*test*.sh and scripts/**/*test*.sh, a bare ./test.sh, ./tests.sh, ./run_tests.sh, and *lint*.sh under tests/ or scripts/, run directly, through bash/sh, from another directory or behind a wrapper; `bash -n` on one is a syntax check, not a run. Earlier: Recognizes more test runners (jest, vitest, mocha, tox, nox, python -m pytest/unittest, mvn verify, gradle clean test, sbt, lein, meson, bazel, bats, ginkgo, xcodebuild, playwright, cypress, deno/bun) and linters (eslint, prettier --check, tsc --noEmit, biome, mypy, pyright, flake8, pylint, black, isort, revive, gosec, hadolint, yamllint, actionlint, markdownlint, ansible-lint, tflint, terraform validate, sqlfluff, clang-format, dart format, mix dialyzer) as evidence. Gate commands wrapped in docker, podman, nerdctl, incus, lxc, kubectl, ssh, vagrant, multipass, machinectl, sh -c and the like are recognized as test/lint evidence (and, in no-subagent-gates.sh, blocked for subagents): make/go/cargo options before the verb (make -C dir test, go -C dir test, cargo +nightly test) match, and a reader or printer (echo, grep, cat, git, ...) before the match makes it an argument, not a command. Earlier: Also blocks the dockersrc image test pipelines (go-workflow, rust-workflow) and gotestsum from a subagent. Earlier: Also blocks the template test-tier scripts (tests/run_tests.sh, docker.sh, incus.sh, virt.sh, e2e.sh, directly or through bash/sh) and the swift, flutter, dart, composer, rake and bundle exec test runners, matching the language conventions' test targets. Log the caller agent_id, agent_type, and payload keys on every block, to diagnose a main session blocked in error.
# @@TODO             :  None
# @@Other            :  Mirrors no-subagent-commit.sh; the main session owns the test gate, the lint gate, and the commit.
# @@Resource         :  CLAUDE.md - Agent Usage - "Agents never run tests, builds, or gates"
# @@Terminal App     :  no
# @@sudo/root        :  no
# @@Template         :  shell/bash
# - - - - - - - - - - - - - - - - - - - - - - - - -
# shellcheck disable=SC1001,SC1003,SC2001,SC2003,SC2016,SC2031,SC2090,SC2115,SC2120,SC2155,SC2199,SC2229,SC2317,SC2329
# - - - - - - - - - - - - - - - - - - - - - - - - -
VERSION="202612200003-git"
# - - - - - - - - - - - - - - - - - - - - - - - - -
set -uo pipefail
# - - - - - - - - - - - - - - - - - - - - - - - - -

INPUT="$(cat)"
[ -z "$INPUT" ] && exit 0

# Fail-open if python3 is missing — a broken hook exits 0 (no-op) so we never silently block every Bash call.
if ! command -v python3 >/dev/null 2>&1; then
  printf 'no-subagent-gates.sh: required command not found: python3\n' >&2
  exit 0
fi

INPUT_TMPFILE="$(mktemp)"
trap 'rm -f "$INPUT_TMPFILE"' EXIT
printf '%s' "$INPUT" > "$INPUT_TMPFILE"

python3 - "$INPUT_TMPFILE" <<'PYEOF'
import json
import os
import re
import shlex
import sys
import time

try:
    with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as _f:
        raw = _f.read()
    d = json.loads(raw, strict=False)
except Exception:
    sys.exit(0)

if not isinstance(d, dict):
    sys.exit(0)

for _field in ("tool_input", "tool_response"):
    if _field in d and not isinstance(d[_field], dict):
        d[_field] = {}

for _obj in (d, d.get("tool_input") or {}, d.get("tool_response") or {}):
    for _key in ("command", "file_path", "cwd", "session_id", "transcript_path",
                 "content", "new_string", "old_string", "pattern", "path",
                 "agent_type", "last_assistant_message"):
        if _key in _obj and not isinstance(_obj[_key], str):
            _obj[_key] = ""

if d.get("tool_name", "") != "Bash":
    sys.exit(0)

# agent_id is present only on tool calls made from inside a subagent —
# absent for the main session. No agent_id -> not our concern.
if not d.get("agent_id", ""):
    sys.exit(0)

cmd = d.get("tool_input", {}).get("command", "") or ""
if not cmd:
    sys.exit(0)

HEREDOC_SHELLS = {"bash", "sh", "zsh", "dash", "ksh", "mksh", "ash"}
HEREDOC_CONTAINER_TOOLS = {"docker", "docker-compose", "podman", "podman-compose",
                           "kubectl", "incus", "lxc", "machinectl", "systemd-nspawn",
                           "vagrant", "multipass", "distrobox", "toolbox", "virsh",
                           "nsenter", "chroot"}
# Prefix commands that only launch another command, with the options of each that
# take a separate value (so `sudo -u builder podman ...` still reaches `podman`).
# The number is the count of positional arguments the prefix consumes first
# (`timeout 600 cmd`, `flock file cmd`).
WRAPPER_PREFIXES = {
    "command": ("", 0), "env": ("uCS", 0), "exec": ("a", 0), "nohup": ("", 0),
    "time": ("fo", 0), "sudo": ("ugChpCDRTU", 0), "doas": ("uC", 0),
    "timeout": ("sk", 1), "nice": ("n", 0), "ionice": ("cnp", 0), "stdbuf": ("ioe", 0),
    "setsid": ("", 0), "flock": ("wE", 1), "unbuffer": ("", 0), "chrt": ("", 0),
}
# Everything that runs a command inside another environment: containers, VMs,
# remote hosts and namespaces. A gate behind any of them is still a gate.
CONTAINER_HEADS = {
    "docker", "docker-compose", "podman", "podman-compose", "nerdctl", "finch", "buildah",
    "incus", "lxc", "lxd", "kubectl", "oc", "nsenter", "chroot", "distrobox", "toolbox",
    "machinectl", "systemd-nspawn", "vagrant", "multipass", "limactl", "lima", "ssh",
    "virsh", "virt-customize", "ctr", "crictl", "runc", "apptainer", "singularity",
    "lxd.lxc", "lxc-attach", "lxc-execute", "systemd-run", "pct", "qm", "colima", "orb", "orbctl",
    "devcontainer", "gcloud", "sshpass", "mosh", "su", "runuser", "nix-shell", "nix",
    "earthly", "dagger", "act", "unshare", "bwrap", "firejail", "proot", "fakeroot", "scl",
    "flatpak", "capsh", "jailer", "firecracker", "qemu-system-x86_64", "qemu-system-aarch64",
}
# Readers and printers: a gate command that only appears as their argument is data.
INERT_HEADS = {
    "echo", "printf", "cat", "grep", "egrep", "fgrep", "rg", "less", "more", "head", "tail",
    "sed", "awk", "man", "which", "type", "whereis", "ls", "find", "jq", "wc", "diff", "git",
}
BARE_RUNNERS = {"make", "gmake", "pytest", "py.test", "rspec", "phpunit", "ctest", "nosetests", "tox",
                "nox", "jest", "vitest", "mocha", "ginkgo", "bats", "busted"}
JS_RUNNERS = {"npm", "yarn", "pnpm", "bun"}
# The template test tiers (tests/run_tests.sh basic tier, incus.sh, virt.sh,
# e2e.sh, docker.sh): developer-initiated runs that start containers or VMs, so
# a subagent never launches them any more than it runs make test.
# Any project test script counts, not only the tiers: tests/**/*test*.sh,
# scripts/**/*test*.sh and a bare test.sh / tests.sh / run_tests.sh.
TIER_SCRIPT_RE = re.compile(
    r"(^|/)tests?/([\w.@-]+/)*(run_tests?|docker|incus|virt|e2e|e2e[-_][\w-]+|[\w-]*test[\w-]*)\.sh$"
    r"|(^|/)scripts?/([\w.@-]+/)*[\w-]*test[\w-]*\.sh$"
    r"|^(\./)?(run_)?tests?\.sh$"
)
SHELL_HEADS = {"bash", "sh", "zsh", "dash", "ksh", "fish"}


def strip_heredoc_bodies(text):
    # Non-shell heredoc bodies are data, not commands - drop them before scanning
    # so a cat/tee/python3 heredoc that merely MENTIONS a blocked command is not a
    # false positive. Bodies fed to a host shell stay fully scanned. Fails open to
    # the original text on any parse error so scanning never silently weakens.
    try:
        out = []
        lines = text.split("\n")
        i = 0
        while i < len(lines):
            line = lines[i]
            out.append(line)
            delims = []
            risky_line = bool(re.search(r"\||\$\(|`", line))
            for m in re.finditer(r"(?<!<)<<(?!<)-?\s*(['\"]?)(\w+)\1", line):
                if risky_line:
                    continue
                head = {t.rsplit("/", 1)[-1].lstrip("\\") for t in line[: m.start()].split()}
                if head & HEREDOC_CONTAINER_TOOLS or not (head & HEREDOC_SHELLS):
                    delims.append(m.group(2))
            i += 1
            for delim in delims:
                while i < len(lines):
                    if lines[i].strip() == delim:
                        out.append(lines[i])
                        i += 1
                        break
                    i += 1
        return "\n".join(out)
    except Exception:
        return text


cmd = strip_heredoc_bodies(cmd)

# Cheap pre-filter: nothing resembling a gate command anywhere -> allow.
GATE_WORD_RE = (
    r"\b(make|gmake|pytest|py\.test|rspec|phpunit|ctest|nosetests|tox|test|nextest|clippy|go-workflow|rust-workflow|gotestsum|mvn|gradle|dotnet|mix"
    r"|swift|flutter|dart|composer|rake|bundle|jest|vitest|mocha|nox|ginkgo|bats|busted|deno|sbt|lein|meson|bazel|bazelisk|stack|cabal|dune|crystal|xcodebuild|playwright|cypress|python3?(\.\d+)?)\b|tests?/|scripts?/|[\w-]*test[\w-]*\.sh"
)
if not re.search(GATE_WORD_RE, cmd):
    sys.exit(0)


def has_pair(tokens, first, seconds):
    # True when `first` is directly followed by one of `seconds` (flags between
    # them are skipped so `go -C dir test` and `cargo +nightly test` still match).
    for idx, tok in enumerate(tokens):
        if tok != first:
            continue
        skip_value = False
        for nxt in tokens[idx + 1:idx + 7]:
            if skip_value:
                skip_value = False
                continue
            if nxt in ("-C", "-f"):
                skip_value = True
                continue
            if nxt.startswith("-") or nxt.startswith("+"):
                continue
            if nxt in seconds:
                return True
            break
    return False


def is_gate(tokens):
    # Expects argv of one sub-command with wrapper/env prefixes already stripped.
    if not tokens:
        return False
    head = tokens[0].rsplit("/", 1)[-1]
    if head in BARE_RUNNERS:
        return True
    if TIER_SCRIPT_RE.search(tokens[0]):
        return True
    if head in SHELL_HEADS and "-n" not in tokens[1:3] and any(TIER_SCRIPT_RE.search(t) for t in tokens[1:3]):
        return True
    if head in ("go-workflow", "rust-workflow", "gotestsum"):
        return True
    if head in ("swift", "flutter", "dart", "composer", "rake", "deno", "sbt", "lein", "meson",
                "bazel", "bazelisk", "stack", "cabal", "dune", "crystal"):
        return has_pair(tokens, head, {"test", "runtest", "spec"})
    if head in ("python", "python3") or re.match(r"^python3\.\d+$", head):
        return has_pair(tokens, "-m", {"pytest", "unittest"})
    if head == "xcodebuild":
        return "test" in tokens[1:] or "test-without-building" in tokens[1:]
    if head in ("playwright", "cypress"):
        return has_pair(tokens, head, {"test", "run"})
    if head == "bundle":
        return has_pair(tokens, "bundle", {"exec"}) and any(
            t.rsplit("/", 1)[-1] in ("rspec", "rake") for t in tokens[1:6]
        )
    if head == "go":
        return has_pair(tokens, "go", {"test"})
    if head == "blood":
        return has_pair(tokens, "blood", {"test", "lint", "check"})
    if head == "cargo":
        return has_pair(tokens, "cargo", {"test", "nextest", "clippy"})
    if head in JS_RUNNERS:
        if has_pair(tokens, head, {"test", "t", "tst"}):
            return True
        if has_pair(tokens, head, {"run", "run-script"}):
            idx = tokens.index(head)
            rest = [t for t in tokens[idx + 1:] if not t.startswith("-")]
            return len(rest) >= 2 and re.match(r"^(test|lint|build|check)(:|$)", rest[1]) is not None
        return False
    if head == "mvn" or head == "mvnw":
        return any(t in ("test", "verify", "install") for t in tokens[1:])
    if head in ("gradle", "gradlew"):
        return any(t in ("test", "check", "build") for t in tokens[1:])
    if head == "dotnet":
        return has_pair(tokens, "dotnet", {"test"})
    if head == "mix":
        return has_pair(tokens, "mix", {"test"})
    if head in SHELL_HEADS:
        # sh -c 'make test', bash -lc "go test ./...": the quoted payload is the command.
        for idx, tok in enumerate(tokens[1:-1], 1):
            if tok.startswith("-") and not tok.startswith("--") and "c" in tok[1:]:
                return text_has_gate(tokens[idx + 1])
    if head in CONTAINER_HEADS:
        # docker/podman/incus/kubectl/ssh/... run or exec ... make test, go test, etc:
        # the gate runs in another environment but is still a gate the subagent
        # launched. A reader or printer before it makes it an argument, not a command.
        rest = tokens[1:]
        for idx, tok in enumerate(rest):
            base = tok.rsplit("/", 1)[-1]
            if base in INERT_HEADS:
                return False
            if base in BARE_RUNNERS or TIER_SCRIPT_RE.search(tok):
                return True
            if base in ("go-workflow", "rust-workflow", "gotestsum"):
                return True
            if re.search(r"\s", tok) and text_has_gate(tok):
                return True
            # Any other runner behind the wrapper: judge it by its own command line
            # (npm/pnpm run test, python -m unittest, mvn clean verify, ./gradlew clean test).
            if base not in CONTAINER_HEADS and base not in WRAPPER_PREFIXES and is_gate(rest[idx:]):
                return True
            if base.startswith("+") and "test" in base:
                return True
    return False


def strip_prefixes(tokens):
    # Drop wrapper/alias-bypass prefixes, their options and env assignments (any
    # case): \make, command make, env [KEY=VAL...] make, sudo -u x make,
    # timeout 600 make, KEY=VAL make.
    clean = []
    idx = 0
    while idx < len(tokens):
        tok = tokens[idx]
        base = tok.lstrip("\\").rsplit("/", 1)[-1]
        if base in WRAPPER_PREFIXES:
            valopts, positionals = WRAPPER_PREFIXES[base]
            idx += 1
            while idx < len(tokens):
                nxt = tokens[idx]
                if nxt.startswith("-") and len(nxt) > 1:
                    flag = nxt.lstrip("-")
                    idx += 2 if (nxt.startswith("-") and not nxt.startswith("--")
                                 and len(flag) == 1 and flag in valopts) else 1
                elif re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", nxt):
                    idx += 1
                elif positionals > 0:
                    positionals -= 1
                    idx += 1
                else:
                    break
            continue
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tok):
            idx += 1
            continue
        break
    for tok in tokens[idx:]:
        clean.append(tok.lstrip("\\"))
    return clean


def text_has_gate(text):
    # A quoted shell payload (sh -c '...', ssh host '...', vagrant ssh -c '...').
    for sub in re.split(r"[\n;]|&&|\|\||[|&]", text):
        sub = sub.strip()
        if not sub:
            continue
        try:
            toks = shlex.split(sub)
        except ValueError:
            toks = sub.split()
        if is_gate(strip_prefixes(toks)):
            return True
    return False


found = ""
for sub in re.split(r"[\n;]|&&|\|\||[|&]", cmd):
    sub = sub.strip()
    if not sub:
        continue
    try:
        tokens = shlex.split(sub)
    except ValueError:
        tokens = sub.split()

    clean = strip_prefixes(tokens)

    if is_gate(clean):
        found = " ".join(clean[:4])
        break

if not found:
    sys.exit(0)

# Record who was blocked so a wrongly blocked main session can be diagnosed from the log.
try:
    log_dir = os.path.join(os.environ.get("TMPDIR") or "/tmp", "claude-hooks", "no-subagent-gates")
    os.makedirs(log_dir, exist_ok=True)
    log_name = re.sub(r"[^A-Za-z0-9_.-]", "_", d.get("session_id", "") or "unknown") + ".log"
    with open(os.path.join(log_dir, log_name), "a", encoding="utf-8") as lf:
        lf.write(json.dumps({
            "ts": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
            "agent_id": d.get("agent_id", ""),
            "agent_type": d.get("agent_type", ""),
            "permission_mode": d.get("permission_mode", ""),
            "cwd": d.get("cwd", ""),
            "payload_keys": sorted(d.keys()),
            "matched": found,
            "command": (d.get("tool_input", {}).get("command", "") or "")[:200],
        }) + "\n")
except Exception:
    pass

agent_type = d.get("agent_type", "") or "unknown"
msg = (
    f"BLOCKED: subagents never run make, tests, or build/lint gates (agent_type: {agent_type}).\n"
    f"Command: {found}\n\n"
    "Edit the files in your scope and report back — the main session runs\n"
    "the test gate and lint gate once, after reviewing the whole diff.\n\n"
    "See CLAUDE.md's Agent Usage section: \"Agents never run tests, builds, or gates\"."
)
print(msg)
sys.stderr.write(msg + "\n")
sys.exit(2)
PYEOF
