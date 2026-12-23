#!/usr/bin/env bash
# shellcheck shell=bash
# - - - - - - - - - - - - - - - - - - - - - - - - -
##@Version           :  202612231822-git
# @@Author           :  Jason Hempstead
# @@Contact          :  git-admin@casjaysdev.pro
# @@License          :  WTFPL
# @@ReadME           :  limit-build-cache.sh --help
# @@Copyright        :  Copyright: (c) 2026 Jason Hempstead, Casjays Developments
# @@Created          :  Wednesday, December 23, 2026 00:00 EST
# @@File             :  limit-build-cache.sh
# @@Description      :  PreToolUse hook: blocks docker/podman runs that mount host build caches, and blocks builds while a project cache is at or over its size cap.
# @@Changelog        :  New script
# @@TODO             :  None
# @@Other            :  Only blocks, never deletes. A Makefile with a TRIM_ step or a command that empties the cache is allowed. Fails open when a size cannot be measured.
# @@Resource         :  home/memory/execution_hierarchy.md - Build caches are size-capped
# @@Terminal App     :  no
# @@sudo/root        :  no
# @@Template         :  shell/bash
# - - - - - - - - - - - - - - - - - - - - - - - - -
# shellcheck disable=SC1001,SC1003,SC2001,SC2003,SC2034,SC2016,SC2031,SC2090,SC2115,SC2120,SC2155,SC2199,SC2229,SC2317,SC2329
# - - - - - - - - - - - - - - - - - - - - - - - - -
VERSION="202612231822-git"
# - - - - - - - - - - - - - - - - - - - - - - - - -
set -uo pipefail
# - - - - - - - - - - - - - - - - - - - - - - - - -

INPUT="$(cat)"
[ -z "$INPUT" ] && exit 0

# Fail-open if python3 is missing — a broken hook exits 0 (no-op) so we never silently block every Bash call.
if ! command -v python3 >/dev/null 2>&1; then
  printf 'limit-build-cache.sh: required command not found: python3\n' >&2
  exit 0
fi

INPUT_TMPFILE="$(mktemp)"
trap 'rm -f "$INPUT_TMPFILE"' EXIT
printf '%s' "$INPUT" > "$INPUT_TMPFILE"

python3 - "$INPUT_TMPFILE" <<'PYEOF'
import glob
import json
import os
import re
import shlex
import subprocess
import sys
import time

try:
    with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as _f:
        d = json.loads(_f.read(), strict=False)
    if d.get("tool_name", "") != "Bash":
        sys.exit(0)
    cmd = d["tool_input"].get("command", "")
    cwd = d.get("cwd") or os.getcwd()
except SystemExit:
    raise
except Exception:
    sys.exit(0)

if not isinstance(cmd, str) or not re.search(r"\b(make|docker|podman)\b", cmd):
    sys.exit(0)


def block(msg):
    print(msg)
    sys.stderr.write(msg + "\n")
    sys.exit(2)


# Command substitutions hold pipes and parentheses that would split a segment.
flat = cmd.replace("\\\n", " ")
for _ in range(3):
    flat = re.sub(r"\$\([^()]*\)", "X", flat)
try:
    lex = shlex.shlex(flat.replace("\n", " ; "), posix=True, punctuation_chars=True)
    lex.whitespace_split = True
    tokens = list(lex)
except ValueError:
    sys.exit(0)

segments, current = [], []
for tok in tokens:
    if tok and set(tok) <= set("();<>|&"):
        segments.append(current)
        current = []
    else:
        current.append(tok)
segments.append(current)

home = re.escape(os.environ.get("HOME", "/root").rstrip("/") or "/root")
HOST_CACHE = re.compile(
    r"(?:^|:-)(?:~|\$HOME|\$\{HOME\}|/root|/home/[^/]+|" + home + r")/"
    r"(?:\.cache/(?:go-build|cargo-target|sccache)(?=$|[/}])"
    r"|\.(?:cargo|gradle)(?=$|[/}])"
    r"|go(?=$|\}|/pkg))"
)

WRAPPERS = {"command", "env", "exec", "nohup", "time", "sudo", "doas", "do", "then", "else", "{"}


def strip_prefix(seg):
    i = 0
    while i < len(seg):
        tok = seg[i]
        if tok in WRAPPERS or re.match(r"^[A-Za-z_]\w*=", tok):
            i += 1
        elif tok.rsplit("/", 1)[-1] == "timeout":
            i += 1
            while i < len(seg) and seg[i].startswith("-"):
                i += 2 if seg[i] in ("-k", "-s", "--kill-after", "--signal") else 1
            i += 1
        else:
            break
    return [t.lstrip("\\") if j == 0 else t for j, t in enumerate(seg[i:])]


def volume_sources(args):
    for i, tok in enumerate(args):
        spec = None
        if tok in ("-v", "--volume") and i + 1 < len(args):
            spec = args[i + 1]
        elif tok.startswith("--volume="):
            spec = tok[9:]
        elif tok.startswith("-v") and len(tok) > 2:
            spec = tok[2:]
        if spec is not None:
            yield spec.rsplit(":/", 1)[0]
            continue
        mount = None
        if tok == "--mount" and i + 1 < len(args):
            mount = args[i + 1]
        elif tok.startswith("--mount="):
            mount = tok[8:]
        if mount:
            for part in mount.split(","):
                key, _, value = part.partition("=")
                if key in ("source", "src"):
                    yield value


EMPTIES = re.compile(r"go clean -(?:cache|modcache)|-mindepth 1 -delete|cargo clean|TRIM_|rm -rf [^;&|]*build-cache")

builds = []
where = cwd
for seg in segments:
    argv = strip_prefix(seg)
    if not argv:
        continue
    head = argv[0].rsplit("/", 1)[-1]
    if head == "cd" and len(argv) > 1:
        where = os.path.join(where, os.path.expanduser(argv[1]))
    elif head in ("docker", "podman") and "run" in argv[1:3]:
        for source in volume_sources(argv):
            if HOST_CACHE.search(source):
                block(
                    f"BLOCKED: this container mounts a host build cache: {source}\n\n"
                    "Nothing trims host caches, so they grow until the disk is full.\n"
                    "Mount the project temp directory instead:\n"
                    "  ${TMPDIR:-$HOME/.local/tmp}/{project_org}/{internal_name}/go/{mod,build}\n"
                    "  ${TMPDIR:-$HOME/.local/tmp}/{project_org}/{internal_name}/rust/{cargo,rustup,sccache,target}\n\n"
                    "See execution_hierarchy.md - Build caches are size-capped."
                )
        if any(re.search(r"casjaysdev/(go|rust|android)\b", a) for a in argv) and not EMPTIES.search(cmd):
            builds.append((where, None))
    elif head == "make":
        directory, targets, i = where, [], 1
        while i < len(argv):
            tok = argv[i]
            if tok == "-C" and i + 1 < len(argv):
                directory = os.path.join(where, os.path.expanduser(argv[i + 1]))
                i += 2
                continue
            if tok.startswith("--directory="):
                directory = os.path.join(where, os.path.expanduser(tok[12:]))
            elif tok in ("build", "test", "release"):
                targets.append(tok)
            i += 1
        if targets:
            builds.append((directory, "Makefile"))

if not builds:
    sys.exit(0)


def read(path):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            return handle.read(1 << 20)
    except OSError:
        return ""


def project(directory):
    try:
        top = subprocess.run(["git", "-C", directory, "rev-parse", "--show-toplevel"],
                             capture_output=True, text=True, timeout=2)
        if top.returncode == 0 and top.stdout.strip():
            return top.stdout.strip()
    except Exception:
        pass
    return os.path.abspath(directory)


def cap(name, default):
    try:
        value = int(os.environ.get(name, default))
        return value if value > 0 else default
    except ValueError:
        return default


DEADLINE = time.monotonic() + 8


def size_mb(paths):
    left = DEADLINE - time.monotonic()
    if not paths or left <= 0:
        return 0
    try:
        out = subprocess.run(["du", "-smc", "--"] + paths, capture_output=True, text=True, timeout=left)
        return int(out.stdout.strip().splitlines()[-1].split()[0])
    except Exception:
        return 0


tmp_root = os.environ.get("TMPDIR") or os.path.join(os.environ.get("HOME", "/root"), ".local/tmp")

for directory, kind in builds:
    top = project(directory)
    # A Makefile with its own trim step empties the cache itself; blocking it would block the fix.
    if kind == "Makefile" and "TRIM_" in read(os.path.join(directory, "Makefile")):
        continue
    idea = read(os.path.join(top, "IDEA.md"))
    values = {}
    for key, fallback in (("project_org", os.path.basename(os.path.dirname(top))),
                          ("internal_name", os.path.basename(top))):
        found = re.search(r"(?m)^\s*" + key + r":\s*([A-Za-z0-9._-]+)\s*$", idea)
        values[key] = found.group(1) if found else fallback
    base = os.path.join(tmp_root, values["project_org"], values["internal_name"])
    android = [os.path.join(base, "android/build")] + glob.glob(os.path.join(base, "android/gradle/caches/build-cache-*"))
    checks = (
        ("Go compile cache", [os.path.join(base, "go/build")], cap("GO_BUILD_MAX_MB", 20480),
         "go clean -cache (inside the casjaysdev/go container, with this directory mounted as GOCACHE)"),
        ("Cargo target directory", [os.path.join(base, "rust/target")], cap("CARGO_TARGET_MAX_MB", 40960),
         "find target -mindepth 1 -delete (inside the casjaysdev/rust container, with this directory mounted at /app/target)"),
        ("Android build cache", android, cap("BUILD_MAX_MB", 20480),
         "rm -rf the android/build/* and build-cache-* contents (inside the casjaysdev/android container)"),
    )
    for label, paths, limit, fix in checks:
        existing = [p for p in paths if os.path.isdir(p)]
        used = size_mb(existing)
        if used >= limit:
            block(
                f"BLOCKED: {label} is {used} MB (cap {limit} MB):\n  " + "\n  ".join(existing) + "\n\n"
                f"Empty it first: {fix}\n"
                "or add the TRIM_ step to the Makefile so every run does it.\n\n"
                "See execution_hierarchy.md - Build caches are size-capped."
            )
sys.exit(0)
PYEOF
