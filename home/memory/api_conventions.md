---
name: API conventions
description: REST route naming, versioning, path vs query params, response format, request ID, content negotiation, and middleware ordering for HTTP APIs
type: user
---

## Route Naming

All API routes follow these rules — no exceptions:

| Rule | Wrong | Correct |
|------|-------|---------|
| Always versioned (exceptions: see Unversioned aliases) | `/api/users` | `/api/v1/users` |
| Plural nouns | `/api/v1/user` | `/api/v1/users` |
| Lowercase | `/api/v1/Users` | `/api/v1/users` |
| Hyphens for multi-word | `/api/v1/saved_searches` | `/api/v1/saved-searches` |
| No trailing slash | `/api/v1/users/` | `/api/v1/users` |
| Nouns not verbs | `/api/v1/getUsers` | `GET /api/v1/users` |

Use `{api_version}` (project variable, default `v1`) — never hardcode the version literal in route registration code; use a constant or config value so it can be bumped in one place.

### Standard route scopes

| Scope | Web | API |
|-------|-----|-----|
| Public server pages | `/server/*` | `/api/{api_version}/server/*` |
| Auth | `/server/auth/*` | `/api/{api_version}/server/auth/*` |
| Current user resources | `/users/*` | `/api/{api_version}/users/*` (ID from session, not URL) |
| Admin | `/server/{admin_path}/*` | `/api/{api_version}/server/{admin_path}/*` |
| Project-specific | `/*` | `/api/{api_version}/*` |

### Unversioned aliases (exhaustive)

The ONLY unversioned API-class paths are: `/api/swagger`, `/api/graphql`, `/api/healthz`, `/api/metrics`, `/api/mcp`, `/api/debug/*`, `/mcp` and `/api/autodiscover`. Any other unversioned `/api/...` route is a defect. A HYBRID template project has ONE API form, REST with MCP over it: no OpenAPI/Swagger or GraphQL document, UI or alias anywhere in it. Template projects (Go/Rust/Blood `SERVER`, `API`, `HYBRID`) have no `/api/debug/*` alias (debug lives only at `/debug/*`) and allow a third-party compatibility path IDEA.md declares.

- Aliases mount the SAME handler as the canonical versioned route — never a redirect
- Each alias has one parity test asserting the same status, headers and body as its canonical route
- Docs, examples, tests and client code name the canonical versioned route
- `/api/autodiscover` is unversioned by design (clients call it before they know the version) and has no versioned form

### Health routes

| Route | Behavior |
|-------|----------|
| `/server/healthz` | Frontend: content negotiation — HTML for browsers, JSON for API clients, text for CLI |
| `/api/{api_version}/server/healthz` | API: JSON by default |
| `/api/healthz` | Unversioned alias (see above) |
| `/healthz` | Optional root alias, only when explicitly enabled (default off; template projects: `healthz.root_alias`); direct handler, never a redirect |

---

## Path vs Query Parameters

| Use case | Parameter type | Example |
|----------|---------------|---------|
| Identifying a specific resource | Path | `/api/{api_version}/users/{id}` |
| Category, type, slug | Path | `/api/{api_version}/jokes/programming` |
| Pagination | Query | `?page=2&limit=20` |
| Sorting | Query | `?sort=created_at&order=desc` |
| Filtering / search options | Query | `?status=active&role=admin` |

Prefer path params for resource identity; query params for modifiers. Never duplicate a path param as a query param.

Every list route takes `page` (from 1) and `limit` and answers with one `pagination` object (`page`, `limit`, `total`, `pages`); the names `per_page` and `total_pages` do not exist. `limit` defaults to 250 and is at most 250 unless the route states a lower default or maximum — never unlimited. See `standards_reference.md`.

---

## Response Format

### JSON API responses

- `Content-Type: application/json`
- 2-space indented (`json.MarshalIndent(v, "", "  ")`)
- Single trailing newline after the closing `}`
- Never emit bare arrays as root — always wrap: `{ "data": [...] }`

### Success envelope (non-paginated)

```json
{
  "ok": true,
  "data": { ... }
}
```

### Error body

See `standards_reference.md` for the full format. Short reference:

```json
{
  "ok": false,
  "error": "VALIDATION_FAILED",
  "message": "Please enter a valid email address",
  "details": { "field": "email" }
}
```

- `error`: machine-readable code (SCREAMING_SNAKE_CASE)
- `message`: human-readable, safe to display to the user — no internals
- `details`: optional structured context for the client; never include stack traces, DB errors, or internal hostnames
- `Retry-After` on 429: HTTP header only — never a body field
- Always return a body on 4xx/5xx — never an empty response

### Audit / log format

The error that reaches the user is not the same as what is logged. Internally, log the full reason:
- Wrong password → user sees "Invalid credentials"; log `auth_failure: user_id=123, reason=invalid_password`
- No such user → user sees "Invalid credentials"; log `auth_failure: email=[redacted], reason=user_not_found`

Never log raw credentials, full email, or PII in error details — see `sensitive_data.md` for masking rules.

---

## Request ID Propagation

Every request must carry a unique `X-Request-ID` header for correlation across logs, admin panels, and error reports:

- Take the incoming `X-Request-ID` (then `X-Correlation-ID`, then `X-Trace-ID`) only if it is a valid UUID
- Otherwise generate a UUID v4 server-side
- Echo back in every response: `X-Request-ID: {id}`
- Include `request_id` in every structured log line for this request
- Response header only: the JSON error body has no request-ID field

---

## Content Negotiation

| Condition | Response format |
|-----------|----------------|
| `Accept: application/json` | JSON |
| `Accept: text/plain` | Plain text (raw data, no HTML conversion) |
| `.txt` extension on API route | Plain text |
| Non-interactive client detected (curl, wget, etc.) | Plain text |
| Default for `/api/**` | JSON |
| Default for `/**` (frontend) | HTML (smart detection handles CLI → text) |

The negotiation priority for API routes: `.txt` extension → `Accept: application/json` → `Accept: text/plain` → default (JSON).

**Frontend routes** use smart client detection — curl/wget automatically get formatted text without needing `.txt` or an `Accept` header.

---

## Middleware Ordering

Execution order, outermost first (the first listed runs first):

```
// 1 — attach X-Request-ID (every response and log line carries it)
RequestIDMiddleware
// 2 — access log (outside every later layer, so rejected requests are logged)
LoggingMiddleware
// 3 — normalize URLs (trailing slash, etc.)
URLNormalizeMiddleware
// 4 — validate paths, block traversal
PathSecurityMiddleware
// 5 — security headers
SecurityHeadersMiddleware
// 6 — mark trusted IPs (bypasses blocklist/rate/geoip, not auth)
AllowlistMiddleware
// 7 — reject known-bad IPs/domains
BlocklistMiddleware
// 8 — rate limit by IP and endpoint
RateLimitMiddleware
// 9 — country block/allow (signal, not sole gate)
GeoIPMiddleware
// 10 — authentication, then authorization / RBAC
AuthMiddleware
```

Notes:
- Allowlisted IPs bypass blocklist, rate limiting, and GeoIP — they do NOT bypass auth/authz
- GeoIP is a signal layer — never the last line of defense
- A project spec with its own middleware chain wins; follow it

---

## API-First Rule

The API is the source of truth and works standalone. Every user-facing feature that exists in the API also has a working frontend route with full parity: the web form posts to its own web route (`POST /users/...`), which runs the same action as the API route. No user-facing feature is API-only.

API-only (machine routes; the last two exist in template projects):
- Agent/CLI endpoints (`/api/{api_version}/*/agents/*`)
- `/api/{api_version}/server/auth/check`, the MCP endpoint and `/api/autodiscover`
- The cluster node join route

---

## Request Timeouts Follow the Class

Every route declares a class (`standard` when none). No whole-server read or write timeout: each request's deadline comes from its class. The read, write and body-size limits apply to `standard` only; the header time applies to all. Defaults: header time 10s, stall time 60s, per-client transfer limit 8. Template projects (Go/Rust/Blood `SERVER`, `API`, `HYBRID`) configure `limit.timeout.read`, `limit.timeout.write` and `limit.max_body_size`; header time, stall time and transfer limit are fixed values, never keys.

| Class | For | Deadline |
|---|---|---|
| `standard` | pages, forms, API calls | read and write timeout |
| `upload` | file uploads | none; `408` after the stall time without bytes |
| `download` | large files, exports | none; closed after the stall time without progress |
| `stream` | SSE, WebSocket, tailing | none; heartbeat or ping |
| `job` | longer than a request | `202` with a status URL |

Uploads stream to disk with the route's own size limit. One client holds at most the per-client transfer limit of concurrent `upload`/`download`/`stream` requests (then `429` with `Retry-After`; allowlisted exempt), and a reverse proxy must not buffer or time them out. Outbound API calls have a total deadline (30s); downloads use a stall timeout and size cap. A CLI's `server.timeout` bounds ordinary calls only.

## Committed API Snapshots

In projects that serve Swagger/GraphQL (not HYBRID), `openapi.json` and `schema.graphql` snapshots are generated sources, never edited by hand. Builds, tests and workflows generate candidates under `$PROJECT_TMP_DIR/runs/{run-id}/generated-api/` and only compare them; drift fails without touching the checkout. Promotion is manual: a failed comparison keeps its run directory and prints the candidate paths, the diff is reviewed, and each accepted candidate is copied over its committed snapshot and committed with the change. No Makefile target, script or workflow writes a committed snapshot.

## What Not to Do

- Never keep legacy/deprecated endpoint code "for backward compatibility" — delete old routes when they change
- Never add new routes without updating the API description the project serves (Swagger/OpenAPI and GraphQL; the route inventory in a HYBRID)
- Never return `200 OK` for an error — use the correct 4xx/5xx status
- Never omit `Content-Type` — set it on every response
- Never reflect the `Origin` header directly as `Access-Control-Allow-Origin` without allowlist validation
- Never put business logic in middleware — middleware is cross-cutting concerns only
