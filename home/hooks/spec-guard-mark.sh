#!/usr/bin/env bash
# shellcheck shell=bash
# - - - - - - - - - - - - - - - - - - - - - - - - -
##@Version           :  202612131500-git
# @@Author           :  Jason Hempstead
# @@Contact          :  git-admin@casjaysdev.pro
# @@License          :  WTFPL
# @@ReadME           :  spec-guard-mark.sh --help
# @@Copyright        :  Copyright: (c) 2026 Jason Hempstead, Casjays Developments
# @@Created          :  Monday, July 20, 2026 00:00 EDT
# @@File             :  spec-guard-mark.sh
# @@Description      :  PostToolUse hook: record that AI.md/SPEC.md was read this session, per project (and per subagent), with a content fingerprint
# @@Changelog        :  A subagent's read is recorded under its own agent_id and a sha256 fingerprint of the project's AI.md/SPEC.md is stored beside the marker, so spec-guard.sh can block edits once the spec changed on disk. Earlier: PROMPT.md (the human-owned prompt/instructions file) is a known non-spec root file. Earlier: realpath-normalise the recorded project path so it matches enforce-test-lint-gate.sh's realpath comparison under symlinked checkouts.
# @@TODO             :
# @@Other              :  Pairs with spec-guard.sh (checks this marker) and enforce-test-lint-gate.sh (reuses it for the spec-collection branch).
# @@Resource         :  ~/.claude/memory/project_conventions.md
# - - - - - - - - - - - - - - - - - - - - - - - - -
VERSION="202612131500-git"
# - - - - - - - - - - - - - - - - - - - - - - - - -

set -euo pipefail

# Fail open when jq is missing — a broken hook must never block every Read call
if ! command -v jq >/dev/null 2>&1; then
  printf 'spec-guard-mark.sh: jq not found — spec guard disabled\n' >&2
  exit 0
fi

SPEC_GUARD_MARK_INPUT="$(cat)"

# Fail open on an empty, malformed, or non-object payload. Without this, jq
# exits 4/5 and `set -e` propagates that code, which Claude Code surfaces as a
# "hook error" instead of the silent no-op Part 6 requires on a parse failure.
if ! printf '%s' "$SPEC_GUARD_MARK_INPUT" | jq -e 'type == "object"' >/dev/null 2>&1; then
  exit 0
fi

SPEC_GUARD_MARK_AGENT_ID=$(printf '%s' "$SPEC_GUARD_MARK_INPUT" | jq -r 'try (.agent_id) catch "" // ""' | tr -c 'A-Za-z0-9_\n-' '_')
SPEC_GUARD_MARK_FILE_PATH=$(printf '%s' "$SPEC_GUARD_MARK_INPUT" | jq -r 'try (.tool_input.file_path) catch "" // ""')
SPEC_GUARD_MARK_SESSION_ID=$(printf '%s' "$SPEC_GUARD_MARK_INPUT" | jq -r 'try (.session_id) catch "" // ""')
[ -z "$SPEC_GUARD_MARK_FILE_PATH" ] && exit 0
[ -z "$SPEC_GUARD_MARK_SESSION_ID" ] && exit 0

SPEC_GUARD_MARK_BASENAME="${SPEC_GUARD_MARK_FILE_PATH##*/}"
SPEC_GUARD_MARK_DIRNAME="${SPEC_GUARD_MARK_FILE_PATH%/*}"

SPEC_GUARD_MARK_PROJECT=$(git -C "$SPEC_GUARD_MARK_DIRNAME" rev-parse --show-toplevel 2>/dev/null) \
  || SPEC_GUARD_MARK_PROJECT="$SPEC_GUARD_MARK_DIRNAME"
# Symlink-normalise so the line matches what enforce-test-lint-gate.sh compares
# against (os.path.realpath of the gitcommit --dir target), exactly.
SPEC_GUARD_MARK_PROJECT=$(realpath -- "$SPEC_GUARD_MARK_PROJECT" 2>/dev/null) || :
[ -z "$SPEC_GUARD_MARK_PROJECT" ] && exit 0

# Mark on AI.md or SPEC.md directly - the two files spec-guard.sh gates on.
# Template-repo fallback: a project with neither AI.md nor SPEC.md at its root
# (e.g. claudemgr/{go,rust,android,docker,mgr} - the spec is a root-level *.md
# template file like APPLICATION.md/COMPOSEMGR.md/SCRIPT.md, never named
# AI.md/SPEC.md) marks on any such root-level *.md read instead, excluding the
# well-known non-spec meta filenames.
case "$SPEC_GUARD_MARK_BASENAME" in
  AI.md | SPEC.md) ;;
  README.md)
    # Last-resort substitute: only counts when there is truly nothing else
    # at the project root that could serve as a spec - no AI.md/SPEC.md,
    # and no other non-meta root-level *.md file either. This is the
    # common shape of a minimal deployment repo (e.g. a composemgr/*
    # app repo, which ships only README.md + LICENSE.md) - without this,
    # such a repo could never satisfy enforce-test-lint-gate.sh's
    # spec-collection check at all, no matter what was read, permanently
    # forcing TEST_LINT_GATE_OVERRIDE=1 on every commit. A repo that also
    # has a genuine other spec file (APPLICATION.md, COMPOSEMGR.md, ...)
    # still requires reading that file - README.md never substitutes for it.
    [ "$SPEC_GUARD_MARK_DIRNAME" = "$SPEC_GUARD_MARK_PROJECT" ] || exit 0
    [ ! -f "$SPEC_GUARD_MARK_PROJECT/AI.md" ] || exit 0
    [ ! -f "$SPEC_GUARD_MARK_PROJECT/SPEC.md" ] || exit 0
    for SPEC_GUARD_MARK_CANDIDATE in "$SPEC_GUARD_MARK_PROJECT"/*.md; do
      [ -e "$SPEC_GUARD_MARK_CANDIDATE" ] || continue
      case "${SPEC_GUARD_MARK_CANDIDATE##*/}" in
        README.md | LICENSE.md | CLAUDE.md | IDEA.md | TODO.AI.md | TODO.md | PLAN.AI.md | PLAN.md | PROMPT.md) ;;
        *) exit 0 ;;
      esac
    done
    ;;
  LICENSE.md | CLAUDE.md | IDEA.md | TODO.AI.md | TODO.md | PLAN.AI.md | PLAN.md | PROMPT.md)
    exit 0
    ;;
  *.md)
    [ "$SPEC_GUARD_MARK_DIRNAME" = "$SPEC_GUARD_MARK_PROJECT" ] || exit 0
    [ ! -f "$SPEC_GUARD_MARK_PROJECT/AI.md" ] || exit 0
    [ ! -f "$SPEC_GUARD_MARK_PROJECT/SPEC.md" ] || exit 0
    ;;
  *) exit 0 ;;
esac

SPEC_GUARD_MARK_DIR="${TMPDIR:-/tmp}/claude-hooks/spec-guard/${SPEC_GUARD_MARK_SESSION_ID}"
# A subagent keeps its own marker: it never inherits what the launching session read
[ -n "$SPEC_GUARD_MARK_AGENT_ID" ] && SPEC_GUARD_MARK_DIR="$SPEC_GUARD_MARK_DIR/agents/${SPEC_GUARD_MARK_AGENT_ID}"
mkdir -p "$SPEC_GUARD_MARK_DIR"
chmod 700 "${TMPDIR:-/tmp}/claude-hooks/spec-guard" "$SPEC_GUARD_MARK_DIR" 2>/dev/null || true

# Prune marker dirs older than 1 day — scoped only to this tool's own temp namespace
find "${TMPDIR:-/tmp}/claude-hooks/spec-guard" -maxdepth 1 -type d -mtime +1 -exec rm -rf -- {} + 2>/dev/null || true

SPEC_GUARD_MARK_MARKER="$SPEC_GUARD_MARK_DIR/read"
grep -qxF -- "$SPEC_GUARD_MARK_PROJECT" "$SPEC_GUARD_MARK_MARKER" 2>/dev/null || printf '%s\n' "$SPEC_GUARD_MARK_PROJECT" >>"$SPEC_GUARD_MARK_MARKER"

# Fingerprint of the spec files as read (only for a project that has AI.md or SPEC.md at its root;
# a template repo's root *.md is not a governed spec). Stored as "project<TAB>sha256", one line per
# project, replaced on every read so a re-read after a change records the new content.
if command -v sha256sum >/dev/null 2>&1 && { [ -f "$SPEC_GUARD_MARK_PROJECT/AI.md" ] || [ -f "$SPEC_GUARD_MARK_PROJECT/SPEC.md" ]; }; then
  SPEC_GUARD_MARK_SPECS=()
  for SPEC_GUARD_MARK_SPEC in AI.md SPEC.md; do
    if [ -f "$SPEC_GUARD_MARK_PROJECT/$SPEC_GUARD_MARK_SPEC" ]; then
      SPEC_GUARD_MARK_SPECS+=("$SPEC_GUARD_MARK_PROJECT/$SPEC_GUARD_MARK_SPEC")
    fi
  done
  SPEC_GUARD_MARK_HASH=$(cat -- "${SPEC_GUARD_MARK_SPECS[@]}" 2>/dev/null | sha256sum | cut -d' ' -f1) || SPEC_GUARD_MARK_HASH=""
  if [ -n "$SPEC_GUARD_MARK_HASH" ]; then
    SPEC_GUARD_MARK_FP="$SPEC_GUARD_MARK_DIR/fp"
    {
      awk -F '\t' -v p="$SPEC_GUARD_MARK_PROJECT" '$1 != p' "$SPEC_GUARD_MARK_FP" 2>/dev/null || true
      printf '%s\t%s\n' "$SPEC_GUARD_MARK_PROJECT" "$SPEC_GUARD_MARK_HASH"
    } >"$SPEC_GUARD_MARK_FP.tmp" && mv -f -- "$SPEC_GUARD_MARK_FP.tmp" "$SPEC_GUARD_MARK_FP"
  fi
fi

exit 0
