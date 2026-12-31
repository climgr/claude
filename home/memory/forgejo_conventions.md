---
name: Forgejo conventions
description: Forgejo-specific conventions for projects — .forgejo/workflows/ patterns, act runner, predefined variables, package registry, federation, branch protection, and self-hosted setup. Load only when the project remote resolves to a Forgejo instance.
type: user
---

## When to Load

Load this file when the response to `GET {host}/api/v1/version` includes an `X-Forgejo-Version` response header, OR when the version string contains `+gitea-` (e.g. `7.0.0+gitea-1.21.0`). Either signal confirms Forgejo — use `X-Forgejo-Version` as the primary signal since it is set on all Forgejo releases.

---

## Workflow Location

Forgejo uses the Forgejo runner (compatible with act runner). Workflow files live at:

```
.forgejo/workflows/ci.yml
.forgejo/workflows/release.yml
.forgejo/workflows/build-toolchain.yml
```

Syntax is GitHub Actions-compatible. Files in `.forgejo/workflows/` take precedence over `.gitea/workflows/` on Forgejo instances.

---

## Predefined Variables

Use `${{ github.* }}`, `GITHUB_ENV` and `GITHUB_OUTPUT` in every workflow. The `forgejo.*`/`forge.*` contexts and `FORGEJO_ENV`-style names are aliases for reading an existing workflow only: an alias exists on its own provider and `act` rejects it.

| Variable | Value |
|----------|-------|
| `${{ github.sha }}` | Full commit SHA |
| `${{ github.ref }}` | Full ref (`refs/heads/main`, `refs/tags/v1.0.0`) |
| `${{ github.ref_name }}` | Short branch or tag name |
| `${{ github.repository }}` | `{owner}/{repo}` |
| `${{ github.repository_owner }}` | Owner login |
| `${{ github.server_url }}` | Instance URL (e.g. `https://codeberg.org`) |
| `${{ github.token }}` | Short-lived job token |
| `${{ github.actor }}` | Username who triggered the workflow |
| `${{ github.event_name }}` | `push`, `pull_request`, `schedule`, `workflow_dispatch` |
| `${{ github.workspace }}` | Runner workspace path |

---

## Build Image Gate (`ensure-build-image`)

> **Go, Rust, Android, and Blood projects default to no `ensure-build-image` and no `build-toolchain.yml`.** Go CI jobs use `container: image: casjaysdev/go:latest` directly; Rust CI jobs use `container: image: casjaysdev/rust:latest` directly; Android CI jobs use `container: image: casjaysdev/android:latest` directly. Exception: a project-declared build image or a genuine custom need (`docker/Dockerfile.build` `FROM` the casjaysdev image) follows the standard toolchain pattern like any other language.

For all other languages: every workflow in `.forgejo/workflows/` must start with an `ensure-build-image` job that confirms `{project_org}/{project_name}:build` exists in the Forgejo package registry and builds + pushes it from `docker/Dockerfile.build` if missing. All other jobs `needs: ensure-build-image` and run inside `${{ needs.ensure-build-image.outputs.image }}`.

A separate scheduled workflow at `.forgejo/workflows/build-toolchain.yml` rebuilds the `:build` image monthly so the toolchain stays current — analogous to the GitHub `build-toolchain.yml` documented in `cicd_conventions.md`. Push it to the Forgejo registry using `${{ secrets.PKG_REGISTRY_TOKEN }}` as the registry password (the job token is rejected).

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
    runs-on: docker
    container:
      # Go projects always use this directly — never golang:alpine
      image: casjaysdev/go:latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1  # v7.0.1
      - name: Build
        run: go build ./...
```

Forgejo runner labels differ from GitHub-hosted runners. Common self-hosted labels: `docker`, `ubuntu-latest`, `native`. Check the instance's runner configuration — do not assume `ubuntu-latest` is available on every Forgejo deployment.

**SHA pinning:** Pin actions to a full commit SHA:

```yaml
- uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1  # v7.0.1
```

Forgejo instances may mirror `actions/` from Codeberg, Forgejo's own action cache, or a configured upstream. Confirm with the instance admin which action mirror is in use. Tags are mutable regardless of source — always pin to the SHA.

---

## Secret Scanning (truffleHog)

Use the `trufflesecurity/trufflehog@{sha}` composite action — never inline `docker run`. `secret-scan` is a host-runner job on every language: no `container:`, no `needs` (it does not wait for `ensure-build-image`), `fetch-depth: 0`.

```yaml
secret-scan:
  runs-on: docker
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

Forgejo has a built-in package registry supporting Docker, Go modules, npm, PyPI, Cargo, Helm, and more — same API surface as Gitea.

**Docker registry:**

```
{forgejo_host}/{owner}/{repo}:{tag}
```

Login:

```bash
printf '%s' "$TOKEN" | docker login {forgejo_host} -u {username} --password-stdin
```

In CI the registry rejects the job token, so the login uses an org secret `secrets.PKG_REGISTRY_TOKEN` (a package-scoped token) with `vars.PKG_REGISTRY_USER` (falls back to `github.actor`); API calls keep the job token. Secret and variable names the project defines must not start with `GITEA_` or `GITHUB_`:

```yaml
- name: Login to Forgejo registry
  env:
    REGISTRY_USER: ${{ vars.PKG_REGISTRY_USER || github.actor }}
    CONTEXT_SERVER_URL: ${{ github.server_url }}
  run: |
    docker login "${CONTEXT_SERVER_URL#*://}" \
      -u "${REGISTRY_USER}" \
      --password-stdin <<<"${{ secrets.PKG_REGISTRY_TOKEN }}"
- name: Build and push
  env:
    CONTEXT_SERVER_URL: ${{ github.server_url }}
    CONTEXT_REPOSITORY: ${{ github.repository }}
    CONTEXT_SHA: ${{ github.sha }}
  run: |
    IMAGE="$(printf '%s' "${CONTEXT_SERVER_URL#*://}/${CONTEXT_REPOSITORY}" | tr '[:upper:]' '[:lower:]'):${CONTEXT_SHA:0:7}"
    docker build -t "$IMAGE" .
    docker push "$IMAGE"
```

**Go module proxy:** `{host}/api/packages/{owner}/go` — same as Gitea.

---

## Federation (Forgejo-specific)

Forgejo 7.0+ supports ActivityPub federation for repositories. This enables following repos across instances and mirroring stars/forks. No workflow changes are needed — federation is instance-level configuration. Relevant only when coordinating cross-instance contribution or visibility.

---

## Branch Protection

Protect `main` against force-push and deletion only; `gitcommit` pushes reach it directly, so no pull request or approval is required. A protected branch refuses force-push and deletion by default.

```bash
curl -qsSf -X POST \
  -H "Authorization: token $FORGEJO_TOKEN" \
  -H "Content-Type: application/json" \
  "{host}/api/v1/repos/{owner}/{repo}/branch_protections" \
  -d '{"rule_name": "main", "enable_push": true}'
```

---

## Pull Request Templates

Location: `.forgejo/PULL_REQUEST_TEMPLATE.md` (preferred on Forgejo) or `.gitea/PULL_REQUEST_TEMPLATE.md` (fallback):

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

Location: `CODEOWNERS` (repo root):

```
* @{project_org}
.forgejo/workflows/ @{project_org}
SECURITY.md @{project_org}
docker/ @{project_org}
```

---

## Release

Forgejo uses the same Releases API as Gitea (v1):

```bash
curl -qsSf -X POST \
  -H "Authorization: token $FORGEJO_TOKEN" \
  -H "Content-Type: application/json" \
  "{host}/api/v1/repos/{owner}/{repo}/releases" \
  -d "{
    \"tag_name\": \"$TAG\",
    \"name\": \"$TAG\",
    \"body\": \"Release $TAG\",
    \"draft\": false,
    \"prerelease\": false
  }"
```

In workflow:

```yaml
release:
  runs-on: docker
  if: github.ref_type == 'tag' && !endsWith(github.ref_name, '-beta')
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
    - name: Create Forgejo release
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

Forgejo supports Renovate. Run as a scheduled workflow:

```yaml
renovate:
  runs-on: docker
  container:
    image: renovate/renovate:latest
  if: github.event_name == 'schedule'
  steps:
    - name: Self-hosted Renovate
      env:
        RENOVATE_TOKEN: ${{ secrets.RENOVATE_TOKEN }}
        RENOVATE_PLATFORM: gitea
        RENOVATE_ENDPOINT: ${{ github.server_url }}
        RENOVATE_REPOSITORIES: ${{ github.repository }}
      run: renovate
```

Renovate uses `platform: gitea` for Forgejo — the API is compatible. `renovate.json` at repo root:

```json
{
  "$schema": "https://docs.renovatebot.com/renovate-schema.json",
  "extends": ["config:recommended"],
  "platform": "gitea",
  "gitAuthor": "Renovate Bot <renovate@example.com>",
  "prCreation": "immediate",
  "automerge": false
}
```

---

## Self-Hosted Forgejo Notes

- **Version detection:** `GET /api/v1/version` response header `X-Forgejo-Version: {version}` — presence of this header = Forgejo. Version string `7.x.x+gitea-1.21.x` is a secondary indicator.
- **Runner registration:** `forgejo-runner register --instance {url} --token {token}` — or use the act runner binary (`act_runner`) which is also compatible
- **Runner labels:** configure labels in `config.yml`; common: `docker`, `native`, `ubuntu-latest` (if using an ubuntu-based runner image)
- **Action cache:** Forgejo can serve as its own action cache at `{host}/_gitea/actions/` — configure in `app.ini` under `[actions]`
- **Codeberg:** `codeberg.org` is a public Forgejo instance — same API, same workflow syntax; `X-Forgejo-Version` header is present
- **Webhook secret:** verify `X-Forgejo-Signature` header (HMAC-SHA256) on incoming webhooks — same signature format as Gitea
- **SSH push secrets:** Forgejo supports `FORGEJO_TOKEN` for API access; for CI push-back (e.g. bumping version files), use a deploy key scoped to the specific repo rather than a personal token
