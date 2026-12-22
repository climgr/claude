#!/usr/bin/env bash
# shellcheck shell=bash
# - - - - - - - - - - - - - - - - - - - - - - - - -
##@Version           :  202612220001-git
# @@Author           :  {author_name}
# @@License          :  MIT
# @@File             :  run_tests.sh
# @@Description      :  Rule-consistency and hook-payload checks for home/**; run it in a container, never on the host
# @@Changelog        :  Checks stale rule wording across home/** and runs payloads through protect-host.sh and no-forbidden-files.sh
# @@Other            :  Usage: docker run --rm --name claude-XXXXXXXX -v "$PWD:/work:ro" casjaysdev/go:latest bash /work/tests/run_tests.sh
# - - - - - - - - - - - - - - - - - - - - - - - - -
set -uo pipefail

SCRIPT_PATH="${BASH_SOURCE[0]}"
if [[ "${SCRIPT_PATH}" != */* ]]; then SCRIPT_PATH="$(command -v -- "${SCRIPT_PATH}")"; fi
SCRIPT_DIR="$(cd -- "${SCRIPT_PATH%/*}" && pwd -P)"
ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
HOME_DIR="${ROOT}/home"
FAILURES=0

# Exit 69 when a required tool is missing: the checks cannot run here.
for tool in bash grep python3; do
  if ! command -v -- "${tool}" >/dev/null 2>&1; then
    printf 'ERROR: %s is required\n' "${tool}" >&2
    exit 69
  fi
done

__fail() {
  printf 'FAIL: %s\n' "$1" >&2
  FAILURES=$((FAILURES + 1))
}

__pass() { printf 'PASS: %s\n' "$1"; }

# __absent <label> <grep -E pattern>: no match anywhere under home/** is the pass condition.
__absent() {
  local label="$1" pattern="$2" hits
  hits="$(grep -rnE -- "${pattern}" "${HOME_DIR}" 2>/dev/null)"
  if [ -n "${hits}" ]; then
    __fail "${label}"
    printf '%s\n' "${hits}" | cut -c1-200 >&2
  else
    __pass "${label}"
  fi
}

# __present <label> <file> <fixed string>: the string must appear in the file.
__present() {
  if grep -qF -- "$3" "$2" 2>/dev/null; then
    __pass "$1"
  else
    __fail "$1"
  fi
}

# Stable tags accept an optional leading v or V, so a v-only rule is stale wording.
__absent "no v-only stable tag trigger" "tags:[[:space:]]*\\[?'v\\*'|tag 'v\\*'|^[[:space:]]*- 'v\\*'"
__absent "no v-only tag validation text" "expected vX\\.Y\\.Z|grep -qE[^|]*'\\^v\\["
__absent "no v{version} tag naming" "tag v\\{version\\}|the stable \`v\\{version\\}\`|\`v\\{version\\}\` already exists"
# aws-lc-rs is the rustls provider; ring is deprecated and has no ML-KEM.
__absent "no ring pre-approval" "ring. is pre-approved|ring is the pre-approved|openssl-sys., .ring."
# The notification keys are the flat notify.email.* form.
__absent "no old nested SMTP keys" "server\\.notifications\\.email"
# The raw-push exception is documented wherever raw git push is called denied.
__present "CLAUDE.md names the push --delete exception" "${HOME_DIR}/CLAUDE.md" "push --delete"
__present "gitcommit conventions name the push --delete exception" "${HOME_DIR}/memory/gitcommit_conventions.md" "push --delete"
__present "system binary rule is in execution_hierarchy.md" "${HOME_DIR}/memory/execution_hierarchy.md" "System Paths Are Never Written"

# __payload <hook> <tool> <json tool_input>: prints blocked or passed for one hook payload.
__payload() {
  local hook="$1" tool="$2" input="$3"
  HOOK="${HOME_DIR}/hooks/${hook}" TOOL="${tool}" INPUT="${input}" python3 -I - <<'PY'
import json, os, subprocess
payload = {"tool_name": os.environ["TOOL"], "tool_input": json.loads(os.environ["INPUT"]),
           "session_id": "run-tests", "cwd": "/work"}
r = subprocess.run(["bash", os.environ["HOOK"]], input=json.dumps(payload), capture_output=True, text=True)
print("blocked" if (r.returncode == 2 or "BLOCKED" in r.stdout + r.stderr) else "passed")
PY
}

# __expect <hook> <tool> <json> <blocked|passed> <label>
__expect() {
  local got
  got="$(__payload "$1" "$2" "$3")"
  if [ "${got}" = "$4" ]; then __pass "$5"; else __fail "$5 (got ${got}, want $4)"; fi
}

# Path text is assembled from pieces so this file itself never names a protected path in one token.
BIN="/usr/""bin"
SBIN="/usr/""sbin"
for cmd in \
  "curl -L https://example.invalid/x -o ${BIN}/uname" \
  "wget https://example.invalid/x -O ${BIN}/uname" \
  "printf test | tee ${SBIN}/service" \
  "cp ./uname /bin/uname" \
  "cp -t ${BIN} ./uname" \
  "install -m 0755 -t ${BIN} ./uname" \
  "cat > ${BIN}/uname" \
  "cp ./x /boot/vmlinuz" \
  "cp ./x /lib64/libc.so.6" \
  "install -m 0755 ./x /usr/lib/systemd/system/x.service"; do
  json="$(CMD="${cmd}" python3 -I -c 'import json,os;print(json.dumps({"command":os.environ["CMD"]}))')"
  __expect protect-host.sh Bash "${json}" blocked "protect-host blocks: ${cmd}"
done
for cmd in \
  "sudo dnf reinstall coreutils" \
  "curl -L https://example.invalid/x -o /usr/local/bin/tool" \
  "install -m 0755 ./tool \$HOME/.local/bin/tool" \
  "ls ${BIN}"; do
  json="$(CMD="${cmd}" python3 -I -c 'import json,os;print(json.dumps({"command":os.environ["CMD"]}))')"
  __expect protect-host.sh Bash "${json}" passed "protect-host allows: ${cmd}"
done

for path in "${BIN}/uname" "/bin/tool" "${SBIN}/svc"; do
  __expect no-forbidden-files.sh Write "{\"file_path\":\"${path}\",\"content\":\"x\\n\"}" blocked "Write blocked: ${path}"
  __expect no-forbidden-files.sh Edit "{\"file_path\":\"${path}\",\"old_string\":\"a\",\"new_string\":\"b\"}" blocked "Edit blocked: ${path}"
done
__expect no-forbidden-files.sh Write '{"file_path":"/boot/x","content":"x\n"}' blocked "Write blocked: /boot/x"
__expect no-forbidden-files.sh Write '{"file_path":"/usr/lib64/x.so","content":"x\n"}' blocked "Write blocked: /usr/lib64/x.so"
__expect no-forbidden-files.sh Write '{"file_path":"/usr/local/bin/tool","content":"x\n"}' passed "Write allowed: /usr/local/bin/tool"
__expect no-forbidden-files.sh Write '{"file_path":"/work/src/server/static/vendor/lib/a.js","content":"x\n"}' passed "Write allowed: static/vendor asset"
__expect no-forbidden-files.sh Write '{"file_path":"/work/src/vendor/lib/a.go","content":"x\n"}' blocked "Write blocked: src/vendor"

if [ "${FAILURES}" -gt 0 ]; then
  printf 'ERROR: %d check(s) failed\n' "${FAILURES}" >&2
  exit 1
fi
printf 'All checks passed\n'
