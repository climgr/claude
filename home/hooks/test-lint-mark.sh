#!/usr/bin/env bash
# shellcheck shell=bash
# - - - - - - - - - - - - - - - - - - - - - - - - -
##@Version           :  202612131633-git
# @@Author           :  Jason Hempstead
# @@Contact          :  git-admin@casjaysdev.pro
# @@License          :  WTFPL
# @@ReadME           :  test-lint-mark.sh --help
# @@Copyright        :  Copyright: (c) 2026 Jason Hempstead, Casjays Developments
# @@Created          :  Sunday, August 30, 2026 22:00 EDT
# @@File             :  test-lint-mark.sh
# @@Description      :  PostToolUse Bash hook: records per session/project that a test-gate or lint-gate command exited 0, pairing with enforce-test-lint-gate.sh.
# @@Changelog        :  fish -n counts as a syntax check like bash -n. Project test and lint scripts count as evidence (and test scripts are blocked for subagents): tests/run_tests.sh, docker.sh, incus.sh, virt.sh, e2e.sh, any tests/**/*test*.sh and scripts/**/*test*.sh, a bare ./test.sh, ./tests.sh, ./run_tests.sh, and *lint*.sh under tests/ or scripts/, run directly, through bash/sh, from another directory or behind a wrapper; `bash -n` on one is a syntax check, not a run. Earlier: Recognizes more test runners (jest, vitest, mocha, tox, nox, python -m pytest/unittest, mvn verify, gradle clean test, sbt, lein, meson, bazel, bats, ginkgo, xcodebuild, playwright, cypress, deno/bun) and linters (eslint, prettier --check, tsc --noEmit, biome, mypy, pyright, flake8, pylint, black, isort, revive, gosec, hadolint, yamllint, actionlint, markdownlint, ansible-lint, tflint, terraform validate, sqlfluff, clang-format, dart format, mix dialyzer) as evidence. Gate commands wrapped in docker, podman, nerdctl, incus, lxc, kubectl, ssh, vagrant, multipass, machinectl, sh -c and the like are recognized as test/lint evidence (and, in no-subagent-gates.sh, blocked for subagents): make/go/cargo options before the verb (make -C dir test, go -C dir test, cargo +nightly test) match, and a reader or printer (echo, grep, cat, git, ...) before the match makes it an argument, not a command. Earlier: Honors the custom dockersrc go/rust image commands (go-workflow, rust-workflow, gotestsum, cargo nextest run) and the claudemgr template gate commands (staticcheck, golangci-lint run, go vet, gofmt -l, cargo clippy, cargo fmt --check, shellcheck, shfmt -d, ktlint, detekt) as test/lint evidence. Earlier: Evidence matching is now segment-aware (a command that only echoes/greps/prints a gate command no longer counts), `make lint` counts as lint evidence for non-Go/Rust projects (their *_conventions.md lint target; Go/Rust keep the lint-agent gate), and every marker line carries the epoch so the gate can reject evidence older than the last code change. Earlier: Fixed a bug where this hook never wrote a marker for any command, pass or fail: the success check read a nonexistent .tool_response.exit_code field, which jq always defaulted to 1 via `// 1`. Replaced with a check of whether tool_response is an object (success) vs. a bare error string (nonzero exit) — the field Bash's tool_response actually carries, confirmed live. Previously test/lint patterns and the script-collection manifest disqualifier list were expanded to also recognize Kotlin/Gradle, Java/Maven, Ruby, PHP, Swift, Dart/Flutter, C/C++, .NET, and Elixir — kept in sync with enforce-test-lint-gate.sh's MANIFESTS/TEST_CMD_RE/LINT_CMD_RE.
# @@TODO             :  None
# @@Other              :  Only marks when tool_response is an object and interrupted == false — a failed or timed-out run must never count as passing.
# @@Resource         :  CLAUDE.md - Commit Workflow (Test gate, Lint gate), home/hooks/spec-guard-mark.sh
# @@Terminal App     :  no
# @@sudo/root        :  no
# @@Template         :  shell/bash
# - - - - - - - - - - - - - - - - - - - - - - - - -
# shellcheck disable=SC1001,SC1003,SC2001,SC2003,SC2016,SC2031,SC2090,SC2115,SC2120,SC2155,SC2199,SC2229,SC2317,SC2329
# - - - - - - - - - - - - - - - - - - - - - - - - -
VERSION="202612200003-git"
# - - - - - - - - - - - - - - - - - - - - - - - - -
set -euo pipefail

# Fail open when jq is missing — a broken hook must never crash the tool run
if ! command -v jq >/dev/null 2>&1; then
  printf 'test-lint-mark.sh: jq not found — test/lint mark disabled\n' >&2
  exit 0
fi

# $(cat) is required here — hook stdin is a socket; $(</dev/stdin) re-opens it and fails with ENXIO
TEST_LINT_MARK_INPUT="$(cat)"

# Fail open on an empty, malformed, or non-object payload. Without this, jq
# exits 4/5 and `set -e` propagates that code, which Claude Code surfaces as a
# "hook error" instead of the silent no-op Part 6 requires on a parse failure.
if ! printf '%s' "$TEST_LINT_MARK_INPUT" | jq -e 'type == "object"' >/dev/null 2>&1; then
  exit 0
fi

TEST_LINT_MARK_TOOL=$(printf '%s' "$TEST_LINT_MARK_INPUT" | jq -r 'try (.tool_name) catch "" // ""')
[ "$TEST_LINT_MARK_TOOL" = "Bash" ] || exit 0

# Bash's tool_response has no exit_code field at all (confirmed against live
# transcript data and by triggering a real nonzero-exit command): on success
# it's an object {stdout, stderr, interrupted, isImage, ...}; on a nonzero
# exit it's a bare string like "Error: Exit code 7". A prior version of this
# check read .tool_response.exit_code, which is always absent, so it always
# fell through jq's `// 1` default and the gate below never once matched —
# no marker was ever written, on any command, pass or fail. Object-vs-string
# is the actual, reliable success signal.
TEST_LINT_MARK_RESPONSE_TYPE=$(printf '%s' "$TEST_LINT_MARK_INPUT" | jq -r '(.tool_response | type) // "null"')
[ "$TEST_LINT_MARK_RESPONSE_TYPE" = "object" ] || exit 0
TEST_LINT_MARK_INTERRUPTED=$(printf '%s' "$TEST_LINT_MARK_INPUT" | jq -r 'try (.tool_response.interrupted) catch false // false')
[ "$TEST_LINT_MARK_INTERRUPTED" = "false" ] || exit 0

TEST_LINT_MARK_CMD=$(printf '%s' "$TEST_LINT_MARK_INPUT" | jq -r 'try (.tool_input.command) catch "" // ""')
TEST_LINT_MARK_CWD=$(printf '%s' "$TEST_LINT_MARK_INPUT" | jq -r 'try (.cwd) catch "" // ""')
TEST_LINT_MARK_SESSION_ID=$(printf '%s' "$TEST_LINT_MARK_INPUT" | jq -r 'try (.session_id) catch "" // ""')
[ -z "$TEST_LINT_MARK_CMD" ] && exit 0
[ -z "$TEST_LINT_MARK_SESSION_ID" ] && exit 0

# __test_lint_mark_matches <regex> <command> — succeeds when any command
# segment (split on && || ; |) matches the regex with no reader/printer (echo,
# grep, cat, ...) in front of the match, so a command that merely mentions a
# gate command is never evidence that the gate ran. The regex is unanchored on
# purpose: a gate wrapped in docker, podman, incus, kubectl, ssh, sh -c and the
# like still counts, while `docker run img echo go test` and
# `incus exec c -- grep "make test" f` (a reader before the match) do not.
__test_lint_mark_matches() {
  local re="$1" cmd="$2" seg hit off before word syntax_flag shell_seen
  while IFS= read -r seg; do
    seg="${seg#"${seg%%[![:space:]]*}"}"
    [ -z "$seg" ] && continue
    hit="$(printf '%s' "$seg" | grep -boE -m1 -- "$re" | head -n1)" || true
    [ -z "$hit" ] && continue
    off="${hit%%:*}"
    before="${seg:0:off}"
    syntax_flag=0
    shell_seen=0
    for word in $before; do
      word="${word//[\"\']/}"
      word="${word##*/}"
      case "$word" in
        echo|printf|cat|grep|egrep|fgrep|rg|less|more|head|tail|sed|awk|man|which|type|whereis|ls|find|jq|wc|diff|git) continue 2 ;;
        shellcheck|shfmt|chmod|chown|stat|file|cp|mv|rm|touch|vim|vi|nano|bat|realpath|dirname|basename|readlink|test|\[) continue 2 ;;
        -n) syntax_flag=1 ;;
        bash|sh|zsh|dash|ksh|fish) shell_seen=1 ;;
      esac
    done
    # `bash -n tests/test.sh` checks syntax; it does not run the script.
    [ "$syntax_flag" = "1" ] && [ "$shell_seen" = "1" ] && continue
    return 0
  done < <(printf '%s\n' "$cmd" | sed -E 's/(&&|\|\||;|\|)/\n/g')
  return 1
}

# Options a gate command may carry before its verb, so `make -C dir test`,
# `make -j4 test`, `go -C dir test` and `cargo +nightly test` still match on the
# host or behind a wrapper. Must stay in sync with enforce-test-lint-gate.sh.
TEST_LINT_MARK_MAKE_OPTS='([[:space:]]+(-[CfjIoW][[:space:]]*[^[:space:]]+|-[A-Za-z]+|--[A-Za-z][A-Za-z-]*(=[^[:space:]]+)?|[A-Za-z0-9_]+=[^[:space:]]+))*'
TEST_LINT_MARK_GO_OPTS='([[:space:]]+-C[=[:space:]][^[:space:]]+)?'
TEST_LINT_MARK_CARGO_OPTS='([[:space:]]+(\+[^[:space:]]+|-[A-Za-z-]+(=[^[:space:]]+)?))*'

TEST_LINT_MARK_IS_TEST=0
TEST_LINT_MARK_IS_LINT=0
TEST_LINT_MARK_IS_BASHN=0
TEST_LINT_MARK_IS_MAKELINT=0
TEST_LINT_MARK_TEST_RE="\\bmake${TEST_LINT_MARK_MAKE_OPTS}[[:space:]]+test\\b|\\bgo${TEST_LINT_MARK_GO_OPTS}[[:space:]]+test\\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\\bcargo${TEST_LINT_MARK_CARGO_OPTS}[[:space:]]+test\\b|\\bpytest\\b|\\bblood[[:space:]]+test\\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\bnpm[[:space:]]+(run[[:space:]]+)?test\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\\bmake${TEST_LINT_MARK_MAKE_OPTS}[[:space:]]+check\\b"
# Must stay in sync with enforce-test-lint-gate.sh's TEST_CMD_RE.
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\bgradle[[:space:]]+test\b|\./gradlew[[:space:]]+test\b|\bmvn[[:space:]]+test\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\brspec\b|\bbundle[[:space:]]+exec[[:space:]]+rspec\b|\brake[[:space:]]+test\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\bphpunit\b|\bcomposer[[:space:]]+test\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\bswift[[:space:]]+test\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\bflutter[[:space:]]+test\b|\bdart[[:space:]]+test\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\bctest\b|\bdotnet[[:space:]]+test\b|\bmix[[:space:]]+test\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\bgo-workflow\b|\brust-workflow\b|\bgotestsum\b|\\bcargo${TEST_LINT_MARK_CARGO_OPTS}[[:space:]]+nextest[[:space:]]+run\\b"
# JS/TS runners, Python runners, JVM phases, and native/other build-system test verbs.
# Must stay in sync with enforce-test-lint-gate.sh's TEST_CMD_RE.
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\\b(yarn|pnpm|bun)[[:space:]]+(run[[:space:]]+)?test\\b|\\b(jest|vitest|mocha)\\b|\\bplaywright[[:space:]]+test\\b|\\bcypress[[:space:]]+run\\b|\\bdeno[[:space:]]+test\\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\\b(tox|nox)\\b|\\bpython3?[[:space:]]+-m[[:space:]]+(pytest|unittest)\\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\\bmvnw?([[:space:]]+[^[:space:]]+)*[[:space:]]+(test|verify)\\b|\\b(gradle|gradlew|\\./gradlew)([[:space:]]+(clean|-[^[:space:]]+))*[[:space:]]+test\\b|\\bsbt[[:space:]]+test\\b|\\blein[[:space:]]+test\\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|\\bmeson[[:space:]]+test\\b|\\bbazel[[:space:]]+test\\b|\\bxcodebuild\\b[^|;&]*\\btest\\b|\\bginkgo\\b|\\bbats\\b|\\bbusted\\b"
# Project test scripts: tests/run_tests.sh, docker.sh, incus.sh, virt.sh, e2e.sh, any
# tests/**/*test*.sh, scripts/**/*test*.sh, and a bare ./test.sh, ./tests.sh, ./run_tests.sh.
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|(^|[[:space:]'\"=])([^[:space:]'\"|;&]*/)?tests?/([A-Za-z0-9_.@-]+/)*(run_tests?|docker|incus|virt|e2e|e2e[-_][A-Za-z0-9_-]+|[A-Za-z0-9_-]*test[A-Za-z0-9_-]*)\\.sh\\b"
TEST_LINT_MARK_TEST_RE="${TEST_LINT_MARK_TEST_RE}|(^|[[:space:]'\"=])([^[:space:]'\"|;&]*/)?scripts?/([A-Za-z0-9_.@-]+/)*[A-Za-z0-9_-]*test[A-Za-z0-9_-]*\\.sh\\b|(^|[[:space:]'\"=])(\\./)?(run_)?tests?\\.sh\\b"
__test_lint_mark_matches "$TEST_LINT_MARK_TEST_RE" "$TEST_LINT_MARK_CMD" && TEST_LINT_MARK_IS_TEST=1
__test_lint_mark_matches '\bbash[[:space:]]+-n\b' "$TEST_LINT_MARK_CMD" && TEST_LINT_MARK_IS_BASHN=1
# Lint gates: script-lint/go-lint/rust-lint agents (shell/Go/Rust), `npm run
# lint` (node_typescript_conventions.md's Node/TS gate, `npx eslint` as its
# direct form), `ruff check` / `ruff format --check` (python_conventions.md's
# Python gate), `make check` (claudemgr/android's APPLICATION.md gate —
# compile + ktlint/detekt lint + JVM unit tests in one Docker-run command;
# ktlint/detekt are never invoked directly on the host, so there is no
# separate bare-tool pattern to match), and the packaging-type per-format
# linters (project_type_conventions.md's Format matrix). Must stay in sync
# with enforce-test-lint-gate.sh's LINT_CMD_RE.
TEST_LINT_MARK_LINT_RE='\bscript-lint\b|\bgo-lint\b|\brust-lint\b'
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bnpm[[:space:]]+run[[:space:]]+lint\b|\bnpx[[:space:]]+eslint\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bruff[[:space:]]+check\b|\bruff[[:space:]]+format[[:space:]]+--check\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\bmake${TEST_LINT_MARK_MAKE_OPTS}[[:space:]]+check\\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\blintian\b|\brpmlint\b|\bnamcap\b|\bapkbuild-lint\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bbrew[[:space:]]+(audit|style)\b|\bsnapcraft[[:space:]]+lint\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bflatpak-builder-lint\b|\bappimagelint\b|\bnix[[:space:]]+flake[[:space:]]+check\b|\bstatix\b"
# Kotlin/Gradle, Java/Maven, Ruby, PHP, Swift, Dart/Flutter, C/C++,
# .NET, Elixir — must stay in sync with enforce-test-lint-gate.sh's
# LINT_CMD_RE, and each has its own ~/.claude/memory/{lang}_conventions.md.
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bgradle[[:space:]]+(lint|ktlintCheck|detekt)\b|\./gradlew[[:space:]]+(lint|ktlintCheck|detekt)\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bmvn[[:space:]]+checkstyle:check\b|\bmvn[[:space:]]+spotbugs:check\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\brubocop\b|\bphpcs\b|\bphp-cs-fixer\b|\bphpstan\b|\bswiftlint\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bflutter[[:space:]]+analyze\b|\bdart[[:space:]]+analyze\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bclang-tidy\b|\bcppcheck\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bdotnet[[:space:]]+format[[:space:]]+--verify-no-changes\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bmix[[:space:]]+credo\b|\bmix[[:space:]]+format[[:space:]]+--check-formatted\b"
# The dockersrc go/rust images' go-workflow/rust-workflow pipelines (fmt, vet or
# clippy, test, build) and the claudemgr template gate commands.
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bgo-workflow\b|\brust-workflow\b|\bgolangci-lint[[:space:]]+run\b|\bstaticcheck\b|\bblood[[:space:]]+(lint|check)\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\bgo${TEST_LINT_MARK_GO_OPTS}[[:space:]]+vet\\b|\\bgofmt[[:space:]]+-l\\b|\\bcargo${TEST_LINT_MARK_CARGO_OPTS}[[:space:]]+clippy\\b|\\bcargo\\b[^|;&]*\\bfmt\\b[^|;&]*--check\\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\bshellcheck\b|\bshfmt[[:space:]]+-d\b|\bktlint\b|\bdetekt\b"
# JS/TS, Python, Go, container/CI/docs/infra and remaining-language lint checks.
# Must stay in sync with enforce-test-lint-gate.sh's LINT_CMD_RE.
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\beslint\\b|\\bprettier\\b[^|;&]*--check\\b|\\btsc\\b[^|;&]*--noEmit\\b|\\bbiome[[:space:]]+(check|lint|ci)\\b|\\boxlint\\b|\\bstylelint\\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\b(yarn|pnpm|bun)[[:space:]]+(run[[:space:]]+)?lint\\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\bmypy\\b|\\bpyright\\b|\\bflake8\\b|\\bpylint\\b|\\bblack\\b[^|;&]*--check\\b|\\bisort\\b[^|;&]*--check(-only)?\\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\brevive\\b|\\bgolint\\b|\\berrcheck\\b|\\bgosec\\b|\\bgofumpt[[:space:]]+-l\\b|\\bgoimports[[:space:]]+-l\\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\bhadolint\\b|\\byamllint\\b|\\bactionlint\\b|\\bmarkdownlint(-cli2)?\\b|\\bbashate\\b|\\bansible-lint\\b|\\btflint\\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\bterraform[[:space:]]+(validate|fmt[[:space:]]+-check)\\b|\\bbuf[[:space:]]+lint\\b|\\bsqlfluff[[:space:]]+lint\\b|\\bluacheck\\b|\\bstylua\\b[^|;&]*--check\\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\bpsalm\\b|\\breek\\b|\\bswiftformat\\b[^|;&]*--lint\\b|\\bclang-format\\b[^|;&]*--dry-run\\b"
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|\\bdart[[:space:]]+format\\b[^|;&]*--(output=none|set-exit-if-changed)\\b|\\bmix[[:space:]]+dialyzer\\b"
# Project lint scripts: any tests|scripts/**/*lint*.sh and a bare ./lint.sh.
TEST_LINT_MARK_LINT_RE="${TEST_LINT_MARK_LINT_RE}|(^|[[:space:]'\"=])([^[:space:]'\"|;&]*/)?(tests?|scripts?)/([A-Za-z0-9_.@-]+/)*[A-Za-z0-9_-]*lint[A-Za-z0-9_-]*\\.sh\\b|(^|[[:space:]'\"=])(\\./)?lint\\.sh\\b"
__test_lint_mark_matches "$TEST_LINT_MARK_LINT_RE" "$TEST_LINT_MARK_CMD" && TEST_LINT_MARK_IS_LINT=1
# `make lint` is the lint target the Node/TS, Python, Kotlin, Java, Ruby, PHP,
# Swift, Dart, C/C++, .NET and Elixir *_conventions.md files define (it runs
# the linters inside Docker). Go, Rust and shell keep the lint-agent gate, so
# `make lint` only counts once the project is known not to be one of those.
__test_lint_mark_matches "\\bmake${TEST_LINT_MARK_MAKE_OPTS}[[:space:]]+lint\\b" "$TEST_LINT_MARK_CMD" && TEST_LINT_MARK_IS_MAKELINT=1

[ "$TEST_LINT_MARK_IS_TEST" = "1" ] || [ "$TEST_LINT_MARK_IS_BASHN" = "1" ] || [ "$TEST_LINT_MARK_IS_LINT" = "1" ] || [ "$TEST_LINT_MARK_IS_MAKELINT" = "1" ] || exit 0

TEST_LINT_MARK_PROJECT=$(git -C "${TEST_LINT_MARK_CWD:-.}" rev-parse --show-toplevel 2>/dev/null) \
  || TEST_LINT_MARK_PROJECT="$TEST_LINT_MARK_CWD"
[ -z "$TEST_LINT_MARK_PROJECT" ] && exit 0
# Normalize the same way enforce-test-lint-gate.sh's reader normalizes its
# --dir lookup key (Python os.path.realpath) — without this, a marker
# written under a symlinked/un-normalized path never matches the reader's
# realpath'd key and the gate falsely reports the test/lint gate as unrun.
TEST_LINT_MARK_PROJECT=$(realpath -- "$TEST_LINT_MARK_PROJECT" 2>/dev/null) || :

if [ "$TEST_LINT_MARK_IS_MAKELINT" = "1" ] && [ ! -f "$TEST_LINT_MARK_PROJECT/go.mod" ] && [ ! -f "$TEST_LINT_MARK_PROJECT/Cargo.toml" ]; then
  TEST_LINT_MARK_IS_LINT=1
fi

# `bash -n` only satisfies the test gate for script-collection projects
# (home/CLAUDE.md's Test gate line) — a project with a real test runner
# (project_type_conventions.md's authoritative manifest set) must not have
# its test gate satisfied by syntax-checking an unrelated script. Must stay
# in sync with enforce-test-lint-gate.sh's MANIFESTS tuple.
if [ "$TEST_LINT_MARK_IS_BASHN" = "1" ] && [ "$TEST_LINT_MARK_IS_TEST" != "1" ]; then
  TEST_LINT_MARK_IS_SCRIPT_COLLECTION=1
  for TEST_LINT_MARK_MANIFEST in \
    go.mod Cargo.toml package.json pyproject.toml \
    build.gradle build.gradle.kts pom.xml \
    Gemfile composer.json Package.swift pubspec.yaml \
    CMakeLists.txt mix.exs; do
    [ -f "$TEST_LINT_MARK_PROJECT/$TEST_LINT_MARK_MANIFEST" ] && TEST_LINT_MARK_IS_SCRIPT_COLLECTION=0 && break
  done
  if [ "$TEST_LINT_MARK_IS_SCRIPT_COLLECTION" = "1" ] \
    && compgen -G "$TEST_LINT_MARK_PROJECT/*.csproj" >/dev/null 2>&1; then
    TEST_LINT_MARK_IS_SCRIPT_COLLECTION=0
  fi
  if [ "$TEST_LINT_MARK_IS_SCRIPT_COLLECTION" = "1" ] \
    && compgen -G "$TEST_LINT_MARK_PROJECT/*.sln" >/dev/null 2>&1; then
    TEST_LINT_MARK_IS_SCRIPT_COLLECTION=0
  fi
  if [ "$TEST_LINT_MARK_IS_SCRIPT_COLLECTION" = "1" ]; then
    TEST_LINT_MARK_IS_TEST=1
  fi
fi
[ "$TEST_LINT_MARK_IS_TEST" = "1" ] || [ "$TEST_LINT_MARK_IS_LINT" = "1" ] || exit 0

# This marker must be a deterministic, reconstructable path so
# enforce-test-lint-gate.sh's reader can look it up again by session_id
# alone. session_id serves as the uniqueness key here. The namespace is
# claude-hooks, not a repo name — these hooks deploy to ~/.claude/hooks
# and run for every project's session, not just this one.
TEST_LINT_MARK_DIR="${TMPDIR:-/tmp}/claude-hooks/test-lint-guard/${TEST_LINT_MARK_SESSION_ID}"
mkdir -p "$TEST_LINT_MARK_DIR"
chmod 700 "${TMPDIR:-/tmp}/claude-hooks/test-lint-guard" "$TEST_LINT_MARK_DIR" 2>/dev/null || true

# Prune marker dirs older than 1 day — scoped only to this tool's own temp namespace
find "${TMPDIR:-/tmp}/claude-hooks/test-lint-guard" -maxdepth 1 -type d -mtime +1 -exec rm -rf -- {} + 2>/dev/null || true

if [ "$TEST_LINT_MARK_IS_TEST" = "1" ]; then
  TEST_LINT_MARK_TEST_MARKER="$TEST_LINT_MARK_DIR/test"
  printf '%s\t%s\n' "$(date +%s)" "$TEST_LINT_MARK_PROJECT" >>"$TEST_LINT_MARK_TEST_MARKER"
fi

if [ "$TEST_LINT_MARK_IS_LINT" = "1" ]; then
  TEST_LINT_MARK_LINT_MARKER="$TEST_LINT_MARK_DIR/lint"
  printf '%s\t%s\n' "$(date +%s)" "$TEST_LINT_MARK_PROJECT" >>"$TEST_LINT_MARK_LINT_MARKER"
fi

exit 0
