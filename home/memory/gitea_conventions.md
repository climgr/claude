---
name: Gitea conventions
description: Gitea-specific conventions for projects — .gitea/workflows/ patterns, act runner, predefined variables, package registry, branch protection, and self-hosted setup. Load only when the project remote resolves to a Gitea instance.
type: user
---

## When to Load

Load this file when `git remote get-url origin` does NOT contain `github.com` or `gitlab.com`, and an API probe to `{host}/api/v1/version` returns a JSON body with a `"version"` field but does NOT return an `X-Forgejo-Version` response header (that header signals Forgejo, not Gitea).

---

## Workflow Location

Gitea uses the same act runner as GitHub Actions. Workflow files live at:

```
.gitea/workflows/ci.yml
.gitea/workflows/release.yml
# only for non-Go/Rust/Android/Blood projects
.gitea/workflows/build-toolchain.yml
```

Syntax is GitHub Actions-compatible with minor differences noted below. All standard CI/CD gates apply identically.

---

## Predefined Variables

Gitea exposes a GitHub-compatible variable set via the act runner:

| Variable | Value |
|----------|-------|
| `${{ github.sha }}` | Full commit SHA |
| `${{ github.ref }}` | Full ref (`refs/heads/main`, `refs/tags/v1.0.0`) |
| `${{ github.ref_name }}` | Short branch or tag name |
| `${{ github.repository }}` | `{owner}/{repo}` |
| `${{ github.repository_owner }}` | Owner login |
| `${{ github.server_url }}` | Instance URL (e.g. `https://gitea.example.com`) |
| `${{ github.token }}` | Short-lived job token (read-only by default) |
| `${{ github.actor }}` | Username who triggered the workflow |
| `${{ github.event_name }}` | `push`, `pull_request`, `schedule`, `workflow_dispatch` |
| `${{ github.workspace }}` | Runner workspace path |

Use `${{ github.* }}`, `GITHUB_ENV` and `GITHUB_OUTPUT` in every workflow. The `gitea.*` context and `GITEA_ENV`-style names are aliases for reading an existing workflow only: an alias exists on its own provider and `act` rejects it.

---

## Build Image Gate (`ensure-build-image`)

> **Go, Rust, Android, and Blood projects default to no `ensure-build-image` and no `build-toolchain.yml`.** Go CI jobs use `container: image: casjaysdev/go:latest` directly; Rust CI jobs use `container: image: casjaysdev/rust:latest` directly; Android CI jobs use `container: image: casjaysdev/android:latest` directly. Exception: a project-declared build image or a genuine custom need (`docker/Dockerfile.build` `FROM` the casjaysdev image) follows the standard toolchain pattern like any other language.

For all other languages: every workflow in `.gitea/workflows/` must start with an `ensure-build-image` job that confirms `{project_org}/{project_name}:build` exists in the Gitea package registry and builds + pushes it from `docker/Dockerfile.build` if missing. All other jobs `needs: ensure-build-image` and run inside `${{ needs.ensure-build-image.outputs.image }}`.

A separate scheduled workflow at `.gitea/workflows/build-toolchain.yml` rebuilds the `:build` image monthly so the toolchain stays current — analogous to the GitHub `build-toolchain.yml` documented in `cicd_conventions.md`. Push it to the Gitea registry using `${{ secrets.PKG_REGISTRY_TOKEN }}` as the registry password (the job token is rejected).

OCI annotations on every image pushed by these workflows: `org.opencontainers.image.source`, `org.opencontainers.image.revision`, `org.opencontainers.image.created`, `org.opencontainers.image.licenses` — populate from `${{ github.repository }}`, `${{ github.sha }}`, build timestamp, and the project license.

**Never install tooling inline** — no `apk add`, `go install`, `cargo install`, or `npm install -g` in a workflow step. All tools live in the `:build` image (or the maintained language image for Go/Rust/Android/Blood).

---

## Workflow Skeleton

```yaml
name: CI

on:
  push:
    branches: ["main"]
  pull_request:
    branches: ["main"]

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1  # v7.0.1 — act runner resolves from gitea mirror or local cache
      - name: Build
        run: go build ./...
```

**SHA pinning:** Gitea's act runner resolves actions from Gitea's own mirror of `actions/` repos (or a configured action cache server). Pin to a full commit SHA exactly as you would on GitHub:

```yaml
- uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1  # v7.0.1
```

Never use a tag reference (`@v4`) — tags are mutable. Always pin to the commit SHA.

---

## Secret Scanning (truffleHog)

Use the `trufflesecurity/trufflehog@{sha}` composite action — never inline `docker run`. `secret-scan` is a host-runner job on every language: no `container:`, no `needs` (it does not wait for `ensure-build-image`), `fetch-depth: 0`.

```yaml
secret-scan:
  runs-on: ubuntu-latest
  steps:
    - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1  # v7.0.1
      with:
        fetch-depth: 0
    - name: Scope
      id: scope
      env:
        CONTEXT_EVENT_NAME: ${{ github.event_name }}
        CONTEXT_PR_BASE_SHA: ${{ github.event.pull_request.base.sha }}
        CONTEXT_PR_HEAD_SHA: ${{ github.event.pull_request.head.sha }}
        CONTEXT_EVENT_BEFORE: ${{ github.event.before }}
        CONTEXT_EVENT_AFTER: ${{ github.event.after }}
      run: |
        if [ "${CONTEXT_EVENT_NAME}" = "pull_request" ]; then
          echo "base=${CONTEXT_PR_BASE_SHA}" >> "$GITHUB_OUTPUT"
          echo "head=${CONTEXT_PR_HEAD_SHA}" >> "$GITHUB_OUTPUT"
          echo "results=verified,unknown" >> "$GITHUB_OUTPUT"
        elif [ "${CONTEXT_EVENT_NAME}" = "push" ] && [ "${CONTEXT_EVENT_BEFORE}" != "0000000000000000000000000000000000000000" ]; then
          echo "base=${CONTEXT_EVENT_BEFORE}" >> "$GITHUB_OUTPUT"
          echo "head=${CONTEXT_EVENT_AFTER}" >> "$GITHUB_OUTPUT"
          echo "results=verified,unknown" >> "$GITHUB_OUTPUT"
        else
          echo "base=" >> "$GITHUB_OUTPUT"
          echo "head=" >> "$GITHUB_OUTPUT"
          echo "results=verified" >> "$GITHUB_OUTPUT"
        fi
    - uses: trufflesecurity/trufflehog@{sha}
      with:
        base: ${{ steps.scope.outputs.base }}
        head: ${{ steps.scope.outputs.head }}
        extra_args: --results=${{ steps.scope.outputs.results }} --exclude-paths=.github/trufflehog-exclude.txt
```

Range scans (PR, push to an existing branch) block on `verified` and `unknown`; full-history scans (new branch, schedule, manual run) block on `verified` only. `--only-verified` is not used. See `cicd_conventions.md` "Secret Scanning Per Provider" for the exclude file and allowlist rules.

truffleHog is Apache-2.0 — no license key required. Never substitute gitleaks (commercial license for org repos).

---

## Package Registry

Gitea has a built-in package registry supporting Docker, Go modules, npm, PyPI, Cargo, Helm, and more.

**Docker registry:**

```
{gitea_host}/{owner}/{repo}:{tag}
```

Login:

```bash
docker login {gitea_host} -u {username} -p {token}
```

In CI the registry rejects the job token (`secrets.GITHUB_TOKEN`), so the login uses an org secret `secrets.PKG_REGISTRY_TOKEN` (a package-scoped token) with `vars.PKG_REGISTRY_USER` (falls back to `github.actor`) against `vars.PKG_REGISTRY` (falls back to `github.server_url` without its scheme; inside jobs that is the runner bridge address). Secret and variable names the project defines must not start with `GITEA_` or `GITHUB_`:

```yaml
- name: Login to Gitea registry
  env:
    REGISTRY: ${{ vars.PKG_REGISTRY || replace(replace(github.server_url, 'https://', ''), 'http://', '') }}
    REGISTRY_USER: ${{ vars.PKG_REGISTRY_USER || github.actor }}
  run: |
    docker login "${REGISTRY}" \
      -u "${REGISTRY_USER}" \
      -p "${{ secrets.PKG_REGISTRY_TOKEN }}"
- name: Build and push
  env:
    CONTEXT_SERVER_URL: ${{ github.server_url }}
    CONTEXT_REPOSITORY: ${{ github.repository }}
    CONTEXT_SHA: ${{ github.sha }}
  run: |
    IMAGE="${CONTEXT_SERVER_URL}/${CONTEXT_REPOSITORY}:${CONTEXT_SHA}"
    docker build -t "$IMAGE" .
    docker push "$IMAGE"
```

**Go module proxy:** Gitea acts as a Go module proxy at `{host}/api/packages/{owner}/go`. Configure with:

```bash
GONOSUMCHECK={gitea_host} GOFLAGS="-mod=mod" GOPROXY="https://{gitea_host}/api/packages/{owner}/go,direct"
```

---

## Branch Protection

Via Gitea API (v1):

```bash
# Protect main — require PR + passing status checks
curl -qsSf -X POST \
  -H "Authorization: token $GITEA_TOKEN" \
  -H "Content-Type: application/json" \
  "{host}/api/v1/repos/{owner}/{repo}/branches/main/protection" \
  -d '{
    "branch_name": "main",
    "enable_push": false,
    "enable_push_whitelist": false,
    "enable_status_check": true,
    "status_check_contexts": ["build", "security"],
    "required_approvals": 1,
    "dismiss_stale_approvals": true,
    "block_on_outdated_branch": true
  }'
```

Required status check context names must match the `name:` field of the job in the workflow.

---

## Pull Request Templates

Location: `.gitea/PULL_REQUEST_TEMPLATE.md`

```markdown
## Summary

<!-- What does this PR do? Link the issue it closes: Closes #N -->

## Changes

-

## Testing

<!-- How was this tested? Were tests added or updated? -->

## Checklist

- [ ] Tests added/updated
- [ ] Tests pass locally inside the `:build` toolchain image
- [ ] No TODO/FIXME left in committed code
- [ ] SECURITY.md updated if this change is security-relevant
```

---

## CODEOWNERS

Location: `CODEOWNERS` (repo root) — same format as GitHub:

```
* @{project_org}
.gitea/workflows/ @{project_org}
SECURITY.md @{project_org}
docker/ @{project_org}
```

Enable in **Settings → Repository → Protected Branches → Require code owner review**.

---

## Release

Gitea has a native Releases API compatible with GitHub's:

```bash
# Create release via API
curl -qsSf -X POST \
  -H "Authorization: token $GITEA_TOKEN" \
  -H "Content-Type: application/json" \
  "{host}/api/v1/repos/{owner}/{repo}/releases" \
  -d "{
    \"tag_name\": \"$TAG\",
    \"name\": \"$TAG\",
    \"body\": \"Release $TAG\",
    \"draft\": false,
    \"prerelease\": false
  }"

# Upload asset
curl -qsSf -X POST \
  -H "Authorization: token $GITEA_TOKEN" \
  -H "Content-Type: application/octet-stream" \
  "{host}/api/v1/repos/{owner}/{repo}/releases/{release_id}/assets?name={filename}" \
  --data-binary @{file}
```

In workflow:

```yaml
release:
  runs-on: ubuntu-latest
  if: startsWith(github.ref, 'refs/tags/v')
  steps:
    - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1  # v7.0.1
    - name: Validate tag
      env:
        CONTEXT_REF_NAME: ${{ github.ref_name }}
      run: |
        tag="${CONTEXT_REF_NAME}"
        if ! printf '%s' "$tag" | grep -qE -- '^[vV]?[0-9]+\.[0-9]+\.[0-9]+$'; then
          echo "::error::Tag '$tag' is not a valid semver tag (expected MAJOR.MINOR.PATCH, optional leading v or V)"
          exit 1
        fi
    - name: Build release binaries
      env:
        CONTEXT_REPOSITORY_NAME: ${{ github.event.repository.name }}
        CONTEXT_REF_NAME: ${{ github.ref_name }}
      run: go build -o "binaries/${CONTEXT_REPOSITORY_NAME}-${CONTEXT_REF_NAME}" ./...
    - name: Create Gitea release
      env:
        CONTEXT_REF_NAME: ${{ github.ref_name }}
        CONTEXT_SERVER_URL: ${{ github.server_url }}
        CONTEXT_REPOSITORY: ${{ github.repository }}
        API_TOKEN: ${{ secrets.GITHUB_TOKEN }}
      run: |
        tag="${CONTEXT_REF_NAME}"
        curl -qsSf -X POST \
          -H "Authorization: token $API_TOKEN" \
          -H "Content-Type: application/json" \
          "${CONTEXT_SERVER_URL}/api/v1/repos/${CONTEXT_REPOSITORY}/releases" \
          -d "{\"tag_name\":\"$tag\",\"name\":\"$tag\",\"body\":\"Release $tag\"}"
```

---

## Dependency Updates (Renovate)

Gitea supports Renovate. Run as a scheduled workflow:

```yaml
renovate:
  runs-on: ubuntu-latest
  if: github.event_name == 'schedule'
  steps:
    - name: Self-hosted Renovate
      env:
        CONTEXT_SERVER_URL: ${{ github.server_url }}
        CONTEXT_REPOSITORY: ${{ github.repository }}
      run: |
        docker run --rm \
          --name renovate-$RANDOM \
          -e RENOVATE_TOKEN="${{ secrets.RENOVATE_TOKEN }}" \
          -e RENOVATE_PLATFORM=gitea \
          -e RENOVATE_ENDPOINT="${CONTEXT_SERVER_URL}" \
          -e RENOVATE_REPOSITORIES="${CONTEXT_REPOSITORY}" \
          renovate/renovate:latest
```

`renovate.json` at repo root:

```json
{
  "$schema": "https://docs.renovatebot.com/renovate-schema.json",
  "extends": ["config:base"],
  "platform": "gitea",
  "gitAuthor": "Renovate Bot <renovate@example.com>",
  "prCreation": "immediate",
  "automerge": false
}
```

---

## Self-Hosted Gitea Notes

- **act runner registration:** `act_runner register --instance {url} --token {token} --name {runner-name} --labels ubuntu-latest`
- **Action cache server:** set `[actions] DEFAULT_ACTIONS_URL = https://gitea.com` or self-host `gitea/act_runner` with a local action cache to avoid pulling from github.com
- **Version detection:** `GET /api/v1/version` → `{"version":"1.21.x"}` — no `X-Forgejo-Version` header = Gitea
- **OAuth2 apps:** Settings → Applications → OAuth2 Applications for external auth integrations
- **Webhook secret:** always set `secret` on webhooks; verify `X-Gitea-Signature` header (HMAC-SHA256)
