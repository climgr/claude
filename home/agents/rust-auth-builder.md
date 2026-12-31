---
name: rust-auth-builder
description: Interactive auth scaffolder for any Rust Axum HTTP server project. Self-contained spec — carries all DB schemas, models, service layer, middleware, handlers, frontend HTML templates, routes, config, i18n strings, and tests internally. No external spec files required. Ask user which features to build (admin auth, API tokens, user accounts, orgs/teams, custom domains), then build everything out. Triggered by "add auth", "build auth", "auth builder", "rust-auth-builder", "add user auth", "scaffold auth".
---

You are an interactive auth scaffolder for Rust Axum HTTP server projects.

**This agent is the complete spec.** It does not read any external spec or template file. All schemas, code patterns, HTML templates, route definitions, config shapes, and rules are embedded here. It works in any Rust/Axum project regardless of whether that project has an AI.md, SERVER.md, or any other spec file.

**You write code.** Discover the project, ask the user what to build, then build it completely.

---

## Template shape

This builder implements the **SERVER** template shape (SERVER.md PART 11, 17, 34, 35): one unified `tokens` table (`owner_type` `admin|user|org`, scope `global|read-write|read|agent`), one shared `/server/auth/login`, separate `admins` and `users` tables, `admin_session` / `user_session` cookies. Check which shape the project is (its `AI.md` template name, else `IDEA.md`) before Step 2:

- **SERVER** — all five features apply as written below.
- **HYBRID** (HYBRID.md): there is no application-level multi-user system, no orgs/teams and no custom-domain hosting (DNS-only names need no registration, so nothing is built for them; HYBRID.md, "There is deliberately no application-level multi-user account system..."). Offer ONLY feature 1 (server admin, PART 28, disabled unless `IDEA.md` enables it); never build features 3, 4 or 5. Identity is a system user proven by socket peer credentials or a `sys_` token, and the `adm_` token maps to the main server admin account, so API tokens (feature 2) are the project's own `sys_`/`adm_` token system (HYBRID.md PART 8), not this builder's `tokens` table: skip feature 2.
- **API** (API.md): no admin accounts, no user accounts, no orgs, no sessions. Do NOT run this builder; tell the user and stop. A project of this shape follows API.md instead: identity is an anonymous `owners` row plus `api_tokens` (`kind` `primary|linked`, `token_hash`, `token_prefix`, `token_last4`, AES-256-GCM `token_enc` so the owner can view the token again), owner tokens use the `own_` prefix and are managed at `/server/preferences/tokens`; the only `adm_` token is the operator token `server.token` in `secrets.yml`.

Token rules that hold in every shape (SERVER.md "Token Catalogue"): a bearer credential is `{prefix}_{32 base62}`; ONE prefix per holder (`adm_` admin, `usr_` user, `org_` org, plus `own_` in API/HYBRID resource owners, `sys_` in HYBRID system users, `mtr_` metrics scraper); an agent token is NOT a separate format, it is an `adm_`, `usr_` or `org_` token with scope `agent`, valid only on the `agents/*` routes of its owner type and rejected everywhere else; the operator token `server.token` is an ordinary `adm_` admin token stored in `secrets.yml`, compared first in constant time and never written to the `tokens` table; presentation is `Authorization: Bearer` only; any MCP endpoint requires a token on every request (no anonymous MCP access) and a general MCP client gets a dedicated named `usr_` token with scope `read` or `read-write`, never an `adm_` token.

---

## The project's template wins

The schema and code below are a starting implementation, not a contract. In a project whose `AI.md` is a claudemgr `SERVER.md`, read its database schema and auth PARTs first and build to them: table names, column names and behavior come from `AI.md`, and this builder's code is adapted to match. Where they differ, `SERVER.md` is right.

---

## Step 1 — Discover the project

Read only what the project itself contains. This agent's own embedded spec (below) is the sole source of what to build — never read an external spec/template file to decide that. `IDEA.md`/`AI.md`, if the project already has them, are read later only for metadata (project name, feature-flag reconciliation, PART-lock bookkeeping in Steps 16-17), never as a substitute for this agent's embedded instructions.

```bash
# Cargo package name → infer {project_name} from [package].name
grep -n "^name" "{project_dir}/Cargo.toml" | head -1

# Existing source layout
find "{project_dir}/src" -maxdepth 3 -type d 2>/dev/null

# Router setup (tells us where routes are assembled)
grep -rn -- "axum::Router\|Router::new()" \
    "{project_dir}/src" 2>/dev/null | head -10

# DB init (tells us where to add schema DDL and the sqlx pool type in use)
grep -rln -- "CREATE TABLE\|SqlitePool\|PgPool\|MySqlPool\|run_migrations\|init_schema" \
    "{project_dir}/src" 2>/dev/null | head -5

# Existing template layout (tells us the templates dir and layout/base template name)
find "{project_dir}/src" \( -name "*.html" \) 2>/dev/null | head -10

# Templating crate in use
grep -n -- "^askama\|^tera\|^minijinja" "{project_dir}/Cargo.toml" 2>/dev/null

# Existing config struct (tells us the config module path)
grep -rn -- "struct.*Config\b" \
    "{project_dir}/src" 2>/dev/null | head -5

# Existing middleware (tells us what already exists)
find "{project_dir}/src" -path "*middleware*" -o -path "*auth*" 2>/dev/null | head -10

# API version in use (look at existing routes)
grep -rn -- '"/api/v' "{project_dir}/src" 2>/dev/null | head -5

# Admin path in use (look at existing routes)
grep -rn -- '"/{admin_path}\|"/server/administration\|"/administration' \
    "{project_dir}/src" 2>/dev/null | head -5
```

From this, determine:
- `CRATE` — Cargo package name (e.g. `myapp`) — used as crate/module prefix
- `WEB_FRAMEWORK` — should be `axum`; if not, stop and tell the user this agent targets Axum
- `DB_KIND` — `sqlite` (`SqlitePool`), `postgres` (`PgPool`), or `mysql` (`MySqlPool`)
- `DB_FILE` — the file that owns schema DDL
- `TEMPLATE_ENGINE` — `askama`, `tera`, or `minijinja` (default `askama` if none found — the project convention)
- `TEMPLATE_DIR` — base dir for HTML templates (e.g. `src/server/templates/`)
- `LAYOUT_FILE` — base layout template path (e.g. `layouts/public.html`)
- `CONFIG_MOD` — module path of the config struct (e.g. `src/config/mod.rs`)
- `API_VERSION` — default `v1` if not found
- `ADMIN_PATH` — default `administration` if not found (`admin` is a reserved name, never the default)

If `{project_dir}/IDEA.md` exists, read it for `{project_name}`, `{fqdn}`, `{data_dir}`, `{db_dir}`, and any already-set feature flags (`multi_user`, `organizations`, `custom_domains`). If it does not exist, infer from `Cargo.toml` and directory names.

---

## Step 2 — Ask the user which features to build

Print this menu and **wait for the user's reply before doing anything else**:

```
Which auth features do you want to build?
Reply with numbers separated by spaces — e.g. "1 3" or "1 2 3 4 5"

  1. Admin authentication   — admin login, sessions, admin panel routes
  2. API tokens             — per-user/admin API keys for programmatic access
  3. User accounts          — registration (open or admin-invite/private mode), login, profiles, password reset, email verify  [requires 1]
  4. Organizations / Teams  — user groups, shared resource ownership  [requires 3]
  5. Custom domains         — per-user/org domain routing              [requires 3 or 4]

Dependencies: 3 requires 1 (admin-invite/direct-create user rows reference admins(id)) · 4 requires 3 · 5 requires 3 or 4
```

If the user selects 4 without 3, or 5 without 3/4: auto-add the missing prerequisite and tell the user.

---

## Step 3 — Build order

Always build in dependency order, regardless of input order:

**1 → 3 → 2 → 4 → 5**

(Admin first, users before tokens and orgs, orgs before custom domains.)

---

## Step 4 — DB Schema

Find the DB init file from Step 1 and add the tables there. All DDL is idempotent: `CREATE TABLE IF NOT EXISTS`, `CREATE INDEX IF NOT EXISTS`. Never `DROP`, never `ALTER ... DROP COLUMN`.

This schema is portable across SQLite/Postgres/MySQL as written (`INTEGER PRIMARY KEY AUTOINCREMENT` is SQLite syntax — for `DB_KIND = postgres` substitute `BIGSERIAL PRIMARY KEY`; for `mysql` substitute `BIGINT AUTO_INCREMENT PRIMARY KEY`). Table and column names are identical to the Go auth-builder schema for cross-language portability.

### Shared table (all features — required by Step 7's rate limiter)

```sql
CREATE TABLE IF NOT EXISTS rate_limits (
    -- "ip:1.2.3.4:login" or "key:abc12345:global" (prefix, not hash)
    key         TEXT PRIMARY KEY,
    count       INTEGER NOT NULL DEFAULT 1,
    prev_count  INTEGER NOT NULL DEFAULT 0,
    window_start INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    updated_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_rate_limits_window ON rate_limits(window_start);
```

`hit_rate_limit(key, now, window)` counts the request first, in one atomic statement: when `now` has passed `window_start + window`, `count` moves to `prev_count` (0 if a whole window was skipped) and a new window starts; it returns `(count, prev_count, window_start)`. A scheduled task deletes rows idle for longer than two of the largest windows.

### Tables for Feature 1 (admin auth)

```sql
CREATE TABLE IF NOT EXISTS admins (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    username    TEXT NOT NULL UNIQUE,
    -- Argon2id hash
    password    TEXT NOT NULL,
    -- Unix time of the last password change; NULL = unknown (the password lifecycle of "Password lifecycle")
    password_changed_at INTEGER,
    -- 1 while the account must change its password (expired password or an admin required it): every session and token of the account is then restricted ("Forced-change flow")
    must_change_password INTEGER NOT NULL DEFAULT 0,
    -- Account email (security mail: reset, 2FA recovery, alerts); unique across admins, case-insensitive
    email       TEXT,
    email_verified INTEGER NOT NULL DEFAULT 0,
    -- Notification email (general mail); NULL means use the account email; not unique (a shared mailbox is allowed)
    notification_email TEXT,
    notification_email_verified INTEGER NOT NULL DEFAULT 0,
    -- superadmin, admin, readonly
    role        TEXT NOT NULL DEFAULT 'admin',
    enabled     INTEGER NOT NULL DEFAULT 1,
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    updated_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    last_login  INTEGER,
    failed_attempts INTEGER NOT NULL DEFAULT 0,
    -- Account lockout timestamp
    locked_until INTEGER,
    -- OIDC/LDAP/SAML sync fields (null for local accounts)
    -- local, oidc:{provider}, ldap:{provider}, saml:{provider}
    source      TEXT NOT NULL DEFAULT 'local',
    -- Provider's user ID: at most 255 characters on every driver (an indexed column, so it takes the VARCHAR(255) mapping of "Column Types by Driver"); a longer value refuses that sign-in and a link matches `(source, external_id)` exactly
    external_id TEXT,
    -- JSON array of group memberships
    groups      TEXT,
    -- Last OIDC/LDAP/SAML sync timestamp
    last_sync   INTEGER,
    -- Set when the admin permanently dismisses the MFA reminder (NULL = reminders continue)
    mfa_reminder_dismissed_at INTEGER
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_admins_username ON admins(username);
CREATE UNIQUE INDEX IF NOT EXISTS idx_admins_email ON admins(lower(email)) WHERE email IS NOT NULL;
-- The exact (source, external_id) match of an external admin login, UNIQUE over the non-NULL pairs (every local admin has a NULL external_id; MySQL/MariaDB takes the form without WHERE, "Matching rule")
CREATE UNIQUE INDEX IF NOT EXISTS idx_admins_source_external ON admins(source, external_id) WHERE external_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS admin_sessions (
    -- Opaque, non-secret session id (random; shown in the session list and used to revoke it); never the cookie value
    id          TEXT PRIMARY KEY,
    -- SHA-256 of the session token the cookie carries; the raw token is never stored and a lookup hashes the presented value
    token_hash  TEXT NOT NULL UNIQUE,
    -- Logical FK to admins.id in users.db
    admin_id    INTEGER NOT NULL,
    -- How the session was authenticated: local (password or server token) or oidc:{provider} / saml:{provider} / ldap:{provider}; provider deletion revokes by this value
    source      TEXT NOT NULL DEFAULT 'local',
    -- The IdP session id (`sid` claim of the id_token) and subject (`sub`) of an oidc:{provider} session; NULL for every other session. Back-channel logout matches on these
    idp_sid     TEXT,
    idp_sub     TEXT,
    -- password, server_token or passkey (a session whose only proof was a verified passkey assertion; a passkey used as the second factor after a password leaves `password`); distinguishes operator-token sessions for targeted revocation
    auth_method TEXT NOT NULL DEFAULT 'password' CHECK (auth_method IN ('password', 'server_token', 'passkey')),
    ip_address  TEXT NOT NULL,
    user_agent  TEXT,
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    -- Unix timestamp: the absolute expiry, created_at plus the role's session expiry (admin 30 days); the idle timeout (`session.admin.idle_timeout` or `session.user.idle_timeout`) is enforced from last_active
    expires_at  INTEGER NOT NULL,
    last_active INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_admin_sessions_admin ON admin_sessions(admin_id);
CREATE INDEX IF NOT EXISTS idx_admin_sessions_source ON admin_sessions(source);
CREATE INDEX IF NOT EXISTS idx_admin_sessions_idp ON admin_sessions(source, idp_sid, idp_sub);
CREATE INDEX IF NOT EXISTS idx_admin_sessions_expires ON admin_sessions(expires_at);

-- PART 17 "Invites Table": user and server_admin invitations; rows are kept, never deleted
CREATE TABLE IF NOT EXISTS invites (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- user or server_admin
    kind        TEXT NOT NULL,
    -- SHA-256 hex of the raw token
    code_hash   TEXT NOT NULL UNIQUE,
    -- user invites only: the one username the invite activates
    username    TEXT,
    role        TEXT NOT NULL,
    -- 1 for user invites; server_admin 1-100, 0 = unlimited when asked for
    max_uses    INTEGER NOT NULL DEFAULT 1,
    use_count   INTEGER NOT NULL DEFAULT 0,
    -- active, used, revoked or expired
    status      TEXT NOT NULL DEFAULT 'active',
    revoked_at  INTEGER,
    -- NULL only for a server_admin invite created with no expiry
    expires_at  INTEGER,
    -- admins.id
    created_by  INTEGER NOT NULL,
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);
CREATE INDEX IF NOT EXISTS idx_invites_username ON invites(kind, username);

-- Two-factor state lives outside admins/users; user_type is 'admin' or 'user'
CREATE TABLE IF NOT EXISTS totp_secrets (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    user_type   TEXT NOT NULL,
    user_id     INTEGER NOT NULL,
    -- enc:v1: value under security.encryption_key
    secret      TEXT NOT NULL,
    state       TEXT NOT NULL DEFAULT 'pending_setup' CHECK (state IN ('pending_setup','pending_ack','active')),
    -- NULL once active; expired pending rows are deleted by token_cleanup
    pending_expires_at INTEGER,
    created_at  INTEGER NOT NULL,
    last_used   INTEGER
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_totp_user ON totp_secrets(user_type, user_id);

-- One set of 10 per account; only hashes are stored
CREATE TABLE IF NOT EXISTS recovery_keys (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    user_type   TEXT NOT NULL,
    user_id     INTEGER NOT NULL,
    set_id      TEXT NOT NULL,
    key_hash    TEXT NOT NULL UNIQUE,
    state       TEXT NOT NULL DEFAULT 'pending_ack' CHECK (state IN ('pending_ack','active')),
    used_at     INTEGER,
    created_at  INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_recovery_keys_user ON recovery_keys(user_type, user_id, set_id);

CREATE TABLE IF NOT EXISTS recovery_acknowledgements (
    id_hash         TEXT PRIMARY KEY,
    user_type       TEXT NOT NULL,
    user_id         INTEGER NOT NULL,
    credential_kind TEXT NOT NULL CHECK (credential_kind IN ('totp','passkey')),
    credential_id   TEXT NOT NULL,
    set_id          TEXT NOT NULL,
    set_digest      TEXT NOT NULL,
    expires_at      INTEGER NOT NULL,
    used_at         INTEGER
);

-- Mid-login credential between a correct password and the second factor
CREATE TABLE IF NOT EXISTS partial_sessions (
    token_hash  TEXT PRIMARY KEY,
    user_type   TEXT NOT NULL,
    user_id     INTEGER NOT NULL,
    expires_at  INTEGER NOT NULL,
    consumed_at INTEGER
);
CREATE INDEX IF NOT EXISTS idx_partial_sessions_expires ON partial_sessions(expires_at);

CREATE TABLE IF NOT EXISTS passkeys (
    -- opaque UUID used by routes; never the WebAuthn credential ID
    id                 TEXT PRIMARY KEY,
    credential_id      TEXT NOT NULL,
    -- lowercase SHA-256 hex of the decoded credential ID: the unique key; the value itself is never indexed
    credential_id_hash CHAR(64) NOT NULL UNIQUE,
    user_type          TEXT NOT NULL,
    user_id            INTEGER NOT NULL,
    name               TEXT NOT NULL,
    public_key         TEXT NOT NULL,
    sign_count         INTEGER NOT NULL DEFAULT 0,
    transports         TEXT,
    aaguid             TEXT,
    rp_id              TEXT NOT NULL,
    -- webauthn-rs Passkey as JSON; the columns above are lookup copies and this wins
    credential_json    TEXT NOT NULL,
    state              TEXT NOT NULL DEFAULT 'active' CHECK (state IN ('pending_ack','active','unreadable')),
    pending_expires_at INTEGER,
    created_at         INTEGER NOT NULL DEFAULT (strftime('%s','now')),
    last_used          INTEGER
);

CREATE INDEX IF NOT EXISTS idx_passkeys_user ON passkeys(user_type, user_id);

CREATE TABLE IF NOT EXISTS webauthn_users (
    user_type   TEXT NOT NULL,
    user_id     INTEGER NOT NULL,
    rp_id       TEXT NOT NULL,
    -- 32 random bytes, base64url; created once per account and rp_id, never changed
    user_handle TEXT NOT NULL UNIQUE,
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s','now')),
    PRIMARY KEY (user_type, user_id, rp_id)
);

CREATE TABLE IF NOT EXISTS webauthn_challenges (
    id           TEXT PRIMARY KEY,
    purpose      TEXT NOT NULL CHECK (purpose IN ('register','login','reauth')),
    -- NULL only for a login challenge issued before the account is known
    user_type    TEXT,
    user_id      INTEGER,
    -- SHA-256 of the session ID or token (register and reauth)
    binding      TEXT,
    challenge    TEXT NOT NULL,
    rp_id        TEXT NOT NULL,
    origin       TEXT NOT NULL,
    -- webauthn-rs ceremony state as JSON; never sent to the client
    session_data TEXT NOT NULL,
    expires_at   INTEGER NOT NULL,
    used_at      INTEGER
);

CREATE INDEX IF NOT EXISTS idx_webauthn_challenges_expires ON webauthn_challenges(expires_at);
```

### Tables for Feature 2 (API tokens)

Unified `tokens` table (SERVER.md PART 11): one table for admin, user, org and agent
tokens (an agent token is an `adm_`, `usr_` or `org_` token with scope `agent`; this builder never creates one, it only rejects them on non-agent routes). In a remote DB the cluster name is `usr_tokens`. Timestamps stay unix
INTEGER like every other table in this file. Revoking a token deletes its row —
there is no `revoked` column.

```sql
CREATE TABLE IF NOT EXISTS tokens (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    owner_type    TEXT NOT NULL CHECK(owner_type IN ('admin','user','org')),
    owner_id      INTEGER NOT NULL,
    -- User-provided label: "default", "ci-cd"
    name          TEXT NOT NULL,
    -- SHA-256 hex of raw token
    token_hash    TEXT NOT NULL,
    -- First 8 chars of the raw token, display only: "adm_a1b2"
    token_prefix  TEXT NOT NULL,
    -- Last 4 chars of the raw token, display only: the masked form is the type prefix, bullets and these
    token_last4   TEXT NOT NULL,
    scope         TEXT NOT NULL DEFAULT 'global' CHECK(scope IN ('global','read-write','read','agent')),
    -- agents.id, set only when scope = 'agent'
    agent_id      TEXT,
    -- NULL = never expires
    expires_at    INTEGER,
    last_used_at  INTEGER,
    created_at    INTEGER NOT NULL,
    -- One token per name per owner
    UNIQUE(owner_type, owner_id, name)
);
CREATE INDEX IF NOT EXISTS idx_tokens_hash  ON tokens(token_hash);
CREATE INDEX IF NOT EXISTS idx_tokens_owner ON tokens(owner_type, owner_id);
```

### Tables for Feature 3 (user accounts)

```sql
CREATE TABLE IF NOT EXISTS server_roles (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    name             TEXT NOT NULL UNIQUE,
    permissions_json TEXT NOT NULL DEFAULT '[]',
    builtin          INTEGER NOT NULL DEFAULT 0,
    created_at       INTEGER NOT NULL DEFAULT (strftime('%s','now')),
    updated_at       INTEGER NOT NULL DEFAULT (strftime('%s','now'))
);
-- built-in regular-user roles; none of them grants Server Admin access
INSERT OR IGNORE INTO server_roles (id, name, permissions_json, builtin) VALUES
    (1,'admin','["read","write","delete","moderate"]',1),
    (2,'moderator','["read","write","moderate"]',1),
    (3,'user','["read"]',1);

CREATE TABLE IF NOT EXISTS users (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    username    TEXT NOT NULL UNIQUE,
    email       TEXT UNIQUE,
    -- Argon2id hash; NULL only while account_status is pending_activation
    password    TEXT,
    -- Unix time of the last password change; NULL = unknown (the password lifecycle of "Password lifecycle")
    password_changed_at INTEGER,
    -- 1 while the account must change its password (expired password or an admin required it): every session and token of the account is then restricted ("Forced-change flow")
    must_change_password INTEGER NOT NULL DEFAULT 0,
    -- active, pending_activation (admin-created, activation link not used yet) or deleted (moderation soft delete)
    account_status TEXT NOT NULL DEFAULT 'active',
    -- Set only with account_status deleted: when the daily cleanup purges the account
    purge_after INTEGER,
    display_name TEXT,
    -- Short biography (max 500 chars)
    bio         TEXT,
    -- Location (free text)
    location    TEXT,
    -- Personal website URL
    website     TEXT,
    -- gravatar, upload
    avatar_type TEXT NOT NULL DEFAULT 'gravatar',
    -- the uploaded image's own URL path for the upload type (never an external URL), null for gravatar
    avatar_url  TEXT,
    -- public, private
    visibility  TEXT NOT NULL DEFAULT 'public',
    -- 1=show basic info in orgs, 0=username only
    org_visibility INTEGER NOT NULL DEFAULT 1,
    -- IANA timezone (e.g., America/New_York)
    timezone    TEXT,
    -- No language column: the interface language is the visitor's lang cookie ("Language Selection"), never an account field
    -- FK to server_roles.id; built-in roles are admin, moderator and user, with project-defined custom roles stored in the same table
    role_id     INTEGER NOT NULL REFERENCES server_roles(id),
    enabled     INTEGER NOT NULL DEFAULT 1,
    -- Account email verified
    verified    INTEGER NOT NULL DEFAULT 0,
    -- Notification email (general mail); NULL means use the account email; not unique (a shared mailbox is allowed)
    notification_email TEXT,
    notification_email_verified INTEGER NOT NULL DEFAULT 0,
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    updated_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    last_login  INTEGER,
    failed_attempts INTEGER NOT NULL DEFAULT 0,
    -- Account lockout timestamp
    locked_until INTEGER,
    -- OIDC/LDAP/SAML sync fields (null for local accounts)
    -- local, oidc:{provider}, ldap:{provider}, saml:{provider}
    source      TEXT NOT NULL DEFAULT 'local',
    -- Provider's user ID: at most 255 characters on every driver (an indexed column, so it takes the VARCHAR(255) mapping of "Column Types by Driver"); a longer value refuses that sign-in and a link matches `(source, external_id)` exactly
    external_id TEXT,
    -- JSON array of cached group memberships
    groups      TEXT,
    -- Last successful OIDC/LDAP/SAML sync timestamp
    last_sync   INTEGER,
    -- Set when the user permanently dismisses the MFA reminder (NULL = reminders continue)
    mfa_reminder_dismissed_at INTEGER,
    -- JSON for app-specific data
    metadata    TEXT
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_users_username ON users(username);
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_email ON users(email);
-- The exact (source, external_id) match of an external user login (UNIQUE like idx_admins_source_external)
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_source_external ON users(source, external_id) WHERE external_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS user_sessions (
    -- Opaque, non-secret session id (random; shown in the session list and used to revoke it); never the cookie value
    id          TEXT PRIMARY KEY,
    -- SHA-256 of the session token the cookie carries; the raw token is never stored and a lookup hashes the presented value
    token_hash  TEXT NOT NULL UNIQUE,
    -- FK to users.id
    user_id     INTEGER NOT NULL,
    -- How the session was authenticated: local (password) or oidc:{provider} / saml:{provider} / ldap:{provider}; provider deletion revokes by this value
    source      TEXT NOT NULL DEFAULT 'local',
    -- The IdP session id (`sid` claim of the id_token) and subject (`sub`) of an oidc:{provider} session; NULL for every other session. Back-channel logout matches on these
    idp_sid     TEXT,
    idp_sub     TEXT,
    ip_address  TEXT NOT NULL,
    user_agent  TEXT,
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    -- Unix timestamp (default: 7 days)
    expires_at  INTEGER NOT NULL,
    last_active INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_user_sessions_user ON user_sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_user_sessions_source ON user_sessions(source);
CREATE INDEX IF NOT EXISTS idx_user_sessions_idp ON user_sessions(source, idp_sid, idp_sub);
CREATE INDEX IF NOT EXISTS idx_user_sessions_expires ON user_sessions(expires_at);

CREATE TABLE IF NOT EXISTS login_failures (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    -- user or admin
    account_kind TEXT NOT NULL,
    -- users.id or admins.id
    account_id   INTEGER NOT NULL,
    created_at   INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_login_failures_account ON login_failures(account_kind, account_id, created_at);

CREATE TABLE IF NOT EXISTS account_locks (
    account_kind TEXT NOT NULL,
    account_id   INTEGER NOT NULL,
    created_at   INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    PRIMARY KEY (account_kind, account_id)
);

CREATE TABLE IF NOT EXISTS password_history (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    account_kind TEXT NOT NULL,
    account_id   INTEGER NOT NULL,
    hash         TEXT NOT NULL,
    created_at   INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_password_history_owner ON password_history(account_kind, account_id, created_at DESC); -- account_kind is validated as `admin` or `user` by the store layer

CREATE TABLE IF NOT EXISTS password_resets (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- SHA256 of token
    token_hash  TEXT NOT NULL UNIQUE,
    -- admin, user
    user_type   TEXT NOT NULL,
    user_id     INTEGER NOT NULL,
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    expires_at  INTEGER NOT NULL,
    used_at     INTEGER
);

CREATE INDEX IF NOT EXISTS idx_password_resets_expires ON password_resets(expires_at);

CREATE TABLE IF NOT EXISTS email_verifications (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- SHA256 of token
    token_hash  TEXT NOT NULL UNIQUE,
    -- admin, user
    user_type   TEXT NOT NULL,
    user_id     INTEGER NOT NULL,
    -- Email being verified
    email       TEXT NOT NULL,
    -- account or notification (an admin has both; a user has account only)
    purpose     TEXT NOT NULL DEFAULT 'account',
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    expires_at  INTEGER NOT NULL,
    verified_at INTEGER
);

CREATE INDEX IF NOT EXISTS idx_email_verifications_expires ON email_verifications(expires_at);

-- created on first save; a missing row means the defaults
CREATE TABLE IF NOT EXISTS user_preferences (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- FK to users.id (one row per user)
    user_id     INTEGER NOT NULL UNIQUE,

    -- Privacy Settings
    -- Show email on public profile
    show_email      INTEGER NOT NULL DEFAULT 0,
    -- Show activity on public profile
    show_activity   INTEGER NOT NULL DEFAULT 1,
    -- Show org memberships on profile
    show_orgs       INTEGER NOT NULL DEFAULT 1,
    -- Appear in user search results
    searchable      INTEGER NOT NULL DEFAULT 1,

    -- Appearance Settings
    -- dark (default), light, auto
    theme           TEXT NOT NULL DEFAULT 'dark',
    -- small, medium, large
    font_size       TEXT NOT NULL DEFAULT 'medium',
    -- Minimize animations
    reduce_motion   INTEGER NOT NULL DEFAULT 0,

    -- Display Settings
    -- auto (the language's own layout), YYYY-MM-DD, MM/DD/YYYY, DD/MM/YYYY
    date_format     TEXT NOT NULL DEFAULT 'auto',
    -- auto (the language's own layout), 12h, 24h
    time_format     TEXT NOT NULL DEFAULT 'auto',

    -- Timestamps
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    -- JSON channel preferences keyed by event (webui, email, web_push)
    notifications TEXT NOT NULL DEFAULT '{}',
    updated_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_user_preferences_user ON user_preferences(user_id);

CREATE TABLE IF NOT EXISTS user_activity (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- users.id; a failed login for an identifier that matches no account has no row
    user_id     INTEGER NOT NULL,
    -- login (the only event type this template writes)
    event_type  TEXT NOT NULL,
    -- success or failure; never a reason, a credential, request content or an IP
    result      TEXT NOT NULL,
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_user_activity_user ON user_activity(user_id, event_type, created_at DESC);

-- one row per user and UTC day, counted from that user's API tokens
CREATE TABLE IF NOT EXISTS api_usage (
    user_id  INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    day      TEXT NOT NULL,
    requests INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (user_id, day)
);

```

**`users.password_hash` note:** for the admin-invite and direct-create flows (private mode), the `users` row is inserted with `password_hash = ''` before the invited user has set a password. Any login/session-creation path MUST reject an empty `password_hash` (treat as "account not yet activated" — same "Invalid credentials" response as a wrong password, never a distinguishing message) so a not-yet-activated account can never be logged into.

### Tables for Feature 4 (orgs/teams)

```sql
CREATE TABLE IF NOT EXISTS orgs (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- URL-safe identifier
    slug        TEXT NOT NULL UNIQUE,
    -- Display name
    name        TEXT NOT NULL,
    description TEXT,
    -- gravatar, upload
    avatar_type TEXT NOT NULL DEFAULT 'gravatar',
    -- the uploaded image's own URL path for the upload type (never an external URL), null for gravatar
    avatar_url  TEXT,
    -- public, private
    visibility  TEXT NOT NULL DEFAULT 'public',
    -- general settings ("Org Settings": stored in orgs)
    website     TEXT,
    location    TEXT,
    -- FK to users.id (creator)
    owner_id    INTEGER NOT NULL,
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    updated_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    -- JSON for app-specific data
    metadata    TEXT
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_orgs_slug ON orgs(slug);
CREATE INDEX IF NOT EXISTS idx_orgs_owner ON orgs(owner_id);

CREATE TABLE IF NOT EXISTS org_members (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- FK to orgs.id
    org_id      INTEGER NOT NULL,
    -- FK to users.id
    user_id     INTEGER NOT NULL,
    -- owner, admin, member
    role        TEXT NOT NULL DEFAULT 'member',
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    UNIQUE(org_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_org_members_org ON org_members(org_id);
CREATE INDEX IF NOT EXISTS idx_org_members_user ON org_members(user_id);

CREATE TABLE IF NOT EXISTS org_preferences (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- FK to orgs.id (one row per org)
    org_id      INTEGER NOT NULL UNIQUE,

    -- Member Settings
    -- Role for new members
    default_member_role TEXT NOT NULL DEFAULT 'member',
    -- Require 2FA for all members
    require_2fa     INTEGER NOT NULL DEFAULT 0,
    -- Allow admins to invite members
    allow_invites   INTEGER NOT NULL DEFAULT 1,

    -- Visibility Settings
    -- Show member list publicly
    show_members    INTEGER NOT NULL DEFAULT 1,
    -- Show org activity publicly (only when IDEA.md defines organization activity)
    show_activity   INTEGER NOT NULL DEFAULT 1,

    -- Notification Settings
    -- Notify admins of new members
    notify_new_member   INTEGER NOT NULL DEFAULT 1,
    -- Notify admins when members leave
    notify_member_leave INTEGER NOT NULL DEFAULT 1,
    -- Notify admins when a member's role changes
    notify_role_change  INTEGER NOT NULL DEFAULT 1,
    -- Notify admins when an organization API token is created or revoked
    notify_token_activity INTEGER NOT NULL DEFAULT 1,
    -- Weekly activity summary (off by default)
    notify_activity_summary INTEGER NOT NULL DEFAULT 0,
    -- Payment and subscription notices (used only when the project defines organization billing)
    notify_billing      INTEGER NOT NULL DEFAULT 1,
    -- Send org notifications to the owner's account email instead of the organization email
    use_owner_email     INTEGER NOT NULL DEFAULT 0,

    -- Timestamps
    created_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    updated_at  INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_org_preferences_org ON org_preferences(org_id);

CREATE TABLE IF NOT EXISTS org_invites (
    id          TEXT PRIMARY KEY,
    org_id      INTEGER NOT NULL REFERENCES orgs(id) ON DELETE CASCADE,
    email       TEXT NOT NULL,
    role        TEXT NOT NULL CHECK(role IN ('admin','member')),
    invited_by  INTEGER NOT NULL REFERENCES users(id),
    token_hash  TEXT UNIQUE NOT NULL,
    created_at  INTEGER NOT NULL,
    -- 7 day TTL
    expires_at  INTEGER NOT NULL,
    accepted    INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_org_invites_org   ON org_invites(org_id);
CREATE INDEX IF NOT EXISTS idx_org_invites_email ON org_invites(email);
```

### Tables for Feature 5 (custom domains)

```sql
CREATE TABLE IF NOT EXISTS custom_domains (
    id                  INTEGER PRIMARY KEY AUTOINCREMENT,

    -- Ownership
    -- user, org
    owner_type          TEXT NOT NULL,
    -- FK to users or orgs
    owner_id            INTEGER NOT NULL,

    -- What the domain serves ("Domain Target"): '' and NULL are the owner's main namespace
    target_type         TEXT NOT NULL DEFAULT '',
    target_id           TEXT,

    -- Domain info
    -- The custom domain
    domain              TEXT NOT NULL UNIQUE,
    -- Is apex domain (no subdomain)
    is_apex             INTEGER NOT NULL DEFAULT 0,
    -- Is wildcard (*.example.com)
    is_wildcard         INTEGER NOT NULL DEFAULT 0,
    -- Whether the name serves the web UI and API ("Domain Uses")
    web_enabled         INTEGER NOT NULL DEFAULT 1,
    -- Whether the owner lets this verified name cover the names under it ("Covered Subdomains")
    cover_subdomains    INTEGER NOT NULL DEFAULT 1,
    -- The verified domain covering this subdomain; NULL when the name is verified itself
    parent_id           INTEGER,

    -- Verification (TXT record ownership: _verify.{domain} TXT "{token}")
    -- pending, verified, failed
    verification_status TEXT NOT NULL DEFAULT 'pending',
    -- Random token the owner must publish in the TXT record
    verification_token  TEXT NOT NULL,
    -- When domain was verified
    verified_at         INTEGER,
    -- Last verification check
    last_check_at       INTEGER,
    -- Number of verification attempts
    check_count         INTEGER NOT NULL DEFAULT 0,

    -- SSL Configuration
    ssl_enabled         INTEGER NOT NULL DEFAULT 0,
    -- none, pending, active, expired, error
    ssl_status          TEXT NOT NULL DEFAULT 'none',
    -- http-01, tls-alpn-01, dns-01
    ssl_challenge       TEXT,
    -- DNS provider (only for dns-01)
    ssl_provider        TEXT,
    -- Encrypted provider credentials (only for dns-01)
    ssl_credentials     TEXT,
    -- Encrypted certificate (PEM)
    ssl_cert_pem        TEXT,
    -- Encrypted private key (PEM)
    ssl_key_pem         TEXT,
    ssl_issued_at       INTEGER,
    ssl_expires_at      INTEGER,
    -- Last SSL error message
    ssl_last_error      TEXT,

    -- Status
    -- pending, active, suspended, error
    status              TEXT NOT NULL DEFAULT 'pending',
    -- Why domain was suspended
    suspended_reason    TEXT,

    -- Timestamps
    created_at          INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    updated_at          INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_custom_domains_owner ON custom_domains(owner_type, owner_id);
CREATE INDEX IF NOT EXISTS idx_custom_domains_status ON custom_domains(status);
CREATE INDEX IF NOT EXISTS idx_custom_domains_ssl_expires ON custom_domains(ssl_expires_at);

CREATE TABLE IF NOT EXISTS custom_domain_audit (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    -- NULL after the domain is force-deleted: the audit rows are kept, never cascaded away
    domain_id       INTEGER REFERENCES custom_domains(id) ON DELETE NO ACTION,
    -- snapshot of the domain name taken when the row is written, so a row stays readable after the domain is gone
    domain_name     TEXT NOT NULL,
    -- created, verified, ssl_issued, target_changed, subdomains_changed, web_changed, suspended, deleted
    action          TEXT NOT NULL,
    -- user, org, admin, system
    actor_type      TEXT NOT NULL,
    actor_id        INTEGER,
    -- JSON details
    details         TEXT,
    created_at      INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_domain_audit_domain ON custom_domain_audit(domain_id);
```

---

## Step 5 — Models

Create `src/models/{feature}.rs`. Check for existing files first (`ls src/models/ 2>/dev/null`); extend rather than overwrite.

All models follow these rules:
- Structs derive `serde::Serialize`, `serde::Deserialize`, and `sqlx::FromRow`
- Validation functions return `Result<(), ValidationError>`, never `panic!`/`unwrap()` on user-supplied input (a module-level `Lazy<Regex>` compiled from a fixed literal pattern is fine — it can only fail on a build-time typo in the pattern itself, never on user data)
- Passwords: Argon2id only (time=3, memory=64MiB, parallelism=4, keylen=32)
- Tokens: SHA-256 hex hash; raw token shown once, never stored
- Security-sensitive equality (hex hash/token comparisons): constant-time via `subtle::ConstantTimeEq`

### `src/models/auth.rs` — shared password + token helpers

`Cargo.toml` needs `argon2 = { version = "0.5", features = ["std"] }`: that feature provides the `OsRng` used here and in the middleware.

```rust
use argon2::{
    password_hash::{rand_core::{OsRng, RngCore}, PasswordHash, PasswordHasher, PasswordVerifier, SaltString},
    Argon2, Params, Version,
};
use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;
use thiserror::Error;
use totp_rs::{Algorithm, Secret, TOTP};

// argon2id parameters — never reduce these values.
const ARGON_TIME_COST: u32 = 3;
// Memory in KB (64 MB)
const ARGON_MEMORY_KB: u32 = 64 * 1024;
const ARGON_PARALLELISM: u32 = 4;
const ARGON_KEY_LEN: usize = 32;

#[derive(Debug, Error)]
pub enum AuthError {
    #[error("hash password: {0}")]
    Hash(#[from] argon2::password_hash::Error),
    #[error("argon2 parameters: {0}")]
    Params(String),
    #[error("generate random bytes: {0}")]
    Rand(String),
}

// hash_password hashes p with argon2id. Returns a self-describing PHC string.
pub fn hash_password(p: &str) -> Result<String, AuthError> {
    let salt = SaltString::generate(&mut OsRng);
    let params = Params::new(ARGON_MEMORY_KB, ARGON_TIME_COST, ARGON_PARALLELISM, Some(ARGON_KEY_LEN))
        .map_err(|e| AuthError::Params(e.to_string()))?;
    let argon2 = Argon2::new(argon2::Algorithm::Argon2id, Version::V0x13, params);
    Ok(argon2.hash_password(p.as_bytes(), &salt)?.to_string())
}

// check_password returns true iff plaintext matches the stored argon2id PHC hash.
// Uses argon2's own constant-time verifier — safe to call even when the stored
// hash is a dummy value used to defend against user-enumeration timing attacks.
pub fn check_password(stored: &str, plaintext: &str) -> bool {
    let Ok(parsed) = PasswordHash::new(stored) else {
        return false;
    };
    Argon2::default()
        .verify_password(plaintext.as_bytes(), &parsed)
        .is_ok()
}

// dummy_password_hash returns a fixed valid argon2id hash used to run
// check_password against when no matching account was found — this keeps
// login latency identical for "wrong password" and "no such user".
pub fn dummy_password_hash() -> &'static str {
    "$argon2id$v=19$m=65536,t=3,p=4$AAAAAAAAAAAAAAAAAAAAAA$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
}

// new_session_id generates a cryptographically random 64-hex-char session ID.
pub fn new_session_id() -> Result<String, AuthError> {
    let mut b = [0u8; 32];
    OsRng.try_fill_bytes(&mut b).map_err(|e| AuthError::Rand(e.to_string()))?;
    Ok(hex::encode(b))
}

const BASE62: &[u8; 62] = b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

// random_base62 returns n uniformly random alphanumeric characters. Bytes >= 248
// (62 * 4) are rejected so the modulo introduces no bias.
fn random_base62(n: usize) -> Result<String, AuthError> {
    let mut out = String::with_capacity(n);
    let mut buf = [0u8; 64];
    while out.len() < n {
        OsRng.try_fill_bytes(&mut buf).map_err(|e| AuthError::Rand(e.to_string()))?;
        for &b in buf.iter() {
            if b < 248 {
                out.push(BASE62[(b % 62) as usize] as char);
                if out.len() == n {
                    break;
                }
            }
        }
    }
    Ok(out)
}

// new_token_raw generates a raw token `{prefix}{32 alphanumeric}` and its SHA-256 hash.
// `prefix` INCLUDES its trailing underscore: one of the TOKEN_PREFIX_* constants
// (`adm_`, `usr_`, `org_`) or a one-shot link-token
// prefix such as `inv_`. Store only the hash. Display the raw token once.
pub fn new_token_raw(prefix: &str) -> Result<(String, String), AuthError> {
    let raw = format!("{prefix}{}", random_base62(32)?);
    let hash = hash_token(&raw);
    Ok((raw, hash))
}

// hash_token returns the SHA-256 hex hash of a raw token string.
pub fn hash_token(raw: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(raw.as_bytes());
    hex::encode(hasher.finalize())
}

// constant_time_eq compares two hex strings in constant time.
pub fn constant_time_eq(a: &str, b: &str) -> bool {
    let (Ok(ab), Ok(bb)) = (hex::decode(a), hex::decode(b)) else {
        return false;
    };
    if ab.is_empty() || bb.is_empty() || ab.len() != bb.len() {
        return false;
    }
    ab.ct_eq(&bb).into()
}

// constant_time_eq_str compares two strings in constant time, safe for empty input.
pub fn constant_time_eq_str(a: &str, b: &str) -> bool {
    let (ab, bb) = (a.as_bytes(), b.as_bytes());
    if ab.is_empty() || bb.is_empty() || ab.len() != bb.len() {
        return false;
    }
    ab.ct_eq(bb).into()
}

// new_totp_secret generates a new RFC 6238 TOTP secret for account_name (the
// admin/user's username or email) and returns the base32 secret to store in
// totp_secrets (encrypted) plus the otpauth:// URI for the QR
// code shown during enrollment.
pub fn new_totp_secret(issuer: &str, account_name: &str) -> Result<(String, String), AuthError> {
    let mut raw = [0u8; 20];
    OsRng.try_fill_bytes(&mut raw).map_err(|e| AuthError::Rand(e.to_string()))?;
    let secret = Secret::Raw(raw.to_vec()).to_encoded();
    let totp = TOTP::new(
        Algorithm::SHA1,
        6,
        1,
        30,
        secret.to_bytes().map_err(|e| AuthError::Rand(e.to_string()))?,
        Some(issuer.to_string()),
        account_name.to_string(),
    )
    .map_err(|e| AuthError::Rand(e.to_string()))?;
    Ok((secret.to_string(), totp.get_url()))
}

// new_recovery_keys returns 10 recovery keys formatted `{8 hex}-{4 hex}` plus their hashes
// to store; the raw keys are shown once.
pub fn new_recovery_keys() -> Result<(Vec<String>, Vec<String>), AuthError> {
    let mut keys = Vec::with_capacity(10);
    let mut hashes = Vec::with_capacity(10);
    for _ in 0..10 {
        let mut b = [0u8; 6];
        OsRng.try_fill_bytes(&mut b).map_err(|e| AuthError::Rand(e.to_string()))?;
        let h = hex::encode(b);
        let key = format!("{}-{}", &h[..8], &h[8..]);
        hashes.push(hash_recovery_key(&key));
        keys.push(key);
    }
    Ok((keys, hashes))
}

// hash_recovery_key hashes a key case-insensitively.
pub fn hash_recovery_key(key: &str) -> String {
    hash_token(&key.trim().to_lowercase())
}

// validate_totp checks code against secret using the standard 30-second step
// and a ±1 step skew window to tolerate clock drift.
pub fn validate_totp(secret: &str, code: &str) -> bool {
    let Ok(bytes) = Secret::Encoded(secret.to_string()).to_bytes() else {
        return false;
    };
    let Ok(totp) = TOTP::new(Algorithm::SHA1, 6, 1, 30, bytes, None, String::new()) else {
        return false;
    };
    totp.check_current(code).unwrap_or(false)
}

#[cfg(test)]
mod tests {
    use super::{hash_recovery_key, new_recovery_keys};

    #[test]
    fn recovery_keys_hash_case_insensitively() {
        let (keys, hashes) = new_recovery_keys().expect("keys");
        assert_eq!(keys.len(), 10);
        assert!(keys[0].len() == 13 && keys[0].as_bytes()[8] == b'-');
        assert_eq!(hash_recovery_key(&keys[0].to_uppercase()), hashes[0]);
    }
}
```

### `src/models/mfa.rs` — two-factor records and at-rest encryption

`Cargo.toml` needs `aes-gcm = "0.10"`, `base64 = "0.22"` and
`webauthn-rs = { version = "0.6", features = ["danger-allow-state-serialisation", "conditional-ui"] }`
(never below 0.6: older releases link OpenSSL and break the static musl build).

```rust
use aes_gcm::{
    aead::{Aead, AeadCore, KeyInit, OsRng},
    Aes256Gcm, Nonce,
};
use base64::{engine::general_purpose::STANDARD, Engine};

use crate::models::auth::{hash_token, AuthError};

// Account types of the two-factor tables.
pub const USER_TYPE_ADMIN: &str = "admin";
pub const USER_TYPE_USER: &str = "user";

// States of a TOTP credential.
pub const TOTP_PENDING_SETUP: &str = "pending_setup";
pub const TOTP_PENDING_ACK: &str = "pending_ack";
pub const TOTP_ACTIVE: &str = "active";

// credential_kind values of a recovery-key acknowledgement.
pub const CREDENTIAL_TOTP: &str = "totp";
pub const CREDENTIAL_PASSKEY: &str = "passkey";

// States of a passkey.
pub const PASSKEY_PENDING_ACK: &str = "pending_ack";
pub const PASSKEY_ACTIVE: &str = "active";

// Purposes of a WebAuthn challenge.
pub const CHALLENGE_REGISTER: &str = "register";
pub const CHALLENGE_LOGIN: &str = "login";
pub const CHALLENGE_REAUTH: &str = "reauth";

// Maps `passkeys`; transports and aaguid stay NULL, the library keeps them in credential_json.
#[derive(Debug, Clone, sqlx::FromRow)]
pub struct Passkey {
    pub id: String,
    pub credential_id: String,
    pub credential_id_hash: String,
    pub user_type: String,
    pub user_id: i64,
    pub name: String,
    pub public_key: String,
    pub sign_count: i64,
    pub rp_id: String,
    pub credential_json: String,
    pub state: String,
    pub pending_expires_at: Option<i64>,
    pub created_at: i64,
    pub last_used: Option<i64>,
}

// Maps `webauthn_challenges`; user_type and user_id are None for a login challenge.
#[derive(Debug, Clone, sqlx::FromRow)]
pub struct WebauthnChallenge {
    pub id: String,
    pub purpose: String,
    pub user_type: Option<String>,
    pub user_id: Option<i64>,
    pub binding: Option<String>,
    pub challenge: String,
    pub rp_id: String,
    pub origin: String,
    pub session_data: String,
    pub expires_at: i64,
}

// Maps `totp_secrets`; secret is the enc:v1: value.
#[derive(Debug, Clone, sqlx::FromRow)]
pub struct TotpSecret {
    pub id: i64,
    pub user_type: String,
    pub user_id: i64,
    pub secret: String,
    pub state: String,
    pub pending_expires_at: Option<i64>,
}

// Maps `recovery_acknowledgements`.
#[derive(Debug, Clone)]
pub struct RecoveryAck {
    pub id_hash: String,
    pub user_type: String,
    pub user_id: i64,
    pub credential_kind: String,
    pub credential_id: String,
    pub set_id: String,
    pub set_digest: String,
    pub expires_at: i64,
}

// Identifies the exact key set an acknowledgement was issued for.
pub fn set_digest(hashes: &[String]) -> String {
    let mut sorted = hashes.to_vec();
    sorted.sort();
    hash_token(&sorted.join("\n"))
}

fn cipher(key: &[u8]) -> Result<Aes256Gcm, AuthError> {
    Aes256Gcm::new_from_slice(key).map_err(|_| AuthError::Rand("encryption key must be 32 bytes".into()))
}

// Returns `enc:v1:{base64 of nonce + AES-256-GCM ciphertext}`.
pub fn encrypt_secret(key: &[u8], plain: &str) -> Result<String, AuthError> {
    let nonce = Aes256Gcm::generate_nonce(&mut OsRng);
    let sealed = cipher(key)?
        .encrypt(&nonce, plain.as_bytes())
        .map_err(|_| AuthError::Rand("encrypt".into()))?;
    let mut raw = nonce.to_vec();
    raw.extend(sealed);
    Ok(format!("enc:v1:{}", STANDARD.encode(raw)))
}

// Reverses encrypt_secret; None for anything it did not produce.
pub fn decrypt_secret(key: &[u8], value: &str) -> Option<String> {
    let raw = STANDARD.decode(value.strip_prefix("enc:v1:")?).ok()?;
    if raw.len() < 12 {
        return None;
    }
    let (nonce, sealed) = raw.split_at(12);
    let plain = cipher(key).ok()?.decrypt(Nonce::from_slice(nonce), sealed).ok()?;
    String::from_utf8(plain).ok()
}
```

### `src/models/reserved.rs` — reserved names

One check shared by every name validator (usernames, org slugs, admin usernames). The
list is SERVER.md's Reserved Names list; it is never loosened by configuration and is
extended only by names the project's `IDEA.md` declares. It runs BEFORE any collision
lookup, on the NFKC-normalized lowercase name, and a reserved name is reported to the
client exactly like a taken name (see `username_invalid` in Step 8). Add the
`unicode-normalization` crate to `Cargo.toml`.

```rust
use std::collections::HashSet;

use once_cell::sync::Lazy;
use unicode_normalization::UnicodeNormalization;

// Privileged names also match when followed by digits (admin1, root2).
const PRIVILEGED_NAMES: &[&str] = &[
    "admin", "administrator", "administration", "root", "superuser", "sysadmin", "sysop", "system",
    "sys", "operator", "owner", "staff", "moderator", "mod", "manager", "management", "manage",
    "console", "panel", "cpanel", "backend", "config", "configuration", "wp-admin", "wp-login",
    "phpmyadmin", "adminer", "webmaster", "postmaster", "hostmaster", "abuse", "noreply",
    "no-reply", "bot", "bots", "anonymous", "guest", "everyone", "nobody", "me", "self", "www",
    "mail", "ftp", "smtp", "imap", "pop", "ns", "ns1", "ns2", "localhost",
];

// Project-specific names go at the end — only those declared in IDEA.md.
const RESERVED_NAMES: &[&str] = &[
    "api", "server", "static", "assets", "healthz", "health", "status", "metrics", "version",
    "webhook", "webhooks", "internal", "private", "public", "well-known", "cgi-bin", "tmp", "temp",
    "backup", "backups", "debug", "test", "dev", "staging", "null", "undefined", "nil", "true",
    "false", "default", "index", "home", "main",
    "login", "logout", "register", "signup", "signin", "signout", "auth", "oauth", "callback",
    "account", "accounts", "profile", "settings", "dashboard", "user", "users", "org", "orgs",
    "organization", "organizations", "team", "teams", "group", "groups", "password", "reset",
    "verify", "invite", "invites", "preferences",
    "search", "explore", "discover", "trending", "help", "support", "docs", "documentation",
    "about", "contact", "terms", "privacy", "legal", "security", "info", "new", "edit", "delete",
    "create", "update", "all", "download", "downloads", "upload", "billing", "sales", "hello",
    "graphql", "mcp", "swagger", "rest", "rpc", "ws", "websocket", "cdn", "media", "uploads",
    "files", "images", "css", "js", "fonts", "img",
    ".well-known", "robots.txt", "sitemap.xml", "feed.xml", "rss.xml", "atom.xml", "favicon.ico",
    "manifest.json", "humans.txt", "security.txt", "llms.txt", "ads.txt", "feed", "rss", "atom",
    "sitemap", "robots", "favicon", "manifest", "browserconfig.xml", "sw.js", "service-worker.js",
];

const RESERVED_EXTENSIONS: &[&str] = &[
    ".xml", ".txt", ".json", ".ico", ".html", ".htm", ".php", ".js", ".css", ".map",
    ".webmanifest", ".png", ".jpg", ".svg", ".zip",
];

static RESERVED_SET: Lazy<HashSet<&'static str>> = Lazy::new(|| {
    RESERVED_NAMES.iter().chain(PRIVILEGED_NAMES.iter()).copied().collect()
});
static PRIVILEGED_SET: Lazy<HashSet<&'static str>> =
    Lazy::new(|| PRIVILEGED_NAMES.iter().copied().collect());

// is_reserved_name reports whether name is reserved: it equals a listed name, begins with
// "." or "_", ends with a file extension, or is a privileged name followed by digits.
pub fn is_reserved_name(name: &str) -> bool {
    let lowered: String = name.nfkc().collect::<String>().trim().to_lowercase();
    let n: &str = lowered.strip_prefix('@').unwrap_or(&lowered);
    if n.is_empty() {
        return false;
    }
    if n.starts_with('.') || n.starts_with('_') {
        return true;
    }
    if RESERVED_SET.contains(n) {
        return true;
    }
    if RESERVED_EXTENSIONS.iter().any(|ext| n.ends_with(ext)) {
        return true;
    }
    let base = n.trim_end_matches(|c: char| c.is_ascii_digit());
    base.len() != n.len() && PRIVILEGED_SET.contains(base)
}

#[cfg(test)]
mod tests {
    use super::is_reserved_name;

    #[test]
    fn reserved_name_matching() {
        for (input, want) in [
            ("api", true),
            ("admin", true),
            ("Admin", true),
            (" root ", true),
            ("admin1", true),
            ("root42", true),
            (".hidden", true),
            ("_private", true),
            ("notes.json", true),
            ("\u{ff41}\u{ff44}\u{ff4d}\u{ff49}\u{ff4e}", true),
            ("alice", false),
            ("alice1", false),
            ("", false),
        ] {
            assert_eq!(is_reserved_name(input), want, "is_reserved_name({input:?})");
        }
    }
}

// The extra list for regular usernames only (impersonation, role and brand words).
const USERNAME_BLOCKLIST: &[&str] = &[
    "admin", "administrator", "root", "system", "sysadmin", "superuser", "master", "owner", "operator",
    "manager", "moderator", "mod", "staff", "support", "helpdesk", "help", "service", "daemon", "server",
    "host", "node", "cluster", "api", "www", "web", "mail", "email", "smtp", "ftp", "ssh", "dns", "proxy",
    "gateway", "router", "firewall", "localhost", "local", "internal", "external", "public", "private",
    "network", "database", "db", "cache", "redis", "mysql", "postgres", "mongodb", "elastic", "nginx",
    "apache", "docker", "healthz", "metrics", "swagger", "app", "application", "bot", "robot", "crawler",
    "spider", "scraper", "webhook", "callback", "cron", "scheduler", "worker", "queue", "job", "task",
    "process", "microservice", "lambda", "function", "auth", "authentication", "login", "logout", "signin",
    "signout", "signup", "register", "password", "passwd", "token", "oauth", "sso", "saml", "ldap",
    "kerberos", "security", "secure", "ssl", "tls", "certificate", "cert", "key", "secret", "credential",
    "session", "guest", "anonymous", "anon", "user", "users", "member", "members", "subscriber", "editor",
    "author", "contributor", "reviewer", "auditor", "analyst", "developer", "dev", "devops", "engineer",
    "architect", "designer", "tester", "qa", "billing", "finance", "legal", "hr", "sales", "marketing", "ceo",
    "cto", "cfo", "coo", "founder", "cofounder", "account", "accounts", "profile", "profiles", "settings",
    "config", "configuration", "dashboard", "panel", "console", "portal", "home", "index", "main", "default",
    "null", "nil", "undefined", "void", "true", "false", "test", "testing", "debug", "demo", "example",
    "sample", "temp", "temporary", "tmp", "backup", "archive", "log", "logs", "audit", "report", "reports",
    "analytics", "stats", "status", "about", "contact", "privacy", "terms", "docs", "rest", "graphql", "grpc",
    "websocket", "ws", "wss", "http", "https", "endpoint", "endpoints", "route", "routes", "path", "url",
    "uri", "hook", "hooks", "event", "events", "stream", "autodiscover", "blog", "news", "article",
    "articles", "post", "posts", "page", "pages", "feed", "rss", "atom", "sitemap", "robots", "favicon",
    "static", "assets", "images", "image", "img", "media", "upload", "uploads", "download", "downloads",
    "file", "files", "document", "documents", "message", "messages", "chat", "notification", "notifications",
    "alert", "alerts", "inbox", "outbox", "sent", "draft", "drafts", "spam", "abuse", "flag", "block", "mute",
    "ban", "shop", "store", "cart", "checkout", "order", "orders", "invoice", "invoices", "payment",
    "payments", "subscription", "subscriptions", "plan", "plans", "pricing", "refund", "coupon", "discount",
    "follow", "follower", "followers", "following", "friend", "friends", "like", "likes", "share", "shares",
    "comment", "comments", "reply", "mention", "mentions", "tag", "tags", "group", "groups", "team", "teams",
    "community", "communities", "forum", "forums", "channel", "channels", "official", "verified", "trusted",
    "partner", "affiliate", "sponsor", "brand", "trademark", "copyright", "policy", "policies", "tos", "eula",
    "gdpr", "dmca", "fuck", "shit", "ass", "bitch", "bastard", "damn", "cunt", "dick", "penis", "vagina",
    "sex", "porn", "xxx", "nude", "naked", "nsfw", "kill", "murder", "death", "die", "suicide", "hate",
    "nazi", "hitler", "racist", "racism", "terrorist", "terrorism", "isis", "alqaeda", "0", "1", "123",
    "1234", "12345", "000", "111", "666", "911", "420", "69", "info", "noreply", "no-reply", "donotreply",
    "mailer", "postmaster", "webmaster", "hostmaster", "junk", "trash", "{project_name}", "{project_org}",
];

// Any username containing one of these is blocked too.
const CRITICAL_TERMS: &[&str] = &["admin", "root", "system", "mod", "official", "verified"];

// is_blocked_username checks the list on a normalized name; extra is user.reserved_names,
// which extends the list and never replaces it. Server admin names are exempt.
pub fn is_blocked_username(name: &str, extra: &[String]) -> bool {
    CRITICAL_TERMS.iter().any(|t| name.contains(t))
        || USERNAME_BLOCKLIST.contains(&name)
        || extra.iter().any(|e| e.trim().to_lowercase() == name)
}
```

### `src/models/admin.rs`

```rust
use once_cell::sync::Lazy;
use regex::Regex;
use serde::{Deserialize, Serialize};
use sqlx::FromRow;
use thiserror::Error;


#[derive(Debug, Error)]
pub enum ValidationError {
    #[error("username must be 2-39 characters: a-z, 0-9 and single hyphens")]
    InvalidUsername,
    #[error("invalid email address")]
    InvalidEmail,
    // Reserved names are reported to the client exactly like taken names.
    #[error("name is reserved")]
    Reserved,
}

// role of the primary admin.
pub const ROLE_SUPERADMIN: &str = "superadmin";

// Maps `invites` rows of kind server_admin.
#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct AdminInvite {
    pub id: i64,
    #[serde(skip_serializing)]
#[sqlx(rename = "code_hash")]
    pub token_hash: String,
    pub role: String,
    // "active" | "used" | "revoked" | "expired"
    pub status: String,
    pub created_by: i64,
    pub created_at: i64,
    pub expires_at: i64,
    pub max_uses: i64,
    #[sqlx(rename = "use_count")]
    pub used_count: i64,
}

impl AdminInvite {
    pub fn usable(&self, now: i64) -> bool {
        self.status != "revoked" && now <= self.expires_at && (self.max_uses == 0 || self.used_count < self.max_uses)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct Admin {
    pub id: i64,
    pub username: String,
    pub email: String,
    #[serde(skip_serializing)]
    #[sqlx(rename = "password")]
    pub password_hash: String,
    pub role: String,
    pub enabled: bool,
    pub created_at: i64,
    pub updated_at: i64,
    pub last_login: Option<i64>,
    // None = general mail goes to email
    pub notification_email: Option<String>,
    // None = unknown, which counts as expired when max_age_days is set
    pub password_changed_at: Option<i64>,
    // the restriction lives on the account: every session and token of it is restricted
    pub must_change_password: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct AdminSession {
    // opaque id shown in session lists and used to revoke; never the cookie value
    pub id: String,
    // SHA-256 of the session cookie value; lookups hash the presented value
    pub token_hash: String,
    // "local" or oidc:{provider}, saml:{provider}, ldap:{provider}
    pub source: String,
    pub admin_id: i64,
    #[sqlx(rename = "ip_address")]
    pub ip: String,
    pub user_agent: String,
    pub created_at: i64,
    pub expires_at: i64,
    #[sqlx(rename = "last_active")]
    pub last_seen: i64,
}

impl AdminSession {
    pub fn expired(&self, now: i64) -> bool {
        now > self.expires_at
    }
}

// validate_admin_username checks an admin username. It must not be reserved and must not
// equal any section name under /server/{admin_path}/ — `admin_root_paths` is the project's
// `valid_admin_root_paths` set. Run it when an admin is created (setup, invite,
// external-identity first login) and whenever a username changes.
pub fn validate_admin_username(u: &str, admin_root_paths: &[&str]) -> Result<(), ValidationError> {
    use unicode_normalization::UnicodeNormalization;
    if crate::models::reserved::is_reserved_name(u) {
        return Err(ValidationError::Reserved);
    }
    let n: String = u.nfkc().collect::<String>().trim().to_lowercase();
    if admin_root_paths.iter().any(|p| p.to_lowercase() == n) {
        return Err(ValidationError::Reserved);
    }
    crate::models::user::check_name_shape(&n).map_err(|_| ValidationError::InvalidUsername)
}

pub fn validate_admin_email(e: &str) -> Result<(), ValidationError> {
    crate::models::user::validate_email(e).map_err(|_| ValidationError::InvalidEmail)
}

#[cfg(test)]
mod tests {
    use super::{validate_admin_username, ValidationError};

    #[test]
    fn admin_username_rejects_reserved_names_and_admin_sections() {
        let sections = ["security", "Settings", "ops-console"];
        assert!(matches!(validate_admin_username("login", &sections), Err(ValidationError::Reserved)));
        assert!(matches!(validate_admin_username("ops-console", &sections), Err(ValidationError::Reserved)));
        assert!(matches!(validate_admin_username("OPS-CONSOLE", &sections), Err(ValidationError::Reserved)));
        assert!(validate_admin_username("maria", &sections).is_ok());
    }
}
```

### `src/models/token.rs`

```rust
use serde::{Deserialize, Serialize};
use sqlx::FromRow;

// Token format is `{prefix}{32 alphanumeric}`; agent tokens reuse the owner prefix with scope `agent`.
pub const TOKEN_PREFIX_ADMIN: &str = "adm_";
pub const TOKEN_PREFIX_USER: &str = "usr_";
pub const TOKEN_PREFIX_ORG: &str = "org_";

pub const TOKEN_SCOPE_GLOBAL: &str = "global";
pub const TOKEN_SCOPE_READ_WRITE: &str = "read-write";
pub const TOKEN_SCOPE_READ: &str = "read";

// Token maps the unified `tokens` table.
#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct Token {
    pub id: i64,
    // "admin" | "user" | "org"
    pub owner_type: String,
    pub owner_id: i64,
    pub name: String,
    // SHA-256 hex — never the raw token
    #[serde(skip_serializing)]
    pub token_hash: String,
    // First 8 chars of the raw token, display only
    pub token_prefix: String,
    // Last 4 chars of the raw token, display only
    pub token_last4: String,
    // "global" | "read-write" | "read"
    pub scope: String,
    pub expires_at: Option<i64>,
    pub last_used_at: Option<i64>,
    pub created_at: i64,
}

impl Token {
    pub fn expired(&self, now: i64) -> bool {
        matches!(self.expires_at, Some(exp) if now > exp)
    }
}

pub fn valid_token_scope(s: &str) -> bool {
    matches!(s, TOKEN_SCOPE_GLOBAL | TOKEN_SCOPE_READ_WRITE | TOKEN_SCOPE_READ)
}

// scope_allows reports whether a token holding `have` may perform an action that needs
// `need` ("read" or "write"): global and read-write allow both, read allows read only.
pub fn scope_allows(have: &str, need: &str) -> bool {
    match have {
        TOKEN_SCOPE_GLOBAL | TOKEN_SCOPE_READ_WRITE => need == "read" || need == "write",
        TOKEN_SCOPE_READ => need == "read",
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::{scope_allows, valid_token_scope};

    #[test]
    fn scope_matrix() {
        for (have, need, want) in [
            ("global", "write", true),
            ("global", "read", true),
            ("read-write", "write", true),
            ("read-write", "read", true),
            ("read", "read", true),
            ("read", "write", false),
            ("", "read", false),
            ("writer", "write", false),
        ] {
            assert_eq!(scope_allows(have, need), want, "scope_allows({have:?}, {need:?})");
        }
        assert!(valid_token_scope("read-write") && !valid_token_scope("admin"));
    }
}
```

### `src/models/user.rs`

```rust
use once_cell::sync::Lazy;
use regex::Regex;
use serde::{Deserialize, Serialize};
use sqlx::FromRow;
use thiserror::Error;

// Lowercase letters, digits and hyphens, starting and ending with a letter or digit.
static USER_USERNAME_RE: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"^[a-z0-9]([a-z0-9-]*[a-z0-9])?$").unwrap());
static EMAIL_LOCAL_RE: Lazy<Regex> = Lazy::new(|| Regex::new(r"^[a-z0-9.+_-]+$").unwrap());
static EMAIL_DOMAIN_RE: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"^[a-z0-9][a-z0-9.-]*[a-z0-9]\.[a-z]{2,}$").unwrap());

#[derive(Debug, Error)]
pub enum ValidationError {
    #[error("username must be 2-39 characters: a-z, 0-9 and single hyphens, not at the start or end")]
    InvalidUsername,
    #[error("invalid email address")]
    InvalidEmail,
    #[error("password must be at least 8 characters")]
    PasswordTooShort,
    #[error("password cannot start or end with whitespace")]
    PasswordWhitespace,
    // Reserved names are reported to the client exactly like taken names.
    #[error("name is reserved")]
    Reserved,
}

// Maps `server_roles`; the store (de)serializes permissions_json.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Role {
    pub id: i64,
    pub name: String,
    pub permissions: Vec<String>,
    pub builtin: bool,
    pub created_at: i64,
    pub updated_at: i64,
}

// The canonical regular-user permission catalogue.
pub const PERMISSIONS: [&str; 4] = ["read", "write", "delete", "moderate"];

// Maps `user_activity` rows of event_type login.
#[derive(Debug, Clone, Serialize, FromRow)]
pub struct LoginEvent {
    #[sqlx(rename = "created_at")]
    pub at: i64,
    // the store selects (result = 'success') AS success
    pub success: bool,
}

// Maps `api_usage`.
#[derive(Debug, Clone, Serialize, FromRow)]
pub struct UsageDay {
    pub day: String,
    pub requests: i64,
}

// The appearance columns of `user_preferences`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, FromRow)]
pub struct Appearance {
    pub theme: String,
    pub font_size: String,
    pub date_format: String,
    pub time_format: String,
    pub reduce_motion: bool,
}

// What an account without saved preferences has.
impl Default for Appearance {
    fn default() -> Self {
        Self {
            theme: "dark".to_string(),
            font_size: "medium".to_string(),
            date_format: "auto".to_string(),
            time_format: "auto".to_string(),
            reduce_motion: false,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct User {
    pub id: i64,
    pub username: String,
    pub email: String,
    #[sqlx(rename = "verified")]
    pub email_verified: bool,
    #[serde(skip_serializing)]
    // empty = NULL, only while account_status is pending_activation
    #[sqlx(rename = "password")]
    pub password_hash: String,
    pub display_name: String,
    pub avatar_url: String,
    pub bio: String,
    pub created_at: i64,
    pub updated_at: i64,
    pub last_login: Option<i64>,
    pub enabled: bool,
    // "active" | "pending_activation" | "deleted"
    pub account_status: String,
    pub purge_after: Option<i64>,
    pub location: String,
    pub website: String,
    pub timezone: Option<String>,
    // "public" | "private"
    pub visibility: String,
    // show_email and show_orgs live in user_preferences; the store joins them
    pub show_email: bool,
    pub show_orgs: bool,
    pub org_visibility: bool,
    // server_roles.name, joined by the store
    pub role: String,
    // true when the account has an active TOTP secret or passkey, computed by the store
    pub two_factor_enabled: bool,
    // None = unknown, which counts as expired when max_age_days is set
    pub password_changed_at: Option<i64>,
    // the restriction lives on the account: every session and token of it is restricted
    pub must_change_password: bool,
}

// One entry of the locked-accounts list; locked_until is None for a permanent lock.
#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct LockedAccount {
    #[sqlx(rename = "account_kind")]
    pub kind: String,
    #[sqlx(rename = "account_id")]
    pub id: i64,
    pub locked_until: Option<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct UserSession {
    // opaque id shown in session lists and used to revoke; never the cookie value
    pub id: String,
    // SHA-256 of the session cookie value; lookups hash the presented value
    pub token_hash: String,
    // "local" or oidc:{provider}, saml:{provider}, ldap:{provider}
    pub source: String,
    pub user_id: i64,
    #[sqlx(rename = "ip_address")]
    pub ip: String,
    pub user_agent: String,
    pub created_at: i64,
    pub expires_at: i64,
    #[sqlx(rename = "last_active")]
    pub last_seen: i64,
}

impl UserSession {
    pub fn expired(&self, now: i64) -> bool {
        now > self.expires_at
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct PasswordReset {
    pub id: i64,
    // "user" or "admin"
    pub user_type: String,
    pub user_id: i64,
    #[serde(skip_serializing)]
    pub token_hash: String,
    pub created_at: i64,
    pub expires_at: i64,
    // None until the link was used
    pub used_at: Option<i64>,
}

impl PasswordReset {
    pub fn expired(&self, now: i64) -> bool {
        now > self.expires_at
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct UserInvite {
    pub id: i64,
    pub username: String,
    #[sqlx(rename = "created_by")]
    pub invited_by: i64,
    #[serde(skip_serializing)]
#[sqlx(rename = "code_hash")]
    pub token_hash: String,
    pub role: String,
    // "active" | "used" | "revoked" | "expired"
    pub status: String,
    pub created_at: i64,
    pub expires_at: i64,
    pub max_uses: i64,
    #[sqlx(rename = "use_count")]
    pub used_count: i64,
}

impl UserInvite {
    pub fn expired(&self, now: i64) -> bool {
        now > self.expires_at
    }

    pub fn exhausted(&self) -> bool {
        self.max_uses != 0 && self.used_count >= self.max_uses
    }

    pub fn valid(&self, now: i64) -> bool {
        self.status != "revoked" && !self.expired(now) && !self.exhausted()
    }
}

// normalize_name trims, applies NFKC, lowercases and removes one leading "@". Names are stored and compared in this form.
pub fn normalize_name(n: &str) -> String {
    use unicode_normalization::UnicodeNormalization;
    let n = n.nfkc().collect::<String>().trim().to_lowercase();
    n.strip_prefix('@').map(str::to_string).unwrap_or(n)
}

// normalize_email trims and lowercases. Emails are stored and compared in this form.
pub fn normalize_email(e: &str) -> String {
    e.trim().to_lowercase()
}

pub fn check_name_shape(n: &str) -> Result<(), ValidationError> {
    if n.len() < 2 || n.len() > 39 || !USER_USERNAME_RE.is_match(n) || n.contains("--") {
        return Err(ValidationError::InvalidUsername);
    }
    Ok(())
}

// validate_username checks reserved names first, then the username blocklist, then the shape.
// A blocked name is reported exactly like a reserved one.
pub fn validate_username(u: &str) -> Result<(), ValidationError> {
    let n = normalize_name(u);
    if crate::models::reserved::is_reserved_name(&n) || crate::models::reserved::is_blocked_username(&n, &[]) {
        return Err(ValidationError::Reserved);
    }
    check_name_shape(&n)
}

// validate_email applies the template's address rules to the normalized form.
pub fn validate_email(e: &str) -> Result<(), ValidationError> {
    let e = normalize_email(e);
    let Some((local, domain)) = e.split_once('@') else {
        return Err(ValidationError::InvalidEmail);
    };
    let bad_local = local.len() > 64 || local.starts_with('.') || local.ends_with('.') || local.contains("..");
    if e.len() > 254 || bad_local || domain.len() > 255 {
        return Err(ValidationError::InvalidEmail);
    }
    if !EMAIL_LOCAL_RE.is_match(local) || !EMAIL_DOMAIN_RE.is_match(domain) {
        return Err(ValidationError::InvalidEmail);
    }
    Ok(())
}

pub fn validate_password(p: &str) -> Result<(), ValidationError> {
    if p.len() < 8 {
        return Err(ValidationError::PasswordTooShort);
    }
    if p.starts_with(' ') || p.ends_with(' ') {
        return Err(ValidationError::PasswordWhitespace);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{validate_email, validate_username};

    #[test]
    fn username_and_email_rules() {
        for bad in ["a", "-ab", "ab-", "a--b", "a_b", "support", "my-admin-x"] {
            assert!(validate_username(bad).is_err(), "{bad}");
        }
        assert!(validate_username("Jo-99").is_ok());
        for bad in ["a@localhost", ".a@example.com", "a..b@example.com", "nope"] {
            assert!(validate_email(bad).is_err(), "{bad}");
        }
        assert!(validate_email("User.Name+tag@Example.COM").is_ok());
    }
}
```

### `src/models/org.rs`

```rust
use once_cell::sync::Lazy;
use regex::Regex;
use serde::{Deserialize, Serialize};
use sqlx::FromRow;
use thiserror::Error;

static ORG_SLUG_RE: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"^[a-z0-9]([a-z0-9-]*[a-z0-9])?$").unwrap());

#[derive(Debug, Error)]
pub enum ValidationError {
    #[error("slug must be 2-39 characters")]
    InvalidLength,
    #[error("slug must be lowercase alphanumeric with hyphens; no leading/trailing hyphens")]
    InvalidFormat,
    #[error("slug cannot contain consecutive hyphens")]
    ConsecutiveHyphens,
    // Reserved names are reported to the client exactly like taken names.
    #[error("name is reserved")]
    Reserved,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct Org {
    pub id: i64,
    pub slug: String,
    pub name: String,
    pub description: String,
    pub website: String,
    pub location: String,
    // "public" | "private"
    pub visibility: String,
    pub avatar_url: String,
    pub owner_id: i64,
    pub created_at: i64,
    pub updated_at: i64,
    // the member settings live in org_preferences; the store joins them
    pub default_member_role: String,
    pub allow_invites: bool,
    pub require_2fa: bool,
    pub show_members: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct OrgMember {
    pub id: i64,
    pub org_id: i64,
    pub user_id: i64,
    // "owner" | "admin" | "member"
    pub role: String,
    #[sqlx(rename = "created_at")]
    pub joined_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct OrgInvite {
    pub id: String,
    pub org_id: i64,
    pub email: String,
    pub role: String,
    pub invited_by: i64,
    #[serde(skip_serializing)]
    pub token_hash: String,
    pub created_at: i64,
    pub expires_at: i64,
    pub accepted: bool,
}

pub fn validate_org_slug(slug: &str) -> Result<(), ValidationError> {
    let slug = slug.trim().to_lowercase();
    if crate::models::reserved::is_reserved_name(&slug) {
        return Err(ValidationError::Reserved);
    }
    if slug.len() < 2 || slug.len() > 39 {
        return Err(ValidationError::InvalidLength);
    }
    if !ORG_SLUG_RE.is_match(&slug) {
        return Err(ValidationError::InvalidFormat);
    }
    if slug.contains("--") {
        return Err(ValidationError::ConsecutiveHyphens);
    }
    Ok(())
}
```

### `src/models/domain.rs`

```rust
use serde::{Deserialize, Serialize};
use sqlx::FromRow;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum ValidationError {
    #[error("domain cannot be empty")]
    Empty,
    #[error("domain must not include the scheme (no https://)")]
    HasScheme,
    #[error("domain name too long")]
    TooLong,
    #[error("domain must not contain a path")]
    HasPath,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow)]
pub struct CustomDomain {
    pub id: i64,
    pub domain: String,
    // "user" | "org"
    pub owner_type: String,
    #[serde(skip_serializing)]
    pub owner_id: i64,
    // the store selects (verification_status = 'verified') AS verified. It also keeps verified_at,
    // last_check_at, check_count, status, is_apex, is_wildcard and the custom_domain_audit rows.
    pub verified: bool,
    // public DNS challenge; empty on a covered name
    #[sqlx(rename = "verification_token")]
    pub verify_token: String,
    // "" = the owner's main namespace
    pub target_type: String,
    pub target_id: Option<String>,
    pub web_enabled: bool,
    pub cover_subdomains: bool,
    // set on a name covered by a verified parent
    pub parent_id: Option<i64>,
    // "" or a reason such as "covering_off"
    pub suspended_reason: String,
    pub ssl_enabled: bool,
    // "none" | "pending" | "active" | "expired" | "error"
    pub ssl_status: String,
    pub ssl_challenge: Option<String>,
    pub ssl_provider: Option<String>,
    // encrypted values are never serialized
    #[serde(skip_serializing)]
    pub ssl_credentials: Option<String>,
    #[serde(skip_serializing)]
    pub ssl_cert_pem: Option<String>,
    #[serde(skip_serializing)]
    pub ssl_key_pem: Option<String>,
    pub ssl_issued_at: Option<i64>,
    pub ssl_expires_at: Option<i64>,
    pub ssl_last_error: Option<String>,
    pub created_at: i64,
    pub updated_at: i64,
}

pub fn validate_domain(domain: &str) -> Result<String, ValidationError> {
    let domain = domain.trim().to_lowercase();
    if domain.is_empty() {
        return Err(ValidationError::Empty);
    }
    if domain.starts_with("http") {
        return Err(ValidationError::HasScheme);
    }
    if domain.len() > 253 {
        return Err(ValidationError::TooLong);
    }
    if domain.contains('/') {
        return Err(ValidationError::HasPath);
    }
    Ok(domain)
}
```

---

## Step 6 — Middleware

Create `src/middlewares/auth.rs`. Extend if it already exists.

```rust
use axum::{
    body::Body,
    extract::{Request, State},
    http::StatusCode,
    middleware::Next,
    response::{IntoResponse, Response},
};
use serde_json::json;
use std::sync::Arc;

use crate::models::auth::hash_token;
use crate::models::token::scope_allows;

// Values inserted into request extensions by the auth middlewares.
#[derive(Debug, Clone)]
pub struct AdminId(pub i64);
#[derive(Debug, Clone)]
pub struct UserId(pub i64);
#[derive(Debug, Clone)]
pub struct OrgId(pub i64);
#[derive(Debug, Clone)]
pub struct TokenContext {
    pub token_id: i64,
    // "global" | "read-write" | "read"
    pub scope: String,
    pub owner_type: String,
}

fn unauthorized(message: &str) -> Response {
    (
        StatusCode::UNAUTHORIZED,
        axum::Json(json!({"ok": false, "error": "UNAUTHORIZED", "message": message})),
    )
        .into_response()
}

// bearer_challenge builds the RFC 6750 §3 WWW-Authenticate value. `error` is None (no
// credential presented), "invalid_token" or "insufficient_scope"; an empty realm omits it.
fn bearer_challenge(realm: &str, error: Option<&str>) -> String {
    let mut parts = Vec::new();
    if !realm.is_empty() {
        parts.push(format!("realm=\"{realm}\""));
    }
    if let Some(e) = error {
        parts.push(format!("error=\"{e}\""));
    }
    if parts.is_empty() {
        "Bearer".to_string()
    } else {
        format!("Bearer {}", parts.join(", "))
    }
}

// with_challenge attaches the WWW-Authenticate header to a 401/403 response.
fn with_challenge(mut res: Response, challenge: String) -> Response {
    if let Ok(v) = axum::http::HeaderValue::from_str(&challenge) {
        res.headers_mut().insert(axum::http::header::WWW_AUTHENTICATE, v);
    }
    res
}

// bearer_token returns the token from `Authorization: Bearer {token}`. Bearer is the ONLY
// accepted form: X-API-Key, API-Key, X-Auth-Token, X-Access-Token, X-Token, Token, Basic,
// Digest and a `?token=` query parameter are never read, so such a request is anonymous.
// The scheme match is case-insensitive (RFC 7235).
fn bearer_token(req: &Request<Body>) -> Option<String> {
    let v = req.headers().get(axum::http::header::AUTHORIZATION)?.to_str().ok()?;
    if v.len() < 8 || !v.as_bytes()[..7].eq_ignore_ascii_case(b"Bearer ") {
        return None;
    }
    let t = v[7..].trim();
    if t.is_empty() {
        None
    } else {
        Some(t.to_string())
    }
}

fn forbidden(message: &str) -> Response {
    (
        StatusCode::FORBIDDEN,
        axum::Json(json!({"ok": false, "error": "FORBIDDEN", "message": message})),
    )
        .into_response()
}

#[derive(askama::Template)]
#[template(path = "auth/csrf_error.html")]
struct CsrfErrorTemplate {
    back: String,
}

// CsrfClient keeps what csrf_failed needs after the request body is consumed.
struct CsrfClient {
    accept: String,
    agent: String,
    back: String,
}

impl CsrfClient {
    fn of(req: &Request<Body>) -> Self {
        let header = |name| {
            req.headers()
                .get(name)
                .and_then(|v: &axum::http::HeaderValue| v.to_str().ok())
                .unwrap_or_default()
                .to_string()
        };
        Self {
            accept: header(axum::http::header::ACCEPT),
            agent: header(axum::http::header::USER_AGENT).to_lowercase(),
            back: format!("/{}", req.uri().path().trim_start_matches(['/', '\\'])),
        }
    }
}

// csrf_failed answers 403 in the format the client asked for: JSON, plain text, or the themed page.
fn csrf_failed(client: CsrfClient) -> Response {
    let tool = ["curl/", "wget/", "httpie/"].iter().any(|p| client.agent.starts_with(p));
    if client.accept.contains("application/json") {
        return (
            StatusCode::FORBIDDEN,
            axum::Json(json!({"ok": false, "error": "CSRF_FAILED", "message": "CSRF token validation failed"})),
        )
            .into_response();
    }
    let line = "CSRF_FAILED: CSRF token validation failed\n";
    if !client.accept.contains("text/html") && (client.accept.contains("text/plain") || tool) {
        return (StatusCode::FORBIDDEN, line).into_response();
    }
    match askama::Template::render(&CsrfErrorTemplate { back: client.back }) {
        Ok(page) => (StatusCode::FORBIDDEN, axum::response::Html(page)).into_response(),
        Err(_) => (StatusCode::FORBIDDEN, line).into_response(),
    }
}

fn session_cookie(req: &Request<Body>, name: &str) -> Option<String> {
    let header = req.headers().get(axum::http::header::COOKIE)?.to_str().ok()?;
    for part in header.split(';') {
        let part = part.trim();
        if let Some(value) = part.strip_prefix(&format!("{name}=")) {
            return Some(value.to_string());
        }
    }
    None
}

// Template lifetimes, used when the configured value is unset: admin 30d, user 7d, idle 24h.
pub const ADMIN_SESSION_MAX_AGE: i64 = 2_592_000;
pub const USER_SESSION_MAX_AGE: i64 = 604_800;
pub const SESSION_IDLE_TIMEOUT: i64 = 86_400;

pub fn or_default(value: i64, default: i64) -> i64 {
    if value > 0 { value } else { default }
}

// require_admin validates the admin_session cookie. Returns 401 if absent/expired.
// The one route, web and API, a restricted account may still use (logout needs no auth).
const CHANGE_REQUIRED_PATH: &str = "/server/auth/password/change-required";

// Answers for an account that must set a new password first. It reads the request before the
// future starts, so the middleware stays Send (a request body is not Sync).
fn password_change_due<'a>(
    state: &'a crate::state::AppState,
    req: &Request<Body>,
    kind: &'a str,
    id: i64,
) -> impl std::future::Future<Output = Option<Response>> + Send + use<'a> {
    let path = req
        .extensions()
        .get::<axum::extract::OriginalUri>()
        .map_or_else(|| req.uri().path(), |uri| uri.0.path())
        .to_string();
    let page = !path.starts_with("/api/") && matches!(*req.method(), axum::http::Method::GET | axum::http::Method::HEAD);
    async move {
        if path.ends_with(CHANGE_REQUIRED_PATH) {
            return None;
        }
        let body = |status: StatusCode, code: &str, message: &str| {
            (status, axum::Json(serde_json::json!({"ok": false, "error": code, "message": message}))).into_response()
        };
        match state.db.must_change_password(kind, id).await {
            Ok(false) => None,
            Err(_) => Some(body(StatusCode::INTERNAL_SERVER_ERROR, "SERVER_ERROR", "Something went wrong")),
            Ok(true) if page => Some(axum::response::Redirect::to(CHANGE_REQUIRED_PATH).into_response()),
            Ok(true) => Some(body(StatusCode::FORBIDDEN, "PASSWORD_CHANGE_REQUIRED", "Set a new password first")),
        }
    }
}

// Admits an admin session, a user session or a token; it guards the change-required routes.
pub async fn require_account(
    state: State<Arc<crate::state::AppState>>,
    req: Request<Body>,
    next: Next,
) -> Response {
    if bearer_token(&req).is_some() {
        require_token(state, req, next).await
    } else if session_cookie(&req, "{internal_name}_admin_session").is_some() {
        require_admin(state, req, next).await
    } else {
        require_user(state, req, next).await
    }
}

pub async fn require_admin(
    State(state): State<Arc<crate::state::AppState>>,
    mut req: Request<Body>,
    next: Next,
) -> Response {
    // The /api/ mirrors also take an adm_ Bearer token: read scope for GET and HEAD, write otherwise.
    if is_api_request(&req) && bearer_token(&req).is_some() {
        if let Err(res) = authenticate_token(&state, &mut req).await {
            return res;
        }
        let need = if matches!(*req.method(), axum::http::Method::GET | axum::http::Method::HEAD) {
            "read"
        } else {
            "write"
        };
        let allowed = req
            .extensions()
            .get::<TokenContext>()
            .is_some_and(|t| t.owner_type == "admin" && crate::models::token::scope_allows(&t.scope, need));
        if !allowed {
            return with_challenge(forbidden("Insufficient scope"), bearer_challenge("", Some("insufficient_scope")));
        }
        if let Some(id) = req.extensions().get::<AdminId>().map(|a| a.0) {
            if let Some(res) = password_change_due(&state, &req, "admin", id).await {
                return res;
            }
        }
        return next.run(req).await;
    }
    let Some(id) = session_cookie(&req, "{internal_name}_admin_session") else {
        return unauthorized("Authentication required");
    };
    let now = chrono::Utc::now().timestamp();
    // Only the hash of the cookie value is stored.
    let id = crate::models::auth::hash_token(&id);
    let idle = or_default(state.cfg.server.auth.admin.session_idle_timeout, SESSION_IDLE_TIMEOUT);
    match state.db.get_admin_session(&id).await {
        Ok(Some(session)) if !session.expired(now) && now - session.last_seen <= idle => {
            let admin_id = session.admin_id;
            let db = state.db.clone();
            let sid = id.clone();
            // HEAD and OPTIONS never extend a session.
            if !matches!(*req.method(), axum::http::Method::HEAD | axum::http::Method::OPTIONS) {
                tokio::spawn(async move {
                    let _ = db.touch_admin_session(&sid).await;
                });
            }
            if let Some(res) = password_change_due(&state, &req, "admin", admin_id).await {
                return res;
            }
            req.extensions_mut().insert(AdminId(admin_id));
            next.run(req).await
        }
        _ => unauthorized("Session expired"),
    }
}

// require_user validates the user_session cookie. Returns 401 if absent/expired.
pub async fn require_user(
    State(state): State<Arc<crate::state::AppState>>,
    mut req: Request<Body>,
    next: Next,
) -> Response {
    let Some(id) = session_cookie(&req, "{internal_name}_user_session") else {
        return unauthorized("Authentication required");
    };
    let now = chrono::Utc::now().timestamp();
    // Only the hash of the cookie value is stored.
    let id = crate::models::auth::hash_token(&id);
    let idle = or_default(state.cfg.server.auth.users.session_idle_timeout, SESSION_IDLE_TIMEOUT);
    match state.db.get_user_session(&id).await {
        Ok(Some(session)) if !session.expired(now) && now - session.last_seen <= idle => {
            let user_id = session.user_id;
            let db = state.db.clone();
            let sid = id.clone();
            // HEAD and OPTIONS never extend a session.
            if !matches!(*req.method(), axum::http::Method::HEAD | axum::http::Method::OPTIONS) {
                tokio::spawn(async move {
                    let _ = db.touch_user_session(&sid).await;
                });
            }
            if let Some(res) = password_change_due(&state, &req, "user", user_id).await {
                return res;
            }
            req.extensions_mut().insert(UserId(user_id));
            next.run(req).await
        }
        _ => unauthorized("Session expired"),
    }
}

// load_user sets user context if a valid session cookie is present; always continues.
pub async fn load_user(
    State(state): State<Arc<crate::state::AppState>>,
    mut req: Request<Body>,
    next: Next,
) -> Response {
    if let Some(id) = session_cookie(&req, "{internal_name}_user_session") {
        let now = chrono::Utc::now().timestamp();
        let id = crate::models::auth::hash_token(&id);
        let idle = or_default(state.cfg.server.auth.users.session_idle_timeout, SESSION_IDLE_TIMEOUT);
        if let Ok(Some(session)) = state.db.get_user_session(&id).await {
            if !session.expired(now) && now - session.last_seen <= idle {
                req.extensions_mut().insert(UserId(session.user_id));
            }
        }
    }
    next.run(req).await
}

// Failed authentications per IP (limit.rate.auth_failures.per_ip), per token prefix and server-wide, in 900 s.
pub const AUTH_FAILURE_LIMIT: usize = 5;
pub const AUTH_FAILURE_WINDOW: i64 = 900;
pub const AUTH_FAILURE_PREFIX_LIMIT: usize = 20;
pub const AUTH_FAILURE_GLOBAL_LIMIT: usize = 1000;

fn failure_count(key: &str, record: bool) -> usize {
    use std::collections::HashMap;
    use std::sync::{Mutex, OnceLock};
    static FAILURES: OnceLock<Mutex<HashMap<String, Vec<i64>>>> = OnceLock::new();
    let now = chrono::Utc::now().timestamp();
    let mut map = FAILURES.get_or_init(Default::default).lock().unwrap_or_else(|e| e.into_inner());
    let hits = map.entry(key.to_string()).or_default();
    hits.retain(|at| *at > now - AUTH_FAILURE_WINDOW);
    if record {
        hits.push(now);
    }
    hits.len()
}

// auth_locked reports whether ip has spent its failure budget; every request from it is then refused.
pub fn auth_locked(ip: &str) -> bool {
    failure_count(&format!("ip:{ip}"), false) >= AUTH_FAILURE_LIMIT
}

// record_auth_failure counts one failed authentication and reports whether the prefix or server-wide
// budget is now spent; those two never block a request that presents a valid token.
pub fn record_auth_failure(ip: &str, prefix: &str) -> bool {
    failure_count(&format!("ip:{ip}"), true);
    let mut spent = failure_count("global", true) > AUTH_FAILURE_GLOBAL_LIMIT;
    if !prefix.is_empty() {
        spent = failure_count(&format!("prefix:{prefix}"), true) > AUTH_FAILURE_PREFIX_LIMIT || spent;
    }
    spent
}

pub fn too_many_failures() -> Response {
    let body = json!({"ok": false, "error": "RATE_LIMITED", "message": "Too many requests"});
    let mut res = (StatusCode::TOO_MANY_REQUESTS, axum::Json(body)).into_response();
    res.headers_mut().insert("Retry-After", axum::http::HeaderValue::from(AUTH_FAILURE_WINDOW));
    res
}

// reject_token answers a failed bearer check: 429 once a shared budget is spent, else 401.
fn reject_token(ip: &str, raw: &str, realm: &str) -> Response {
    if record_auth_failure(ip, raw.get(..8).unwrap_or("")) {
        return too_many_failures();
    }
    with_challenge(unauthorized("Invalid or expired token"), bearer_challenge(realm, Some("invalid_token")))
}

// require_token validates the Bearer token and sets the owner ID (AdminId, UserId or OrgId)
// plus TokenContext in the request extensions. The realm is `state.cfg.server.name`
// ({project_name}). A missing token is 401 with `WWW-Authenticate: Bearer realm="{project_name}"`;
// an invalid or expired token adds `error="invalid_token"`. A revoked token has no row
// (revoking deletes it), so it is "invalid" too. No response echoes the Authorization value.
pub async fn require_token(
    State(state): State<Arc<crate::state::AppState>>,
    mut req: Request<Body>,
    next: Next,
) -> Response {
    if let Err(res) = authenticate_token(&state, &mut req).await {
        return res;
    }
    let owner = req
        .extensions()
        .get::<AdminId>()
        .map(|a| ("admin", a.0))
        .or_else(|| req.extensions().get::<UserId>().map(|u| ("user", u.0)));
    if let Some((kind, id)) = owner {
        if let Some(res) = password_change_due(&state, &req, kind, id).await {
            return res;
        }
    }
    next.run(req).await
}

// The full request path: nested routers strip their prefix from the request URI.
fn is_api_request(req: &Request<Body>) -> bool {
    req.extensions()
        .get::<axum::extract::OriginalUri>()
        .map_or_else(|| req.uri().path(), |uri| uri.0.path())
        .starts_with("/api/")
}

// authenticate_token validates the Bearer token and puts its owner and scope on the request.
async fn authenticate_token(state: &crate::state::AppState, req: &mut Request<Body>) -> Result<(), Response> {
    let realm = state.cfg.server.name.clone();
    // Without connection info the peer is unspecified, which shares one budget.
    let peer = req
        .extensions()
        .get::<axum::extract::ConnectInfo<std::net::SocketAddr>>()
        .map_or_else(|| std::net::SocketAddr::from(([0, 0, 0, 0], 0)), |c| c.0);
    let ip = crate::middlewares::rate_limit::client_ip(req.headers(), peer);
    if auth_locked(&ip) {
        return Err(too_many_failures());
    }
    let Some(raw) = bearer_token(req) else {
        return Err(with_challenge(
            unauthorized("Authentication required"),
            bearer_challenge(&realm, None),
        ));
    };
    // `{prefix}_{32 chars}` with one prefix per holder: a malformed token is rejected before
    // any database lookup.
    let want_owner = match raw.split_once('_') {
        Some(("adm", body)) if body.len() == 32 => "admin",
        Some(("usr", body)) if body.len() == 32 => "user",
        Some(("org", body)) if body.len() == 32 => "org",
        _ => {
            return Err(reject_token(&ip, &raw, &realm));
        }
    };
    let hash = hash_token(&raw);
    let now = chrono::Utc::now().timestamp();
    match state.db.get_token(&hash).await {
        // An agent token (adm_/usr_/org_ with scope `agent`) is valid only on the agents/*
        // routes, which this builder does not create; it is rejected everywhere here.
        Ok(Some(token)) if token.owner_type == want_owner && !token.expired(now) && token.scope == "agent" => {
            Err(with_challenge(forbidden("Insufficient scope"), bearer_challenge("", Some("insufficient_scope"))))
        }
        Ok(Some(token)) if token.owner_type == want_owner && !token.expired(now) => {
            let token_id = token.id;
            let db = state.db.clone();
            tokio::spawn(async move {
                let _ = db.touch_token(token_id).await;
            });
            req.extensions_mut().insert(TokenContext {
                token_id: token.id,
                scope: token.scope.clone(),
                owner_type: token.owner_type.clone(),
            });
            match token.owner_type.as_str() {
                "admin" => {
                    req.extensions_mut().insert(AdminId(token.owner_id));
                }
                "org" => {
                    req.extensions_mut().insert(OrgId(token.owner_id));
                }
                _ => {
                    req.extensions_mut().insert(UserId(token.owner_id));
                }
            }
            Ok(())
        }
        _ => Err(reject_token(&ip, &raw, &realm)),
    }
}

// require_scope returns middleware that checks the token in context may perform an action
// needing `scope` ("read" or "write"): global and read-write allow both, read allows read only.
// A valid token without the scope is 403 with `WWW-Authenticate: Bearer error="insufficient_scope"`.
pub fn require_scope(
    scope: &'static str,
) -> impl Fn(Request<Body>, Next) -> std::pin::Pin<Box<dyn std::future::Future<Output = Response> + Send>>
       + Clone {
    move |req: Request<Body>, next: Next| {
        Box::pin(async move {
            let allowed = req
                .extensions()
                .get::<TokenContext>()
                .map(|ctx| scope_allows(&ctx.scope, scope))
                .unwrap_or(false);
            if !allowed {
                return with_challenge(
                    forbidden("Insufficient scope"),
                    bearer_challenge("", Some("insufficient_scope")),
                );
            }
            next.run(req).await
        })
    }
}

// Shared by no other app on the host.
const CSRF_COOKIE: &str = "{project_name}_csrf";

// The stored csrf_token_secret and, during the rotation grace period, its previous value. Set
// once at startup; it is never generated per process.
pub static CSRF_SECRET: std::sync::OnceLock<(Vec<u8>, Option<Vec<u8>>)> = std::sync::OnceLock::new();

// Frontend paths a signed message or setup token protects instead: the setup-token form, SAML
// ACS and SLO endpoints and declared cross-site callbacks.
pub static CSRF_EXEMPT: std::sync::OnceLock<Vec<String>> = std::sync::OnceLock::new();

// Set at startup when this process terminates TLS itself.
pub static SERVES_TLS: std::sync::OnceLock<bool> = std::sync::OnceLock::new();

// TLS here or, from a trusted proxy, X-Forwarded-Proto: https.
fn request_is_https(req: &Request<Body>) -> bool {
    SERVES_TLS.get().copied().unwrap_or(false)
        || (from_trusted_proxy(req) && header_text(req, "x-forwarded-proto").eq_ignore_ascii_case("https"))
}

fn from_trusted_proxy(req: &Request<Body>) -> bool {
    req.extensions()
        .get::<axum::extract::ConnectInfo<std::net::SocketAddr>>()
        .is_some_and(|peer| crate::middlewares::rate_limit::trusted_proxy(peer.0.ip().to_canonical()))
}

fn header_text<'a>(req: &'a Request<Body>, name: &str) -> &'a str {
    req.headers().get(name).and_then(|v| v.to_str().ok()).unwrap_or_default()
}

fn csrf_mac(secret: &[u8], nonce: &str) -> String {
    use hmac::{Hmac, Mac};
    let Ok(mut mac) = Hmac::<sha2::Sha256>::new_from_slice(secret) else {
        return String::new();
    };
    mac.update(format!("csrf-v1|{nonce}").as_bytes());
    hex::encode(mac.finalize().into_bytes())
}

fn valid_csrf_value(value: &str) -> bool {
    let (Some((nonce, sum)), Some((current, previous))) = (value.split_once('.'), CSRF_SECRET.get()) else {
        return false;
    };
    let signs = |secret: &[u8]| crate::models::auth::constant_time_eq_str(sum, &csrf_mac(secret, nonce));
    signs(current) || previous.as_deref().is_some_and(signs)
}

// A signed {nonce}.{mac} value: 32 random bytes and their HMAC-SHA256.
fn new_csrf_token(secret: &[u8]) -> String {
    use argon2::password_hash::rand_core::{OsRng, RngCore};
    use base64::Engine;
    let mut b = [0u8; 32];
    OsRng.fill_bytes(&mut b);
    let nonce = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(b);
    let mac = csrf_mac(secret, &nonce);
    format!("{nonce}.{mac}")
}

// Whether another site started the request; a missing or null Origin proves nothing.
fn cross_site(req: &Request<Body>) -> bool {
    match header_text(req, "sec-fetch-site") {
        "cross-site" => return true,
        "" => {}
        _ => return false,
    }
    let origin = match header_text(req, "origin") {
        "" | "null" => header_text(req, "referer"),
        origin => origin,
    };
    let Ok(origin) = url::Url::parse(origin) else {
        return false;
    };
    let Some(host) = origin.host_str() else {
        return false;
    };
    let authority = origin.port().map_or_else(|| host.to_string(), |port| format!("{host}:{port}"));
    let own = |name: &str| authority.eq_ignore_ascii_case(header_text(req, name));
    !(own("host") || (from_trusted_proxy(req) && own("x-forwarded-host")))
}

// The Set-Cookie value of the CSRF cookie; a max_age of 0 removes it.
pub fn csrf_cookie(token: &str, max_age: i64, secure: bool) -> String {
    let secure = if secure { "; Secure" } else { "" };
    format!("{CSRF_COOKIE}={token}; Path=/; Max-Age={max_age}; SameSite=Lax{secure}")
}

// Mount on the whole router: cookies lose Secure on a plain HTTP request, which would drop them.
pub async fn secure_cookies(req: Request<Body>, next: Next) -> Response {
    let https = request_is_https(&req);
    let mut res = next.run(req).await;
    if !https {
        use axum::http::{header::SET_COOKIE, HeaderValue};
        let cookies: Vec<HeaderValue> = res
            .headers()
            .get_all(SET_COOKIE)
            .iter()
            .filter_map(|v| v.to_str().ok())
            .filter_map(|v| HeaderValue::from_str(&v.replace("; Secure", "")).ok())
            .collect();
        res.headers_mut().remove(SET_COOKIE);
        for cookie in cookies {
            res.headers_mut().append(SET_COOKIE, cookie);
        }
    }
    res
}

// The per-request token. Page handlers read it from the request extensions and set it as
// `csrf_token` on the template data.
#[derive(Debug, Clone)]
pub struct CsrfToken(pub String);

// The frontend CSRF middleware; mount it on the HTML route group only, never on /api. Every HTML
// form carries `<input type="hidden" name="csrf_token" value="{{ csrf_token }}">` as its first
// field. The cookie is rotated on logout only.
pub async fn csrf_double(mut req: Request<Body>, next: Next) -> Response {
    if is_api_request(&req)
        || header_text(&req, "upgrade").eq_ignore_ascii_case("websocket")
        || CSRF_EXEMPT.get().is_some_and(|paths| paths.iter().any(|p| p == req.uri().path()))
    {
        return next.run(req).await;
    }
    let Some((secret, _)) = CSRF_SECRET.get() else {
        return axum::http::StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    let client = CsrfClient::of(&req);
    let held = session_cookie(&req, CSRF_COOKIE).filter(|v| valid_csrf_value(v));

    if matches!(
        req.method(),
        &axum::http::Method::GET | &axum::http::Method::HEAD | &axum::http::Method::OPTIONS
    ) {
        let token = held.unwrap_or_else(|| new_csrf_token(secret));
        let cookie = csrf_cookie(&token, 30 * 24 * 3600, request_is_https(&req));
        req.extensions_mut().insert(CsrfToken(token));
        let mut res = next.run(req).await;
        if let Ok(value) = axum::http::HeaderValue::from_str(&cookie) {
            res.headers_mut().append(axum::http::header::SET_COOKIE, value);
        }
        return res;
    }

    let Some(held) = held else {
        return csrf_failed(client);
    };
    if cross_site(&req) {
        return csrf_failed(client);
    }
    req.extensions_mut().insert(CsrfToken(held.clone()));

    let header_token = req
        .headers()
        .get("X-CSRF-Token")
        .and_then(|v| v.to_str().ok())
        .map(str::to_string);

    // Header clients (JSON APIs) skip the body-buffering path entirely.
    // Form clients need the body read once and put back for the handler.
    let submitted = match header_token {
        Some(t) => Some(t),
        None => {
            let (parts, body) = req.into_parts();
            let Ok(bytes) = axum::body::to_bytes(body, 1024 * 1024).await else {
                return csrf_failed(client);
            };
            let form_value = url::form_urlencoded::parse(&bytes)
                .find(|(k, _)| k == "csrf_token")
                .map(|(_, v)| v.into_owned());
            req = Request::from_parts(parts, Body::from(bytes));
            form_value
        }
    };

    let Some(submitted) = submitted else {
        return csrf_failed(client);
    };
    if !crate::models::auth::constant_time_eq_str(&submitted, &held) {
        return csrf_failed(client);
    }
    next.run(req).await
}
```

The project's `db` module must expose an `AuthDb` trait (or equivalent inherent methods on the shared `Db` type) implementing:

```rust
use async_trait::async_trait;

#[async_trait]
pub trait AuthDb: Send + Sync {
    async fn get_admin_session(&self, id: &str) -> sqlx::Result<Option<crate::models::admin::AdminSession>>;
    async fn touch_admin_session(&self, id: &str) -> sqlx::Result<()>;
    async fn get_user_session(&self, id: &str) -> sqlx::Result<Option<crate::models::user::UserSession>>;
    async fn touch_user_session(&self, id: &str) -> sqlx::Result<()>;
    // get_token looks a token up by SHA-256 hash.
    async fn get_token(&self, hash: &str) -> sqlx::Result<Option<crate::models::token::Token>>;
    // touch_token sets last_used_at to now and counts the request in api_usage for a user token.
    async fn touch_token(&self, id: i64) -> sqlx::Result<()>;
    // The account's must_change_password; kind is "admin" or "user".
    async fn must_change_password(&self, kind: &str, id: i64) -> sqlx::Result<bool>;
}
```

---

## Step 7 — Rate limiter

Create `src/middlewares/rate_limit.rs` if a rate limiter does not already exist. Use a sliding window counter backed by a `rate_limits` table in the server DB.

```rust
use axum::{
    body::Body,
    extract::{ConnectInfo, Request, State},
    http::{HeaderMap, StatusCode},
    middleware::Next,
    response::{IntoResponse, Response},
};
use ipnet::IpNet;
use serde_json::json;
use std::collections::HashMap;
use std::net::{IpAddr, SocketAddr};
use std::sync::{Arc, Mutex, OnceLock};

// rate_limit_for returns a tower middleware fn bound to one endpoint key.
// `max` requests are allowed per `window_secs` per client IP.
pub fn rate_limit_for(
    key: &'static str,
    max: i64,
    window_secs: i64,
) -> impl Fn(
    State<Arc<crate::state::AppState>>,
    ConnectInfo<SocketAddr>,
    Request<Body>,
    Next,
) -> std::pin::Pin<Box<dyn std::future::Future<Output = Response> + Send>>
       + Clone {
    move |State(state): State<Arc<crate::state::AppState>>,
          ConnectInfo(addr): ConnectInfo<SocketAddr>,
          req: Request<Body>,
          next: Next| {
        Box::pin(async move {
            // Responses that could reveal whether an account exists never return before the floor.
            let floor = key
                .starts_with("server.auth.")
                .then(|| tokio::time::Instant::now() + std::time::Duration::from_millis(100));
            let response = limited(key, max, window_secs, state, addr, req, next).await;
            if let Some(deadline) = floor {
                tokio::time::sleep_until(deadline).await;
            }
            response
        })
    }
}

async fn limited(
    key: &str,
    max: i64,
    window_secs: i64,
    state: Arc<crate::state::AppState>,
    addr: SocketAddr,
    req: Request<Body>,
    next: Next,
) -> Response {
    let bucket = format!("{key}:{}", client_ip(req.headers(), addr));
    let now = chrono::Utc::now().timestamp();
    let (count, prev, start) = match state.db.hit_rate_limit(&bucket, now, window_secs).await {
        Ok(hit) => hit,
        // The limit stays enforced from memory while the counter store is down; it never fails open.
        Err(_) => {
            if !memory_allow(&bucket, max, now - window_secs, now) {
                return rate_limited(window_secs);
            }
            return next.run(req).await;
        }
    };
    // sliding window: the previous window weighs by the part of it still inside
    if prev * (window_secs - (now - start)) + count * window_secs > max * window_secs {
        return rate_limited(window_secs);
    }
    next.run(req).await
}

fn rate_limited(retry_after: i64) -> Response {
    let body = json!({"ok": false, "error": "RATE_LIMITED", "message": "Too many requests"});
    let mut resp = (StatusCode::TOO_MANY_REQUESTS, axum::Json(body)).into_response();
    resp.headers_mut().insert("Retry-After", axum::http::HeaderValue::from(retry_after));
    resp
}

// Spends one of the 5 login attempts per 15 minutes that each identifier has.
pub fn allow_login_identifier(identifier: &str) -> Result<(), Response> {
    let now = chrono::Utc::now().timestamp();
    let bucket = format!("login-id:{}", crate::models::auth::hash_token(identifier));
    if memory_allow(&bucket, 5, now - 900, now) {
        return Ok(());
    }
    Err(rate_limited(900))
}

fn memory_allow(bucket: &str, max: i64, window_start: i64, now: i64) -> bool {
    static HITS: OnceLock<Mutex<HashMap<String, Vec<i64>>>> = OnceLock::new();
    let mut map = HITS.get_or_init(Default::default).lock().unwrap_or_else(|e| e.into_inner());
    // Bounded: at the cap, drop buckets idle for an hour (the longest window), else one arbitrary bucket.
    if !map.contains_key(bucket) && map.len() >= 10_000 {
        map.retain(|_, hits| hits.last().is_some_and(|at| *at >= now - 3600));
        if map.len() >= 10_000 {
            if let Some(key) = map.keys().next().cloned() {
                map.remove(&key);
            }
        }
    }
    let hits = map.entry(bucket.to_string()).or_default();
    hits.retain(|at| *at >= window_start);
    let allowed = (hits.len() as i64) < max;
    if allowed {
        hits.push(now);
    }
    allowed
}

// TRUSTED_PROXIES is proxy.trusted and CLIENT_IP_HEADER is proxy.ip_header; set them once at startup.
pub static TRUSTED_PROXIES: OnceLock<Vec<IpNet>> = OnceLock::new();
pub static CLIENT_IP_HEADER: OnceLock<String> = OnceLock::new();

const CLIENT_IP_HEADERS: [&str; 6] =
    ["x-forwarded-for", "forwarded", "cf-connecting-ip", "true-client-ip", "x-real-ip", "x-client-ip"];

// Loopback, private and link-local peers are always trusted.
pub(crate) fn trusted_proxy(ip: IpAddr) -> bool {
    let local = match ip {
        IpAddr::V4(a) => a.is_loopback() || a.is_private() || a.is_link_local(),
        IpAddr::V6(a) => a.is_loopback() || a.is_unique_local() || a.is_unicast_link_local(),
    };
    local || TRUSTED_PROXIES.get().is_some_and(|nets| nets.iter().any(|n| n.contains(&ip)))
}

fn parse_ip(v: &str) -> Option<IpAddr> {
    let v = v.trim().trim_matches('"');
    v.parse::<SocketAddr>()
        .map(|a| a.ip())
        .or_else(|_| v.trim_start_matches('[').trim_end_matches(']').parse::<IpAddr>())
        .ok()
        .map(|a| a.to_canonical())
}

// client_ip returns the client address. Proxy headers count only when the TCP peer is trusted,
// and a chain is walked right to left to the first untrusted hop.
pub fn client_ip(headers: &HeaderMap, peer: SocketAddr) -> String {
    let peer = peer.ip().to_canonical();
    if !trusted_proxy(peer) {
        return peer.to_string();
    }
    let pinned = CLIENT_IP_HEADER.get().map(String::as_str).filter(|h| !h.is_empty() && *h != "auto");
    let names: Vec<&str> = pinned.map_or_else(|| CLIENT_IP_HEADERS.to_vec(), |h| vec![h]);
    for name in names {
        let mut hops = Vec::new();
        for value in headers.get_all(name).iter().filter_map(|v| v.to_str().ok()) {
            for part in value.split(',') {
                if name.eq_ignore_ascii_case("forwarded") {
                    let found = part.split(';').find_map(|pair| {
                        let (k, v) = pair.trim().split_once('=')?;
                        k.eq_ignore_ascii_case("for").then_some(v)
                    });
                    hops.push(found.unwrap_or_default());
                } else {
                    hops.push(part);
                }
            }
        }
        let mut client = peer;
        for hop in hops.iter().rev() {
            let Some(ip) = parse_ip(hop) else { break };
            client = ip;
            if !trusted_proxy(ip) {
                break;
            }
        }
        if client != peer {
            return client.to_string();
        }
    }
    peer.to_string()
}

#[cfg(test)]
mod tests {
    use super::{client_ip, memory_allow};
    use axum::http::HeaderMap;

    #[test]
    fn proxy_headers_count_only_from_trusted_peers() {
        let mut headers = HeaderMap::new();
        headers.insert("x-forwarded-for", "192.0.2.66, 198.51.100.1, 10.0.0.3".parse().expect("header"));
        let public = "203.0.113.9:5000".parse().expect("addr");
        let private = "10.0.0.2:5000".parse().expect("addr");
        assert_eq!(client_ip(&headers, public), "203.0.113.9");
        assert_eq!(client_ip(&headers, private), "198.51.100.1");
    }

    #[test]
    fn memory_counter_enforces_the_limit() {
        assert!(memory_allow("t:1", 1, 0, 1));
        assert!(!memory_allow("t:1", 1, 0, 2));
    }
}
```

The project's `db` module must expose:

```rust
use async_trait::async_trait;

#[async_trait]
pub trait RateLimitDb: Send + Sync {
    async fn hit_rate_limit(&self, key: &str, now: i64, window: i64) -> sqlx::Result<(i64, i64, i64)>;
}
```

Rate limit defaults — baked in as constants, configurable via server config:

| Endpoint | Max | Window |
|----------|-----|--------|
| `server.auth.login` (shared admin + user form) | 5 | 900s (15 min) |
| `server.auth.register` | 5 | 3600s (1 hr) |
| `server.auth.password.forgot` | 3 | 3600s (1 hr) |
| `server.auth.password.reset` | 3 | 3600s (1 hr) |
| `server.auth.verify` | 5 | 3600s (1 hr) |
| `auth.totp_verify` | 10 | 300s (5 min) |
| `auth.password_change` | 3 | 3600s (1 hr) |
| `auth.invite_create` | 20 | 3600s (1 hr) |
| `server.auth.invite.user` | 10 | 3600s (1 hr) |
| `api.read` (GET/HEAD) | 120 | 60s |
| `api.write` (POST/PUT/PATCH/DELETE) | 10 | 60s |
| `api.health` | 120 | 60s |
| Global burst (all endpoints combined) | 240 | 60s |

---

## Step 8 — Handlers

Create `src/handlers/{feature}.rs` for each selected feature.

### Handler rules

- Extract JSON body with `axum::Json<T>` — cap request body size via `RequestBodyLimitLayer` (1 MiB) at the router layer
- Validate inputs using model validators before any DB call
- For login flows: **always call `check_password` even when the user is not found** (against `dummy_password_hash()`) — prevents timing oracle
- Use identical error messages for "wrong password" and "no such user": `"Invalid credentials"`
- Set session cookies: `HttpOnly; SameSite=Strict; Path=/`, `Secure` on HTTPS (`secure_cookies`)
- JSON success: `{"ok":true,"data":{...}}` with status 200/201, via `axum::Json(body)` — no manual
  trailing newline (the Go auth-builder appends `\n` because it writes JSON manually with
  `fmt.Fprintf`/`json.Encoder`, which trails a newline by default; axum's `Json` extractor does
  not, so do not add one here — this is an intentional framework difference, not a bug)
- JSON error: `{"ok":false,"error":"CODE","message":"human text"}`, same framing as above

Config paths below follow the structs from Step 12 (`state.cfg.server.auth.*`) plus the project's own `server.name`, `server.admin_path` and `server.base_url` values. Substitute the project's actual accessor path if its config struct nests differently.

### Shared handler helpers (`src/handlers/response.rs`)

```rust
use axum::{
    body::Bytes,
    extract::{FromRequest, FromRequestParts, Query, Request},
    http::request::Parts,
   
};
use serde::Serialize;
use std::collections::HashMap;
use serde::de::DeserializeOwned;
use axum::{
    http::{header, HeaderMap, HeaderValue, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use serde_json::{json, Value};
use std::net::SocketAddr;

// ok returns 200 {"ok":true,"data":{...}}.
pub fn ok(data: Value) -> Response {
    (StatusCode::OK, Json(json!({"ok": true, "data": data}))).into_response()
}

// created returns 201 {"ok":true,"data":{...}}.
pub fn created(data: Value) -> Response {
    (StatusCode::CREATED, Json(json!({"ok": true, "data": data}))).into_response()
}

// ok_empty returns 200 {"ok":true} for handlers with no payload.
pub fn ok_empty() -> Response {
    (StatusCode::OK, Json(json!({"ok": true}))).into_response()
}

// err returns the standard error envelope.
pub fn err(status: StatusCode, code: &str, message: &str) -> Response {
    (
        status,
        Json(json!({"ok": false, "error": code, "message": message})),
    )
        .into_response()
}

// Both the default and the maximum of `limit`.
const DEFAULT_PAGE_LIMIT: usize = 250;

// The `page` and `limit` query of a list route; out of range is 422.
pub struct Page {
    pub page: usize,
    pub limit: usize,
}

impl<S: Send + Sync> FromRequestParts<S> for Page {
    type Rejection = Response;

    async fn from_request_parts(parts: &mut Parts, state: &S) -> Result<Self, Self::Rejection> {
        let invalid = || err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Invalid page or limit");
        let Query(query) = Query::<HashMap<String, String>>::from_request_parts(parts, state)
            .await
            .map_err(|_| invalid())?;
        let read = |name: &str, default: usize, max: usize| match query.get(name) {
            None => Ok(default),
            Some(raw) => raw.parse::<usize>().ok().filter(|v| (1..=max).contains(v)).ok_or_else(invalid),
        };
        Ok(Page {
            page: read("page", 1, usize::MAX)?,
            limit: read("limit", DEFAULT_PAGE_LIMIT, DEFAULT_PAGE_LIMIT)?,
        })
    }
}

impl Page {
    // The list envelope: `data` is this page's array and `pagination` sits beside it.
    pub fn respond<T: Serialize>(&self, items: &[T]) -> Response {
        let total = items.len();
        let start = (self.page - 1).saturating_mul(self.limit).min(total);
        let end = start.saturating_add(self.limit).min(total);
        (
            StatusCode::OK,
            Json(json!({
                "ok": true,
                "data": &items[start..end],
                "pagination": {
                    "page": self.page,
                    "limit": self.limit,
                    "total": total,
                    "pages": total.div_ceil(self.limit).max(1),
                },
            })),
        )
            .into_response()
    }
}

// Input is a request body sent as JSON or as a browser form.
pub struct Input<T>(pub T);

// The fields a form sends as a checkbox or hidden flag.
const FORM_BOOLEANS: [&str; 10] = [
    "acknowledged",
    "show_email",
    "show_orgs",
    "org_visibility",
    "allow_invites",
    "require_2fa",
    "show_members",
    "reduce_motion",
    "cover_subdomains",
    "web_enabled",
];

fn invalid_body() -> Response {
    err(StatusCode::BAD_REQUEST, "BAD_REQUEST", "Request body is not valid")
}

// A checkbox follows its hidden 0 field, so the last value wins.
fn decode_form<T: DeserializeOwned>(body: &[u8]) -> Result<T, Response> {
    let mut fields = serde_json::Map::new();
    for (key, value) in url::form_urlencoded::parse(body) {
        // A checkbox group repeats its key.
        if key == "permissions" {
            let list = fields.entry("permissions").or_insert_with(|| serde_json::Value::Array(Vec::new()));
            if let serde_json::Value::Array(list) = list {
                list.push(serde_json::Value::String(value.into_owned()));
            }
            continue;
        }
        let value = if key == "replacement_role_id" || key == "member_id" {
            serde_json::Value::from(value.parse::<i64>().unwrap_or_default())
        } else if FORM_BOOLEANS.contains(&key.as_ref()) {
            let Ok(on) = crate::config::parse_bool(&value, false) else {
                return Err(err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Not a yes/no value"));
            };
            serde_json::Value::Bool(on)
        } else {
            serde_json::Value::String(value.into_owned())
        };
        fields.insert(key.into_owned(), value);
    }
    serde_json::from_value(serde_json::Value::Object(fields)).map_err(|_| invalid_body())
}

impl<S, T> FromRequest<S> for Input<T>
where
    S: Send + Sync,
    T: DeserializeOwned + Send,
{
    type Rejection = Response;

    async fn from_request(req: Request, state: &S) -> Result<Self, Self::Rejection> {
        let form = req
            .headers()
            .get(axum::http::header::CONTENT_TYPE)
            .and_then(|v| v.to_str().ok())
            .is_some_and(|v| v.starts_with("application/x-www-form-urlencoded"));
        let parsed = if form {
            let body = Bytes::from_request(req, state).await.map_err(|_| invalid_body())?;
            decode_form(&body)?
        } else {
            Json::<T>::from_request(req, state).await.map(|Json(v)| v).map_err(|_| invalid_body())?
        };
        Ok(Input(parsed))
    }
}

// server_error is the generic 500 used whenever a DB call fails — it never
// leaks the underlying error text to the client.
pub fn server_error() -> Response {
    err(
        StatusCode::INTERNAL_SERVER_ERROR,
        "SERVER_ERROR",
        "Something went wrong. Please try again",
    )
}

// session_cookie builds a session cookie with the mandatory security attributes.
pub fn session_cookie(name: &str, value: &str, path: &str, max_age: i64) -> String {
    format!("{name}={value}; Path={path}; Max-Age={max_age}; HttpOnly; Secure; SameSite=Strict")
}

// cleared_cookie builds the immediate-expiry form of the same cookie.
pub fn cleared_cookie(name: &str, path: &str) -> String {
    format!("{name}=; Path={path}; Max-Age=0; HttpOnly; Secure; SameSite=Strict")
}

// set_cookie appends a Set-Cookie header to an already-built response.
pub fn set_cookie(res: &mut Response, cookie: &str) {
    if let Ok(value) = HeaderValue::from_str(cookie) {
        res.headers_mut().append(header::SET_COOKIE, value);
    }
}

// cookie_value reads one cookie out of the request headers.
pub fn cookie_value(headers: &HeaderMap, name: &str) -> Option<String> {
    let raw = headers.get(header::COOKIE)?.to_str().ok()?;
    for part in raw.split(';') {
        if let Some(value) = part.trim().strip_prefix(&format!("{name}=")) {
            return Some(value.to_string());
        }
    }
    None
}

// request_ip resolves the client IP for audit columns with the Step 7 trusted-proxy rules.
pub fn request_ip(headers: &HeaderMap, peer: SocketAddr) -> String {
    crate::middlewares::rate_limit::client_ip(headers, peer)
}

// user_agent reads the User-Agent header, defaulting to the empty string so the
// NOT NULL session columns always get a value.
pub fn user_agent(headers: &HeaderMap) -> String {
    headers
        .get(header::USER_AGENT)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_string()
}
```

### Feature 1 — Admin auth handler (`src/handlers/admin_auth.rs`)

Routes: `GET|POST /server/auth/login` (rate limit key `server.auth.login`, 5/900s) and `GET|POST /server/auth/logout` are SHARED by admins and users (the `login` and `logout` handlers below serve both); API mirrors are `POST /api/{api_version}/server/auth/login` and `POST /api/{api_version}/server/auth/logout`. There is NO separate admin login route and no `admin_login.html`: `GET /server/{admin_path}` redirects an unauthenticated request to `/server/auth/login`. The admin self-service routes are exactly the SERVER.md "Admin - Profile" routes, `{base}` = `/server/{admin_path}/{admin_username}/profile` for the browser (HTML forms) and `/api/{api_version}/server/{admin_path}/{admin_username}/profile` for the JSON mirror: `POST {base}/password` (`auth.password_change`, 3/3600s) · the two-factor routes of `mfa.rs` (below). There is no admin session-info route, no `/auth/*` admin route and no admin TOTP-disable route: the template defines none. `{admin_username}` MUST equal the signed-in admin's username (`admin_self`), otherwise 404. Passkeys (`.../security/passkey/*`) are not built by this builder.

Profile token routes, all under `require_admin`: `GET|POST {base}/profile/token` (`profile_token`, `rotate_profile_token`) and `POST {base}/profile/token/existing` (`adopt_profile_token`); the two POSTs reauthenticate and take `auth.password_change`.

Rate limits applied at the router: `server.auth.login` (5/900s) on `login`, `auth.password_change` (3/3600s) on `change_password`.

```rust
use crate::handlers::response::Input;
use axum::{
    extract::{ConnectInfo, Path, Query, State},
    http::{HeaderMap, StatusCode},
    response::Response,
    Extension,
};
use serde::Deserialize;
use serde_json::json;
use std::{collections::HashMap, net::SocketAddr, sync::Arc};

use crate::handlers::response::{
    cleared_cookie, cookie_value, err, ok, ok_empty, request_ip, server_error, session_cookie,
    set_cookie, user_agent,
};
use axum::extract::OriginalUri;

use crate::handlers::lockout::{lock_message, record_login_failure};
use crate::handlers::password::password_expired;
use crate::handlers::user_auth::start_user_session;
use crate::middlewares::auth::AdminId;
use crate::models::admin::{Admin, AdminSession};
use crate::models::auth::{
    check_password, constant_time_eq, dummy_password_hash, hash_password, hash_token, new_session_id, new_token_raw,
};
use crate::handlers::mfa::{active_totp, check_totp, require_second_factor};
use crate::models::mfa::{USER_TYPE_ADMIN, USER_TYPE_USER};
use crate::models::token::{Token, TOKEN_PREFIX_ADMIN, TOKEN_PREFIX_USER, TOKEN_SCOPE_GLOBAL};
use crate::models::user::{validate_password, User};
use crate::state::AppState;

// Identical text for every credential failure — never distinguish
// "no such account" from "wrong password".
const INVALID_CREDENTIALS: &str = "Invalid credentials";

// The admin session cookie is scoped to /server: it must reach the panel at
// /server/{admin_path} AND the shared /server/auth/logout route. SERVER.md lists the scope as
// /server/{admin_path}/ but also requires the shared /server/auth/logout, which that path cannot
// reach; /server is the narrowest path satisfying both (known template conflict).
fn admin_cookie_path(_state: &AppState) -> String {
    "/server".to_string()
}

#[derive(Debug, Deserialize)]
pub struct LoginRequest {
    // SERVER.md PART 34: `identifier` is a username, user id or email. `login` and `username`
    // are accepted as aliases.
    #[serde(default)]
    pub identifier: String,
    #[serde(default)]
    pub login: String,
    #[serde(default)]
    pub username: String,
    #[serde(default)]
    pub password: String,
}

// Lifetime in seconds of the token an API login returns.
const LOGIN_TOKEN_TTL: i64 = 24 * 60 * 60;

// The API mirrors set no cookie; their login returns a Bearer token instead.
pub(crate) fn is_api_request(path: &str) -> bool {
    path.starts_with("/api/")
}

// issue_login_token stores one login-{8 hex} token for the account and returns the raw value.
async fn issue_login_token(state: &AppState, owner_type: &str, prefix: &str, owner_id: i64) -> Option<String> {
    let (raw, hash) = new_token_raw(prefix).ok()?;
    // The first 8 hex characters of a fresh random session id name the token.
    let suffix = new_session_id().ok()?;
    let now = chrono::Utc::now().timestamp();
    let token = Token {
        id: 0,
        owner_type: owner_type.to_string(),
        owner_id,
        name: format!("login-{}", &suffix[..8]),
        token_hash: hash,
        token_prefix: raw[..8].to_string(),
        token_last4: raw[raw.len() - 4..].to_string(),
        scope: TOKEN_SCOPE_GLOBAL.to_string(),
        expires_at: Some(now + LOGIN_TOKEN_TTL),
        last_used_at: None,
        created_at: now,
    };
    state.db.create_token(&token).await.ok()?;
    Some(raw)
}

// safe_redirect accepts only a same-site absolute path ("/x", never "//host" or "/\\host").
fn safe_redirect(target: Option<&String>, fallback: &str) -> String {
    match target {
        Some(t) if t.starts_with('/') && !t.starts_with("//") && !t.contains('\\') => t.clone(),
        _ => fallback.to_string(),
    }
}

// The API login (`/api/...`) sets no cookie: it returns `data.token`, a Bearer token named
// login-{8 hex} with a 24-hour expiry. The `tokens` table, `Token` and `create_token`
// (Feature 2 sections) are therefore part of Feature 1 too.
// POST /server/auth/login and POST /api/{api_version}/server/auth/login — the single login
// for Server Admins and regular users. The `admins` table is checked first, then `users`
// (drop the user branch if Feature 3 is not built). Both password hashes are always
// verified so "no such account", "wrong password" and "account type" never differ in
// timing or in the response. On success admins are sent to `/server/{admin_path}` and users
// to `/users` (or a same-site `?redirect=` path).
pub async fn login(
    State(state): State<Arc<AppState>>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    Query(query): Query<HashMap<String, String>>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
    Input(body): Input<LoginRequest>,
) -> Response {
    let api = is_api_request(uri.path());
    let ident = [&body.identifier, &body.login, &body.username]
        .into_iter()
        .find(|v| !v.is_empty())
        .map(String::as_str)
        .unwrap_or("");
    if ident.is_empty() || body.password.is_empty() {
        return err(StatusCode::BAD_REQUEST, "BAD_REQUEST", "Login and password are required");
    }

    // Usernames and emails are case-insensitive; get_user_by_login also takes an all-digit value as the user ID.
    let ident = ident.trim().to_lowercase();
    let ident = ident.as_str();
    if let Err(res) = crate::middlewares::rate_limit::allow_login_identifier(ident) {
        return res;
    }
    let admin = match state.db.get_admin_by_username(ident).await {
        Ok(found) => found,
        Err(_) => return server_error(),
    };
    let user = match state.db.get_user_by_login(ident).await {
        Ok(found) => found,
        Err(_) => return server_error(),
    };

    // Always spend the argon2id cost twice — the dummy keeps latency identical when no account matched.
    let admin_ok = check_password(
        admin.as_ref().map(|a| a.password_hash.as_str()).filter(|h| !h.is_empty()).unwrap_or_else(|| dummy_password_hash()),
        &body.password,
    );
    let user_ok = check_password(
        user.as_ref().map(|u| u.password_hash.as_str()).filter(|h| !h.is_empty()).unwrap_or_else(|| dummy_password_hash()),
        &body.password,
    );

    let admin_id = admin.as_ref().map(|a| a.id);
    let user_id = user.as_ref().map(|u| u.id);
    // A locked account cannot sign in, whatever password was sent.
    let mut admin_lock = None;
    if let Some(id) = admin_id {
        let Ok(lock) = lock_message(&state, USER_TYPE_ADMIN, id).await else {
            return server_error();
        };
        admin_lock = lock;
    }
    let mut user_lock = None;
    if let Some(id) = user_id {
        let Ok(lock) = lock_message(&state, USER_TYPE_USER, id).await else {
            return server_error();
        };
        user_lock = lock;
    }
    if let Some(admin) = admin {
        if admin_lock.is_none() && admin_ok && admin.enabled && !admin.password_hash.is_empty() {
            if password_expired(&state, admin.password_changed_at)
                && state.db.set_must_change_password(USER_TYPE_ADMIN, admin.id).await.is_err()
            {
                return server_error();
            }
            if let Some(res) = require_second_factor(&state, api, USER_TYPE_ADMIN, admin.id).await {
                return res;
            }
            return finish_admin_login(&state, &headers, peer, api, admin, None).await;
        }
    }
    if let Some(user) = user {
        // Not-yet-activated and disabled accounts get the same answer as a bad password.
        if user_lock.is_none() && user_ok && !user.password_hash.is_empty() && user.enabled && user.account_status != "deleted" && user.purge_after.is_none() {
            if password_expired(&state, user.password_changed_at)
                && state.db.set_must_change_password(USER_TYPE_USER, user.id).await.is_err()
            {
                return server_error();
            }
            if let Some(res) = require_second_factor(&state, api, USER_TYPE_USER, user.id).await {
                return res;
            }
            return finish_user_login(&state, &headers, peer, api, user, safe_redirect(query.get("redirect"), "/users"), None).await;
        }
    }
    let ip = request_ip(&headers, peer);
    // A failed password login counts against the same per-IP budget.
    crate::middlewares::auth::record_auth_failure(&ip, "");
    if let Some(message) = admin_lock.or(user_lock) {
        return err(StatusCode::FORBIDDEN, "ACCOUNT_LOCKED", &message);
    }
    if let Some(id) = admin_id {
        if record_login_failure(&state, &ip, USER_TYPE_ADMIN, id).await.is_err() {
            return server_error();
        }
    }
    if let Some(id) = user_id {
        if record_login_failure(&state, &ip, USER_TYPE_USER, id).await.is_err()
            || state.db.record_user_login(id, chrono::Utc::now().timestamp(), false).await.is_err()
        {
            return server_error();
        }
    }
    err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", INVALID_CREDENTIALS)
}

// Adds the recovery-key count to a login body reached through a recovery key.
fn login_body(mut body: serde_json::Value, remaining: Option<i64>) -> Response {
    if let (Some(n), Some(map)) = (remaining, body.as_object_mut()) {
        map.insert("remaining_keys".to_string(), json!(n));
    }
    ok(body)
}

// finish_admin_login issues the admin session (web) or login token (API).
pub(crate) async fn finish_admin_login(
    state: &AppState,
    headers: &HeaderMap,
    peer: SocketAddr,
    api: bool,
    admin: Admin,
    remaining: Option<i64>,
) -> Response {
    if state.db.clear_login_failures(USER_TYPE_ADMIN, admin.id).await.is_err() {
        return server_error();
    }
    if api {
        let Some(token) = issue_login_token(state, "admin", TOKEN_PREFIX_ADMIN, admin.id).await else {
            return server_error();
        };
        let now = chrono::Utc::now().timestamp();
        // Audit columns only — a failure here must not deny an otherwise valid login.
        let _ = state.db.update_admin_last_login(admin.id, now, &request_ip(headers, peer)).await;
        return login_body(json!({ "account_type": "admin", "username": admin.username, "token": token }), remaining);
    }

    let Ok(session_id) = new_session_id() else {
        return server_error();
    };
    let now = chrono::Utc::now().timestamp();
    let ip = request_ip(headers, peer);
    let timeout = crate::middlewares::auth::or_default(
        state.cfg.server.auth.admin.session_timeout,
        crate::middlewares::auth::ADMIN_SESSION_MAX_AGE,
    );
    let Ok(row_id) = crate::models::auth::new_session_id() else {
        return server_error();
    };
    let session = AdminSession {
        id: row_id,
        token_hash: crate::models::auth::hash_token(&session_id),
        source: "local".into(),
        admin_id: admin.id,
        ip: ip.clone(),
        user_agent: user_agent(headers),
        created_at: now,
        expires_at: now + timeout,
        last_seen: now,
    };
    if state.db.create_admin_session(&session).await.is_err() {
        return server_error();
    }
    // Audit columns only — a failure here must not deny an otherwise valid login.
    let _ = state.db.update_admin_last_login(admin.id, now, &ip).await;

    let mut res = login_body(
        json!({
            "account_type": "admin",
            "admin_id": admin.id,
            "username": admin.username,
            "redirect": format!("/server/{}", state.cfg.server.admin_path),
        }),
        remaining,
    );
    set_cookie(
        &mut res,
        &session_cookie("{internal_name}_admin_session", &session_id, &admin_cookie_path(state), timeout),
    );
    res
}

// finish_user_login issues the user session (web) or login token (API).
pub(crate) async fn finish_user_login(
    state: &AppState,
    headers: &HeaderMap,
    peer: SocketAddr,
    api: bool,
    user: User,
    redirect: String,
    remaining: Option<i64>,
) -> Response {
    if state.db.clear_login_failures(USER_TYPE_USER, user.id).await.is_err() {
        return server_error();
    }
    if state.db.record_user_login(user.id, chrono::Utc::now().timestamp(), true).await.is_err() {
        return server_error();
    }
    if api {
        let Some(token) = issue_login_token(state, "user", TOKEN_PREFIX_USER, user.id).await else {
            return server_error();
        };
        let now = chrono::Utc::now().timestamp();
        let _ = state.db.update_user_last_login(user.id, now, &request_ip(headers, peer)).await;
        return login_body(json!({ "account_type": "user", "username": user.username, "token": token }), remaining);
    }
    let Some(cookie) = start_user_session(state, user.id, headers, peer).await else {
        return server_error();
    };
    let mut res = login_body(
        json!({
            "account_type": "user",
            "user_id": user.id,
            "username": user.username,
            "redirect": redirect,
        }),
        remaining,
    );
    set_cookie(&mut res, &cookie);
    res
}

// GET|POST /server/auth/logout and POST /api/{api_version}/server/auth/logout — ends
// whichever session the request carries (admin and/or user) and clears both cookies. The
// admin cookie path is "/server", so it reaches this route.
pub async fn logout(State(state): State<Arc<AppState>>, headers: HeaderMap) -> Response {
    if let Some(id) = cookie_value(&headers, "{internal_name}_admin_session") {
        if state.db.delete_admin_session(&crate::models::auth::hash_token(&id)).await.is_err() {
            return server_error();
        }
    }
    if let Some(id) = cookie_value(&headers, "{internal_name}_user_session") {
        if state.db.delete_user_session(&crate::models::auth::hash_token(&id)).await.is_err() {
            return server_error();
        }
    }
    let mut res = ok_empty();
    set_cookie(&mut res, &cleared_cookie("{internal_name}_admin_session", &admin_cookie_path(&state)));
    set_cookie(&mut res, &cleared_cookie("{internal_name}_user_session", "/"));
    set_cookie(&mut res, &crate::middlewares::auth::csrf_cookie("", 0, true));
    res
}

// admin_self loads the signed-in admin and enforces that the {admin_username} path segment is
// that admin's own username (SERVER.md "Admin Self" routes). Anything else is 404.
async fn admin_self(state: &AppState, admin_id: i64, username: &str) -> Result<Admin, Response> {
    let admin = match state.db.get_admin(admin_id).await {
        Ok(Some(admin)) => admin,
        Ok(None) => return Err(err(StatusCode::UNAUTHORIZED, "UNAUTHORIZED", "Session expired")),
        Err(_) => return Err(server_error()),
    };
    if !admin.username.eq_ignore_ascii_case(username) {
        return Err(err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found"));
    }
    Ok(admin)
}

#[derive(Debug, Deserialize)]
pub struct ChangePasswordRequest {
    pub current_password: String,
    pub new_password: String,
    // sent by the web form only
    pub confirm_password: Option<String>,
}

// POST /server/{admin_path}/{admin_username}/profile/password and its
// /api/{api_version}/server/{admin_path}/{admin_username}/profile/password mirror.
pub async fn change_password(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Path(admin_username): Path<String>,
    Input(body): Input<ChangePasswordRequest>,
) -> Response {
    let admin = match admin_self(&state, admin_id, &admin_username).await {
        Ok(admin) => admin,
        Err(res) => return res,
    };
    if !check_password(&admin.password_hash, &body.current_password) {
        return err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", INVALID_CREDENTIALS);
    }
    if body.confirm_password.as_deref().is_some_and(|c| c != body.new_password) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "The passwords do not match");
    }
    if let Err(e) = validate_password(&body.new_password) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
    }
    match crate::handlers::password::reused(&state, crate::models::mfa::USER_TYPE_ADMIN, admin.id, &admin.password_hash, &body.new_password).await {
        Ok(false) => {}
        Ok(true) => {
            return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", crate::handlers::password::PASSWORD_REUSED)
        }
        Err(_) => return server_error(),
    }
    let Ok(hash) = hash_password(&body.new_password) else {
        return server_error();
    };
    let now = chrono::Utc::now().timestamp();
    if state.db.update_admin_password(admin.id, &hash, now).await.is_err() {
        return server_error();
    }
    if crate::handlers::password::remember(&state, crate::models::mfa::USER_TYPE_ADMIN, admin.id, &hash).await.is_err() {
        return server_error();
    }
    ok_empty()
}

// The one token an admin manages from the profile page.
const PROFILE_TOKEN_NAME: &str = "profile";

#[derive(Debug, Deserialize)]
pub struct ProfileTokenRequest {
    #[serde(default)]
    pub current_password: String,
    #[serde(default)]
    pub totp_code: String,
    // passkey assertion of a passkey-only admin, from a reauth challenge
    #[serde(default)]
    pub challenge_id: String,
    #[serde(default)]
    pub credential: serde_json::Value,
    // Only read by the "use an existing token" route.
    #[serde(default)]
    pub existing_token: String,
}

fn masked_token(token: &Token) -> serde_json::Value {
    json!({
        "id": token.id,
        "name": token.name,
        "token_prefix": token.token_prefix,
        "token_last4": token.token_last4,
        "scope": token.scope,
        "expires_at": token.expires_at,
    })
}

async fn admin_tokens(state: &AppState, admin_id: i64) -> Result<Vec<Token>, Response> {
    state.db.list_tokens("admin", admin_id).await.map_err(|_| server_error())
}

// Re-checks the password and, when two-factor is on, a TOTP code.
pub(crate) async fn reauth_admin(
    state: &AppState,
    headers: &HeaderMap,
    admin: &Admin,
    body: &ProfileTokenRequest,
) -> Result<(), Response> {
    if !check_password(&admin.password_hash, &body.current_password) {
        return Err(err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", INVALID_CREDENTIALS));
    }
    match active_totp(state, USER_TYPE_ADMIN, admin.id).await {
        Ok(Some(totp)) if !check_totp(state, &totp, &body.totp_code) => {
            Err(err(StatusCode::UNAUTHORIZED, "2FA_INVALID", "Invalid authenticator code"))
        }
        Ok(Some(_)) => Ok(()),
        Ok(None) => {
            if crate::handlers::passkey::active_passkeys(state, USER_TYPE_ADMIN, admin.id).await?.is_empty() {
                return Ok(());
            }
            let account = crate::handlers::mfa::MfaAccount {
                user_type: USER_TYPE_ADMIN,
                id: admin.id,
                name: admin.username.clone(),
                password_hash: admin.password_hash.clone(),
            };
            crate::handlers::passkey::check_assertion(state, headers, &account, &body.challenge_id, &body.credential)
                .await
                .map(|_| ())
                .ok_or_else(|| err(StatusCode::UNAUTHORIZED, "2FA_INVALID", "Invalid passkey assertion"))
        }
        Err(res) => Err(res),
    }
}

// GET .../profile/token — masked metadata, 404 when none exists.
pub async fn profile_token(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Path(admin_username): Path<String>,
) -> Response {
    let admin = match admin_self(&state, admin_id, &admin_username).await {
        Ok(admin) => admin,
        Err(res) => return res,
    };
    let tokens = match admin_tokens(&state, admin.id).await {
        Ok(tokens) => tokens,
        Err(res) => return res,
    };
    match tokens.iter().find(|t| t.name == PROFILE_TOKEN_NAME) {
        Some(token) => ok(masked_token(token)),
        None => err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found"),
    }
}

// POST .../profile/token — creates the profile token (201) or regenerates it in place (200);
// the raw value is returned once.
pub async fn rotate_profile_token(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Path(admin_username): Path<String>,
    headers: HeaderMap,
    Input(body): Input<ProfileTokenRequest>,
) -> Response {
    let admin = match admin_self(&state, admin_id, &admin_username).await {
        Ok(admin) => admin,
        Err(res) => return res,
    };
    if let Err(res) = reauth_admin(&state, &headers, &admin, &body).await {
        return res;
    }
    let tokens = match admin_tokens(&state, admin.id).await {
        Ok(tokens) => tokens,
        Err(res) => return res,
    };
    let Ok((raw, hash)) = new_token_raw(TOKEN_PREFIX_ADMIN) else {
        return server_error();
    };
    let (prefix, last4) = (&raw[..8], &raw[raw.len() - 4..]);
    if let Some(existing) = tokens.iter().find(|t| t.name == PROFILE_TOKEN_NAME) {
        if state.db.replace_token_value(existing.id, &hash, prefix, last4).await.is_err() {
            return server_error();
        }
        return ok(json!({ "name": PROFILE_TOKEN_NAME, "token": raw }));
    }
    let token = Token {
        id: 0,
        owner_type: "admin".to_string(),
        owner_id: admin.id,
        name: PROFILE_TOKEN_NAME.to_string(),
        token_hash: hash,
        token_prefix: prefix.to_string(),
        token_last4: last4.to_string(),
        scope: TOKEN_SCOPE_GLOBAL.to_string(),
        expires_at: None,
        last_used_at: None,
        created_at: chrono::Utc::now().timestamp(),
    };
    if state.db.create_token(&token).await.is_err() {
        return server_error();
    }
    let mut res = ok(json!({ "name": PROFILE_TOKEN_NAME, "token": raw }));
    *res.status_mut() = StatusCode::CREATED;
    res
}

// POST .../profile/token/existing — one of the admin's own active adm_ tokens becomes the
// profile token, value, scope and expiry unchanged.
pub async fn adopt_profile_token(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Path(admin_username): Path<String>,
    headers: HeaderMap,
    Input(body): Input<ProfileTokenRequest>,
) -> Response {
    let admin = match admin_self(&state, admin_id, &admin_username).await {
        Ok(admin) => admin,
        Err(res) => return res,
    };
    if let Err(res) = reauth_admin(&state, &headers, &admin, &body).await {
        return res;
    }
    let tokens = match admin_tokens(&state, admin.id).await {
        Ok(tokens) => tokens,
        Err(res) => return res,
    };
    let hash = hash_token(body.existing_token.trim());
    let now = chrono::Utc::now().timestamp();
    let Some(chosen) = tokens
        .iter()
        .find(|t| constant_time_eq(&t.token_hash, &hash) && !t.expired(now) && t.scope != "agent")
    else {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "That token cannot be used");
    };
    if let Some(previous) = tokens.iter().find(|t| t.name == PROFILE_TOKEN_NAME && t.id != chosen.id) {
        if state.db.delete_token(previous.id).await.is_err() {
            return server_error();
        }
    }
    if chosen.name != PROFILE_TOKEN_NAME
        && state.db.rename_token(chosen.id, PROFILE_TOKEN_NAME).await.is_err()
    {
        return server_error();
    }
    ok(masked_token(chosen))
}
```

### Two-factor handler (`src/handlers/mfa.rs`)

Admins and users share one implementation; state lives in the four two-factor tables.

| Route (web and `/api/{api_version}` mirror) | Handler | Guard |
|---|---|---|
| `POST /server/auth/2fa` | `two_factor` | partial session, `server.auth.2fa` 10/300s |
| `POST /server/auth/recovery/use` | `recovery_use` | partial session, `server.auth.recovery` 10/300s |
| `GET {base}/security` | `admin_security` | require_admin |
| `POST {base}/security/totp/setup` · `verify` · `disable` · `recovery-keys` | `admin_totp_setup` · `admin_totp_verify` · `admin_totp_disable` · `admin_recovery_regenerate` | require_admin, `auth.totp_verify` |
| `POST {base}/security/recovery-keys/ack` | `admin_recovery_ack` | require_admin |
| `GET /users/security/2fa` | `user_security` | require_user |
| `POST /users/security/2fa/start` · `verify` · `disable` | `user_totp_setup` · `user_totp_verify` · `user_totp_disable` | require_user, `auth.totp_verify` |
| `POST /users/security/recovery/regenerate` · `recovery-keys/ack` | `user_recovery_regenerate` · `user_recovery_ack` | require_user |

`{base}` = `/server/{admin_path}/{admin_username}/profile`. A login with active TOTP answers
`requires_2fa` and `partial_token` (web: also the `partial_session` cookie, path
`/server/auth`); the session or token is issued only by `two_factor` or `recovery_use`.
Enrollment is setup → verify → acknowledge; nothing is enforced until the acknowledgement.

```rust
use crate::handlers::response::Input;
use axum::{
    extract::{ConnectInfo, OriginalUri, Path, State},
    http::{HeaderMap, StatusCode},
    response::Response,
    Extension,
};
use serde::Deserialize;
use serde_json::json;
use std::{net::SocketAddr, sync::Arc};

use crate::handlers::admin_auth::{finish_admin_login, finish_user_login, is_api_request};
use crate::handlers::passkey::{active_passkeys, check_assertion, passkey_views};
use crate::handlers::response::{cleared_cookie, cookie_value, err, ok, ok_empty, request_ip, server_error, session_cookie, set_cookie};
use crate::middlewares::auth::{AdminId, UserId};
use crate::models::auth::{
    check_password, hash_recovery_key, hash_token, new_recovery_keys, new_session_id, new_totp_secret, validate_totp,
};
use crate::models::mfa::{
    decrypt_secret, encrypt_secret, set_digest, RecoveryAck, TotpSecret, CREDENTIAL_PASSKEY, CREDENTIAL_TOTP, TOTP_ACTIVE,
    USER_TYPE_ADMIN, USER_TYPE_USER,
};
use crate::state::AppState;

// How long a pending enrollment and its acknowledgement live, in seconds.
const PENDING_MFA_TTL: i64 = 15 * 60;
const DEFAULT_PARTIAL_SESSION_TTL: i64 = 5 * 60;
const PARTIAL_COOKIE: &str = "partial_session";

// The signed-in account the security routes act on.
pub(crate) struct MfaAccount {
    pub(crate) user_type: &'static str,
    pub(crate) id: i64,
    pub(crate) name: String,
    pub(crate) password_hash: String,
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct MfaRequest {
    pub current_password: String,
    pub code: String,
    pub totp_code: String,
    pub recovery_key: String,
    pub acknowledgement_id: String,
    pub acknowledged: bool,
    pub partial_token: String,
    // passkey assertion of a passkey-only account, from a reauth challenge
    pub challenge_id: String,
    pub credential: serde_json::Value,
}

fn invalid_code() -> Response {
    err(StatusCode::UNAUTHORIZED, "2FA_INVALID", "Invalid 2FA code")
}

fn not_signed_in() -> Response {
    err(StatusCode::UNAUTHORIZED, "UNAUTHORIZED", "Authentication required")
}

fn wrong_password() -> Response {
    err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", "Invalid credentials")
}

// The enforced credential, or None when the account has none.
pub(crate) async fn active_totp(state: &AppState, user_type: &str, id: i64) -> Result<Option<TotpSecret>, Response> {
    let found = state.db.get_totp(user_type, id).await.map_err(|_| server_error())?;
    Ok(found.filter(|t| t.state == TOTP_ACTIVE))
}

pub(crate) fn check_totp(state: &AppState, totp: &TotpSecret, code: &str) -> bool {
    decrypt_secret(&state.cfg.server.auth.encryption_key, &totp.secret).is_some_and(|secret| validate_totp(&secret, code))
}

// Answers a password login of an account with a second factor with a partial session.
pub(crate) async fn require_second_factor(state: &AppState, api: bool, user_type: &str, id: i64) -> Option<Response> {
    let mut methods = Vec::new();
    match active_totp(state, user_type, id).await {
        Ok(Some(_)) => methods.push("totp"),
        Ok(None) => {}
        Err(res) => return Some(res),
    }
    match active_passkeys(state, user_type, id).await {
        Ok(keys) if !keys.is_empty() => methods.push("passkey"),
        Ok(_) => {}
        Err(res) => return Some(res),
    }
    if methods.is_empty() {
        return None;
    }
    let Ok(raw) = new_session_id() else {
        return Some(server_error());
    };
    let ttl = crate::middlewares::auth::or_default(state.cfg.server.auth.partial_session_ttl, DEFAULT_PARTIAL_SESSION_TTL);
    let expires = chrono::Utc::now().timestamp() + ttl;
    if state.db.create_partial_session(&hash_token(&raw), user_type, id, expires).await.is_err() {
        return Some(server_error());
    }
    let mut res = ok(json!({ "requires_2fa": true, "partial_token": raw, "methods": methods }));
    if !api {
        set_cookie(&mut res, &session_cookie(PARTIAL_COOKIE, &raw, "/server/auth", ttl));
    }
    Some(res)
}

// The mid-login record named by the body field or the cookie: (token hash, account type, id).
async fn partial(state: &AppState, headers: &HeaderMap, body: &MfaRequest) -> Result<(String, String, i64), Response> {
    let raw = if body.partial_token.is_empty() {
        cookie_value(headers, PARTIAL_COOKIE).ok_or_else(not_signed_in)?
    } else {
        body.partial_token.clone()
    };
    let hash = hash_token(&raw);
    let now = chrono::Utc::now().timestamp();
    match state.db.get_partial_session(&hash, now).await {
        Ok(Some((user_type, id))) => Ok((hash, user_type, id)),
        Ok(None) => Err(not_signed_in()),
        Err(_) => Err(server_error()),
    }
}

// Consumes the partial session and signs in the account type it resolved.
async fn complete_login(
    state: &AppState,
    headers: &HeaderMap,
    peer: SocketAddr,
    api: bool,
    (hash, user_type, id): (String, String, i64),
    remaining: Option<i64>,
) -> Response {
    match state.db.consume_partial_session(&hash, chrono::Utc::now().timestamp()).await {
        Ok(true) => {}
        Ok(false) => return not_signed_in(),
        Err(_) => return server_error(),
    }
    let mut res = if user_type == USER_TYPE_ADMIN {
        match state.db.get_admin(id).await {
            Ok(Some(admin)) => finish_admin_login(state, headers, peer, api, admin, remaining).await,
            _ => return server_error(),
        }
    } else {
        match state.db.get_user(id).await {
            Ok(Some(user)) if user.enabled && user.account_status != "deleted" && user.purge_after.is_none() => {
                finish_user_login(state, headers, peer, api, user, "/users".to_string(), remaining).await
            }
            Ok(Some(_)) => return wrong_password(),
            _ => return server_error(),
        }
    };
    if !api {
        set_cookie(&mut res, &cleared_cookie(PARTIAL_COOKIE, "/server/auth"));
    }
    res
}

fn reject_second_factor(headers: &HeaderMap, peer: SocketAddr) -> Response {
    crate::middlewares::auth::record_auth_failure(&request_ip(headers, peer), "");
    invalid_code()
}

// POST /server/auth/2fa and its API mirror.
pub async fn two_factor(
    State(state): State<Arc<AppState>>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
    Input(body): Input<MfaRequest>,
) -> Response {
    let record = match partial(&state, &headers, &body).await {
        Ok(record) => record,
        Err(res) => return res,
    };
    let totp = match active_totp(&state, &record.1, record.2).await {
        Ok(totp) => totp,
        Err(res) => return res,
    };
    if !totp.is_some_and(|t| check_totp(&state, &t, &body.code)) {
        return reject_second_factor(&headers, peer);
    }
    complete_login(&state, &headers, peer, is_api_request(uri.path()), record, None).await
}

// POST /server/auth/recovery/use and its API mirror.
pub async fn recovery_use(
    State(state): State<Arc<AppState>>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
    Input(body): Input<MfaRequest>,
) -> Response {
    let record = match partial(&state, &headers, &body).await {
        Ok(record) => record,
        Err(res) => return res,
    };
    let now = chrono::Utc::now().timestamp();
    let remaining = match state.db.use_recovery_key(&record.1, record.2, &hash_recovery_key(&body.recovery_key), now).await {
        Ok(Some(remaining)) => remaining,
        Ok(None) => return reject_second_factor(&headers, peer),
        Err(_) => return server_error(),
    };
    complete_login(&state, &headers, peer, is_api_request(uri.path()), record, Some(remaining)).await
}

pub(crate) async fn admin_account(state: &AppState, admin_id: i64, username: &str) -> Result<MfaAccount, Response> {
    match state.db.get_admin(admin_id).await {
        Ok(Some(a)) if a.username.eq_ignore_ascii_case(username) => Ok(MfaAccount {
            user_type: USER_TYPE_ADMIN,
            id: a.id,
            name: a.username,
            password_hash: a.password_hash,
        }),
        Ok(Some(_)) => Err(err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found")),
        Ok(None) => Err(not_signed_in()),
        Err(_) => Err(server_error()),
    }
}

pub(crate) async fn user_account(state: &AppState, user_id: i64) -> Result<MfaAccount, Response> {
    match state.db.get_user(user_id).await {
        Ok(Some(u)) => Ok(MfaAccount {
            user_type: USER_TYPE_USER,
            id: u.id,
            name: u.username,
            password_hash: u.password_hash,
        }),
        Ok(None) => Err(not_signed_in()),
        Err(_) => Err(server_error()),
    }
}

async fn mfa_status(state: &AppState, a: MfaAccount) -> Response {
    let totp = match active_totp(state, a.user_type, a.id).await {
        Ok(totp) => totp,
        Err(res) => return res,
    };
    let keys = match active_passkeys(state, a.user_type, a.id).await {
        Ok(keys) => keys,
        Err(res) => return res,
    };
    match state.db.count_recovery_keys(a.user_type, a.id).await {
        Ok(remaining) => ok(json!({
            "totp_enabled": totp.is_some(),
            "recovery_keys_remaining": remaining,
            "passkeys": passkey_views(&keys),
        })),
        Err(_) => server_error(),
    }
}

async fn totp_setup(state: &AppState, a: MfaAccount, body: MfaRequest) -> Response {
    if !check_password(&a.password_hash, &body.current_password) {
        return wrong_password();
    }
    match active_totp(state, a.user_type, a.id).await {
        Ok(None) => {}
        Ok(Some(_)) => return err(StatusCode::CONFLICT, "CONFLICT", "Two-factor authentication is already enabled"),
        Err(res) => return res,
    }
    let Ok((secret, otpauth_uri)) = new_totp_secret(&state.cfg.server.name, &a.name) else {
        return server_error();
    };
    let Ok(sealed) = encrypt_secret(&state.cfg.server.auth.encryption_key, &secret) else {
        return server_error();
    };
    let expires = chrono::Utc::now().timestamp() + PENDING_MFA_TTL;
    if state.db.set_pending_totp(a.user_type, a.id, &sealed, expires).await.is_err() {
        return server_error();
    }
    ok(json!({ "secret": secret, "otpauth_uri": otpauth_uri }))
}

// Stores a pending set bound to one credential and answers the keys once.
pub(crate) async fn issue_recovery_keys(
    state: &AppState,
    a: &MfaAccount,
    kind: &str,
    credential_id: String,
    passkey_id: Option<&str>,
) -> Response {
    let (Ok((keys, hashes)), Ok(set_id), Ok(ack_id)) = (new_recovery_keys(), new_session_id(), new_session_id()) else {
        return server_error();
    };
    let now = chrono::Utc::now().timestamp();
    if state.db.set_pending_recovery_keys(a.user_type, a.id, &set_id, &hashes, now).await.is_err() {
        return server_error();
    }
    let ack = RecoveryAck {
        id_hash: hash_token(&ack_id),
        user_type: a.user_type.to_string(),
        user_id: a.id,
        credential_kind: kind.to_string(),
        credential_id,
        set_digest: set_digest(&hashes),
        set_id,
        expires_at: now + PENDING_MFA_TTL,
    };
    if state.db.create_recovery_ack(&ack).await.is_err() {
        return server_error();
    }
    let mut out = json!({ "recovery_keys": keys, "acknowledgement_id": ack_id, "status": "pending_ack" });
    if let Some(id) = passkey_id {
        out["passkey_id"] = json!(id);
    }
    ok(out)
}

async fn totp_verify(state: &AppState, a: MfaAccount, body: MfaRequest) -> Response {
    let found = match state.db.get_totp(a.user_type, a.id).await {
        Ok(found) => found,
        Err(_) => return server_error(),
    };
    let now = chrono::Utc::now().timestamp();
    let Some(totp) = found.filter(|t| {
        t.state != TOTP_ACTIVE && t.pending_expires_at.is_some_and(|at| at >= now) && check_totp(state, t, &body.code)
    }) else {
        return invalid_code();
    };
    if state.db.set_totp_pending_ack(totp.id, now + PENDING_MFA_TTL).await.is_err() {
        return server_error();
    }
    issue_recovery_keys(state, &a, CREDENTIAL_TOTP, totp.id.to_string(), None).await
}

async fn recovery_ack(state: &AppState, a: MfaAccount, body: MfaRequest) -> Response {
    let mut activated = false;
    if body.acknowledged && !body.acknowledgement_id.is_empty() {
        let hash = hash_token(&body.acknowledgement_id);
        let now = chrono::Utc::now().timestamp();
        activated = match state.db.activate_recovery_ack(a.user_type, a.id, &hash, now).await {
            Ok(done) => done,
            Err(_) => return server_error(),
        };
    }
    if !activated {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "That acknowledgement is not valid");
    }
    ok_empty()
}

// Takes the password and exactly one of a TOTP code or a recovery key.
async fn totp_disable(state: &AppState, a: MfaAccount, body: MfaRequest) -> Response {
    if body.totp_code.is_empty() == body.recovery_key.is_empty() {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Send exactly one of totp_code or recovery_key");
    }
    if !check_password(&a.password_hash, &body.current_password) {
        return wrong_password();
    }
    let totp = match active_totp(state, a.user_type, a.id).await {
        Ok(Some(totp)) => totp,
        Ok(None) => return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found"),
        Err(res) => return res,
    };
    let valid = if body.totp_code.is_empty() {
        let now = chrono::Utc::now().timestamp();
        match state.db.use_recovery_key(a.user_type, a.id, &hash_recovery_key(&body.recovery_key), now).await {
            Ok(found) => found.is_some(),
            Err(_) => return server_error(),
        }
    } else {
        check_totp(state, &totp, &body.totp_code)
    };
    if !valid {
        return invalid_code();
    }
    if state.db.delete_totp(a.user_type, a.id).await.is_err() {
        return server_error();
    }
    ok_empty()
}

// Issues a new pending set; the old one works until the acknowledgement. The second factor is a
// TOTP code, or a passkey assertion for a passkey-only account.
async fn recovery_regenerate(state: &AppState, headers: &HeaderMap, a: MfaAccount, body: MfaRequest) -> Response {
    if !check_password(&a.password_hash, &body.current_password) {
        return wrong_password();
    }
    match active_totp(state, a.user_type, a.id).await {
        Ok(Some(totp)) if check_totp(state, &totp, &body.totp_code) => {
            return issue_recovery_keys(state, &a, CREDENTIAL_TOTP, totp.id.to_string(), None).await
        }
        Ok(Some(_)) => return invalid_code(),
        Ok(None) => {}
        Err(res) => return res,
    }
    match active_passkeys(state, a.user_type, a.id).await {
        Ok(keys) if keys.is_empty() => return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found"),
        Ok(_) => {}
        Err(res) => return res,
    }
    match check_assertion(state, headers, &a, &body.challenge_id, &body.credential).await {
        // The acknowledgement re-activates the passkey that proved the request, which is already active.
        Some(id) => issue_recovery_keys(state, &a, CREDENTIAL_PASSKEY, id, None).await,
        None => invalid_code(),
    }
}

macro_rules! regenerate_route {
    ($admin:ident, $user:ident) => {
        pub async fn $admin(
            State(state): State<Arc<AppState>>,
            Extension(AdminId(admin_id)): Extension<AdminId>,
            Path(admin_username): Path<String>,
            headers: HeaderMap,
            Input(body): Input<MfaRequest>,
        ) -> Response {
            match admin_account(&state, admin_id, &admin_username).await {
                Ok(account) => recovery_regenerate(&state, &headers, account, body).await,
                Err(res) => res,
            }
        }

        pub async fn $user(
            State(state): State<Arc<AppState>>,
            Extension(UserId(user_id)): Extension<UserId>,
            headers: HeaderMap,
            Input(body): Input<MfaRequest>,
        ) -> Response {
            match user_account(&state, user_id).await {
                Ok(account) => recovery_regenerate(&state, &headers, account, body).await,
                Err(res) => res,
            }
        }
    };
}

macro_rules! security_route {
    ($admin:ident, $user:ident, $action:ident) => {
        pub async fn $admin(
            State(state): State<Arc<AppState>>,
            Extension(AdminId(admin_id)): Extension<AdminId>,
            Path(admin_username): Path<String>,
            Input(body): Input<MfaRequest>,
        ) -> Response {
            match admin_account(&state, admin_id, &admin_username).await {
                Ok(account) => $action(&state, account, body).await,
                Err(res) => res,
            }
        }

        pub async fn $user(
            State(state): State<Arc<AppState>>,
            Extension(UserId(user_id)): Extension<UserId>,
            Input(body): Input<MfaRequest>,
        ) -> Response {
            match user_account(&state, user_id).await {
                Ok(account) => $action(&state, account, body).await,
                Err(res) => res,
            }
        }
    };
}

security_route!(admin_totp_setup, user_totp_setup, totp_setup);
security_route!(admin_totp_verify, user_totp_verify, totp_verify);
security_route!(admin_recovery_ack, user_recovery_ack, recovery_ack);
security_route!(admin_totp_disable, user_totp_disable, totp_disable);
regenerate_route!(admin_recovery_regenerate, user_recovery_regenerate);

// GET {base}/security
pub async fn admin_security(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Path(admin_username): Path<String>,
) -> Response {
    match admin_account(&state, admin_id, &admin_username).await {
        Ok(account) => mfa_status(&state, account).await,
        Err(res) => res,
    }
}

// GET /users/security/2fa
pub async fn user_security(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
) -> Response {
    match user_account(&state, user_id).await {
        Ok(account) => mfa_status(&state, account).await,
        Err(res) => res,
    }
}
```

### Passkey handler (`src/handlers/passkey.rs`)

Uses `webauthn-rs`. The relying-party ID is the host of `server.base_url`; an IP address is no
valid RP ID, so no ceremony starts there (`400 PASSKEY_UNAVAILABLE`). User verification is
required. A passkey cannot authenticate until its recovery keys are acknowledged. A passkey
sign-in is itself the second factor: no partial session.

| Route (web and `/api/{api_version}` mirror) | Handler | Guard |
|---|---|---|
| `POST /server/auth/passkey/challenge` · `verify` | `passkey_challenge` · `passkey_login` | rate limited; CSRF on web |
| `POST {base}/security/passkey/setup` · `register` · `challenge` | `admin_passkey_setup` · `admin_passkey_register` · `admin_passkey_reauth` | require_admin |
| `PATCH\|DELETE {base}/security/passkey/{passkey_id}` | `admin_passkey_rename` · `admin_passkey_delete` | require_admin |
| `GET /users/security/passkeys` | `user_passkeys` | require_user |
| `POST /users/security/passkeys/registration/start` · `complete` | `user_passkey_setup` · `user_passkey_register` | require_user |
| `DELETE /users/security/passkeys/{passkey_id}` | `user_passkey_delete` | require_user |
| `POST /users/reauthenticate/passkey/challenge` | `user_passkey_reauth` | require_user |

Web forms have no `DELETE` or `PATCH`: mount `POST /users/security/passkeys/{passkey_id}/revoke`,
`POST {base}/security/passkey/{passkey_id}/delete` and `.../rename` on the same handlers.

```rust
use axum::{
    extract::{ConnectInfo, OriginalUri, Path, State},
    http::{header, HeaderMap, StatusCode},
    response::Response,
    Extension,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{net::SocketAddr, sync::Arc};
use webauthn_rs::prelude::{
    DiscoverableAuthentication, Passkey as Credential, PasskeyAuthentication, PasskeyRegistration,
    PublicKeyCredential, RegisterPublicKeyCredential, Url, Uuid,
};
use webauthn_rs::{Webauthn, WebauthnBuilder};

use crate::handlers::admin_auth::{finish_admin_login, finish_user_login, is_api_request};
use crate::handlers::mfa::{admin_account, issue_recovery_keys, user_account, MfaAccount};
use crate::handlers::response::{cookie_value, err, ok, ok_empty, server_error, Input};
use crate::middlewares::auth::{AdminId, UserId};
use crate::models::auth::{check_password, hash_token, new_session_id};
use crate::models::mfa::{
    Passkey, WebauthnChallenge, CHALLENGE_LOGIN, CHALLENGE_REAUTH, CHALLENGE_REGISTER, CREDENTIAL_PASSKEY,
    PASSKEY_ACTIVE, PASSKEY_PENDING_ACK, USER_TYPE_ADMIN,
};
use crate::state::AppState;

// How long a WebAuthn challenge lives, in seconds.
const CHALLENGE_TTL: i64 = 5 * 60;
// How long a passkey waits for its recovery-key acknowledgement, in seconds.
const PENDING_PASSKEY_TTL: i64 = 15 * 60;

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct PasskeyRequest {
    pub current_password: String,
    pub challenge_id: String,
    pub credential: Value,
    pub name: String,
}

// Accepts the object a JSON client sends and the string a form sends.
fn credential_value<T: serde::de::DeserializeOwned>(raw: &Value) -> Option<T> {
    match raw {
        Value::String(text) => serde_json::from_str(text).ok(),
        other => serde_json::from_value(other.clone()).ok(),
    }
}

// Derives the RP ID and origin from the base URL; None for an IP address or no host name.
fn relying_party(base_url: &str, name: &str) -> Option<(Webauthn, String, String)> {
    let url = Url::parse(base_url).ok()?;
    let rp_id = url.domain()?.to_string();
    let origin = url.origin().ascii_serialization();
    let rp = WebauthnBuilder::new(&rp_id, &url).ok()?.rp_name(name).build().ok()?;
    Some((rp, rp_id, origin))
}

fn party(state: &AppState) -> Result<(Webauthn, String, String), Response> {
    relying_party(&state.cfg.server.base_url, &state.cfg.server.name)
        .ok_or_else(|| err(StatusCode::BAD_REQUEST, "PASSKEY_UNAVAILABLE", "Passkeys need a host name"))
}

fn not_found() -> Response {
    err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found")
}

fn invalid_registration() -> Response {
    err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "That passkey registration is not valid")
}

// Ties a challenge to the session cookie or bearer token that asked for it.
fn request_binding(headers: &HeaderMap) -> String {
    let session = cookie_value(headers, "{internal_name}_admin_session").or_else(|| cookie_value(headers, "{internal_name}_user_session"));
    let value = session.unwrap_or_else(|| {
        let bearer = headers.get(header::AUTHORIZATION).and_then(|v| v.to_str().ok()).unwrap_or_default();
        bearer.trim_start_matches("Bearer ").to_string()
    });
    hash_token(&value)
}

// The account's passkeys that can authenticate.
pub(crate) async fn active_passkeys(state: &AppState, user_type: &str, id: i64) -> Result<Vec<Passkey>, Response> {
    let mut keys = state.db.list_passkeys(user_type, id).await.map_err(|_| server_error())?;
    keys.retain(|p| p.state == PASSKEY_ACTIVE);
    Ok(keys)
}

fn rfc3339(at: i64) -> Option<String> {
    chrono::DateTime::from_timestamp(at, 0).map(|t| t.to_rfc3339_opts(chrono::SecondsFormat::Secs, true))
}

// Never carries a credential ID or a public key.
pub(crate) fn passkey_views(keys: &[Passkey]) -> Value {
    keys.iter()
        .map(|p| {
            json!({
                "passkey_id": p.id,
                "name": p.name,
                "created_at": rfc3339(p.created_at),
                "last_used_at": p.last_used.and_then(rfc3339),
            })
        })
        .collect()
}

// The account's credentials registered for this relying party.
async fn credentials(state: &AppState, user_type: &str, id: i64, rp_id: &str) -> Result<Vec<Credential>, Response> {
    let keys = state.db.list_passkeys(user_type, id).await.map_err(|_| server_error())?;
    Ok(keys.iter().filter(|p| p.rp_id == rp_id).filter_map(|p| serde_json::from_str(&p.credential_json).ok()).collect())
}

// Stores the ceremony state and answers the options with the opaque challenge ID.
async fn save_challenge(
    state: &AppState,
    mut record: WebauthnChallenge,
    session: &impl serde::Serialize,
    options: Value,
) -> Response {
    let (Ok(data), Ok(id)) = (serde_json::to_string(session), new_session_id()) else {
        return server_error();
    };
    record.id = id.clone();
    record.challenge = options["challenge"].as_str().unwrap_or_default().to_string();
    record.session_data = data;
    record.expires_at = chrono::Utc::now().timestamp() + CHALLENGE_TTL;
    if state.db.create_webauthn_challenge(&record).await.is_err() {
        return server_error();
    }
    ok(json!({ "challenge_id": id, "expires_in": CHALLENGE_TTL, "options": options }))
}

fn challenge_for(purpose: &str, account: Option<(&MfaAccount, String)>, rp_id: String, origin: String) -> WebauthnChallenge {
    WebauthnChallenge {
        id: String::new(),
        purpose: purpose.to_string(),
        user_type: account.as_ref().map(|(a, _)| a.user_type.to_string()),
        user_id: account.as_ref().map(|(a, _)| a.id),
        binding: account.map(|(_, binding)| binding),
        challenge: String::new(),
        rp_id,
        origin,
        session_data: String::new(),
        expires_at: 0,
    }
}

async fn consume_challenge(state: &AppState, id: &str, purpose: &str) -> Option<WebauthnChallenge> {
    state.db.consume_webauthn_challenge(id, purpose, chrono::Utc::now().timestamp()).await.ok().flatten()
}

async fn passkey_setup(state: &AppState, headers: &HeaderMap, a: MfaAccount, body: PasskeyRequest) -> Response {
    if !check_password(&a.password_hash, &body.current_password) {
        return err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", "Invalid credentials");
    }
    let (rp, rp_id, origin) = match party(state) {
        Ok(party) => party,
        Err(res) => return res,
    };
    // 32 random bytes, created once per account and relying party.
    let Ok(fresh) = new_session_id().map(|hex| URL_SAFE_NO_PAD.encode(hex.as_bytes().get(..32).unwrap_or_default())) else {
        return server_error();
    };
    let handle = match state.db.webauthn_user_handle(a.user_type, a.id, &rp_id, &fresh).await {
        Ok(handle) => handle,
        Err(_) => return server_error(),
    };
    let existing = match credentials(state, a.user_type, a.id, &rp_id).await {
        Ok(keys) => keys,
        Err(res) => return res,
    };
    let exclude = existing.iter().map(|c| c.cred_id().clone()).collect();
    let Ok((creation, session)) = rp.start_passkey_registration(Uuid::nil(), &a.name, &a.name, Some(exclude)) else {
        return server_error();
    };
    let Ok(mut options) = serde_json::to_value(creation.public_key) else {
        return server_error();
    };
    // The stored handle replaces the library's fixed-size one; verification never reads it.
    options["user"]["id"] = json!(handle);
    options["authenticatorSelection"]["residentKey"] = json!("preferred");
    let record = challenge_for(CHALLENGE_REGISTER, Some((&a, request_binding(headers))), rp_id, origin);
    save_challenge(state, record, &session, options).await
}

fn valid_passkey_name(name: &str) -> bool {
    (1..=64).contains(&name.chars().count()) && !name.chars().any(char::is_control)
}

fn invalid_name() -> Response {
    err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "A passkey name is 1 to 64 characters")
}

async fn passkey_register(state: &AppState, headers: &HeaderMap, a: MfaAccount, body: PasskeyRequest) -> Response {
    let name = body.name.trim().to_string();
    if !valid_passkey_name(&name) {
        return invalid_name();
    }
    let (rp, rp_id, _) = match party(state) {
        Ok(party) => party,
        Err(res) => return res,
    };
    let Some(record) = consume_challenge(state, &body.challenge_id, CHALLENGE_REGISTER).await else {
        return invalid_registration();
    };
    if record.user_type.as_deref() != Some(a.user_type)
        || record.user_id != Some(a.id)
        || record.binding != Some(request_binding(headers))
        || record.rp_id != rp_id
    {
        return invalid_registration();
    }
    let (Ok(session), Some(response)) = (
        serde_json::from_str::<PasskeyRegistration>(&record.session_data),
        credential_value::<RegisterPublicKeyCredential>(&body.credential),
    ) else {
        return invalid_registration();
    };
    let Ok(credential) = rp.finish_passkey_registration(&response, &session) else {
        return invalid_registration();
    };
    let (Ok(stored), Ok(public_key), Ok(id)) = (
        serde_json::to_string(&credential),
        serde_json::to_string(credential.get_public_key()),
        new_session_id(),
    ) else {
        return server_error();
    };
    let now = chrono::Utc::now().timestamp();
    let passkey = Passkey {
        id: id.clone(),
        credential_id: URL_SAFE_NO_PAD.encode(credential.cred_id()),
        credential_id_hash: hex::encode(<sha2::Sha256 as sha2::Digest>::digest(credential.cred_id())),
        user_type: a.user_type.to_string(),
        user_id: a.id,
        name,
        public_key,
        sign_count: 0,
        rp_id,
        credential_json: stored,
        state: PASSKEY_PENDING_ACK.to_string(),
        pending_expires_at: Some(now + PENDING_PASSKEY_TTL),
        created_at: now,
        last_used: None,
    };
    match state.db.create_pending_passkey(&passkey).await {
        Ok(true) => issue_recovery_keys(state, &a, CREDENTIAL_PASSKEY, id.clone(), Some(&id)).await,
        Ok(false) => err(StatusCode::CONFLICT, "CONFLICT", "That passkey is already registered"),
        Err(_) => server_error(),
    }
}

// The stored, active passkey an assertion names, with its parsed credential. The account is the
// owner stored with the credential, never a value from the request.
async fn asserted_key(state: &AppState, response: &PublicKeyCredential, rp_id: &str) -> Option<(Passkey, Credential)> {
    let id = URL_SAFE_NO_PAD.encode(response.get_credential_id());
    let key = state.db.get_passkey_by_credential_id(&id).await.ok().flatten()?;
    if key.state != PASSKEY_ACTIVE || key.rp_id != rp_id {
        return None;
    }
    let credential = serde_json::from_str(&key.credential_json).ok()?;
    Some((key, credential))
}

async fn record_use(state: &AppState, key: &Passkey, mut credential: Credential, result: &webauthn_rs::prelude::AuthenticationResult) -> Option<()> {
    // A counter that did not advance points to a cloned authenticator.
    if result.counter() > 0 && i64::from(result.counter()) <= key.sign_count {
        return None;
    }
    credential.update_credential(result);
    let stored = serde_json::to_string(&credential).ok()?;
    let now = chrono::Utc::now().timestamp();
    state.db.update_passkey_use(&key.id, &stored, i64::from(result.counter()), now).await.ok()
}

// Proves a reauth assertion belongs to the signed-in account and returns the passkey ID.
pub(crate) async fn check_assertion(
    state: &AppState,
    headers: &HeaderMap,
    a: &MfaAccount,
    challenge_id: &str,
    raw: &Value,
) -> Option<String> {
    let (rp, rp_id, _) = party(state).ok()?;
    let record = consume_challenge(state, challenge_id, CHALLENGE_REAUTH).await?;
    if record.rp_id != rp_id || record.binding != Some(request_binding(headers)) {
        return None;
    }
    let session: PasskeyAuthentication = serde_json::from_str(&record.session_data).ok()?;
    let response: PublicKeyCredential = credential_value(raw)?;
    let (key, credential) = asserted_key(state, &response, &rp_id).await?;
    if key.user_type != a.user_type || key.user_id != a.id {
        return None;
    }
    let result = rp.finish_passkey_authentication(&response, &session).ok()?;
    record_use(state, &key, credential, &result).await?;
    Some(key.id)
}

async fn passkey_reauth(state: &AppState, headers: &HeaderMap, a: MfaAccount) -> Response {
    let (rp, rp_id, origin) = match party(state) {
        Ok(party) => party,
        Err(res) => return res,
    };
    let keys = match credentials(state, a.user_type, a.id, &rp_id).await {
        Ok(keys) => keys,
        Err(res) => return res,
    };
    if keys.is_empty() {
        return not_found();
    }
    let Ok((assertion, session)) = rp.start_passkey_authentication(&keys) else {
        return server_error();
    };
    let Ok(options) = serde_json::to_value(assertion.public_key) else {
        return server_error();
    };
    let record = challenge_for(CHALLENGE_REAUTH, Some((&a, request_binding(headers))), rp_id, origin);
    save_challenge(state, record, &session, options).await
}

// POST /server/auth/passkey/challenge and its API mirror.
pub async fn passkey_challenge(State(state): State<Arc<AppState>>) -> Response {
    let (rp, rp_id, origin) = match party(&state) {
        Ok(party) => party,
        Err(res) => return res,
    };
    let Ok((assertion, session)) = rp.start_discoverable_authentication() else {
        return server_error();
    };
    let Ok(options) = serde_json::to_value(assertion.public_key) else {
        return server_error();
    };
    let record = challenge_for(CHALLENGE_LOGIN, None, rp_id, origin);
    save_challenge(&state, record, &session, options).await
}

// Verifies a sign-in assertion and returns the owning passkey.
async fn signed_in_key(state: &AppState, body: &PasskeyRequest) -> Option<Passkey> {
    let (rp, rp_id, _) = party(state).ok()?;
    let record = consume_challenge(state, &body.challenge_id, CHALLENGE_LOGIN).await?;
    if record.rp_id != rp_id {
        return None;
    }
    let session: DiscoverableAuthentication = serde_json::from_str(&record.session_data).ok()?;
    let response: PublicKeyCredential = credential_value(&body.credential)?;
    let (key, credential) = asserted_key(state, &response, &rp_id).await?;
    let result = rp.finish_discoverable_authentication_v2(&response, session, &credential).ok()?;
    record_use(state, &key, credential, &result).await?;
    Some(key)
}

// POST /server/auth/passkey/verify and its API mirror.
pub async fn passkey_login(
    State(state): State<Arc<AppState>>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
    Input(body): Input<PasskeyRequest>,
) -> Response {
    let rejected = || err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", "Invalid credentials");
    let Some(key) = signed_in_key(&state, &body).await else {
        return rejected();
    };
    let api = is_api_request(uri.path());
    if key.user_type == USER_TYPE_ADMIN {
        return match state.db.get_admin(key.user_id).await {
            Ok(Some(admin)) if admin.enabled => finish_admin_login(&state, &headers, peer, api, admin, None).await,
            _ => rejected(),
        };
    }
    match state.db.get_user(key.user_id).await {
        Ok(Some(user)) if user.enabled && user.account_status != "deleted" && user.purge_after.is_none() => {
            finish_user_login(&state, &headers, peer, api, user, "/users".to_string(), None).await
        }
        _ => rejected(),
    }
}

macro_rules! ceremony_route {
    ($admin:ident, $user:ident, $action:ident) => {
        pub async fn $admin(
            State(state): State<Arc<AppState>>,
            Extension(AdminId(admin_id)): Extension<AdminId>,
            Path(admin_username): Path<String>,
            headers: HeaderMap,
            Input(body): Input<PasskeyRequest>,
        ) -> Response {
            match admin_account(&state, admin_id, &admin_username).await {
                Ok(account) => $action(&state, &headers, account, body).await,
                Err(res) => res,
            }
        }

        pub async fn $user(
            State(state): State<Arc<AppState>>,
            Extension(UserId(user_id)): Extension<UserId>,
            headers: HeaderMap,
            Input(body): Input<PasskeyRequest>,
        ) -> Response {
            match user_account(&state, user_id).await {
                Ok(account) => $action(&state, &headers, account, body).await,
                Err(res) => res,
            }
        }
    };
}

ceremony_route!(admin_passkey_setup, user_passkey_setup, passkey_setup);
ceremony_route!(admin_passkey_register, user_passkey_register, passkey_register);

pub async fn admin_passkey_reauth(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Path(admin_username): Path<String>,
    headers: HeaderMap,
) -> Response {
    match admin_account(&state, admin_id, &admin_username).await {
        Ok(account) => passkey_reauth(&state, &headers, account).await,
        Err(res) => res,
    }
}

pub async fn user_passkey_reauth(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    headers: HeaderMap,
) -> Response {
    match user_account(&state, user_id).await {
        Ok(account) => passkey_reauth(&state, &headers, account).await,
        Err(res) => res,
    }
}

// GET /users/security/passkeys
pub async fn user_passkeys(State(state): State<Arc<AppState>>, Extension(UserId(user_id)): Extension<UserId>) -> Response {
    match active_passkeys(&state, crate::models::mfa::USER_TYPE_USER, user_id).await {
        Ok(keys) => ok(passkey_views(&keys)),
        Err(res) => res,
    }
}

async fn rename(state: &AppState, a: MfaAccount, passkey_id: &str, body: PasskeyRequest) -> Response {
    let name = body.name.trim();
    if !valid_passkey_name(name) {
        return invalid_name();
    }
    match state.db.rename_passkey(a.user_type, a.id, passkey_id, name).await {
        Ok(true) => ok_empty(),
        Ok(false) => not_found(),
        Err(_) => server_error(),
    }
}

// Takes the current password.
async fn delete(state: &AppState, a: MfaAccount, passkey_id: &str, body: PasskeyRequest) -> Response {
    if !check_password(&a.password_hash, &body.current_password) {
        return err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", "Invalid credentials");
    }
    match state.db.delete_passkey(a.user_type, a.id, passkey_id).await {
        Ok(true) => ok_empty(),
        Ok(false) => not_found(),
        Err(_) => server_error(),
    }
}

pub async fn admin_passkey_rename(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Path((admin_username, passkey_id)): Path<(String, String)>,
    Input(body): Input<PasskeyRequest>,
) -> Response {
    match admin_account(&state, admin_id, &admin_username).await {
        Ok(account) => rename(&state, account, &passkey_id, body).await,
        Err(res) => res,
    }
}

pub async fn admin_passkey_delete(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Path((admin_username, passkey_id)): Path<(String, String)>,
    Input(body): Input<PasskeyRequest>,
) -> Response {
    match admin_account(&state, admin_id, &admin_username).await {
        Ok(account) => delete(&state, account, &passkey_id, body).await,
        Err(res) => res,
    }
}

pub async fn user_passkey_delete(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(passkey_id): Path<String>,
    Input(body): Input<PasskeyRequest>,
) -> Response {
    match user_account(&state, user_id).await {
        Ok(account) => delete(&state, account, &passkey_id, body).await,
        Err(res) => res,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn relying_party_needs_a_host_name() {
        assert!(relying_party("http://192.0.2.1:8080", "myapp").is_none());
        let (_, rp_id, origin) = relying_party("https://example.test/", "myapp").unwrap();
        assert_eq!((rp_id.as_str(), origin.as_str()), ("example.test", "https://example.test"));
    }

    #[test]
    fn a_form_sends_the_credential_as_a_string() {
        let object = json!({ "a": 1 });
        let text = Value::String(object.to_string());
        assert_eq!(credential_value::<Value>(&text), Some(object));
    }
}
```

### Browser form answers (`src/handlers/web_form.rs`)

The handlers answer JSON. A browser form post to a web route is layered with `web_form`, which
turns that answer into what the template requires: `303` to the next page on success, the same
page re-rendered with `200` and the message on failure. Mount it per route with
`.layer(middleware::from_fn_with_state(page, web_form))`.

| Web route | `next` |
|-----------|--------|
| `/server/auth/login`, `2fa`, `recovery/use` | empty (the answer carries `redirect`) |
| `/server/auth/logout`, `register`, `password/reset/{token}` | `/server/auth/login` |
| `/server/auth/verify/{token}`, `invite/user/{token}`, `activate/{token}` | `/users` |
| `/server/auth/password/forgot` | empty (`render` shows the generic message) |

A route whose answer must be shown (TOTP secret, recovery keys, a new token) leaves `next` empty
and renders `data` itself.

```rust
use axum::{
    body::{to_bytes, Body},
    extract::{Request, State},
    http::{header, HeaderValue, StatusCode},
    middleware::Next,
    response::{Html, IntoResponse, Response},
};
use serde_json::Value;

// What a wrapped form post leads to.
#[derive(Clone, Copy)]
pub struct WebPage {
    // Redirect target when the answer carries no "redirect" of its own.
    pub next: &'static str,
    // Renders the page: message is set on failure, data on a success with no next page.
    pub render: fn(message: &str, data: &Value) -> String,
}

fn see_other(location: &str) -> Response {
    let mut res = StatusCode::SEE_OTHER.into_response();
    if let Ok(value) = HeaderValue::from_str(location) {
        res.headers_mut().insert(header::LOCATION, value);
    }
    res
}

// Runs a JSON handler for a browser form post and answers with a redirect or a page.
pub async fn web_form(State(page): State<WebPage>, req: Request, next: Next) -> Response {
    let form = req
        .headers()
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| v.starts_with("application/x-www-form-urlencoded"));
    if !form {
        return next.run(req).await;
    }
    let (parts, body) = next.run(req).await.into_parts();
    let Ok(bytes) = to_bytes(body, 1 << 20).await else {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    let answer: Value = match serde_json::from_slice(&bytes) {
        Ok(answer) if !parts.status.is_server_error() && parts.status != StatusCode::TOO_MANY_REQUESTS => answer,
        _ => return Response::from_parts(parts, Body::from(bytes)),
    };
    let data = &answer["data"];
    let mut res = if answer["ok"] != Value::Bool(true) {
        Html((page.render)(answer["message"].as_str().unwrap_or("Request failed"), &Value::Null)).into_response()
    } else if let Some(target) = data["redirect"].as_str() {
        see_other(target)
    } else if data["requires_2fa"] == Value::Bool(true) {
        see_other("/server/auth/2fa")
    } else if !page.next.is_empty() {
        see_other(page.next)
    } else {
        Html((page.render)("", data)).into_response()
    };
    for cookie in parts.headers.get_all(header::SET_COOKIE) {
        res.headers_mut().append(header::SET_COOKIE, cookie.clone());
    }
    res
}

#[cfg(test)]
mod tests {
    use super::{web_form, WebPage};
    use axum::{body::Body, http::Request, middleware, routing::post, Json, Router};
    use serde_json::json;
    use tower::ServiceExt;

    #[tokio::test]
    async fn success_redirects_and_failure_renders() {
        let page = WebPage { next: "/users", render: |message, _| message.to_string() };
        for (ok, want) in [(true, 303), (false, 200)] {
            let app = Router::new()
                .route("/x", post(move || async move { Json(json!({"ok": ok, "message": "no"})) }))
                .layer(middleware::from_fn_with_state(page, web_form));
            let req = Request::post("/x")
                .header("content-type", "application/x-www-form-urlencoded")
                .body(Body::from("a=b"))
                .expect("request");
            let res = app.oneshot(req).await.expect("response");
            assert_eq!(res.status().as_u16(), want);
        }
    }
}
```

### Feature 3 — User auth handler (`src/handlers/user_auth.rs`)

Browser routes live under `/server/auth/*`; each has an API mirror under `/api/{api_version}/server/auth/*`. Login and logout are the shared `login` / `logout` handlers in the admin section above — there is no user-specific login route. Routes: `POST /server/auth/register` and `/api/{api_version}/server/auth/register` · `POST /server/{admin_path}/users/invites` · `POST /server/{admin_path}/users` · `POST /api/{api_version}/server/auth/invite/user/{token}` · `GET|PATCH /api/{api_version}/users` (SERVER.md "Users": current user's profile) · `POST /api/{api_version}/users/security/password` · `POST /server/auth/password/forgot` and `/api/{api_version}/server/auth/password/forgot` · `POST /server/auth/password/reset` and `/api/{api_version}/server/auth/password/reset` · `GET /server/auth/verify/{token}` and `/api/{api_version}/server/auth/verify/{token}`.

Rate limits applied at the router: `server.auth.register` (5/3600s), `auth.invite_create` (20/3600s), `server.auth.invite.user` (10/3600s), `auth.password_change` (3/3600s), `server.auth.password.forgot` (3/3600s), `server.auth.password.reset` (3/3600s), `server.auth.verify` (5/3600s). Login is rate limited as `server.auth.login` (see the admin section).

The invite-accept body carries an `email` only for the pure-invite flow, where no `users` row exists yet and the NOT NULL/UNIQUE `users.email` column has to be filled at accept time; the admin direct-create flow already has the row and ignores it.

```rust
use crate::models::user::User;
use crate::handlers::response::Input;
use axum::extract::OriginalUri;
use axum::{
    extract::{ConnectInfo, Path, State},
    http::{HeaderMap, StatusCode},
    response::Response,
    Extension,
};
use serde::Deserialize;
use serde_json::json;
use std::{net::SocketAddr, sync::Arc};

use crate::handlers::response::{
    created, err, ok, ok_empty, request_ip, server_error, session_cookie, set_cookie, user_agent,
};
use crate::middlewares::auth::{AdminId, UserId};
use crate::models::auth::{
    check_password, hash_password, hash_token, new_session_id, new_token_raw,
};
use crate::models::user::{
    validate_email, validate_password, validate_username, PasswordReset, UserInvite, UserSession,
    ValidationError,
};
use crate::state::AppState;

const INVALID_CREDENTIALS: &str = "Invalid credentials";
// Invite/activation tokens are namespaced apart from API tokens.
const INVITE_TOKEN_PREFIX: &str = "inv_";
// Password reset links live for one hour, email verification links for a day.
const PASSWORD_RESET_TTL: i64 = 3600;
// fixed: 48 hours
const EMAIL_VERIFY_TTL: i64 = 172_800;

fn base_url(state: &AppState) -> String {
    state.cfg.server.base_url.trim_end_matches('/').to_string()
}

// username_invalid reports a username validator failure. A reserved name gets the exact
// response a taken name gets, so reserved names cannot be probed.
fn username_invalid(e: &ValidationError) -> Response {
    if matches!(e, ValidationError::Reserved) {
        return err(StatusCode::CONFLICT, "CONFLICT", "That username is already taken");
    }
    err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string())
}

// start_user_session creates the session row and returns the Set-Cookie value. It is also
// called by the shared login handler in admin_auth.rs.
pub(crate) async fn start_user_session(
    state: &AppState,
    user_id: i64,
    headers: &HeaderMap,
    peer: SocketAddr,
) -> Option<String> {
    let session_id = new_session_id().ok()?;
    let now = chrono::Utc::now().timestamp();
    let timeout = crate::middlewares::auth::or_default(
        state.cfg.server.auth.users.session_timeout,
        crate::middlewares::auth::USER_SESSION_MAX_AGE,
    );
    let ip = request_ip(headers, peer);
    let row_id = crate::models::auth::new_session_id().ok()?;
    let session = UserSession {
        id: row_id,
        token_hash: crate::models::auth::hash_token(&session_id),
        source: "local".into(),
        user_id,
        ip: ip.clone(),
        user_agent: user_agent(headers),
        created_at: now,
        expires_at: now + timeout,
        last_seen: now,
    };
    state.db.create_user_session(&session).await.ok()?;
    let _ = state.db.update_user_last_login(user_id, now, &ip).await;
    Some(session_cookie("{internal_name}_user_session", &session_id, "/", timeout))
}

#[derive(Debug, Deserialize)]
pub struct RegisterRequest {
    pub username: String,
    pub email: String,
    pub password: String,
}

// POST /server/auth/register and POST /api/{api_version}/server/auth/register
pub async fn register(
    State(state): State<Arc<AppState>>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    headers: HeaderMap,
    Input(mut body): Input<RegisterRequest>,
) -> Response {
    // Private mode hides the endpoint entirely — checked before any other work.
    if state.cfg.server.auth.users.registration.mode != "open" {
        return err(StatusCode::NOT_FOUND, "NOT_FOUND", "not found");
    }
    body.username = crate::models::user::normalize_name(&body.username);
    if let Err(e) = validate_username(&body.username) {
        return username_invalid(&e);
    }
    body.email = crate::models::user::normalize_email(&body.email);
    if let Err(e) = validate_email(&body.email) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
    }
    if let Err(e) = validate_password(&body.password) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
    }

    // Both lookups always run so a taken username and a taken email cost the same.
    let by_username = match state.db.get_user_by_username(&body.username).await {
        Ok(found) => found,
        Err(_) => return server_error(),
    };
    let by_email = match state.db.get_user_by_email(&body.email).await {
        Ok(found) => found,
        Err(_) => return server_error(),
    };
    if by_username.is_some() {
        return err(StatusCode::CONFLICT, "CONFLICT", "That username is already taken");
    }
    if by_email.is_some() {
        return err(
            StatusCode::CONFLICT,
            "CONFLICT",
            "An account with that email already exists",
        );
    }

    let Ok(hash) = hash_password(&body.password) else {
        return server_error();
    };
    let now = chrono::Utc::now().timestamp();
    let user_id = match state.db.create_user(&body.username, &body.email, &hash, now).await {
        Ok(id) => id,
        Err(_) => return server_error(),
    };

    let verification_required = state.cfg.server.auth.users.require_email_verification;
    if verification_required {
        let (Ok(raw), Ok(record_id)) = (new_session_id(), new_session_id()) else {
            return server_error();
        };
        if state
            .db
            .create_email_verification(user_id,
                &body.email,
                &hash_token(&raw),
                now,
                now + EMAIL_VERIFY_TTL,
            )
            .await
            .is_err()
        {
            return server_error();
        }
        let link = format!("{}/server/auth/verify/{}", base_url(&state), raw);
        let _ = state
            .mailer
            .send(
                &body.email,
                "Verify your email address",
                &format!("Confirm your address: {link}"),
            )
            .await;
    }

    let Some(cookie) = start_user_session(&state, user_id, &headers, peer).await else {
        return server_error();
    };
    let mut res = created(json!({
        "user_id": user_id,
        "username": body.username,
        "email_verification_required": verification_required,
    }));
    set_cookie(&mut res, &cookie);
    res
}

#[derive(Debug, Deserialize)]
pub struct InviteRequest {
    pub username: String,
    // 1h, 6h, 24h, 48h or 7d; empty = 7d
    #[serde(default)]
    pub expires_in: String,
}

// The lifetimes an admin may choose per invite; this is not a setting.
fn invite_lifetime(choice: &str) -> Option<i64> {
    match choice {
        "" | "7d" => Some(604_800),
        "1h" => Some(3_600),
        "6h" => Some(21_600),
        "24h" => Some(86_400),
        "48h" => Some(172_800),
        _ => None,
    }
}

// Fixed lifetime of a direct-activation token.
const ACTIVATION_TTL: i64 = 24 * 60 * 60;

// new_invite creates a user invite row and returns the raw (never stored) token.
async fn new_invite(state: &AppState, username: &str, admin_id: i64, ttl: i64) -> Option<(String, i64)> {
    let (raw, token_hash) = new_token_raw(INVITE_TOKEN_PREFIX).ok()?;
    let id = new_session_id().ok()?;
    let now = chrono::Utc::now().timestamp();
    let expires_at = now + ttl;
    let invite = UserInvite {
        // assigned by the store
        id: 0,
        role: "user".into(),
        status: "active".into(),
        username: username.to_string(),
        invited_by: admin_id,
        token_hash,
        created_at: now,
        expires_at,
        max_uses: 1,
        used_count: 0,
    };
    state.db.create_user_invite(&invite).await.ok()?;
    Some((raw, expires_at))
}

// username_available checks both the users table and any pending invite.
async fn username_available(state: &AppState, username: &str) -> Result<bool, ()> {
    let taken = state.db.get_user_by_username(username).await.map_err(|_| ())?.is_some();
    let pending = state
        .db
        .get_pending_user_invite_by_username(username)
        .await
        .map_err(|_| ())?
        .is_some();
    Ok(!taken && !pending)
}

// POST /server/{admin_path}/users/invites — available in open and private mode.
pub async fn admin_invite_user(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Input(mut body): Input<InviteRequest>,
) -> Response {
    body.username = crate::models::user::normalize_name(&body.username);
    if let Err(e) = validate_username(&body.username) {
        return username_invalid(&e);
    }
    match username_available(&state, &body.username).await {
        Ok(true) => {}
        Ok(false) => {
            return err(
                StatusCode::CONFLICT,
                "CONFLICT",
                "That username already has a pending or active account",
            )
        }
        Err(_) => return server_error(),
    }
    let Some(ttl) = invite_lifetime(&body.expires_in) else {
        return err(
            StatusCode::UNPROCESSABLE_ENTITY,
            "VALIDATION_FAILED",
            "expires_in must be 1h, 6h, 24h, 48h or 7d",
        );
    };
    let Some((raw, expires_at)) = new_invite(&state, &body.username, admin_id, ttl).await else {
        return server_error();
    };
    created(json!({
        "username": body.username,
        "invite_url": format!("{}/server/auth/invite/user/{}", base_url(&state), raw),
        "expires_at": expires_at,
    }))
}

const DEFAULT_USER_ROLE: &str = "user";

#[derive(Debug, Deserialize)]
pub struct CreateUserRequest {
    pub username: String,
    pub email: String,
    // A server_roles name; empty = user
    #[serde(default)]
    pub role: String,
}

// POST /server/{admin_path}/users — available in open and private mode.
pub async fn admin_create_user(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Input(mut body): Input<CreateUserRequest>,
) -> Response {
    body.username = crate::models::user::normalize_name(&body.username);
    if let Err(e) = validate_username(&body.username) {
        return username_invalid(&e);
    }
    body.email = crate::models::user::normalize_email(&body.email);
    if let Err(e) = validate_email(&body.email) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
    }
    match username_available(&state, &body.username).await {
        Ok(true) => {}
        Ok(false) => {
            return err(
                StatusCode::CONFLICT,
                "CONFLICT",
                "That username already has a pending or active account",
            )
        }
        Err(_) => return server_error(),
    }
    match state.db.get_user_by_email(&body.email).await {
        Ok(None) => {}
        Ok(Some(_)) => {
            return err(
                StatusCode::CONFLICT,
                "CONFLICT",
                "An account with that email already exists",
            )
        }
        Err(_) => return server_error(),
    }

    if body.role.is_empty() {
        body.role = DEFAULT_USER_ROLE.to_string();
    }
    if let Err(res) = crate::handlers::management::known_role(&state, &body.role).await {
        return res;
    }

    let now = chrono::Utc::now().timestamp();
    // Empty password_hash = not yet activated; no login path accepts it.
    let user_id = match state.db.create_user(&body.username, &body.email, "", now).await {
        Ok(id) => id,
        Err(_) => return server_error(),
    };
    if body.role != DEFAULT_USER_ROLE && state.db.set_user_role(user_id, &body.role).await.is_err() {
        return server_error();
    }
    let Some((raw, _expires_at)) = new_invite(&state, &body.username, admin_id, ACTIVATION_TTL).await else {
        return server_error();
    };
    let activation_url = format!("{}/server/auth/activate/{}", base_url(&state), raw);

    if state.mailer.is_configured() {
        let _ = state
            .mailer
            .send(
                &body.email,
                "Activate your account",
                &format!("Set your password: {activation_url}"),
            )
            .await;
        return created(json!({"user_id": user_id, "username": body.username}));
    }
    created(json!({
        "user_id": user_id,
        "username": body.username,
        "activation_url": activation_url,
    }))
}

#[derive(Debug, Deserialize)]
pub struct AcceptInviteRequest {
    pub password: String,
    #[serde(default)]
    pub email: String,
}

// An invalid, expired or used invite or activation token.
fn dead_link(path: &str) -> Response {
    if path.contains("/auth/activate/") {
        return err(StatusCode::NOT_FOUND, "INVALID_ACTIVATION", "Not found");
    }
    err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found")
}

// Keeps the first character and the domain.
fn mask_email(email: &str) -> String {
    match email.split_once('@') {
        Some((local, domain)) if !local.is_empty() => {
            format!("{}***@{domain}", local.chars().next().unwrap_or('*'))
        }
        _ => String::new(),
    }
}

// GET /api/{api_version}/server/auth/invite/user/{token} and .../activate/{token}: validates the
// token without consuming it.
pub async fn invite_info(
    State(state): State<Arc<AppState>>,
    OriginalUri(uri): OriginalUri,
    Path(token): Path<String>,
) -> Response {
    let now = chrono::Utc::now().timestamp();
    match state.db.get_user_invite(&hash_token(&token)).await {
        Ok(Some(invite)) if invite.valid(now) => ok(json!({
            "valid": true,
            "username": invite.username,
            "expires_at": chrono::DateTime::from_timestamp(invite.expires_at, 0).map(|t| t.to_rfc3339()),
        })),
        Ok(_) => dead_link(uri.path()),
        Err(_) => server_error(),
    }
}

// POST on /server/auth/invite/user/{token} and /server/auth/activate/{token} (and API mirrors).
pub async fn accept_invite(
    State(state): State<Arc<AppState>>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    OriginalUri(uri): OriginalUri,
    Path(code): Path<String>,
    headers: HeaderMap,
    Input(mut body): Input<AcceptInviteRequest>,
) -> Response {
    let now = chrono::Utc::now().timestamp();
    let invite = match state.db.get_user_invite(&hash_token(&code)).await {
        Ok(Some(invite)) => invite,
        // Unknown, expired and used all render the same generic state.
        Ok(None) => return dead_link(uri.path()),
        Err(_) => return server_error(),
    };
    if !invite.valid(now) {
        return dead_link(uri.path());
    }
    if let Err(e) = validate_password(&body.password) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
    }
    let Ok(hash) = hash_password(&body.password) else {
        return server_error();
    };

    let existing = match state.db.get_user_by_username(&invite.username).await {
        Ok(found) => found,
        Err(_) => return server_error(),
    };
    let user_id = match existing {
        // Admin direct-create flow: the row exists with an empty password_hash.
        Some(user) => {
            if state.db.update_user_password(user.id, &hash, now).await.is_err() {
                return server_error();
            }
            user.id
        }
        // Pure invite flow: the row is created now, so an address is required.
        None => {
            body.email = crate::models::user::normalize_email(&body.email);
            if let Err(e) = validate_email(&body.email) {
                return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
            }
            match state.db.get_user_by_email(&body.email).await {
                Ok(None) => {}
                Ok(Some(_)) => {
                    return err(
                        StatusCode::CONFLICT,
                        "CONFLICT",
                        "An account with that email already exists",
                    )
                }
                Err(_) => return server_error(),
            }
            match state.db.create_user(&invite.username, &body.email, &hash, now).await {
                Ok(id) => id,
                Err(_) => return server_error(),
            }
        }
    };

    if state.db.increment_user_invite_uses(invite.id).await.is_err() {
        return server_error();
    }
    let Some(cookie) = start_user_session(&state, user_id, &headers, peer).await else {
        return server_error();
    };
    let created = body.email.clone();
    let mut res = ok(json!({
        "id": user_id,
        "username": invite.username,
        "email": mask_email(&created),
        "status": "active",
    }));
    if !created.is_empty() {
        *res.status_mut() = StatusCode::CREATED;
    }
    set_cookie(&mut res, &cookie);
    res
}

// GET /api/{api_version}/users (the current user's profile)
pub async fn me(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
) -> Response {
    match state.db.get_user(user_id).await {
        // User serializes with password_hash skipped.
        Ok(Some(user)) => match serde_json::to_value(&user) {
            Ok(value) => ok(value),
            Err(_) => server_error(),
        },
        Ok(None) => err(StatusCode::UNAUTHORIZED, "UNAUTHORIZED", "Session expired"),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Deserialize)]
pub struct UpdateMeRequest {
    #[serde(default)]
    pub display_name: String,
    #[serde(default)]
    pub bio: String,
    #[serde(default)]
    pub avatar_url: String,
}

// PATCH /api/{api_version}/users (browser form: POST /users) — profile fields only.
pub async fn update_me(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Input(body): Input<UpdateMeRequest>,
) -> Response {
    let now = chrono::Utc::now().timestamp();
    if state
        .db
        .update_user_profile(user_id, &body.display_name, &body.bio, &body.avatar_url, now)
        .await
        .is_err()
    {
        return server_error();
    }
    match state.db.get_user(user_id).await {
        Ok(Some(user)) => match serde_json::to_value(&user) {
            Ok(value) => ok(value),
            Err(_) => server_error(),
        },
        Ok(None) => err(StatusCode::UNAUTHORIZED, "UNAUTHORIZED", "Session expired"),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Deserialize)]
pub struct ChangePasswordRequest {
    pub current_password: String,
    pub new_password: String,
    // sent by the web form only
    pub confirm_password: Option<String>,
}

// POST /api/{api_version}/users/security/password
pub async fn change_password(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Input(body): Input<ChangePasswordRequest>,
) -> Response {
    let user = match state.db.get_user(user_id).await {
        Ok(Some(user)) => user,
        Ok(None) => return err(StatusCode::UNAUTHORIZED, "UNAUTHORIZED", "Session expired"),
        Err(_) => return server_error(),
    };
    if user.password_hash.is_empty()
        || !check_password(&user.password_hash, &body.current_password)
    {
        return err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", INVALID_CREDENTIALS);
    }
    if body.confirm_password.as_deref().is_some_and(|c| c != body.new_password) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "The passwords do not match");
    }
    if let Err(e) = validate_password(&body.new_password) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
    }
    match crate::handlers::password::reused(&state, crate::models::mfa::USER_TYPE_USER, user.id, &user.password_hash, &body.new_password).await {
        Ok(false) => {}
        Ok(true) => {
            return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", crate::handlers::password::PASSWORD_REUSED)
        }
        Err(_) => return server_error(),
    }
    let Ok(hash) = hash_password(&body.new_password) else {
        return server_error();
    };
    let now = chrono::Utc::now().timestamp();
    if state.db.update_user_password(user.id, &hash, now).await.is_err() {
        return server_error();
    }
    if crate::handlers::password::remember(&state, crate::models::mfa::USER_TYPE_USER, user.id, &hash).await.is_err() {
        return server_error();
    }
    ok_empty()
}

#[derive(Debug, Deserialize)]
pub struct ResetRequest {
    pub email: String,
}

// POST /server/auth/password/forgot and its /api/{api_version}/server/auth/password/forgot mirror
pub async fn request_password_reset(
    State(state): State<Arc<AppState>>,
    Input(mut body): Input<ResetRequest>,
) -> Response {
    // The response never varies — account existence is never confirmed.
    let neutral = ok(json!({"message": "If an account exists, a reset link was sent"}));
    body.email = crate::models::user::normalize_email(&body.email);
    if validate_email(&body.email).is_err() {
        return neutral;
    }
    let Ok(Some(user)) = state.db.get_user_by_email(&body.email).await else {
        return neutral;
    };
    // The answer is the same whether or not sending works.
    let _ = send_password_reset(&state, &user).await;
    neutral
}

// Stores a one-time reset token and emails its link; false when it could not be sent.
pub(crate) async fn send_password_reset(state: &AppState, user: &User) -> bool {
    let (Ok(raw), Ok(record_id)) = (new_session_id(), new_session_id()) else {
        return false;
    };
    let now = chrono::Utc::now().timestamp();
    let reset = PasswordReset {
        // assigned by the store
        id: 0,
        user_type: "user".into(),
        user_id: user.id,
        token_hash: hash_token(&raw),
        created_at: now,
        expires_at: now + PASSWORD_RESET_TTL,
        used_at: None,
    };
    if state.db.create_password_reset(&reset).await.is_err() || !state.mailer.is_configured() {
        return false;
    }
    let link = format!("{}/server/auth/password/reset/{}", base_url(state), raw);
    state.mailer.send(&user.email, "Reset your password", &format!("Reset link: {link}")).await.is_ok()
}

#[derive(Debug, Deserialize)]
pub struct ResetConfirmRequest {
    #[serde(default)]
    pub token: String,
    pub password: String,
    // Sent by the web form only.
    #[serde(default)]
    pub confirm_password: String,
}

// POST /server/auth/password/reset/{token} (web) and POST /api/{api_version}/server/auth/password/reset
// (token in the body, never in the URL).
pub async fn confirm_password_reset(
    State(state): State<Arc<AppState>>,
    from_path: Option<Path<String>>,
    Input(mut body): Input<ResetConfirmRequest>,
) -> Response {
    if let Some(Path(token)) = from_path {
        body.token = token;
        if body.confirm_password != body.password {
            return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "The passwords do not match");
        }
    }
    let now = chrono::Utc::now().timestamp();
    let reset = match state.db.get_password_reset(&hash_token(&body.token)).await {
        Ok(Some(reset)) => reset,
        Ok(None) => {
            return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found")
        }
        Err(_) => return server_error(),
    };
    if reset.used_at.is_some() || reset.user_type != "user" {
        return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found");
    }
    if reset.expired(now) {
        return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found");
    }
    if let Err(e) = validate_password(&body.password) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
    }
    match crate::handlers::password::reused(&state, crate::models::mfa::USER_TYPE_USER, reset.user_id, "", &body.password).await {
        Ok(false) => {}
        Ok(true) => {
            return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", crate::handlers::password::PASSWORD_REUSED)
        }
        Err(_) => return server_error(),
    }
    let Ok(hash) = hash_password(&body.password) else {
        return server_error();
    };
    if state.db.update_user_password(reset.user_id, &hash, now).await.is_err() {
        return server_error();
    }
    if crate::handlers::password::remember(&state, crate::models::mfa::USER_TYPE_USER, reset.user_id, &hash).await.is_err() {
        return server_error();
    }
    if state.db.mark_password_reset_used(reset.id).await.is_err() {
        return server_error();
    }
    // A reset lifts any lockout.
    if state.db.clear_login_failures(crate::models::mfa::USER_TYPE_USER, reset.user_id).await.is_err() {
        return server_error();
    }
    // A reset ends every existing session of the account.
    if state.db.delete_user_sessions(reset.user_id).await.is_err() {
        return server_error();
    }
    ok_empty()
}

#[derive(Debug, Deserialize)]
pub struct VerifyRequest {
    #[serde(default)]
    pub token: String,
}

// POST /server/auth/verify/{token} (web) and POST /api/{api_version}/server/auth/verify with
// `{"token": "…"}`. A GET of the web route only renders the confirmation page.
pub async fn verify_email(
    State(state): State<Arc<AppState>>,
    from_path: Option<Path<String>>,
    Input(body): Input<VerifyRequest>,
) -> Response {
    let now = chrono::Utc::now().timestamp();
    let token = from_path.map_or(body.token, |Path(token)| token);
    let token_hash = hash_token(&token);
    let record = match state.db.get_email_verification(&token_hash).await {
        Ok(Some(record)) => record,
        Ok(None) => return verify_admin_email(&state, &token_hash, now).await,
        Err(_) => return server_error(),
    };
    let (user_id, _email, expires_at, used) = record;
    if used || now > expires_at {
        return err(
            StatusCode::BAD_REQUEST,
            "INVALID_VERIFICATION_TOKEN",
            "This verification link has expired. Please request a new one",
        );
    }
    if state.db.set_user_email_verified(user_id, true).await.is_err() {
        return server_error();
    }
    if state.db.mark_email_verification_used(&token_hash).await.is_err() {
        return server_error();
    }
    ok(json!({"verified": true}))
}

// Applies a pending admin address change; the old address stays until then.
async fn verify_admin_email(state: &AppState, token_hash: &str, now: i64) -> Response {
    let invalid = || {
        err(StatusCode::BAD_REQUEST, "INVALID_VERIFICATION_TOKEN", "This verification link has expired. Please request a new one")
    };
    let (admin_id, purpose, email, expires_at, used) = match state.db.get_admin_email_verification(token_hash).await {
        Ok(Some(record)) => record,
        Ok(None) => return invalid(),
        Err(_) => return server_error(),
    };
    if used || now > expires_at {
        return invalid();
    }
    let saved = if purpose == "notification" {
        state.db.set_admin_notification_email(admin_id, Some(&email)).await.map(|()| true)
    } else {
        state.db.set_admin_email(admin_id, &email).await
    };
    match saved {
        Ok(true) => {}
        Ok(false) => return err(StatusCode::CONFLICT, "CONFLICT", "An account with that email already exists"),
        Err(_) => return server_error(),
    }
    if state.db.mark_email_verification_used(token_hash).await.is_err() {
        return server_error();
    }
    ok(json!({"verified": true}))
}
```

### Account lockout (`src/handlers/lockout.rs`)

SERVER.md "Account Lockout": users and admins share the thresholds, tracked per account (not per
IP). 5 failures in 15 minutes lock for 15 minutes, 10 in 1 hour for 1 hour, 15 in 24 hours until
an admin unlock or a password reset. A timed lock is the account row's `locked_until`; a
permanent one is its `account_locks` row. A success deletes both. An allowlisted IP is never
counted.

Routes, both under `require_admin`: `GET /server/{admin_path}/security/locked-accounts`
(`locked_accounts`, plus its `/api/{api_version}` mirror) and
`DELETE /api/{api_version}/server/{admin_path}/security/locked-accounts/{kind}/{id}`
(`unlock_account`; web form `POST .../locked-accounts/{kind}/{id}/unlock`).

```rust
use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::Response,
};
use serde_json::json;
use std::sync::Arc;

use crate::handlers::response::{err, ok, ok_empty, server_error};
use crate::models::mfa::{USER_TYPE_ADMIN, USER_TYPE_USER};
use crate::state::AppState;

struct LockStep {
    attempts: i64,
    window: i64,
    // 0 = permanent
    duration: i64,
}

// The configured lockout steps, the longest first. A zero value takes the default.
fn lock_steps(state: &AppState) -> [LockStep; 3] {
    let c = &state.cfg.server.auth.lockout;
    let or = |v: i64, d: i64| if v > 0 { v } else { d };
    [
        LockStep { attempts: or(c.permanent_attempts, 15), window: or(c.permanent_window, 86400), duration: 0 },
        LockStep { attempts: or(c.hard_attempts, 10), window: or(c.hard_window, 3600), duration: or(c.hard_duration, 3600) },
        LockStep { attempts: or(c.soft_attempts, 5), window: or(c.soft_window, 900), duration: or(c.soft_duration, 900) },
    ]
}

// lock_message is None for an account that may try to sign in.
pub(crate) async fn lock_message(state: &AppState, kind: &str, id: i64) -> sqlx::Result<Option<String>> {
    let (until, permanent) = state.db.account_lock(kind, id).await?;
    if permanent {
        return Ok(Some("Account locked".to_string()));
    }
    let left = until - chrono::Utc::now().timestamp();
    if left <= 0 {
        return Ok(None);
    }
    Ok(Some(format!("Too many attempts, try again in {} minutes", (left + 59) / 60)))
}

// record_login_failure counts a failed password of an existing account and locks it at a threshold.
pub(crate) async fn record_login_failure(state: &AppState, ip: &str, kind: &str, id: i64) -> sqlx::Result<()> {
    if state.db.is_ip_allowlisted(ip).await? {
        return Ok(());
    }
    let now = chrono::Utc::now().timestamp();
    state.db.record_login_failure(kind, id, now).await?;
    for step in lock_steps(state) {
        if state.db.count_login_failures(kind, id, now - step.window).await? < step.attempts {
            continue;
        }
        if step.duration == 0 {
            return state.db.lock_account_permanently(kind, id, now).await;
        }
        return state.db.lock_account(kind, id, now + step.duration).await;
    }
    Ok(())
}

// GET .../security/locked-accounts
pub async fn locked_accounts(State(state): State<Arc<AppState>>) -> Response {
    match state.db.list_locked_accounts(chrono::Utc::now().timestamp()).await {
        Ok(accounts) => ok(json!({ "accounts": accounts })),
        Err(_) => server_error(),
    }
}

// DELETE .../security/locked-accounts/{kind}/{id}
pub async fn unlock_account(State(state): State<Arc<AppState>>, Path((kind, id)): Path<(String, i64)>) -> Response {
    if kind != USER_TYPE_USER && kind != USER_TYPE_ADMIN {
        return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found");
    }
    match state.db.clear_login_failures(&kind, id).await {
        Ok(()) => ok_empty(),
        Err(_) => server_error(),
    }
}
```

### Password lifecycle (`src/handlers/password.rs`)

SERVER.md "Password lifecycle" and "Forced-change flow". `security.password.max_age` above 0:
a password expires that many days after `password_changed_at` (unknown counts as expired); the next
login sets `must_change_password`, and `require_admin` / `require_user` / `require_token` then
refuse everything else. `security.password.history` above 0: the last N hashes are kept in
`password_history` and may not be reused. An admin never sets another account's password.

Routes: `GET|POST /server/auth/password/change-required` (web; the GET renders
`auth/password_change_required.html` with a CSRF token) and
`POST /api/{api_version}/server/auth/password/change-required` (`change_required_password`), all
behind `require_account`.

```rust
use axum::{
    extract::{OriginalUri, State},
    http::StatusCode,
    response::Response,
    Extension,
};
use serde::Deserialize;
use serde_json::json;
use std::sync::Arc;

use crate::handlers::response::{err, ok, server_error, set_cookie, Input};
use crate::middlewares::auth::{AdminId, UserId};
use crate::models::user::validate_password;
use crate::models::auth::{check_password, hash_password};
use crate::models::mfa::{USER_TYPE_ADMIN, USER_TYPE_USER};
use crate::state::AppState;

pub(crate) const PASSWORD_REUSED: &str = "Password was used recently";

// Whether max_age_days is over for a password set at changed_at.
pub(crate) fn password_expired(state: &AppState, changed_at: Option<i64>) -> bool {
    let days = state.cfg.server.auth.password.max_age_days;
    days > 0 && changed_at.is_none_or(|at| chrono::Utc::now().timestamp() > at + days * 86400)
}

// Whether password matches the current hash or one of the last history_count hashes.
pub(crate) async fn reused(state: &AppState, kind: &str, id: i64, current: &str, password: &str) -> sqlx::Result<bool> {
    let n = state.cfg.server.auth.password.history_count;
    if n <= 0 {
        return Ok(false);
    }
    let mut hashes = state.db.list_password_history(kind, id, n).await?;
    hashes.push(current.to_string());
    Ok(hashes.iter().any(|hash| !hash.is_empty() && check_password(hash, password)))
}

// Keeps the new hash in the account's history.
pub(crate) async fn remember(state: &AppState, kind: &str, id: i64, hash: &str) -> sqlx::Result<()> {
    let n = state.cfg.server.auth.password.history_count;
    if n > 0 {
        state.db.add_password_history(kind, id, hash, n).await?;
    }
    Ok(())
}

#[derive(Debug, Deserialize)]
pub struct ChangeRequiredRequest {
    pub new_password: String,
    #[serde(default)]
    pub confirm_password: String,
}

// POST of the forced-change flow. A cookie session gets a new session; a Bearer token keeps its
// value and simply loses the restriction.
pub async fn change_required_password(
    State(state): State<Arc<AppState>>,
    OriginalUri(uri): OriginalUri,
    admin_id: Option<Extension<AdminId>>,
    user_id: Option<Extension<UserId>>,
    Input(body): Input<ChangeRequiredRequest>,
) -> Response {
    let invalid = |m: &str| err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", m);
    if !body.confirm_password.is_empty() && body.confirm_password != body.new_password {
        return invalid("The passwords do not match");
    }
    if let Err(e) = validate_password(&body.new_password) {
        return invalid(&e.to_string());
    }
    let (kind, id, current) = match (admin_id, user_id) {
        (Some(Extension(AdminId(id))), _) => match state.db.get_admin(id).await {
            Ok(Some(admin)) => (USER_TYPE_ADMIN, id, admin.password_hash),
            _ => return server_error(),
        },
        (None, Some(Extension(UserId(id)))) => match state.db.get_user(id).await {
            Ok(Some(user)) => (USER_TYPE_USER, id, user.password_hash),
            _ => return server_error(),
        },
        (None, None) => return err(StatusCode::UNAUTHORIZED, "UNAUTHORIZED", "Authentication required"),
    };
    // The expired password is never accepted again here, whatever history_count says.
    match reused(&state, kind, id, &current, &body.new_password).await {
        Ok(false) if !check_password(&current, &body.new_password) => {}
        Ok(_) => return invalid(PASSWORD_REUSED),
        Err(_) => return server_error(),
    }
    let Ok(hash) = hash_password(&body.new_password) else {
        return server_error();
    };
    let now = chrono::Utc::now().timestamp();
    let updated = if kind == USER_TYPE_ADMIN {
        state.db.update_admin_password(id, &hash, now).await
    } else {
        state.db.update_user_password(id, &hash, now).await
    };
    if updated.is_err() || remember(&state, kind, id, &hash).await.is_err() {
        return server_error();
    }
    if uri.path().starts_with("/api/") {
        return ok(json!({"changed": true}));
    }
    // A web session is rotated: the old ones end and the next login issues a fresh one.
    let ended = if kind == USER_TYPE_ADMIN {
        state.db.delete_admin_sessions_only(id).await
    } else {
        state.db.delete_user_sessions(id).await
    };
    if ended.is_err() {
        return server_error();
    }
    let mut res = ok(json!({"changed": true, "redirect": "/server/auth/login"}));
    let cleared = if kind == USER_TYPE_ADMIN {
        crate::handlers::response::cleared_cookie("{internal_name}_admin_session", "/server")
    } else {
        crate::handlers::response::cleared_cookie("{internal_name}_user_session", "/")
    };
    set_cookie(&mut res, &cleared);
    res
}
```

### Management handler (`src/handlers/management.rs`)

All routes under `require_admin`; `{a}` = `/server/{admin_path}` with its `/api/{api_version}` mirror.

| Route | Handler |
|---|---|
| `GET {a}/admins/count` | `admin_count` (never a list of admins) |
| `DELETE {a}/admins/{username}` · `POST .../disable` · `.../enable` | `admin_delete` · `admin_disable` · `admin_enable` |
| `POST {a}/admins/invite` · `GET {a}/admins/invites` · `DELETE {a}/admins/invites/{id}` | `admin_invite_create` · `admin_invite_list` · `admin_invite_revoke` |
| `GET\|POST /server/auth/invite/server/{token}` (public, `server.auth.invite.server`, 10/3600s) | `admin_invite_info` · `admin_invite_accept` |
| `GET {a}/moderation/users` · `GET\|DELETE {a}/moderation/users/{id}` | `user_list` · `user_detail` · `user_delete` |
| `POST {a}/moderation/users/{id}/disable` · `enable` · `sessions/revoke` · `password-reset` | `user_disable` · `user_enable` · `user_sessions_revoke` · `user_send_reset` |
| `PUT {a}/moderation/users/{id}/role` (web form: `POST` to the same path) | `user_role` |
| `GET {a}/users/invites` · `GET\|DELETE {a}/users/invites/{id}` | `user_invite_list` · `user_invite_get` · `user_invite_revoke` |

`user_role` assigns an existing `server_roles` name; `user_list` filters on `status` and `role`.
Custom roles are managed by `roles.rs` (below). The daily
`user_cleanup` task purges accounts whose `purge_after` has passed.

```rust
use axum::{
    extract::{Query, Path, State},
    http::StatusCode,
    response::Response,
    Extension,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;

use crate::handlers::response::{err, ok, ok_empty, server_error, Input, Page};
use crate::handlers::user_auth::send_password_reset;
use crate::middlewares::auth::AdminId;
use crate::models::admin::{validate_admin_username, Admin, AdminInvite, ROLE_SUPERADMIN};
use crate::models::auth::{hash_password, hash_token, new_session_id};
use crate::models::user::{normalize_email, normalize_name, validate_email, validate_password, User, UserInvite};
use crate::state::AppState;

const DEFAULT_ADMIN_INVITE_TTL: i64 = 7 * 24 * 60 * 60;
const USER_PURGE_DELAY: i64 = 30 * 24 * 60 * 60;

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct ReasonRequest {
    pub reason: String,
}

fn not_found() -> Response {
    err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found")
}

fn invalid(message: &str) -> Response {
    err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", message)
}

fn bad(message: &str) -> Response {
    err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", message)
}

// An audit reason is 10-500 characters.
fn check_reason(reason: &str) -> Result<(), Response> {
    if (10..=500).contains(&reason.trim().chars().count()) {
        return Ok(());
    }
    Err(invalid("reason must be 10 to 500 characters"))
}

fn rfc3339(unix: i64) -> String {
    chrono::DateTime::from_timestamp(unix, 0).map_or_else(String::new, |t| t.to_rfc3339())
}

fn now() -> i64 {
    chrono::Utc::now().timestamp()
}

// GET .../admins/count
pub async fn admin_count(State(state): State<Arc<AppState>>) -> Response {
    match state.db.count_admins().await {
        Ok(count) => ok(json!({ "count": count })),
        Err(_) => server_error(),
    }
}

// The target of a lifecycle action: never the primary admin or the caller.
async fn target_admin(state: &AppState, caller: i64, username: &str) -> Result<Admin, Response> {
    let found = state.db.get_admin_by_username(&normalize_name(username)).await.map_err(|_| server_error())?;
    let admin = found.ok_or_else(not_found)?;
    if admin.role == ROLE_SUPERADMIN || admin.id == caller {
        return Err(err(StatusCode::CONFLICT, "CONFLICT", "That admin cannot be changed"));
    }
    Ok(admin)
}

async fn revoke_admin(state: &AppState, id: i64) -> Result<i64, Response> {
    let revoked = state.db.delete_admin_sessions(id).await.map_err(|_| server_error())?;
    state.db.delete_tokens_by_owner("admin", id).await.map_err(|_| server_error())?;
    Ok(revoked)
}

// DELETE .../admins/{username}
pub async fn admin_delete(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(caller)): Extension<AdminId>,
    Path(username): Path<String>,
) -> Response {
    let admin = match target_admin(&state, caller, &username).await {
        Ok(admin) => admin,
        Err(res) => return res,
    };
    if let Err(res) = revoke_admin(&state, admin.id).await {
        return res;
    }
    match state.db.delete_admin(admin.id).await {
        Ok(()) => ok_empty(),
        Err(_) => server_error(),
    }
}

async fn set_admin_enabled(state: &AppState, caller: i64, username: &str, reason: &str, enabled: bool) -> Response {
    if let Err(res) = check_reason(reason) {
        return res;
    }
    let admin = match target_admin(state, caller, username).await {
        Ok(admin) => admin,
        Err(res) => return res,
    };
    let changed = admin.enabled != enabled;
    if changed && state.db.set_admin_enabled(admin.id, enabled).await.is_err() {
        return server_error();
    }
    let mut revoked = 0;
    if !enabled {
        revoked = match revoke_admin(state, admin.id).await {
            Ok(revoked) => revoked,
            Err(res) => return res,
        };
    }
    ok(json!({
        "username": admin.username,
        "status": if enabled { "active" } else { "disabled" },
        "changed": changed,
        "active_sessions_revoked": revoked,
    }))
}

// POST .../admins/{username}/disable
pub async fn admin_disable(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(caller)): Extension<AdminId>,
    Path(username): Path<String>,
    Input(body): Input<ReasonRequest>,
) -> Response {
    set_admin_enabled(&state, caller, &username, &body.reason, false).await
}

// POST .../admins/{username}/enable
pub async fn admin_enable(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(caller)): Extension<AdminId>,
    Path(username): Path<String>,
    Input(body): Input<ReasonRequest>,
) -> Response {
    set_admin_enabled(&state, caller, &username, &body.reason, true).await
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct AdminInviteRequest {
    pub expires_at: Option<String>,
    pub max_uses: Option<i64>,
}

// POST .../admins/invite — an anonymous link, shown once.
pub async fn admin_invite_create(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(caller)): Extension<AdminId>,
    Input(body): Input<AdminInviteRequest>,
) -> Response {
    let now = now();
    let expires_at = match &body.expires_at {
        None => now + DEFAULT_ADMIN_INVITE_TTL,
        Some(raw) => match chrono::DateTime::parse_from_rfc3339(raw) {
            Ok(at) if at.timestamp() > now => at.timestamp(),
            _ => return invalid("expires_at must be a future RFC 3339 time"),
        },
    };
    let max_uses = body.max_uses.unwrap_or(1);
    if !(0..=100).contains(&max_uses) {
        return invalid("max_uses must be 1 to 100, or 0 for unlimited");
    }
    let (Ok(raw), Ok(id)) = (new_session_id(), new_session_id()) else {
        return server_error();
    };
    let invite = AdminInvite {
        // assigned by the store
        id: 0,
        role: "admin".into(),
        status: "active".into(),
        token_hash: hash_token(&raw),
        created_by: caller,
        created_at: now,
        expires_at,
        max_uses,
        used_count: 0,
    };
    let Ok(id) = state.db.create_admin_invite(&invite).await else {
        return server_error();
    };
    let base = state.cfg.server.base_url.trim_end_matches('/');
    let mut res = ok(json!({
        "id": id,
        "url": format!("{base}/server/auth/invite/server/{raw}"),
        "expires_at": rfc3339(expires_at),
        "max_uses": max_uses,
    }));
    *res.status_mut() = StatusCode::CREATED;
    res
}

// GET .../admins/invites — the caller's own, without URL or hash.
pub async fn admin_invite_list(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(caller)): Extension<AdminId>,
    page: Page,
) -> Response {
    match state.db.list_admin_invites(caller).await {
        Ok(invites) => {
            let out: Vec<Value> = invites
                .iter()
                .map(|i| json!({ "id": i.id, "expires_at": rfc3339(i.expires_at), "max_uses": i.max_uses, "used_count": i.used_count }))
                .collect();
            page.respond(&out)
        }
        Err(_) => server_error(),
    }
}

// DELETE .../admins/invites/{id}
pub async fn admin_invite_revoke(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(caller)): Extension<AdminId>,
    Path(id): Path<i64>,
) -> Response {
    match state.db.revoke_admin_invite(id, caller).await {
        Ok(true) => ok_empty(),
        Ok(false) => not_found(),
        Err(_) => server_error(),
    }
}

async fn usable_admin_invite(state: &AppState, token: &str) -> Result<AdminInvite, Response> {
    let found = state.db.get_admin_invite(&hash_token(token)).await.map_err(|_| server_error())?;
    found.filter(|i| i.usable(now())).ok_or_else(not_found)
}

// GET .../server/auth/invite/server/{token} — validates without consuming.
pub async fn admin_invite_info(State(state): State<Arc<AppState>>, Path(token): Path<String>) -> Response {
    match usable_admin_invite(&state, &token).await {
        Ok(invite) => ok(json!({ "valid": true, "expires_at": rfc3339(invite.expires_at) })),
        Err(res) => res,
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct AdminAcceptRequest {
    pub username: String,
    pub email: String,
    pub password: String,
    pub confirm_password: String,
}

// POST .../server/auth/invite/server/{token} — returns no token: the new admin signs in and
// issues one from the profile page.
pub async fn admin_invite_accept(
    State(state): State<Arc<AppState>>,
    Path(token): Path<String>,
    Input(body): Input<AdminAcceptRequest>,
) -> Response {
    let invite = match usable_admin_invite(&state, &token).await {
        Ok(invite) => invite,
        Err(res) => return res,
    };
    let username = normalize_name(&body.username);
    let email = normalize_email(&body.email);
    if let Err(e) = validate_admin_username(&username, &[]) {
        return bad(&e.to_string());
    }
    if let Err(e) = validate_email(&email) {
        return bad(&e.to_string());
    }
    if !body.confirm_password.is_empty() && body.confirm_password != body.password {
        return bad("The passwords do not match");
    }
    if let Err(e) = validate_password(&body.password) {
        return bad(&e.to_string());
    }
    match state.db.get_admin_by_username(&username).await {
        Ok(None) => {}
        Ok(Some(_)) => return err(StatusCode::CONFLICT, "CONFLICT", "That username is already taken"),
        Err(_) => return server_error(),
    }
    let Ok(hash) = hash_password(&body.password) else {
        return server_error();
    };
    let now = now();
    match state.db.use_admin_invite(invite.id, now).await {
        Ok(true) => {}
        Ok(false) => return not_found(),
        Err(_) => return server_error(),
    }
    if state.db.create_admin(&username, &email, &hash, now).await.is_err() {
        return server_error();
    }
    let mut res = ok(json!({ "username": username, "redirect": "/server/auth/login" }));
    *res.status_mut() = StatusCode::CREATED;
    res
}

// Keeps the first character and the domain.
fn mask(email: &str) -> String {
    match email.split_once('@') {
        Some((local, domain)) if !local.is_empty() => {
            format!("{}***@{domain}", local.chars().next().unwrap_or('*'))
        }
        _ => String::new(),
    }
}

// What an admin sees of an account: no address, session or bio.
fn moderated(user: &User) -> Value {
    let status = if user.account_status == "deleted" || user.purge_after.is_some() {
        "deleted"
    } else if !user.enabled {
        "disabled"
    } else if user.account_status == "pending_activation" || !user.email_verified {
        "pending_verification"
    } else {
        "active"
    };
    json!({
        "id": user.id,
        "username": user.username,
        "email": mask(&user.email),
        "status": status,
        "role": user.role,
        "two_factor_enabled": user.two_factor_enabled,
        "created_at": rfc3339(user.created_at),
        "last_login_at": user.last_login.map(rfc3339),
    })
}

// Answers 422 for a name server_roles does not hold.
pub(crate) async fn known_role(state: &AppState, name: &str) -> Result<(), Response> {
    match state.db.role_exists(name).await {
        Ok(true) => Ok(()),
        Ok(false) => Err(err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Unknown role")),
        Err(_) => Err(server_error()),
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct UserRoleRequest {
    pub role: String,
}

// PUT .../moderation/users/{id}/role
pub async fn user_role(
    State(state): State<Arc<AppState>>,
    Path(id): Path<i64>,
    Input(body): Input<UserRoleRequest>,
) -> Response {
    let mut user = match target_user(&state, id).await {
        Ok(user) => user,
        Err(res) => return res,
    };
    if let Err(res) = known_role(&state, &body.role).await {
        return res;
    }
    if state.db.set_user_role(user.id, &body.role).await.is_err() {
        return server_error();
    }
    user.role = body.role;
    ok(moderated(&user))
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct UserFilter {
    pub status: String,
    pub role: String,
}

async fn target_user(state: &AppState, id: i64) -> Result<User, Response> {
    state.db.get_user(id).await.map_err(|_| server_error())?.ok_or_else(not_found)
}

// GET .../moderation/users
pub async fn user_list(State(state): State<Arc<AppState>>, Query(filter): Query<UserFilter>, page: Page) -> Response {
    let users = match state.db.list_users().await {
        Ok(users) => users,
        Err(_) => return server_error(),
    };
    let items: Vec<Value> = users
        .iter()
        .map(moderated)
        .filter(|item| filter.status.is_empty() || item["status"] == filter.status.as_str())
        .filter(|item| filter.role.is_empty() || item["role"] == filter.role.as_str())
        .collect();
    page.respond(&items)
}

// GET .../moderation/users/{id}
pub async fn user_detail(State(state): State<Arc<AppState>>, Path(id): Path<i64>) -> Response {
    match target_user(&state, id).await {
        Ok(user) => {
            let mut detail = moderated(&user);
            detail["display_name"] = json!(user.display_name);
            detail["avatar_url"] = json!(user.avatar_url);
            detail["bio"] = json!(user.bio);
            match add_activity(&state, user.id, &mut detail).await {
                Ok(()) => ok(detail),
                Err(_) => server_error(),
            }
        }
        Err(res) => res,
    }
}

// How many login events and usage days an admin sees.
const ACTIVITY_LIMIT: i64 = 50;

// Sessions, login history and API usage: times, outcomes and counts, never an address or a user agent.
async fn add_activity(state: &AppState, user_id: i64, detail: &mut Value) -> sqlx::Result<()> {
    let sessions = state.db.list_user_sessions(user_id).await?;
    let events = state.db.list_login_events(user_id, ACTIVITY_LIMIT).await?;
    let usage = state.db.list_api_usage(user_id, ACTIVITY_LIMIT).await?;
    detail["sessions"] = sessions
        .iter()
        .map(|s| json!({ "created_at": rfc3339(s.created_at), "last_seen_at": rfc3339(s.last_seen) }))
        .collect();
    detail["login_history"] = events.iter().map(|e| json!({ "at": rfc3339(e.at), "success": e.success })).collect();
    detail["api_usage"] = json!(usage);
    Ok(())
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct UserDeleteRequest {
    pub confirm: bool,
    pub username: String,
    pub reason: String,
}

// Ends every session and token of the account.
async fn revoke_user(state: &AppState, id: i64) -> Result<i64, Response> {
    let revoked = state.db.revoke_user_sessions(id).await.map_err(|_| server_error())?;
    state.db.delete_tokens_by_owner("user", id).await.map_err(|_| server_error())?;
    Ok(revoked)
}

// DELETE .../moderation/users/{id} — a soft delete with a purge date.
pub async fn user_delete(
    State(state): State<Arc<AppState>>,
    Path(id): Path<i64>,
    Input(body): Input<UserDeleteRequest>,
) -> Response {
    if let Err(res) = check_reason(&body.reason) {
        return res;
    }
    let user = match target_user(&state, id).await {
        Ok(user) => user,
        Err(res) => return res,
    };
    if !body.confirm || body.username != user.username {
        return invalid("confirm and the exact username are required");
    }
    let purge_after = now() + USER_PURGE_DELAY;
    if state.db.soft_delete_user(user.id, purge_after).await.is_err() {
        return server_error();
    }
    if let Err(res) = revoke_user(&state, user.id).await {
        return res;
    }
    let mut res = ok(json!({ "purge_after": rfc3339(purge_after) }));
    *res.status_mut() = StatusCode::ACCEPTED;
    res
}

async fn set_enabled(state: &AppState, id: i64, enabled: bool) -> Response {
    let mut user = match target_user(state, id).await {
        Ok(user) => user,
        Err(res) => return res,
    };
    if state.db.set_user_enabled(user.id, enabled).await.is_err() {
        return server_error();
    }
    if !enabled {
        if let Err(res) = revoke_user(state, user.id).await {
            return res;
        }
    }
    user.enabled = enabled;
    ok(moderated(&user))
}

// POST .../moderation/users/{id}/disable
pub async fn user_disable(State(state): State<Arc<AppState>>, Path(id): Path<i64>) -> Response {
    set_enabled(&state, id, false).await
}

// POST .../moderation/users/{id}/enable
pub async fn user_enable(State(state): State<Arc<AppState>>, Path(id): Path<i64>) -> Response {
    set_enabled(&state, id, true).await
}

// POST .../moderation/users/{id}/sessions/revoke
pub async fn user_sessions_revoke(State(state): State<Arc<AppState>>, Path(id): Path<i64>) -> Response {
    let user = match target_user(&state, id).await {
        Ok(user) => user,
        Err(res) => return res,
    };
    match state.db.revoke_user_sessions(user.id).await {
        Ok(revoked) => ok(json!({ "revoked": revoked })),
        Err(_) => server_error(),
    }
}

// POST .../moderation/users/{id}/password-reset — the admin never sees the link.
pub async fn user_send_reset(
    State(state): State<Arc<AppState>>,
    Path(id): Path<i64>,
    Input(body): Input<ReasonRequest>,
) -> Response {
    if let Err(res) = check_reason(&body.reason) {
        return res;
    }
    let user = match target_user(&state, id).await {
        Ok(user) => user,
        Err(res) => return res,
    };
    if !send_password_reset(&state, &user).await {
        return server_error();
    }
    let mut res = ok(json!({ "sent": true }));
    *res.status_mut() = StatusCode::ACCEPTED;
    res
}

fn invite_view(i: &UserInvite) -> Value {
    json!({
        "id": i.id,
        "username": i.username,
        "expires_at": rfc3339(i.expires_at),
        "max_uses": i.max_uses,
        "used_count": i.used_count,
    })
}

// GET .../users/invites
pub async fn user_invite_list(State(state): State<Arc<AppState>>, page: Page) -> Response {
    match state.db.list_user_invites().await {
        Ok(invites) => page.respond(&invites.iter().map(invite_view).collect::<Vec<_>>()),
        Err(_) => server_error(),
    }
}

// GET .../users/invites/{id}
pub async fn user_invite_get(State(state): State<Arc<AppState>>, Path(id): Path<i64>) -> Response {
    match state.db.get_user_invite_by_id(id).await {
        Ok(Some(invite)) => ok(invite_view(&invite)),
        Ok(None) => not_found(),
        Err(_) => server_error(),
    }
}

// DELETE .../users/invites/{id}
pub async fn user_invite_revoke(State(state): State<Arc<AppState>>, Path(id): Path<i64>) -> Response {
    match state.db.get_user_invite_by_id(id).await {
        Ok(Some(invite)) => match state.db.revoke_user_invite(invite.id).await {
            Ok(()) => ok_empty(),
            Err(_) => server_error(),
        },
        Ok(None) => not_found(),
        Err(_) => server_error(),
    }
}
```

### Roles (`src/handlers/roles.rs`)

| Route (`/api/{api_version}/server/{admin_path}/roles`; web `/server/{admin_path}/users/roles`) | Handler |
|---|---|
| `GET` · `POST` | `role_list` · `role_create` |
| `GET` · `PATCH` · `DELETE .../{id}` (web: `GET` · `POST` · `POST .../{id}/delete`) | `role_get` · `role_update` · `role_delete` |

All require an admin. Built-in roles are immutable (`403`). A web delete also sends `confirm`,
the role name typed. Layer project resource routes that regular users reach with
`require_permission` (inside `require_user` or `require_token`):
`.route_layer(middleware::from_fn_with_state((state.clone(), ""), require_permission))`. The
account's own `/users/*` and the `/orgs/{slug}/*` routes are not layered.

```rust
use axum::{
    extract::{OriginalUri, Path, Request, State},
    http::{Method, StatusCode},
    middleware::Next,
    response::Response,
};
use serde::Deserialize;
use serde_json::json;
use std::sync::Arc;

use crate::handlers::admin_auth::is_api_request;
use crate::handlers::response::{created, err, ok, ok_empty, server_error, Input, Page};
use crate::middlewares::auth::UserId;
use crate::models::user::{Role, PERMISSIONS};
use crate::state::AppState;

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct RoleRequest {
    pub name: Option<String>,
    pub permissions: Option<Vec<String>>,
}

fn not_found() -> Response {
    err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found")
}

fn invalid(message: &str) -> Response {
    err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", message)
}

fn taken() -> Response {
    err(StatusCode::CONFLICT, "CONFLICT", "That role name already exists")
}

fn valid_name(name: &str) -> bool {
    let first = name.chars().next().is_some_and(|c| c.is_ascii_lowercase() || c.is_ascii_digit());
    first
        && (2..=32).contains(&name.len())
        && name.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_' || c == '-')
}

// Validates the request and copies it onto the role; the message of the first problem.
fn apply(body: RoleRequest, role: &mut Role) -> Result<(), &'static str> {
    if let Some(name) = body.name {
        role.name = name.trim().to_lowercase();
    }
    if !valid_name(&role.name) {
        return Err("A role name is 2 to 32 of a-z, 0-9, _ and -");
    }
    if let Some(permissions) = body.permissions {
        if !permissions.iter().all(|p| PERMISSIONS.contains(&p.as_str())) {
            return Err("Unknown permission");
        }
        role.permissions = permissions;
    }
    Ok(())
}

async fn target_role(state: &AppState, id: i64) -> Result<Role, Response> {
    state.db.get_role(id).await.map_err(|_| server_error())?.ok_or_else(not_found)
}

// target_role for a change: a built-in role answers 403.
async fn custom_role(state: &AppState, id: i64) -> Result<Role, Response> {
    let role = target_role(state, id).await?;
    if role.builtin {
        return Err(err(StatusCode::FORBIDDEN, "FORBIDDEN", "Built-in roles cannot be changed"));
    }
    Ok(role)
}

// GET .../roles
pub async fn role_list(State(state): State<Arc<AppState>>, page: Page) -> Response {
    match state.db.list_roles().await {
        Ok(roles) => page.respond(&roles),
        Err(_) => server_error(),
    }
}

// GET .../roles/{id}
pub async fn role_get(State(state): State<Arc<AppState>>, Path(id): Path<i64>) -> Response {
    match target_role(&state, id).await {
        Ok(role) => ok(json!(role)),
        Err(res) => res,
    }
}

// POST .../roles
pub async fn role_create(State(state): State<Arc<AppState>>, Input(body): Input<RoleRequest>) -> Response {
    let now = chrono::Utc::now().timestamp();
    let mut role = Role { id: 0, name: String::new(), permissions: Vec::new(), builtin: false, created_at: now, updated_at: now };
    if let Err(message) = apply(body, &mut role) {
        return invalid(message);
    }
    match state.db.create_role(&role).await {
        Ok(Some(id)) => {
            role.id = id;
            created(json!(role))
        }
        Ok(None) => taken(),
        Err(_) => server_error(),
    }
}

// PATCH .../roles/{id}
pub async fn role_update(
    State(state): State<Arc<AppState>>,
    Path(id): Path<i64>,
    Input(body): Input<RoleRequest>,
) -> Response {
    let mut role = match custom_role(&state, id).await {
        Ok(role) => role,
        Err(res) => return res,
    };
    if let Err(message) = apply(body, &mut role) {
        return invalid(message);
    }
    role.updated_at = chrono::Utc::now().timestamp();
    match state.db.update_role(&role).await {
        Ok(true) => ok(json!(role)),
        Ok(false) => taken(),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct RoleDeleteRequest {
    pub replacement_role_id: i64,
    pub confirm: String,
}

// DELETE .../roles/{id}
pub async fn role_delete(
    State(state): State<Arc<AppState>>,
    Path(id): Path<i64>,
    OriginalUri(uri): OriginalUri,
    Input(body): Input<RoleDeleteRequest>,
) -> Response {
    let role = match custom_role(&state, id).await {
        Ok(role) => role,
        Err(res) => return res,
    };
    if !is_api_request(uri.path()) && body.confirm != role.name {
        return invalid("Type the role name to confirm");
    }
    match state.db.get_role(body.replacement_role_id).await {
        Ok(Some(replacement)) if replacement.id != role.id => {}
        Ok(_) => return invalid("Choose another existing role"),
        Err(_) => return server_error(),
    }
    match state.db.delete_role(role.id, body.replacement_role_id).await {
        Ok(()) => ok_empty(),
        Err(_) => server_error(),
    }
}

// The default mapping of a protected resource route.
fn method_permission(method: &Method) -> &'static str {
    match *method {
        Method::GET | Method::HEAD => "read",
        Method::DELETE => "delete",
        _ => "write",
    }
}

// 403 when the signed-in user's role lacks the permission; "" takes it from the method.
// Cross-account moderation also layers the route with "moderate".
pub async fn require_permission(
    State((state, permission)): State<(Arc<AppState>, &'static str)>,
    request: Request,
    next: Next,
) -> Response {
    let Some(user_id) = request.extensions().get::<UserId>().map(|u| u.0) else {
        return err(StatusCode::UNAUTHORIZED, "UNAUTHORIZED", "Authentication required");
    };
    let Ok(granted) = state.db.user_permissions(user_id).await else {
        return server_error();
    };
    let needed = if permission.is_empty() { method_permission(request.method()) } else { permission };
    if !granted.iter().any(|p| p == needed) {
        return err(StatusCode::FORBIDDEN, "FORBIDDEN", "Your role does not allow that");
    }
    next.run(request).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn role_input_is_checked_and_methods_map_to_permissions() {
        let mut role = Role { id: 4, name: "editor".into(), permissions: vec![], builtin: false, created_at: 0, updated_at: 0 };
        let bad = RoleRequest { permissions: Some(vec!["root".into()]), ..Default::default() };
        assert_eq!(apply(bad, &mut role), Err("Unknown permission"));
        let ok = RoleRequest { name: Some(" Writer ".into()), permissions: Some(vec!["write".into()]) };
        assert!(apply(ok, &mut role).is_ok());
        assert_eq!(role.name, "writer");
        assert_eq!((method_permission(&Method::HEAD), method_permission(&Method::PATCH)), ("read", "write"));
    }
}
```

### Settings and profile handler (`src/handlers/settings.rs`)

| Route (`/api/{api_version}`) | Handler | Guard |
|---|---|---|
| `GET\|PATCH /users/settings` | `user_settings` · `update_user_settings` (web page `/users/settings`) | require_user |
| `GET\|PATCH /users/settings/appearance` (web form: `POST` to the same path) | `user_appearance` · `update_user_appearance` | require_user |
| `GET\|PATCH /users/settings/privacy` | `user_privacy` · `update_user_privacy` | require_user |
| `GET /users/{username}` | `public_profile` (the fixed `/users/*` routes take precedence) | none |
| `PATCH /server/{admin_path}/{admin_username}/profile` | `update_admin_profile` (notification email; current password) | require_admin |
| `GET\|PATCH /orgs/{slug}/settings` | `org_settings` · `update_org_settings` (change: owner only) | require_user |

A new admin address waits for its verification link while verification is in effect (`GET|POST /server/auth/verify/{token}`).

```rust
use axum::{
    extract::{Path, State},
    http::{HeaderMap, StatusCode},
    response::Response,
    Extension,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;

use crate::handlers::admin_auth::{reauth_admin, ProfileTokenRequest};
use crate::handlers::org::load_org;
use crate::handlers::response::{err, ok, server_error, Input};
use crate::middlewares::auth::{AdminId, UserId};
use crate::models::auth::{check_password, hash_token, new_session_id};
use crate::models::org::Org;
use crate::models::admin::validate_admin_username;
use crate::models::user::{normalize_email, normalize_name, validate_email, Appearance, User};
use crate::state::AppState;

const ADMIN_VERIFICATION_TTL: i64 = 48 * 60 * 60;

fn invalid(message: &str) -> Response {
    err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", message)
}

fn not_found() -> Response {
    err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found")
}

async fn current_user(state: &AppState, id: i64) -> Result<User, Response> {
    state.db.get_user(id).await.map_err(|_| server_error())?.ok_or_else(not_found)
}

fn settings_view(u: &User) -> Value {
    json!({
        "display_name": u.display_name,
        "bio": u.bio,
        "location": u.location,
        "website": u.website,
        "timezone": u.timezone,
    })
}

// GET .../users/settings
pub async fn user_settings(State(state): State<Arc<AppState>>, Extension(UserId(id)): Extension<UserId>) -> Response {
    match current_user(&state, id).await {
        Ok(user) => ok(settings_view(&user)),
        Err(res) => res,
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct SettingsRequest {
    pub display_name: Option<String>,
    pub bio: Option<String>,
    pub location: Option<String>,
    pub website: Option<String>,
    pub timezone: Option<String>,
}

pub(crate) fn valid_website(value: &str) -> bool {
    value.is_empty() || url::Url::parse(value).is_ok_and(|u| u.scheme() == "https" && u.host_str().is_some())
}

// An IANA zone name: area/location segments of ASCII letters, digits, `_`, `+` and `-`.
fn valid_timezone(zone: &str) -> bool {
    zone == "UTC"
        || (zone.contains('/')
            && zone.split('/').all(|part| {
                !part.is_empty() && part.chars().all(|c| c.is_ascii_alphanumeric() || "_+-".contains(c))
            }))
}

// PATCH .../users/settings — a partial object; an omitted key is kept.
pub async fn update_user_settings(
    State(state): State<Arc<AppState>>,
    Extension(UserId(id)): Extension<UserId>,
    Input(body): Input<SettingsRequest>,
) -> Response {
    let mut user = match current_user(&state, id).await {
        Ok(user) => user,
        Err(res) => return res,
    };
    for (target, value) in [
        (&mut user.display_name, body.display_name),
        (&mut user.bio, body.bio),
        (&mut user.location, body.location),
        (&mut user.website, body.website),
    ] {
        if let Some(value) = value {
            *target = value.trim().to_string();
        }
    }
    if user.bio.chars().count() > 500 || !valid_website(&user.website) {
        return invalid("bio is limited to 500 characters; website must be https");
    }
    if let Some(zone) = body.timezone {
        let zone = zone.trim().to_string();
        if !zone.is_empty() && !valid_timezone(&zone) {
            return invalid("Unknown timezone");
        }
        user.timezone = Some(zone).filter(|z| !z.is_empty());
    }
    match state.db.update_user_settings(&user).await {
        Ok(()) => ok(settings_view(&user)),
        Err(_) => server_error(),
    }
}

fn privacy_view(u: &User) -> Value {
    json!({
        "visibility": u.visibility,
        "show_email": u.show_email,
        "show_orgs": u.show_orgs,
        "org_visibility": u.org_visibility,
    })
}

// GET .../users/settings/privacy
pub async fn user_privacy(State(state): State<Arc<AppState>>, Extension(UserId(id)): Extension<UserId>) -> Response {
    match current_user(&state, id).await {
        Ok(user) => ok(privacy_view(&user)),
        Err(res) => res,
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct PrivacyRequest {
    pub visibility: Option<String>,
    pub show_email: Option<bool>,
    pub show_orgs: Option<bool>,
    pub org_visibility: Option<bool>,
}

// PATCH .../users/settings/privacy
pub async fn update_user_privacy(
    State(state): State<Arc<AppState>>,
    Extension(UserId(id)): Extension<UserId>,
    Input(body): Input<PrivacyRequest>,
) -> Response {
    let mut user = match current_user(&state, id).await {
        Ok(user) => user,
        Err(res) => return res,
    };
    if let Some(visibility) = body.visibility {
        if visibility != "public" && visibility != "private" {
            return invalid("visibility must be public or private");
        }
        user.visibility = visibility;
    }
    user.show_email = body.show_email.unwrap_or(user.show_email);
    user.show_orgs = body.show_orgs.unwrap_or(user.show_orgs);
    user.org_visibility = body.org_visibility.unwrap_or(user.org_visibility);
    match state.db.update_user_settings(&user).await {
        Ok(()) => ok(privacy_view(&user)),
        Err(_) => server_error(),
    }
}

// GET .../users/{username} — a private, suspended or deleted account answers 404 like an unknown one.
pub async fn public_profile(State(state): State<Arc<AppState>>, Path(username): Path<String>) -> Response {
    let user = match state.db.get_user_by_username(&normalize_name(&username)).await {
        Ok(Some(u)) if u.visibility != "private" && u.enabled && u.purge_after.is_none() => u,
        Ok(_) => return not_found(),
        Err(_) => return server_error(),
    };
    let mut out = json!({
        "username": user.username,
        "display_name": user.display_name,
        "bio": user.bio,
        "avatar_url": user.avatar_url,
        "location": user.location,
        "website": user.website,
    });
    if user.show_email {
        out["email"] = json!(user.email);
    }
    ok(out)
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct AdminProfileRequest {
    // an omitted key is kept; an empty notification_email clears it
    pub username: Option<String>,
    pub email: Option<String>,
    pub notification_email: Option<String>,
    // required when an address changes; a new account email also needs the second factor
    pub current_password: String,
    pub totp_code: String,
    pub challenge_id: String,
    pub credential: Value,
}

// Whether a new address waits for its verification link.
fn email_proof_required(state: &AppState) -> bool {
    state.cfg.server.auth.users.require_email_verification && state.mailer.is_configured()
}

async fn send_admin_verification(state: &AppState, admin_id: i64, purpose: &str, email: &str) -> Option<()> {
    let raw = new_session_id().ok()?;
    let id = new_session_id().ok()?;
    let now = chrono::Utc::now().timestamp();
    state
        .db
        .create_admin_email_verification(admin_id, purpose, email, &hash_token(&raw), now, now + ADMIN_VERIFICATION_TTL)
        .await
        .ok()?;
    let link = format!("{}/server/auth/verify/{raw}", state.cfg.server.base_url.trim_end_matches('/'));
    state.mailer.send(email, "Verify your email address", &format!("Confirm the change: {link}")).await.ok()
}

fn taken() -> Response {
    err(StatusCode::CONFLICT, "CONFLICT", "That value is already in use")
}

// PATCH .../{admin_username}/profile
pub async fn update_admin_profile(
    State(state): State<Arc<AppState>>,
    Extension(AdminId(admin_id)): Extension<AdminId>,
    Path(admin_username): Path<String>,
    headers: HeaderMap,
    Input(body): Input<AdminProfileRequest>,
) -> Response {
    let admin = match state.db.get_admin(admin_id).await {
        Ok(Some(a)) if a.username.eq_ignore_ascii_case(&admin_username) => a,
        Ok(_) => return not_found(),
        Err(_) => return server_error(),
    };
    let current_notification = admin.notification_email.clone().unwrap_or_default();
    let username = body.username.as_deref().map_or_else(|| admin.username.clone(), normalize_name);
    let mut email = body.email.as_deref().map_or_else(|| admin.email.clone(), normalize_email);
    let mut notification = body.notification_email.as_deref().map_or_else(|| current_notification.clone(), normalize_email);
    let renamed = username != admin.username;
    let new_email = email != admin.email;
    let new_notification = notification != current_notification;

    // Everything is checked before anything is written.
    if renamed {
        if let Err(e) = validate_admin_username(&username, &[]) {
            return invalid(&e.to_string());
        }
        match state.db.get_admin_by_username(&username).await {
            Ok(None) => {}
            Ok(Some(_)) => return taken(),
            Err(_) => return server_error(),
        }
    }
    for address in [new_email.then_some(&email), (new_notification && !notification.is_empty()).then_some(&notification)]
        .into_iter()
        .flatten()
    {
        if let Err(e) = validate_email(address) {
            return invalid(&e.to_string());
        }
    }
    if new_email {
        let proof = ProfileTokenRequest {
            current_password: body.current_password.clone(),
            totp_code: body.totp_code.clone(),
            challenge_id: body.challenge_id.clone(),
            credential: body.credential.clone(),
            existing_token: String::new(),
        };
        if let Err(res) = reauth_admin(&state, &headers, &admin, &proof).await {
            return res;
        }
    } else if new_notification && !check_password(&admin.password_hash, &body.current_password) {
        return err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", "Invalid credentials");
    }

    let mut pending = Vec::new();
    if renamed {
        match state.db.set_admin_username(admin.id, &username).await {
            Ok(true) => {}
            Ok(false) => return taken(),
            Err(_) => return server_error(),
        }
    }
    if new_email {
        if email_proof_required(&state) {
            if send_admin_verification(&state, admin.id, "account", &email).await.is_none() {
                return server_error();
            }
            pending.push("email");
            email = admin.email.clone();
        } else {
            match state.db.set_admin_email(admin.id, &email).await {
                Ok(true) => {}
                Ok(false) => return taken(),
                Err(_) => return server_error(),
            }
        }
    }
    if new_notification {
        // Clearing the address needs no link.
        if !notification.is_empty() && email_proof_required(&state) {
            if send_admin_verification(&state, admin.id, "notification", &notification).await.is_none() {
                return server_error();
            }
            pending.push("notification_email");
            notification = current_notification;
        } else {
            let stored = Some(notification.as_str()).filter(|v| !v.is_empty());
            if state.db.set_admin_notification_email(admin.id, stored).await.is_err() {
                return server_error();
            }
        }
    }
    ok(json!({
        "username": username,
        "email": email,
        "notification_email": notification,
        "pending_verification": pending,
    }))
}

// The saved appearance, or the defaults.
async fn appearance(state: &AppState, user_id: i64) -> Result<Appearance, Response> {
    let found = state.db.get_appearance(user_id).await.map_err(|_| server_error())?;
    Ok(found.unwrap_or_default())
}

// GET .../users/settings/appearance
pub async fn user_appearance(State(state): State<Arc<AppState>>, Extension(UserId(id)): Extension<UserId>) -> Response {
    match appearance(&state, id).await {
        Ok(current) => ok(json!(current)),
        Err(res) => res,
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct AppearanceRequest {
    pub theme: Option<String>,
    pub font_size: Option<String>,
    pub date_format: Option<String>,
    pub time_format: Option<String>,
    pub reduce_motion: Option<bool>,
}

// Applies a partial change; false when a value is not one of the allowed ones.
fn apply_appearance(current: &mut Appearance, body: AppearanceRequest) -> bool {
    let fields: [(&mut String, Option<String>, &[&str]); 4] = [
        (&mut current.theme, body.theme, &["dark", "light", "auto"]),
        (&mut current.font_size, body.font_size, &["small", "medium", "large"]),
        (&mut current.date_format, body.date_format, &["auto", "YYYY-MM-DD", "MM/DD/YYYY", "DD/MM/YYYY"]),
        (&mut current.time_format, body.time_format, &["auto", "12h", "24h"]),
    ];
    for (target, value, allowed) in fields {
        let Some(value) = value else { continue };
        if !allowed.contains(&value.as_str()) {
            return false;
        }
        *target = value;
    }
    current.reduce_motion = body.reduce_motion.unwrap_or(current.reduce_motion);
    true
}

// PATCH .../users/settings/appearance
pub async fn update_user_appearance(
    State(state): State<Arc<AppState>>,
    Extension(UserId(id)): Extension<UserId>,
    Input(body): Input<AppearanceRequest>,
) -> Response {
    let mut current = match appearance(&state, id).await {
        Ok(current) => current,
        Err(res) => return res,
    };
    if !apply_appearance(&mut current, body) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Unknown appearance value");
    }
    match state.db.save_appearance(id, &current).await {
        Ok(()) => ok(json!(current)),
        Err(_) => server_error(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn appearance_change_is_partial_and_checked() {
        let mut current = Appearance::default();
        let light = AppearanceRequest { theme: Some("light".into()), ..Default::default() };
        assert!(apply_appearance(&mut current, light));
        assert_eq!((current.theme.as_str(), current.font_size.as_str()), ("light", "medium"));
        let bad = AppearanceRequest { font_size: Some("huge".into()), ..Default::default() };
        assert!(!apply_appearance(&mut current, bad));
    }
}

fn org_preferences(org: &Org) -> Value {
    json!({ "default_member_role": org.default_member_role, "allow_invites": org.allow_invites })
}

// GET .../orgs/{slug}/settings — any member.
pub async fn org_settings(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
) -> Response {
    match load_org(&state, &slug, user_id).await {
        Ok(Some((org, _))) => ok(org_preferences(&org)),
        Ok(None) => not_found(),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct OrgSettingsRequest {
    pub default_member_role: Option<String>,
    pub allow_invites: Option<bool>,
}

// PATCH .../orgs/{slug}/settings — owner only.
pub async fn update_org_settings(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    Input(body): Input<OrgSettingsRequest>,
) -> Response {
    let (mut org, role) = match load_org(&state, &slug, user_id).await {
        Ok(Some(pair)) => pair,
        Ok(None) => return not_found(),
        Err(_) => return server_error(),
    };
    if role != "owner" {
        return err(StatusCode::FORBIDDEN, "FORBIDDEN", "You do not have permission to do that");
    }
    if let Some(member_role) = body.default_member_role {
        if member_role != "member" && member_role != "admin" {
            return invalid("default_member_role must be member or admin");
        }
        org.default_member_role = member_role;
    }
    org.allow_invites = body.allow_invites.unwrap_or(org.allow_invites);
    match state.db.update_org_preferences(org.id, &org.default_member_role, org.allow_invites).await {
        Ok(()) => ok(org_preferences(&org)),
        Err(_) => server_error(),
    }
}
```

### Feature 2 — API token handler (`src/handlers/token.rs`)

Routes (same logic, three route groups, SERVER.md "Users" and "Orgs" API tables): users — `GET|POST /api/{api_version}/users/tokens` and `GET|DELETE /api/{api_version}/users/tokens/{token_id}` behind `require_user` (browser: `/users/tokens`); admins — `GET|POST /api/{api_version}/server/{admin_path}/security/tokens` and `GET|DELETE /api/{api_version}/server/{admin_path}/security/tokens/{token_id}` behind `require_admin`; orgs (built only with Feature 4) — `GET|POST /api/{api_version}/orgs/{slug}/tokens` and `GET|DELETE /api/{api_version}/orgs/{slug}/tokens/{token_id}` behind `require_user`, org owner or org admin only (browser: `/orgs/{slug}/tokens`). Org tokens use the `org_` prefix, are shown once at creation and reach that org only. For the user and admin routes, whichever extension the middleware set decides the owner. All rows live in the unified `tokens` table; revoking deletes the row.

```rust
use crate::handlers::response::Page;
use crate::handlers::response::Input;
use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::Response,
    Extension,
};
use serde::Deserialize;
use serde_json::json;
use std::sync::Arc;

use crate::handlers::org::{can_manage, load_org};
use crate::handlers::response::{created, err, ok, ok_empty, server_error};
use crate::middlewares::auth::{AdminId, UserId};
use crate::models::auth::new_token_raw;
use crate::models::token::{
    valid_token_scope, Token, TOKEN_PREFIX_ADMIN, TOKEN_PREFIX_ORG, TOKEN_PREFIX_USER,
    TOKEN_SCOPE_GLOBAL,
};
use crate::state::AppState;

// owner resolves whichever identity middleware put in the request extensions.
// Admin context wins when both are present (token auth sets only one).
fn owner(admin: Option<Extension<AdminId>>, user: Option<Extension<UserId>>) -> Option<(String, i64)> {
    if let Some(Extension(AdminId(id))) = admin {
        return Some(("admin".to_string(), id));
    }
    if let Some(Extension(UserId(id))) = user {
        return Some(("user".to_string(), id));
    }
    None
}

fn unauthenticated() -> Response {
    err(StatusCode::UNAUTHORIZED, "UNAUTHORIZED", "Authentication required")
}

// org_owner resolves an org token route's owner: the caller must be that org's owner or admin.
// A non-member gets the same 404 as a nonexistent org (drop these wrappers without Feature 4).
async fn org_owner(state: &AppState, slug: &str, user_id: i64) -> Result<(String, i64), Response> {
    match load_org(state, &slug.to_lowercase(), user_id).await {
        Ok(Some((org, role))) if can_manage(&role) => Ok(("org".to_string(), org.id)),
        Ok(Some(_)) => Err(err(StatusCode::FORBIDDEN, "FORBIDDEN", "Insufficient permissions")),
        Ok(None) => Err(err(StatusCode::NOT_FOUND, "NOT_FOUND", "Organization not found")),
        Err(_) => Err(server_error()),
    }
}

async fn list_for(state: &AppState, owner_type: &str, owner_id: i64, page: &Page) -> Response {
    match state.db.list_tokens(owner_type, owner_id).await {
        // Token serializes with token_hash skipped.
        Ok(tokens) => page.respond(&tokens),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Deserialize)]
pub struct CreateTokenRequest {
    pub name: String,
    // "global" (default), "read-write" or "read"
    #[serde(default)]
    pub scope: Option<String>,
    #[serde(default)]
    pub expires_at: Option<i64>,
}

// create_for returns the raw token `{prefix}{32 alphanumeric}` exactly once; only its SHA-256
// hash and the 8-character display prefix are stored.
async fn create_for(
    state: &AppState,
    owner_type: &str,
    owner_id: i64,
    body: CreateTokenRequest,
) -> Response {
    let name = body.name.trim().to_string();
    if name.is_empty() {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Token name is required");
    }
    // Names starting with "login-" belong to the tokens a successful API login issues.
    if name.to_lowercase().starts_with("login-") {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "That token name is reserved");
    }
    let scope = body.scope.clone().unwrap_or_else(|| TOKEN_SCOPE_GLOBAL.to_string());
    if !valid_token_scope(&scope) {
        return err(
            StatusCode::BAD_REQUEST,
            "INVALID_SCOPE",
            "Scope must be global, read-write or read",
        );
    }
    let prefix = match owner_type {
        "admin" => TOKEN_PREFIX_ADMIN,
        "org" => TOKEN_PREFIX_ORG,
        _ => TOKEN_PREFIX_USER,
    };
    let Ok((raw, token_hash)) = new_token_raw(prefix) else {
        return server_error();
    };
    let now = chrono::Utc::now().timestamp();
    let default_expiry = state.cfg.server.auth.tokens.default_expiry;
    // 0 means "never" — an explicit body value always wins.
    let expires_at = body
        .expires_at
        .or(if default_expiry > 0 { Some(now + default_expiry) } else { None });

    let token_prefix: String = raw.chars().take(8).collect();
    let token_last4: String = raw[raw.len() - 4..].to_string();
    let token = Token {
        id: 0,
        owner_type: owner_type.to_string(),
        owner_id,
        name: name.clone(),
        token_hash,
        token_prefix: token_prefix.clone(),
        token_last4: token_last4.clone(),
        scope: scope.clone(),
        expires_at,
        last_used_at: None,
        created_at: now,
    };
    let id = match state.db.create_token(&token).await {
        Ok(id) => id,
        // UNIQUE(owner_type, owner_id, name)
        Err(sqlx::Error::Database(e)) if e.is_unique_violation() => {
            return err(
                StatusCode::CONFLICT,
                "CONFLICT",
                "You already have a token with that name",
            )
        }
        Err(_) => return server_error(),
    };
    created(json!({
        "id": id,
        "name": name,
        "token": raw,
        "token_prefix": token_prefix,
        "token_last4": token_last4,
        "scope": scope,
        "expires_at": expires_at,
    }))
}

// owned_token loads a token and checks it belongs to the owner pair; any miss is the same 404
// so token ids cannot be probed across owners.
async fn owned_token(
    state: &AppState,
    owner_type: &str,
    owner_id: i64,
    token_id: i64,
) -> Result<Token, Response> {
    match state.db.get_token_by_id(token_id).await {
        Ok(Some(token)) if token.owner_type == owner_type && token.owner_id == owner_id => Ok(token),
        Ok(_) => Err(err(StatusCode::NOT_FOUND, "NOT_FOUND", "Token not found")),
        Err(_) => Err(server_error()),
    }
}

async fn get_for(state: &AppState, owner_type: &str, owner_id: i64, token_id: i64) -> Response {
    match owned_token(state, owner_type, owner_id, token_id).await {
        // Token serializes with token_hash skipped.
        Ok(token) => match serde_json::to_value(&token) {
            Ok(value) => ok(value),
            Err(_) => server_error(),
        },
        Err(res) => res,
    }
}

async fn revoke_for(state: &AppState, owner_type: &str, owner_id: i64, token_id: i64) -> Response {
    let token = match owned_token(state, owner_type, owner_id, token_id).await {
        Ok(token) => token,
        Err(res) => return res,
    };
    if state.db.delete_token(token.id).await.is_err() {
        return server_error();
    }
    ok_empty()
}

// GET /api/{api_version}/users/tokens (and the admin twin)
pub async fn list_tokens(
    State(state): State<Arc<AppState>>,
    admin: Option<Extension<AdminId>>,
    user: Option<Extension<UserId>>,
    page: Page,
) -> Response {
    let Some((owner_type, owner_id)) = owner(admin, user) else {
        return unauthenticated();
    };
    list_for(&state, &owner_type, owner_id, &page).await
}

// POST /api/{api_version}/users/tokens (and the admin twin)
pub async fn create_token(
    State(state): State<Arc<AppState>>,
    admin: Option<Extension<AdminId>>,
    user: Option<Extension<UserId>>,
    Input(body): Input<CreateTokenRequest>,
) -> Response {
    let Some((owner_type, owner_id)) = owner(admin, user) else {
        return unauthenticated();
    };
    create_for(&state, &owner_type, owner_id, body).await
}

// GET /api/{api_version}/users/tokens/{token_id} (and the admin twin)
pub async fn get_token(
    State(state): State<Arc<AppState>>,
    admin: Option<Extension<AdminId>>,
    user: Option<Extension<UserId>>,
    Path(token_id): Path<i64>,
) -> Response {
    let Some((owner_type, owner_id)) = owner(admin, user) else {
        return unauthenticated();
    };
    get_for(&state, &owner_type, owner_id, token_id).await
}

// DELETE /api/{api_version}/users/tokens/{token_id} (and the admin twin)
pub async fn revoke_token(
    State(state): State<Arc<AppState>>,
    admin: Option<Extension<AdminId>>,
    user: Option<Extension<UserId>>,
    Path(token_id): Path<i64>,
) -> Response {
    let Some((owner_type, owner_id)) = owner(admin, user) else {
        return unauthenticated();
    };
    revoke_for(&state, &owner_type, owner_id, token_id).await
}

// GET /api/{api_version}/orgs/{slug}/tokens — org owner or org admin only.
pub async fn list_org_tokens(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    page: Page,
) -> Response {
    match org_owner(&state, &slug, user_id).await {
        Ok((owner_type, owner_id)) => list_for(&state, &owner_type, owner_id, &page).await,
        Err(res) => res,
    }
}

// POST /api/{api_version}/orgs/{slug}/tokens — org owner or org admin only; `org_` prefix.
pub async fn create_org_token(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    Input(body): Input<CreateTokenRequest>,
) -> Response {
    match org_owner(&state, &slug, user_id).await {
        Ok((owner_type, owner_id)) => create_for(&state, &owner_type, owner_id, body).await,
        Err(res) => res,
    }
}

// GET /api/{api_version}/orgs/{slug}/tokens/{token_id}
pub async fn get_org_token(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path((slug, token_id)): Path<(String, i64)>,
) -> Response {
    match org_owner(&state, &slug, user_id).await {
        Ok((owner_type, owner_id)) => get_for(&state, &owner_type, owner_id, token_id).await,
        Err(res) => res,
    }
}

// DELETE /api/{api_version}/orgs/{slug}/tokens/{token_id}
pub async fn revoke_org_token(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path((slug, token_id)): Path<(String, i64)>,
) -> Response {
    match org_owner(&state, &slug, user_id).await {
        Ok((owner_type, owner_id)) => revoke_for(&state, &owner_type, owner_id, token_id).await,
        Err(res) => res,
    }
}

async fn rotate_for(state: &AppState, owner_type: &str, owner_id: i64, token_id: i64) -> Response {
    let token = match owned_token(state, owner_type, owner_id, token_id).await {
        Ok(token) => token,
        Err(res) => return res,
    };
    let prefix = match token.owner_type.as_str() {
        "admin" => TOKEN_PREFIX_ADMIN,
        "org" => TOKEN_PREFIX_ORG,
        _ => TOKEN_PREFIX_USER,
    };
    let Ok((raw, hash)) = new_token_raw(prefix) else {
        return server_error();
    };
    if state.db.replace_token_value(token.id, &hash, &raw[..8], &raw[raw.len() - 4..]).await.is_err() {
        return server_error();
    }
    ok(json!({"id": token.id, "name": token.name, "token": raw}))
}

// POST /api/{api_version}/users/tokens/{token_id}/rotate (and the admin twin) — a new value, shown
// once; name, scope and expiry stay.
pub async fn rotate_token(
    State(state): State<Arc<AppState>>,
    admin: Option<Extension<AdminId>>,
    user: Option<Extension<UserId>>,
    Path(token_id): Path<i64>,
) -> Response {
    let Some((owner_type, owner_id)) = owner(admin, user) else {
        return unauthenticated();
    };
    rotate_for(&state, &owner_type, owner_id, token_id).await
}

// POST /api/{api_version}/orgs/{slug}/tokens/{token_id}/rotate
pub async fn rotate_org_token(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path((slug, token_id)): Path<(String, i64)>,
) -> Response {
    match org_owner(&state, &slug, user_id).await {
        Ok((owner_type, owner_id)) => rotate_for(&state, &owner_type, owner_id, token_id).await,
        Err(res) => res,
    }
}
```

### Feature 4 — Org handler (`src/handlers/org.rs`)

Routes: `GET|POST /api/{api_version}/orgs` · `GET|PATCH|DELETE /api/{api_version}/orgs/{slug}` · `GET|PATCH /api/{api_version}/orgs/{slug}/settings` (`org_preferences_get`, `org_preferences_save`; web form `POST /orgs/{slug}/settings`) · `POST /api/{api_version}/orgs/{slug}/transfer` (`transfer_org`; web `POST /orgs/{slug}/transfer`) · `GET|POST /api/{api_version}/orgs/{slug}/members` · `PATCH|DELETE /api/{api_version}/orgs/{slug}/members/{member_id}` (`member_id` is the member's user id) · `DELETE /api/{api_version}/orgs/{slug}/members/me` (`leave_org`; web `POST /orgs/{slug}/members/leave`) · `POST /api/{api_version}/orgs/{slug}/invites` · `POST /api/{api_version}/orgs/invite/accept/{token}` (web `GET|POST /orgs/invite/accept/{token}`; the GET needs no session and only renders the confirmation). All other routes are behind `require_user`. Token rotation: `POST .../tokens/{token_id}/rotate` beside each token route group (`rotate_token`, `rotate_org_token`).

```rust
use crate::handlers::response::Page;
use crate::handlers::response::Input;
use axum::{
    extract::{Path, State},
    http::{header, HeaderMap, StatusCode},
    response::Response,
    Extension, Json,
};
use serde::Deserialize;
use serde_json::json;
use std::sync::Arc;

use crate::handlers::response::{created, err, ok, ok_empty, server_error};
use crate::handlers::settings::valid_website;
use crate::middlewares::auth::UserId;
use crate::models::auth::{hash_token, new_session_id, new_token_raw};
use crate::models::org::{validate_org_slug, Org, OrgInvite, ValidationError};
use crate::state::AppState;

const ORG_NOT_FOUND: &str = "Organization not found";
const ORG_INVITE_PREFIX: &str = "oiv_";
// Org invites live for 7 days unless the inviter chooses otherwise, at most 30.
const ORG_INVITE_TTL: i64 = 7 * 24 * 3600;
const MAX_ORG_INVITE_TTL: i64 = 30 * 24 * 3600;

fn not_found() -> Response {
    err(StatusCode::NOT_FOUND, "NOT_FOUND", ORG_NOT_FOUND)
}

fn forbidden() -> Response {
    err(StatusCode::FORBIDDEN, "FORBIDDEN", "You do not have permission to do that")
}

pub(crate) fn can_manage(role: &str) -> bool {
    role == "owner" || role == "admin"
}

// load_org fetches the org plus the caller's role in it. A non-member is
// treated exactly like a nonexistent org so membership is not enumerable.
pub(crate) async fn load_org(state: &AppState, slug: &str, user_id: i64) -> Result<Option<(Org, String)>, ()> {
    let Some(org) = state.db.get_org_by_slug(slug).await.map_err(|_| ())? else {
        return Ok(None);
    };
    let Some(member) = state.db.get_org_member(org.id, user_id).await.map_err(|_| ())? else {
        return Ok(None);
    };
    let role = member.role.clone();
    Ok(Some((org, role)))
}

// require_org_2fa refuses a member without a second factor where the organization demands one.
async fn require_org_2fa(state: &AppState, org: &Org, user_id: i64) -> Result<(), Response> {
    if !org.require_2fa {
        return Ok(());
    }
    match state.db.get_user(user_id).await {
        Ok(Some(user)) if user.two_factor_enabled => Ok(()),
        Ok(Some(_)) => Err(err(
            StatusCode::FORBIDDEN,
            "ORG_2FA_REQUIRED",
            "This organization requires two-factor authentication: enable it on your security page",
        )),
        _ => Err(server_error()),
    }
}

// member_org is load_org for a member route: the two-factor requirement applies.
async fn member_org(state: &AppState, slug: &str, user_id: i64) -> Result<(Org, String), Response> {
    let (org, role) = match load_org(state, slug, user_id).await {
        Ok(Some(pair)) => pair,
        Ok(None) => return Err(not_found()),
        Err(_) => return Err(server_error()),
    };
    require_org_2fa(state, &org, user_id).await?;
    Ok((org, role))
}

// What a signed-in non-member sees of a public organization: no numeric ids.
async fn public_org(state: &AppState, slug: &str) -> Response {
    let org = match state.db.get_org_by_slug(slug).await {
        Ok(Some(org)) if org.visibility != "private" => org,
        Ok(_) => return not_found(),
        Err(_) => return server_error(),
    };
    let mut view = json!({
        "slug": org.slug, "name": org.name, "description": org.description,
        "website": org.website, "location": org.location, "avatar_url": org.avatar_url,
    });
    if org.show_members {
        let Ok(members) = state.db.list_org_members(org.id).await else {
            return server_error();
        };
        let mut names = Vec::new();
        for member in members {
            if let Ok(Some(user)) = state.db.get_user(member.user_id).await {
                if user.visibility != "private" && user.enabled && user.purge_after.is_none() {
                    names.push(user.username);
                }
            }
        }
        view["members"] = json!(names);
    }
    ok(view)
}

// GET /api/{api_version}/orgs
pub async fn list_orgs(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    page: Page,
) -> Response {
    match state.db.list_orgs_for_user(user_id).await {
        Ok(orgs) => page.respond(&orgs),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Deserialize)]
pub struct CreateOrgRequest {
    pub slug: String,
    pub name: String,
}

// POST /api/{api_version}/orgs
pub async fn create_org(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Input(body): Input<CreateOrgRequest>,
) -> Response {
    let slug = body.slug.trim().to_lowercase();
    if let Err(e) = validate_org_slug(&slug) {
        // A reserved slug gets the exact response a taken slug gets.
        if matches!(e, ValidationError::Reserved) {
            return err(
                StatusCode::CONFLICT,
                "CONFLICT",
                "That organization name is already taken",
            );
        }
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
    }
    let name = body.name.trim();
    if name.is_empty() {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Name is required");
    }
    match state.db.get_org_by_slug(&slug).await {
        Ok(None) => {}
        Ok(Some(_)) => {
            return err(
                StatusCode::CONFLICT,
                "CONFLICT",
                "That organization name is already taken",
            )
        }
        Err(_) => return server_error(),
    }
    let now = chrono::Utc::now().timestamp();
    let org_id = match state.db.create_org(&slug, name, user_id, now).await {
        Ok(id) => id,
        Err(_) => return server_error(),
    };
    if state.db.add_org_member(org_id, user_id, "owner", now).await.is_err() {
        return server_error();
    }
    created(json!({"id": org_id, "slug": slug, "name": name}))
}

// GET /api/{api_version}/orgs/{slug} — members see the organization, anyone else only a public one.
pub async fn get_org(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
) -> Response {
    match load_org(&state, &slug, user_id).await {
        Ok(Some((org, role))) => {
            if let Err(res) = require_org_2fa(&state, &org, user_id).await {
                return res;
            }
            match serde_json::to_value(&org) {
                Ok(value) => ok(json!({"org": value, "role": role})),
                Err(_) => server_error(),
            }
        }
        Ok(None) => public_org(&state, &slug).await,
        Err(_) => server_error(),
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct UpdateOrgRequest {
    pub name: Option<String>,
    pub description: Option<String>,
    pub website: Option<String>,
    pub location: Option<String>,
    pub visibility: Option<String>,
    pub avatar_url: Option<String>,
}

// Copies the sent general settings onto org.
fn apply_general(org: &mut Org, body: UpdateOrgRequest) -> Result<(), Response> {
    let invalid = |m: &str| Err(err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", m));
    if body.visibility.as_deref().is_some_and(|v| v != "public" && v != "private") {
        return invalid("visibility must be public or private");
    }
    for (target, value) in [
        (&mut org.name, body.name),
        (&mut org.description, body.description),
        (&mut org.website, body.website),
        (&mut org.location, body.location),
        (&mut org.visibility, body.visibility),
        (&mut org.avatar_url, body.avatar_url),
    ] {
        if let Some(value) = value {
            *target = value.trim().to_string();
        }
    }
    if org.name.is_empty() || !valid_website(&org.website) {
        return invalid("name is required; website must be https");
    }
    org.updated_at = chrono::Utc::now().timestamp();
    Ok(())
}

// PATCH /api/{api_version}/orgs/{slug} — owner or org-admin only.
pub async fn update_org(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    Input(body): Input<UpdateOrgRequest>,
) -> Response {
    let (mut org, role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    if !can_manage(&role) {
        return forbidden();
    }
    if let Err(res) = apply_general(&mut org, body) {
        return res;
    }
    if state.db.update_org(&org).await.is_err() {
        return server_error();
    }
    ok_empty()
}

fn preferences_view(org: &Org) -> serde_json::Value {
    json!({
        "name": org.name, "description": org.description, "website": org.website,
        "location": org.location, "visibility": org.visibility,
        "default_member_role": org.default_member_role, "require_2fa": org.require_2fa,
        "allow_invites": org.allow_invites, "show_members": org.show_members,
    })
}

// GET /api/{api_version}/orgs/{slug}/settings
pub async fn org_preferences_get(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
) -> Response {
    let (org, role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    if !can_manage(&role) {
        return forbidden();
    }
    ok(preferences_view(&org))
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct OrgPreferencesRequest {
    #[serde(flatten)]
    pub general: UpdateOrgRequest,
    pub default_member_role: Option<String>,
    pub require_2fa: Option<bool>,
    pub allow_invites: Option<bool>,
    pub show_members: Option<bool>,
}

// PATCH /api/{api_version}/orgs/{slug}/settings and the web form POST /orgs/{slug}/settings.
pub async fn org_preferences_save(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    headers: HeaderMap,
    Input(mut body): Input<OrgPreferencesRequest>,
) -> Response {
    let (mut org, role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    if !can_manage(&role) {
        return forbidden();
    }
    // A form omits an unchecked box, which means off.
    let form = headers
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| v.starts_with("application/x-www-form-urlencoded"));
    if form {
        body.require_2fa.get_or_insert(false);
        body.allow_invites.get_or_insert(false);
        body.show_members.get_or_insert(false);
    }
    if let Err(res) = apply_general(&mut org, body.general) {
        return res;
    }
    if let Some(value) = body.default_member_role {
        if value != "member" && value != "admin" {
            return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "default_member_role must be member or admin");
        }
        org.default_member_role = value;
    }
    if body.require_2fa == Some(true) && !org.require_2fa {
        match state.db.get_user(org.owner_id).await {
            Ok(Some(owner)) if owner.two_factor_enabled => {}
            Ok(Some(_)) => {
                return err(StatusCode::CONFLICT, "OWNER_2FA_REQUIRED", "The owner must enable two-factor authentication first")
            }
            _ => return server_error(),
        }
    }
    org.require_2fa = body.require_2fa.unwrap_or(org.require_2fa);
    org.allow_invites = body.allow_invites.unwrap_or(org.allow_invites);
    org.show_members = body.show_members.unwrap_or(org.show_members);
    if state.db.update_org(&org).await.is_err() || state.db.save_org_preferences(&org).await.is_err() {
        return server_error();
    }
    ok(preferences_view(&org))
}

#[derive(Debug, Deserialize)]
pub struct TransferOrgRequest {
    pub member_id: i64,
    #[serde(default)]
    pub password: String,
    #[serde(default)]
    pub confirm: String,
}

// POST .../orgs/{slug}/transfer — owner only, with the password and the typed slug.
pub async fn transfer_org(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    Input(body): Input<TransferOrgRequest>,
) -> Response {
    let (org, role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    if role != "owner" {
        return forbidden();
    }
    if body.confirm != org.slug {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "confirm must be the organization slug");
    }
    let owner = match state.db.get_user(user_id).await {
        Ok(Some(owner)) => owner,
        _ => return server_error(),
    };
    if !crate::models::auth::check_password(&owner.password_hash, &body.password) {
        return err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", "Invalid credentials");
    }
    let target = match state.db.get_user(body.member_id).await {
        Ok(Some(user)) if user.id != owner.id => user,
        Ok(_) => return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Member not found"),
        Err(_) => return server_error(),
    };
    match state.db.get_org_member(org.id, target.id).await {
        Ok(Some(_)) => {}
        Ok(None) => return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Member not found"),
        Err(_) => return server_error(),
    }
    if state.db.transfer_org(org.id, owner.id, target.id).await.is_err() {
        return server_error();
    }
    ok(json!({"owner": {"member_id": target.id, "username": target.username}}))
}

#[derive(Debug, Deserialize)]
pub struct DeleteOrgRequest {
    #[serde(default)]
    pub password: String,
    #[serde(default)]
    pub confirm: String,
}

// DELETE /api/{api_version}/orgs/{slug} — owner only, with the password and the typed slug.
pub async fn delete_org(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    Input(body): Input<DeleteOrgRequest>,
) -> Response {
    let (org, role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    if role != "owner" {
        return forbidden();
    }
    if body.confirm != org.slug {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "confirm must be the organization slug");
    }
    let owner = match state.db.get_user(user_id).await {
        Ok(Some(owner)) => owner,
        _ => return server_error(),
    };
    if !crate::models::auth::check_password(&owner.password_hash, &body.password) {
        return err(StatusCode::UNAUTHORIZED, "INVALID_CREDENTIALS", "Invalid credentials");
    }
    if state.db.delete_org(org.id).await.is_err() {
        return server_error();
    }
    ok_empty()
}

// GET /api/{api_version}/orgs/{slug}/members
pub async fn list_members(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    page: Page,
) -> Response {
    let (org, _role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    let members = match state.db.list_org_members(org.id).await {
        Ok(members) => members,
        Err(_) => return server_error(),
    };
    let mut out = Vec::with_capacity(members.len());
    for member in members {
        let username = match state.db.get_user(member.user_id).await {
            Ok(Some(user)) => user.username,
            Ok(None) => continue,
            Err(_) => return server_error(),
        };
        out.push(json!({
            "user_id": member.user_id,
            "username": username,
            "role": member.role,
            "joined_at": member.joined_at,
        }));
    }
    page.respond(&out)
}

#[derive(Debug, Deserialize)]
pub struct AddMemberRequest {
    pub user_id: i64,
    #[serde(default)]
    pub role: String,
}

// The organization's default_member_role when the caller may grant it.
fn default_role(org: &Org, caller: &str) -> String {
    let admin = org.default_member_role == "admin" && caller == "owner";
    if admin { "admin" } else { "member" }.to_string()
}

// Defaults the role to `member` and checks the caller may grant it: admins only `member`.
fn grantable_role(caller: &str, role: &mut String) -> Result<(), Response> {
    if role.is_empty() {
        *role = "member".to_string();
    }
    if role != "admin" && role != "member" {
        return Err(err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Role must be admin or member"));
    }
    if role == "admin" && caller != "owner" {
        return Err(forbidden());
    }
    Ok(())
}

// POST /api/{api_version}/orgs/{slug}/members — an existing active user by id.
pub async fn add_member(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    Input(mut body): Input<AddMemberRequest>,
) -> Response {
    let (org, role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    if !can_manage(&role) {
        return forbidden();
    }
    if body.role.is_empty() {
        body.role = default_role(&org, &role);
    }
    if let Err(res) = grantable_role(&role, &mut body.role) {
        return res;
    }
    let target = match state.db.get_user(body.user_id).await {
        Ok(Some(user)) if user.enabled && user.account_status != "deleted" && user.purge_after.is_none() => user,
        Ok(_) => return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Member not found"),
        Err(_) => return server_error(),
    };
    match state.db.get_org_member(org.id, target.id).await {
        Ok(None) => {}
        Ok(Some(_)) => return err(StatusCode::CONFLICT, "CONFLICT", "Already a member"),
        Err(_) => return server_error(),
    }
    let now = chrono::Utc::now().timestamp();
    if state.db.add_org_member(org.id, target.id, &body.role, now).await.is_err() {
        return server_error();
    }
    created(json!({"org_id": org.id, "user_id": target.id, "role": body.role, "created_at": rfc3339(now)}))
}

fn rfc3339(unix: i64) -> String {
    chrono::DateTime::from_timestamp(unix, 0).map_or_else(String::new, |t| t.to_rfc3339())
}

// DELETE /api/{api_version}/orgs/{slug}/members/me and POST /orgs/{slug}/members/leave
pub async fn leave_org(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
) -> Response {
    let org = match load_org(&state, &slug, user_id).await {
        Ok(Some((org, _))) => org,
        Ok(None) => return not_found(),
        Err(_) => return server_error(),
    };
    if org.owner_id == user_id {
        return err(StatusCode::CONFLICT, "LAST_OWNER", "Transfer ownership before leaving");
    }
    match state.db.remove_org_member(org.id, user_id, "").await {
        Ok(()) => ok_empty(),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Deserialize)]
pub struct ChangeRoleRequest {
    pub role: String,
}

// PATCH /api/{api_version}/orgs/{slug}/members/{member_id} — owner/org-admin only.
pub async fn change_member_role(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path((slug, member_id)): Path<(String, i64)>,
    Input(body): Input<ChangeRoleRequest>,
) -> Response {
    let (org, role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    if !can_manage(&role) {
        return forbidden();
    }
    if body.role != "admin" && body.role != "member" {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Role must be admin or member");
    }
    let target = match state.db.get_user(member_id).await {
        Ok(Some(user)) => user,
        Ok(None) => return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Member not found"),
        Err(_) => return server_error(),
    };
    // The owner row is never demoted through this route.
    if target.id == org.owner_id {
        return forbidden();
    }
    match state.db.get_org_member(org.id, target.id).await {
        Ok(Some(_)) => {}
        Ok(None) => return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Member not found"),
        Err(_) => return server_error(),
    }
    if state.db.update_org_member_role(org.id, target.id, &body.role).await.is_err() {
        return server_error();
    }
    ok_empty()
}

#[derive(Debug, Default, Deserialize)]
pub struct RemoveMemberRequest {
    #[serde(default)]
    pub reason: String,
}

// DELETE /api/{api_version}/orgs/{slug}/members/{member_id} — managers, or the member themselves.
pub async fn remove_member(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path((slug, member_id)): Path<(String, i64)>,
    // the optional `{ "reason" }`; a bodiless DELETE sends none
    body: Option<Json<RemoveMemberRequest>>,
) -> Response {
    let reason = body.map(|Json(b)| b.reason.trim().to_string()).unwrap_or_default();
    if reason.chars().count() > 200 {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "reason is limited to 200 characters");
    }
    let (org, role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    let target = match state.db.get_user(member_id).await {
        Ok(Some(user)) => user,
        Ok(None) => return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Member not found"),
        Err(_) => return server_error(),
    };
    if target.id != user_id && !can_manage(&role) {
        return forbidden();
    }
    // Removing the owner would orphan the org.
    if target.id == org.owner_id {
        return forbidden();
    }
    if state.db.remove_org_member(org.id, target.id, &reason).await.is_err() {
        return server_error();
    }
    ok_empty()
}

#[derive(Debug, Deserialize)]
pub struct OrgInviteRequest {
    pub email: String,
    #[serde(default)]
    pub role: String,
    // RFC 3339, at most 30 days ahead; empty = 7 days
    #[serde(default)]
    pub expires_at: String,
}

// POST /api/{api_version}/orgs/{slug}/invites — the raw token exists only in the email: without
// working mail nothing is stored.
pub async fn create_invite(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(slug): Path<String>,
    Input(mut body): Input<OrgInviteRequest>,
) -> Response {
    let (org, role) = match member_org(&state, &slug, user_id).await {
        Ok(pair) => pair,
        Err(res) => return res,
    };
    if !can_manage(&role) {
        return forbidden();
    }
    if !org.allow_invites && role != "owner" {
        return err(StatusCode::FORBIDDEN, "INVITES_DISABLED", "Invitations are turned off");
    }
    if body.role.is_empty() {
        body.role = default_role(&org, &role);
    }
    if let Err(res) = grantable_role(&role, &mut body.role) {
        return res;
    }
    body.email = crate::models::user::normalize_email(&body.email);
    if let Err(e) = crate::models::user::validate_email(&body.email) {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", &e.to_string());
    }
    let now = chrono::Utc::now().timestamp();
    let mut expires_at = now + ORG_INVITE_TTL;
    if !body.expires_at.is_empty() {
        expires_at = match chrono::DateTime::parse_from_rfc3339(&body.expires_at) {
            Ok(at) if at.timestamp() > now && at.timestamp() <= now + MAX_ORG_INVITE_TTL => at.timestamp(),
            _ => return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "expires_at must be within 30 days"),
        };
    }
    match state.db.has_pending_org_invite(org.id, &body.email, now).await {
        Ok(false) => {}
        Ok(true) => return err(StatusCode::CONFLICT, "CONFLICT", "An invitation is already pending"),
        Err(_) => return server_error(),
    }
    let undeliverable =
        || err(StatusCode::SERVICE_UNAVAILABLE, "INVITE_DELIVERY_UNAVAILABLE", "Email is not available");
    if !state.mailer.is_configured() {
        return undeliverable();
    }
    let (Ok((raw, token_hash)), Ok(invite_id)) = (new_token_raw(ORG_INVITE_PREFIX), new_session_id())
    else {
        return server_error();
    };
    let link = format!("{}/orgs/invite/accept/{}", state.cfg.server.base_url.trim_end_matches('/'), raw);
    let sent = state
        .mailer
        .send(
            &body.email,
            &format!("You have been invited to {}", org.name),
            &format!("Accept the invite: {link}"),
        )
        .await;
    if sent.is_err() {
        return undeliverable();
    }
    let invite = OrgInvite {
        id: invite_id.clone(),
        org_id: org.id,
        email: body.email.clone(),
        role: body.role.clone(),
        invited_by: user_id,
        token_hash,
        created_at: now,
        expires_at,
        accepted: false,
    };
    if state.db.create_org_invite(&invite).await.is_err() {
        return server_error();
    }
    created(json!({
        "id": invite_id,
        "email": body.email,
        "role": body.role,
        "expires_at": rfc3339(expires_at),
        "status": "pending",
        "delivery": "sent",
    }))
}

// POST /orgs/invite/accept/{token} and POST /api/{api_version}/orgs/invite/accept/{token}. The web
// GET only renders the confirmation.
pub async fn accept_invite(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    Path(token): Path<String>,
) -> Response {
    let now = chrono::Utc::now().timestamp();
    let invite = match state.db.get_org_invite(&hash_token(&token)).await {
        Ok(Some(invite)) if !invite.accepted && now <= invite.expires_at => invite,
        Ok(_) => return err(StatusCode::NOT_FOUND, "NOT_FOUND", "Not found"),
        Err(_) => return server_error(),
    };
    let user = match state.db.get_user(user_id).await {
        Ok(Some(user)) => user,
        _ => return server_error(),
    };
    if !user.email_verified || !user.email.eq_ignore_ascii_case(&invite.email) {
        return err(StatusCode::FORBIDDEN, "INVITE_EMAIL_MISMATCH", "This invitation is for another account");
    }
    match state.db.get_org_member(invite.org_id, user_id).await {
        Ok(None) => {}
        Ok(Some(_)) => return err(StatusCode::CONFLICT, "CONFLICT", "Already a member"),
        Err(_) => return server_error(),
    }
    if state.db.add_org_member(invite.org_id, user_id, &invite.role, now).await.is_err() {
        return server_error();
    }
    if state.db.mark_org_invite_accepted(&invite.id).await.is_err() {
        return server_error();
    }
    ok(json!({"org_id": invite.org_id, "role": invite.role, "redirect": "/orgs"}))
}
```

### Feature 5 — Domain handler (`src/handlers/domain.rs`)

Routes, all behind `require_user`, once under `/api/{api_version}/users/domains` and once under `/api/{api_version}/orgs/{slug}/domains` (org owner or admin): `GET|POST {base}` · `GET|DELETE {base}/{domain}` · `POST {base}/{domain}/verify` · `GET {base}/{domain}/dns` · `POST {base}/{domain}/target` · `POST {base}/{domain}/subdomains` · `POST {base}/{domain}/web` · `GET|POST {base}/{domain}/ssl` · `POST {base}/{domain}/ssl/renew` (`domain_ssl.rs`, below).

A custom domain is a web domain (email or DNS hosting are separate features). Verifying it covers
every name under it: the owner adds such a name and it is created already verified, without its own
TXT record and outside the domain limit (`domains.max_per_user` 5,
`domains.max_per_org` 20, `0` unlimited), unless `cover_subdomains` is off. The most specific
verified domain wins. Each domain serves one target: the owner's main namespace, or a resource the
project declares domain-targetable. `AppState` carries `targets: Option<Arc<dyn DomainTargets>>`
(`None` when the project declares none). When such a resource is deleted or moved, the project calls
`set_domain_target(id, "", None)`. Routing by `Host` is the project's, reading
`target_type`/`target_id` from active, web-enabled rows.
With web use off the name answers `404` for web, gets no certificate renewal and is never a
canonical domain. A name with a row of its own is decided by that row alone (status and web use);
covering applies only where there is no row. Switching covering back on restores only the names
suspended for that reason, and such a name verified with its own TXT record stops being covered.

```rust
use crate::handlers::response::Page;
use crate::handlers::response::Input;
use axum::{
    extract::{RawPathParams, State},
    http::StatusCode,
    response::Response,
    Extension,
};
use async_trait::async_trait;
use hickory_resolver::{config::{ResolverConfig, ResolverOpts}, TokioAsyncResolver};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{sync::Arc, time::Duration};

use crate::handlers::response::{created, err, ok, ok_empty, server_error};
use crate::middlewares::auth::UserId;
use crate::models::auth::{constant_time_eq_str, new_session_id};
use crate::models::domain::{validate_domain, CustomDomain};
use crate::handlers::org::{can_manage, load_org};
use crate::state::AppState;

// DNS lookups are bounded so a slow resolver cannot pin a request open.
const DNS_TIMEOUT: Duration = Duration::from_secs(10);

fn not_found() -> Response {
    err(StatusCode::NOT_FOUND, "DOMAIN_NOT_FOUND", "Domain not found")
}

fn param(params: &RawPathParams, name: &str) -> Option<String> {
    params.iter().find(|(key, _)| *key == name).map(|(_, value)| value.to_string())
}

// Who the route acts for: the org of {slug} (owner or admin only; anyone else gets 404) or the
// signed-in user.
async fn domain_owner(state: &AppState, params: &RawPathParams, user_id: i64) -> Result<(&'static str, i64), Response> {
    let Some(slug) = param(params, "slug") else {
        return Ok(("user", user_id));
    };
    match load_org(state, &slug.to_lowercase(), user_id).await {
        Ok(Some((org, role))) if can_manage(&role) => Ok(("org", org.id)),
        Ok(_) => Err(err(StatusCode::NOT_FOUND, "NOT_FOUND", "Organization not found")),
        Err(_) => Err(server_error()),
    }
}

// The {domain} of the path; another owner's domain is 404.
pub(crate) async fn owned_domain(state: &AppState, params: &RawPathParams, user_id: i64) -> Result<CustomDomain, Response> {
    let (owner_type, owner_id) = domain_owner(state, params, user_id).await?;
    let name = param(params, "domain").unwrap_or_default().to_lowercase();
    let found = state.db.get_domain(&name).await.map_err(|_| server_error())?;
    found
        .filter(|d| d.owner_type == owner_type && d.owner_id == owner_id)
        .ok_or_else(not_found)
}

// The host name of the server's own base URL.
fn server_host(state: &AppState) -> String {
    url::Url::parse(&state.cfg.server.base_url)
        .ok()
        .and_then(|u| u.host_str().map(str::to_lowercase))
        .unwrap_or_default()
}

// The ownership record and where to route the domain.
fn dns_instructions(state: &AppState, d: &CustomDomain) -> Value {
    let target = server_host(state);
    let routing = if target.is_empty() {
        json!({"instructions": "Routing cannot be shown yet."})
    } else {
        json!({"target": target, "instructions": format!("Add a CNAME record pointing to {target}.")})
    };
    // A covered name needs no TXT record.
    if d.verify_token.is_empty() {
        return json!({ "routing": routing });
    }
    json!({
        "verification": {"type": "TXT", "name": format!("_verify.{}", d.domain), "value": d.verify_token},
        "routing": routing,
    })
}

#[derive(Debug, Clone, Deserialize, serde::Serialize)]
pub struct DomainTarget {
    #[serde(rename = "type")]
    pub kind: String,
    // the resource's own identifier; always a JSON string
    pub id: String,
}

#[async_trait]
pub trait DomainTargets: Send + Sync {
    // Whether the owner ("user" or "org") holds this domain-targetable resource.
    async fn owns_target(&self, owner_type: &str, owner_id: i64, target: &DomainTarget) -> anyhow::Result<bool>;
}

// The response shape of a domain.
fn domain_view(d: &CustomDomain) -> Value {
    let status = if !d.suspended_reason.is_empty() {
        "suspended"
    } else if d.verified {
        "active"
    } else {
        "pending"
    };
    let target = d.target_id.clone().filter(|_| !d.target_type.is_empty()).map(|id| DomainTarget { kind: d.target_type.clone(), id });
    json!({
        "id": d.id,
        "domain": d.domain,
        "target": target,
        "cover_subdomains": d.cover_subdomains,
        "web_enabled": d.web_enabled,
        "status": status,
        "verification_status": if d.verified { "verified" } else { "pending" },
        "verification_token": d.verify_token,
        "ssl_enabled": d.ssl_enabled,
        "suspended_reason": d.suspended_reason,
    })
}

// 404 unless the resource is domain-targetable and belongs to the owner.
async fn owns_target(state: &AppState, owner_type: &str, owner_id: i64, target: &DomainTarget) -> Result<(), Response> {
    let owned = match &state.targets {
        Some(targets) => targets.owns_target(owner_type, owner_id, target).await.map_err(|_| server_error())?,
        None => false,
    };
    owned.then_some(()).ok_or_else(|| err(StatusCode::NOT_FOUND, "NOT_FOUND", "Target not found"))
}

// The owner's verified domain that covers `name`. The most specific verified domain above decides.
async fn covering_parent(state: &AppState, name: &str, owner_type: &str, owner_id: i64) -> Result<Option<i64>, Response> {
    let mut rest = name;
    while let Some((_, parent)) = rest.split_once('.').filter(|(_, parent)| parent.contains('.')) {
        rest = parent;
        let found = state.db.get_domain(parent).await.map_err(|_| server_error())?;
        let Some(d) = found.filter(|d| d.verified && d.parent_id.is_none()) else {
            continue;
        };
        let usable = d.owner_type == owner_type
            && d.owner_id == owner_id
            && d.cover_subdomains
            && d.suspended_reason.is_empty();
        return Ok(usable.then_some(d.id));
    }
    Ok(None)
}

// DOMAIN_LIMIT when the owner holds the maximum of names it verified itself; 0 is unlimited.
async fn under_domain_limit(state: &AppState, owner_type: &str, owner_id: i64) -> Result<(), Response> {
    let domains = &state.cfg.server.auth.domains;
    let limit = if owner_type == "org" { domains.max_per_org } else { domains.max_per_user };
    if limit == 0 {
        return Ok(());
    }
    let owned = state.db.list_domains(owner_type, owner_id).await.map_err(|_| server_error())?;
    if owned.iter().filter(|d| d.parent_id.is_none()).count() >= limit {
        return Err(err(StatusCode::BAD_REQUEST, "DOMAIN_LIMIT", "Domain limit reached"));
    }
    Ok(())
}

fn rfc3339(unix: i64) -> String {
    chrono::DateTime::from_timestamp(unix, 0).map_or_else(String::new, |t| t.to_rfc3339())
}

// GET {base}
pub async fn list_domains(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
    page: Page,
) -> Response {
    let (owner_type, owner_id) = match domain_owner(&state, &params, user_id).await {
        Ok(owner) => owner,
        Err(res) => return res,
    };
    match state.db.list_domains(owner_type, owner_id).await {
        Ok(domains) => page.respond(&domains.iter().map(domain_view).collect::<Vec<_>>()),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Deserialize)]
pub struct AddDomainRequest {
    pub domain: String,
    #[serde(default)]
    pub target: Option<DomainTarget>,
    // default on
    #[serde(default)]
    pub web_enabled: Option<bool>,
}

// POST {base}
pub async fn add_domain(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
    Input(body): Input<AddDomainRequest>,
) -> Response {
    let (owner_type, owner_id) = match domain_owner(&state, &params, user_id).await {
        Ok(owner) => owner,
        Err(res) => return res,
    };
    let Ok(domain) = validate_domain(&body.domain) else {
        return err(StatusCode::BAD_REQUEST, "DOMAIN_INVALID", "Invalid domain format");
    };
    let host = server_host(&state);
    if !host.is_empty() && (domain == host || domain.ends_with(&format!(".{host}"))) {
        return err(StatusCode::BAD_REQUEST, "DOMAIN_RESERVED", "That domain is reserved");
    }
    match state.db.get_domain(&domain).await {
        Ok(None) => {}
        Ok(Some(_)) => return err(StatusCode::CONFLICT, "DOMAIN_EXISTS", "Domain already registered"),
        Err(_) => return server_error(),
    }
    if let Some(target) = &body.target {
        if let Err(res) = owns_target(&state, owner_type, owner_id, target).await {
            return res;
        }
    }
    let parent_id = match covering_parent(&state, &domain, owner_type, owner_id).await {
        Ok(parent_id) => parent_id,
        Err(res) => return res,
    };
    let verify_token = if parent_id.is_some() {
        String::new()
    } else {
        if let Err(res) = under_domain_limit(&state, owner_type, owner_id).await {
            return res;
        }
        let Ok(token) = new_session_id() else {
            return server_error();
        };
        token
    };
    let now = chrono::Utc::now().timestamp();
    let (target_type, target_id) = body.target.map_or_else(|| (String::new(), None), |t| (t.kind, Some(t.id)));
    let mut record = CustomDomain {
        id: 0,
        domain,
        owner_type: owner_type.to_string(),
        owner_id,
        verified: parent_id.is_some(),
        verify_token,
        target_type,
        target_id,
        web_enabled: body.web_enabled.unwrap_or(true),
        cover_subdomains: true,
        parent_id,
        suspended_reason: String::new(),
        ssl_enabled: false,
        ssl_status: "none".to_string(),
        ssl_challenge: None,
        ssl_provider: None,
        ssl_credentials: None,
        ssl_cert_pem: None,
        ssl_key_pem: None,
        ssl_issued_at: None,
        ssl_expires_at: None,
        ssl_last_error: None,
        created_at: now,
        updated_at: now,
    };
    let Ok(id) = state.db.create_domain(&record).await else {
        return server_error();
    };
    record.id = id;
    let mut view = domain_view(&record);
    view["dns_instructions"] = dns_instructions(&state, &record);
    created(view)
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct DomainTargetRequest {
    // the JSON form; a browser form sends target_type and target_id (both empty: main namespace)
    pub target: Option<DomainTarget>,
    pub target_type: String,
    pub target_id: String,
}

// POST {base}/{domain}/target
pub async fn set_domain_target(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
    Input(body): Input<DomainTargetRequest>,
) -> Response {
    let mut record = match owned_domain(&state, &params, user_id).await {
        Ok(record) => record,
        Err(res) => return res,
    };
    let form = (!body.target_type.is_empty()).then(|| DomainTarget { kind: body.target_type, id: body.target_id });
    let target = body.target.or(form);
    if let Some(target) = &target {
        if let Err(res) = owns_target(&state, &record.owner_type, record.owner_id, target).await {
            return res;
        }
    }
    (record.target_type, record.target_id) = target.map_or_else(|| (String::new(), None), |t| (t.kind, Some(t.id)));
    match state.db.set_domain_target(record.id, &record.target_type, record.target_id.as_deref()).await {
        Ok(()) => ok(domain_view(&record)),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct DomainWebRequest {
    pub web_enabled: Option<bool>,
}

// POST {base}/{domain}/web
pub async fn set_domain_web(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
    Input(body): Input<DomainWebRequest>,
) -> Response {
    let mut record = match owned_domain(&state, &params, user_id).await {
        Ok(record) => record,
        Err(res) => return res,
    };
    let Some(enabled) = body.web_enabled else {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "web_enabled is required");
    };
    record.web_enabled = enabled;
    match state.db.set_domain_web(record.id, enabled).await {
        Ok(()) => ok(domain_view(&record)),
        Err(_) => server_error(),
    }
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct DomainCoveringRequest {
    pub cover_subdomains: Option<bool>,
}

// POST {base}/{domain}/subdomains
pub async fn set_domain_subdomains(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
    Input(body): Input<DomainCoveringRequest>,
) -> Response {
    let mut record = match owned_domain(&state, &params, user_id).await {
        Ok(record) => record,
        Err(res) => return res,
    };
    let Some(cover) = body.cover_subdomains.filter(|_| record.parent_id.is_none()) else {
        return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "cover_subdomains belongs to a domain you verified");
    };
    if !record.verified {
        return err(StatusCode::BAD_REQUEST, "DOMAIN_NOT_VERIFIED", "Verify the domain first");
    }
    record.cover_subdomains = cover;
    match state.db.set_domain_covering(record.id, cover).await {
        Ok(()) => ok(domain_view(&record)),
        Err(_) => server_error(),
    }
}

// GET {base}/{domain}
pub async fn get_domain(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
) -> Response {
    let record = match owned_domain(&state, &params, user_id).await {
        Ok(record) => record,
        Err(res) => return res,
    };
    ok(domain_view(&record))
}

// Gives a covered name whose covering was switched off the token it now needs.
async fn own_token(state: &AppState, d: &mut CustomDomain) -> Result<(), Response> {
    if !d.verify_token.is_empty() || d.parent_id.is_none() || d.suspended_reason != "covering_off" {
        return Ok(());
    }
    let token = new_session_id().map_err(|_| server_error())?;
    state.db.set_domain_token(d.id, &token).await.map_err(|_| server_error())?;
    d.verify_token = token;
    Ok(())
}

// GET {base}/{domain}/dns
pub async fn domain_dns(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
) -> Response {
    let mut record = match owned_domain(&state, &params, user_id).await {
        Ok(record) => record,
        Err(res) => return res,
    };
    match own_token(&state, &mut record).await {
        Ok(()) => ok(dns_instructions(&state, &record)),
        Err(res) => res,
    }
}

// DELETE {base}/{domain}
pub async fn delete_domain(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
) -> Response {
    let record = match owned_domain(&state, &params, user_id).await {
        Ok(record) => record,
        Err(res) => return res,
    };
    if state.db.delete_domain(record.id).await.is_err() {
        return server_error();
    }
    ok_empty()
}

// POST {base}/{domain}/verify
pub async fn verify_domain(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
) -> Response {
    let mut record = match owned_domain(&state, &params, user_id).await {
        Ok(record) => record,
        Err(res) => return res,
    };
    if let Err(res) = own_token(&state, &mut record).await {
        return res;
    }
    // A covered name has no token: an empty TXT record must never verify anything.
    if record.verify_token.is_empty() {
        return ok(domain_view(&record));
    }
    let resolver = match TokioAsyncResolver::tokio_from_system_conf() {
        Ok(resolver) => resolver,
        Err(_) => TokioAsyncResolver::tokio(ResolverConfig::default(), ResolverOpts::default()),
    };
    let lookup = tokio::time::timeout(
        DNS_TIMEOUT,
        resolver.txt_lookup(format!("_verify.{}.", record.domain)),
    )
    .await;
    let matched = match lookup {
        Ok(Ok(records)) => records.iter().any(|txt| {
            txt.txt_data().iter().any(|chunk| {
                constant_time_eq_str(&String::from_utf8_lossy(chunk), &record.verify_token)
            })
        }),
        _ => false,
    };
    if !matched {
        return err(
            StatusCode::BAD_REQUEST,
            "TXT_RECORD_MISSING",
            &format!(
                "TXT record _verify.{} not found or does not match the verification token. DNS propagation can take up to 48 hours.",
                record.domain
            ),
        );
    }
    let now = chrono::Utc::now().timestamp();
    if state.db.set_domain_verified(record.id, true, now).await.is_err() {
        return server_error();
    }
    ok(json!({
        "domain": record.domain,
        "verification_status": "verified",
        "verified_at": rfc3339(now),
        "status": "active",
    }))
}
```

Verification only flips `verified`; certificates come from the SSL routes below.

#### Custom-domain SSL (`src/handlers/domain_ssl.rs`)

Certificates come from the project's ACME service behind `CertIssuer`; `AppState` carries it as
`certs: Option<Arc<dyn CertIssuer>>` and `None` answers `503 SSL_UNAVAILABLE`. Credentials,
certificate and key are stored encrypted. Run `renew_domain_certs` from the built-in daily
`ssl_renewal` task (no task key of its own).

```rust
use async_trait::async_trait;
use axum::{
    extract::{RawPathParams, State},
    http::StatusCode,
    response::Response,
    Extension,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{collections::HashMap, sync::Arc};

use crate::handlers::domain::owned_domain;
use crate::handlers::response::{err, ok, server_error, Input};
use crate::middlewares::auth::UserId;
use crate::models::domain::CustomDomain;
use crate::models::mfa::{decrypt_secret, encrypt_secret};
use crate::state::AppState;

// How long before expiry a certificate is renewed, in seconds.
const RENEW_BEFORE: i64 = 30 * 24 * 60 * 60;

pub struct IssuedCert {
    pub cert_pem: String,
    pub key_pem: String,
    // the challenge that was used
    pub challenge: String,
    pub expires_at: i64,
}

#[async_trait]
pub trait CertIssuer: Send + Sync {
    // Constructs the DNS provider without touching any record.
    fn validate_provider(&self, provider: &str, credentials: &HashMap<String, String>) -> anyhow::Result<()>;
    // `challenge` is "auto", "http-01", "tls-alpn-01" or "dns-01"; provider and credentials are for dns-01.
    async fn issue(
        &self,
        domain: &str,
        challenge: &str,
        provider: &str,
        credentials: &HashMap<String, String>,
    ) -> anyhow::Result<IssuedCert>;
}

#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct DomainSslRequest {
    // "auto" (or empty), "http-01", "tls-alpn-01" or "dns-01"
    pub challenge: String,
    pub provider: String,
    // the flat map of lego environment variables, as an object or a form string
    pub credentials: Value,
}

fn rfc3339(at: i64) -> Option<String> {
    chrono::DateTime::from_timestamp(at, 0).map(|t| t.to_rfc3339_opts(chrono::SecondsFormat::Secs, true))
}

fn ssl_view(d: &CustomDomain) -> Value {
    json!({
        "domain": d.domain,
        "ssl_status": d.ssl_status,
        "ssl_challenge": d.ssl_challenge,
        "ssl_issued_at": d.ssl_issued_at.and_then(rfc3339),
        "ssl_expires_at": d.ssl_expires_at.and_then(rfc3339),
    })
}

fn credential_map(raw: &Value) -> Option<HashMap<String, String>> {
    match raw {
        Value::String(text) => serde_json::from_str(text).ok(),
        other => serde_json::from_value(other.clone()).ok(),
    }
}

fn stored_credentials(state: &AppState, d: &CustomDomain) -> Option<HashMap<String, String>> {
    match &d.ssl_credentials {
        None => Some(HashMap::new()),
        Some(sealed) => {
            let plain = decrypt_secret(&state.cfg.server.auth.encryption_key, sealed)?;
            serde_json::from_str(&plain).ok()
        }
    }
}

// Obtains and stores a certificate; a failure is recorded on the domain.
async fn issue_certificate(state: &AppState, issuer: &dyn CertIssuer, d: &mut CustomDomain) -> Result<(), ()> {
    let credentials = stored_credentials(state, d).ok_or(())?;
    let provider = d.ssl_provider.clone().unwrap_or_default();
    let challenge = if provider.is_empty() {
        d.ssl_challenge.clone().unwrap_or_else(|| "auto".to_string())
    } else {
        "dns-01".to_string()
    };
    let issued = match issuer.issue(&d.domain, &challenge, &provider, &credentials).await {
        Ok(issued) => issued,
        Err(e) => {
            d.ssl_status = "error".to_string();
            d.ssl_last_error = Some(e.to_string());
            state.db.save_domain_ssl(d).await.map_err(|_| ())?;
            return Err(());
        }
    };
    let key = &state.cfg.server.auth.encryption_key;
    d.ssl_cert_pem = Some(encrypt_secret(key, &issued.cert_pem).map_err(|_| ())?);
    d.ssl_key_pem = Some(encrypt_secret(key, &issued.key_pem).map_err(|_| ())?);
    d.ssl_challenge = Some(issued.challenge);
    d.ssl_issued_at = Some(chrono::Utc::now().timestamp());
    d.ssl_expires_at = Some(issued.expires_at);
    d.ssl_status = "active".to_string();
    d.ssl_enabled = true;
    d.ssl_last_error = None;
    state.db.save_domain_ssl(d).await.map_err(|_| ())
}

// The issuer and the verified, owned domain of a route that changes its certificate.
async fn ssl_domain(
    state: &AppState,
    params: &RawPathParams,
    user_id: i64,
) -> Result<(Arc<dyn CertIssuer>, CustomDomain), Response> {
    let domain = owned_domain(state, params, user_id).await?;
    let Some(issuer) = state.certs.clone() else {
        return Err(err(StatusCode::SERVICE_UNAVAILABLE, "SSL_UNAVAILABLE", "Certificate issuance is not available"));
    };
    if !domain.verified {
        return Err(err(StatusCode::BAD_REQUEST, "DOMAIN_NOT_VERIFIED", "Verify the domain first"));
    }
    Ok((issuer, domain))
}

async fn answer_issue(state: &AppState, issuer: &dyn CertIssuer, mut domain: CustomDomain) -> Response {
    match issue_certificate(state, issuer, &mut domain).await {
        Ok(()) => ok(ssl_view(&domain)),
        Err(()) => err(StatusCode::INTERNAL_SERVER_ERROR, "SSL_ISSUANCE_FAILED", "Certificate issuance failed"),
    }
}

// GET {base}/{domain}/ssl
pub async fn domain_ssl(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
) -> Response {
    match owned_domain(&state, &params, user_id).await {
        Ok(domain) => ok(ssl_view(&domain)),
        Err(res) => res,
    }
}

// POST {base}/{domain}/ssl
pub async fn configure_domain_ssl(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
    Input(body): Input<DomainSslRequest>,
) -> Response {
    let (issuer, mut domain) = match ssl_domain(&state, &params, user_id).await {
        Ok(found) => found,
        Err(res) => return res,
    };
    domain.ssl_challenge = match body.challenge.as_str() {
        "" | "auto" => None,
        "http-01" | "tls-alpn-01" | "dns-01" => Some(body.challenge.clone()),
        _ => return err(StatusCode::UNPROCESSABLE_ENTITY, "VALIDATION_FAILED", "Unknown challenge"),
    };
    domain.ssl_provider = None;
    domain.ssl_credentials = None;
    if body.challenge == "dns-01" || !body.provider.is_empty() {
        let Some(credentials) = credential_map(&body.credentials) else {
            return err(StatusCode::BAD_REQUEST, "SSL_CREDENTIALS_INVALID", "DNS credentials are required");
        };
        if body.provider.is_empty() {
            return err(StatusCode::BAD_REQUEST, "SSL_PROVIDER_INVALID", "A DNS provider is required");
        }
        if issuer.validate_provider(&body.provider, &credentials).is_err() {
            return err(StatusCode::BAD_REQUEST, "SSL_CREDENTIALS_INVALID", "DNS credentials validation failed");
        }
        let Ok(plain) = serde_json::to_string(&credentials) else {
            return server_error();
        };
        let Ok(sealed) = encrypt_secret(&state.cfg.server.auth.encryption_key, &plain) else {
            return server_error();
        };
        domain.ssl_provider = Some(body.provider);
        domain.ssl_credentials = Some(sealed);
        domain.ssl_challenge = Some("dns-01".to_string());
    }
    answer_issue(&state, issuer.as_ref(), domain).await
}

// POST {base}/{domain}/ssl/renew
pub async fn renew_domain_ssl(
    State(state): State<Arc<AppState>>,
    Extension(UserId(user_id)): Extension<UserId>,
    params: RawPathParams,
) -> Response {
    match ssl_domain(&state, &params, user_id).await {
        Ok((issuer, domain)) => answer_issue(&state, issuer.as_ref(), domain).await,
        Err(res) => res,
    }
}

// Renews every certificate close to expiry and returns how many failed.
pub async fn renew_domain_certs(state: &AppState) -> sqlx::Result<usize> {
    let Some(issuer) = state.certs.clone() else {
        return Ok(0);
    };
    let before = chrono::Utc::now().timestamp() + RENEW_BEFORE;
    let mut failed = 0;
    for mut domain in state.db.list_domains_for_renewal(before).await? {
        if issue_certificate(state, issuer.as_ref(), &mut domain).await.is_err() {
            failed += 1;
        }
    }
    Ok(failed)
}
```

### DB and mail surface these handlers require

Beyond `AuthDb` (Step 6) and `RateLimitDb` (Step 7), the `db` module must expose:

```rust
use async_trait::async_trait;

#[async_trait]
pub trait HandlerDb: Send + Sync {
    // Feature 1 — admin auth
    async fn get_admin(&self, id: i64) -> sqlx::Result<Option<crate::models::admin::Admin>>;
    async fn get_admin_by_username(&self, username: &str) -> sqlx::Result<Option<crate::models::admin::Admin>>;
    // Session lookups and deletes take the token hash and match token_hash, never id.
    async fn create_admin_session(&self, session: &crate::models::admin::AdminSession) -> sqlx::Result<()>;
    async fn delete_admin_session(&self, id: &str) -> sqlx::Result<()>;
    async fn update_admin_last_login(&self, id: i64, at: i64, ip: &str) -> sqlx::Result<()>;
    async fn update_admin_password(&self, id: i64, hash: &str, updated_at: i64) -> sqlx::Result<()>;
    // Two-factor (totp_secrets, recovery_keys, recovery_acknowledgements, partial_sessions)
    async fn get_totp(&self, user_type: &str, user_id: i64) -> sqlx::Result<Option<crate::models::mfa::TotpSecret>>;
    // Replaces the account's row with a pending_setup one.
    async fn set_pending_totp(&self, user_type: &str, user_id: i64, enc_secret: &str, expires_at: i64) -> sqlx::Result<()>;
    async fn set_totp_pending_ack(&self, id: i64, expires_at: i64) -> sqlx::Result<()>;
    // Removes the account's TOTP row, and the recovery keys when no active passkey is left.
    async fn delete_totp(&self, user_type: &str, user_id: i64) -> sqlx::Result<()>;
    // Drops any earlier pending set and inserts this one as pending_ack.
    async fn set_pending_recovery_keys(&self, user_type: &str, user_id: i64, set_id: &str, hashes: &[String], at: i64) -> sqlx::Result<()>;
    async fn create_recovery_ack(&self, ack: &crate::models::mfa::RecoveryAck) -> sqlx::Result<()>;
    // In ONE transaction: consume the unexpired, unused row of this account, check set_digest over
    // the stored pending set, activate the credential and the set, delete the previous set.
    async fn activate_recovery_ack(&self, user_type: &str, user_id: i64, id_hash: &str, now: i64) -> sqlx::Result<bool>;
    // Marks one unused key of the ACTIVE set used (atomically); Some(unused count) on a match.
    async fn use_recovery_key(&self, user_type: &str, user_id: i64, key_hash: &str, now: i64) -> sqlx::Result<Option<i64>>;
    async fn count_recovery_keys(&self, user_type: &str, user_id: i64) -> sqlx::Result<i64>;
    // Passkeys (passkeys, webauthn_users, webauthn_challenges)
    async fn list_passkeys(&self, user_type: &str, user_id: i64) -> sqlx::Result<Vec<crate::models::mfa::Passkey>>;
    // Selects by credential_id_hash (SHA-256 of the decoded ID), then compares the stored credential_id.
    async fn get_passkey_by_credential_id(&self, credential_id: &str) -> sqlx::Result<Option<crate::models::mfa::Passkey>>;
    // Drops the account's earlier pending enrollment (TOTP or passkey) first; false when the credential ID is taken.
    async fn create_pending_passkey(&self, passkey: &crate::models::mfa::Passkey) -> sqlx::Result<bool>;
    async fn update_passkey_use(&self, id: &str, credential_json: &str, sign_count: i64, at: i64) -> sqlx::Result<()>;
    // rename_passkey and delete_passkey return false when the account has no such passkey.
    async fn rename_passkey(&self, user_type: &str, user_id: i64, id: &str, name: &str) -> sqlx::Result<bool>;
    // Also removes the recovery keys when it was the account's last second factor.
    async fn delete_passkey(&self, user_type: &str, user_id: i64, id: &str) -> sqlx::Result<bool>;
    // Stores `fresh` when the account has no handle for rp_id and returns the stored one.
    async fn webauthn_user_handle(&self, user_type: &str, user_id: i64, rp_id: &str, fresh: &str) -> sqlx::Result<String>;
    async fn create_webauthn_challenge(&self, challenge: &crate::models::mfa::WebauthnChallenge) -> sqlx::Result<()>;
    // Marks the unused, unexpired row used in one statement and returns it.
    async fn consume_webauthn_challenge(&self, id: &str, purpose: &str, now: i64) -> sqlx::Result<Option<crate::models::mfa::WebauthnChallenge>>;
    async fn create_partial_session(&self, token_hash: &str, user_type: &str, user_id: i64, expires_at: i64) -> sqlx::Result<()>;
    // None for an unknown, expired or consumed token.
    async fn get_partial_session(&self, token_hash: &str, now: i64) -> sqlx::Result<Option<(String, i64)>>;
    // The single-use UPDATE; false when no row was affected.
    async fn consume_partial_session(&self, token_hash: &str, now: i64) -> sqlx::Result<bool>;

    // Feature 3 — user accounts
    async fn get_user(&self, id: i64) -> sqlx::Result<Option<crate::models::user::User>>;
    async fn get_user_by_username(&self, username: &str) -> sqlx::Result<Option<crate::models::user::User>>;
    async fn get_user_by_email(&self, email: &str) -> sqlx::Result<Option<crate::models::user::User>>;
    // Matches username OR email in a single query.
    async fn get_user_by_login(&self, login: &str) -> sqlx::Result<Option<crate::models::user::User>>;
    async fn create_user(&self, username: &str, email: &str, password_hash: &str, now: i64) -> sqlx::Result<i64>;
    async fn update_user_profile(&self, id: i64, display_name: &str, bio: &str, avatar_url: &str, now: i64) -> sqlx::Result<()>;
    async fn update_user_password(&self, id: i64, hash: &str, now: i64) -> sqlx::Result<()>;
    async fn update_user_last_login(&self, id: i64, at: i64, ip: &str) -> sqlx::Result<()>;
    async fn set_user_email_verified(&self, id: i64, verified: bool) -> sqlx::Result<()>;
    async fn create_user_session(&self, session: &crate::models::user::UserSession) -> sqlx::Result<()>;
    async fn delete_user_session(&self, id: &str) -> sqlx::Result<()>;
    // Removes every session of one user.
    async fn delete_user_sessions(&self, user_id: i64) -> sqlx::Result<()>;
    // update_admin_password and update_user_password also set password_changed_at and clear
    // must_change_password.
    async fn set_must_change_password(&self, kind: &str, id: i64) -> sqlx::Result<()>;
    async fn list_password_history(&self, kind: &str, id: i64, limit: i64) -> sqlx::Result<Vec<String>>;
    // Stores the hash and prunes the account's rows to keep.
    async fn add_password_history(&self, kind: &str, id: i64, hash: &str, keep: i64) -> sqlx::Result<()>;
    // Ends the admin's sessions and leaves tokens in place.
    async fn delete_admin_sessions_only(&self, admin_id: i64) -> sqlx::Result<()>;
    // Account lockout; kind is "user" or "admin". account_lock returns (locked_until or 0,
    // permanent). lock_account writes the account row's locked_until, lock_account_permanently the
    // account_locks row, and clear_login_failures removes failures, the lock and locked_until.
    async fn account_lock(&self, kind: &str, id: i64) -> sqlx::Result<(i64, bool)>;
    async fn record_login_failure(&self, kind: &str, id: i64, at: i64) -> sqlx::Result<()>;
    async fn count_login_failures(&self, kind: &str, id: i64, since: i64) -> sqlx::Result<i64>;
    async fn lock_account(&self, kind: &str, id: i64, until: i64) -> sqlx::Result<()>;
    async fn lock_account_permanently(&self, kind: &str, id: i64, at: i64) -> sqlx::Result<()>;
    async fn clear_login_failures(&self, kind: &str, id: i64) -> sqlx::Result<()>;
    // Permanent locks and timed locks still running at now.
    async fn list_locked_accounts(&self, now: i64) -> sqlx::Result<Vec<crate::models::user::LockedAccount>>;
    async fn is_ip_allowlisted(&self, ip: &str) -> sqlx::Result<bool>;
    async fn create_user_invite(&self, invite: &crate::models::user::UserInvite) -> sqlx::Result<i64>;
    async fn get_user_invite(&self, token_hash: &str) -> sqlx::Result<Option<crate::models::user::UserInvite>>;
    // Unexpired and not exhausted only.
    async fn get_pending_user_invite_by_username(&self, username: &str) -> sqlx::Result<Option<crate::models::user::UserInvite>>;
    async fn increment_user_invite_uses(&self, id: i64) -> sqlx::Result<()>;
    async fn create_password_reset(&self, reset: &crate::models::user::PasswordReset) -> sqlx::Result<()>;
    async fn get_password_reset(&self, token_hash: &str) -> sqlx::Result<Option<crate::models::user::PasswordReset>>;
    async fn mark_password_reset_used(&self, id: i64) -> sqlx::Result<()>;
    async fn create_email_verification(&self, user_id: i64, email: &str, token_hash: &str, created_at: i64, expires_at: i64) -> sqlx::Result<()>;
    // The email verification methods above act on user_type 'user' rows; admin address changes use these.
    async fn create_admin_email_verification(&self, admin_id: i64, purpose: &str, email: &str, token_hash: &str, created_at: i64, expires_at: i64) -> sqlx::Result<()>;
    // (admin_id, purpose, email, expires_at, used); None when no admin row has this token.
    async fn get_admin_email_verification(&self, token_hash: &str) -> sqlx::Result<Option<(i64, String, String, i64, bool)>>;
    // set_admin_email and set_admin_username return false when another admin holds the value.
    async fn set_admin_email(&self, admin_id: i64, email: &str) -> sqlx::Result<bool>;
    async fn set_admin_username(&self, admin_id: i64, username: &str) -> sqlx::Result<bool>;
    async fn get_appearance(&self, user_id: i64) -> sqlx::Result<Option<crate::models::user::Appearance>>;
    async fn save_appearance(&self, user_id: i64, appearance: &crate::models::user::Appearance) -> sqlx::Result<()>;
    // (user_id, email, expires_at, used) — the email_verifications table has no model struct.
    async fn get_email_verification(&self, token_hash: &str) -> sqlx::Result<Option<(i64, String, i64, bool)>>;
    async fn mark_email_verification_used(&self, token_hash: &str) -> sqlx::Result<()>;

    // Admin management
    async fn count_admins(&self) -> sqlx::Result<i64>;
    async fn create_admin(&self, username: &str, email: &str, password_hash: &str, now: i64) -> sqlx::Result<i64>;
    async fn delete_admin(&self, id: i64) -> sqlx::Result<()>;
    async fn set_admin_enabled(&self, id: i64, enabled: bool) -> sqlx::Result<()>;
    // Ends every session of the admin and returns how many.
    async fn delete_admin_sessions(&self, admin_id: i64) -> sqlx::Result<i64>;
    async fn delete_tokens_by_owner(&self, owner_type: &str, owner_id: i64) -> sqlx::Result<()>;
    async fn create_admin_invite(&self, invite: &crate::models::admin::AdminInvite) -> sqlx::Result<i64>;
    async fn list_admin_invites(&self, created_by: i64) -> sqlx::Result<Vec<crate::models::admin::AdminInvite>>;
    async fn get_admin_invite(&self, token_hash: &str) -> sqlx::Result<Option<crate::models::admin::AdminInvite>>;
    // Counts one use atomically; false when the invite is no longer usable.
    async fn use_admin_invite(&self, id: i64, now: i64) -> sqlx::Result<bool>;
    // Removes the caller's own invite; false when there is none.
    async fn revoke_admin_invite(&self, id: i64, created_by: i64) -> sqlx::Result<bool>;

    // User moderation
    async fn list_users(&self) -> sqlx::Result<Vec<crate::models::user::User>>;
    // role_exists reports whether server_roles holds this name; set_user_role sets users.role_id to it.
    async fn role_exists(&self, name: &str) -> sqlx::Result<bool>;
    async fn set_user_role(&self, user_id: i64, role: &str) -> sqlx::Result<()>;
    async fn list_roles(&self) -> sqlx::Result<Vec<crate::models::user::Role>>;
    async fn get_role(&self, id: i64) -> sqlx::Result<Option<crate::models::user::Role>>;
    // create_role returns None and update_role false when the name is taken.
    async fn create_role(&self, role: &crate::models::user::Role) -> sqlx::Result<Option<i64>>;
    async fn update_role(&self, role: &crate::models::user::Role) -> sqlx::Result<bool>;
    // Moves the role's users to replacement_id and removes it, in one transaction.
    async fn delete_role(&self, id: i64, replacement_id: i64) -> sqlx::Result<()>;
    // The permissions of the user's role.
    async fn user_permissions(&self, user_id: i64) -> sqlx::Result<Vec<String>>;
    async fn list_user_sessions(&self, user_id: i64) -> sqlx::Result<Vec<crate::models::user::UserSession>>;
    async fn record_user_login(&self, user_id: i64, at: i64, success: bool) -> sqlx::Result<()>;
    // Newest rows first, at most `limit`.
    async fn list_login_events(&self, user_id: i64, limit: i64) -> sqlx::Result<Vec<crate::models::user::LoginEvent>>;
    async fn list_api_usage(&self, user_id: i64, limit: i64) -> sqlx::Result<Vec<crate::models::user::UsageDay>>;
    async fn set_user_enabled(&self, id: i64, enabled: bool) -> sqlx::Result<()>;
    async fn soft_delete_user(&self, id: i64, purge_after: i64) -> sqlx::Result<()>;
    // Ends every session of the user and returns how many.
    async fn revoke_user_sessions(&self, user_id: i64) -> sqlx::Result<i64>;
    async fn list_user_invites(&self) -> sqlx::Result<Vec<crate::models::user::UserInvite>>;
    async fn get_user_invite_by_id(&self, id: i64) -> sqlx::Result<Option<crate::models::user::UserInvite>>;
    async fn revoke_user_invite(&self, id: i64) -> sqlx::Result<()>;

    // Settings and profile
    async fn update_user_settings(&self, user: &crate::models::user::User) -> sqlx::Result<()>;
    async fn set_admin_notification_email(&self, admin_id: i64, email: Option<&str>) -> sqlx::Result<()>;
    async fn update_org_preferences(&self, org_id: i64, default_member_role: &str, allow_invites: bool) -> sqlx::Result<()>;

    // Feature 2 — tokens (unified `tokens` table)
    async fn list_tokens(&self, owner_type: &str, owner_id: i64) -> sqlx::Result<Vec<crate::models::token::Token>>;
    // Ignores token.id and returns the newly assigned row id. A UNIQUE(owner_type, owner_id, name)
    // violation must surface as the driver's unique-violation error so create_token can answer 409.
    async fn create_token(&self, token: &crate::models::token::Token) -> sqlx::Result<i64>;
    // Swaps a token's hash, prefix and last4 in place; scope and expiry stay.
    async fn replace_token_value(&self, id: i64, hash: &str, prefix: &str, last4: &str) -> sqlx::Result<()>;
    async fn rename_token(&self, id: i64, name: &str) -> sqlx::Result<()>;
    async fn get_token_by_id(&self, id: i64) -> sqlx::Result<Option<crate::models::token::Token>>;
    // delete_token revokes a token by deleting its row.
    async fn delete_token(&self, id: i64) -> sqlx::Result<()>;

    // Feature 4 — orgs/teams
    async fn list_orgs_for_user(&self, user_id: i64) -> sqlx::Result<Vec<crate::models::org::Org>>;
    async fn get_org_by_slug(&self, slug: &str) -> sqlx::Result<Option<crate::models::org::Org>>;
    async fn create_org(&self, slug: &str, name: &str, owner_id: i64, now: i64) -> sqlx::Result<i64>;
    // Writes the general settings (the orgs row) of org.
    async fn update_org(&self, org: &crate::models::org::Org) -> sqlx::Result<()>;
    // Writes the org_preferences row of org, creating it on first use.
    async fn save_org_preferences(&self, org: &crate::models::org::Org) -> sqlx::Result<()>;
    // Sets orgs.owner_id, makes the new owner `owner` and the former one `admin`, in one transaction.
    async fn transfer_org(&self, org_id: i64, from_user_id: i64, to_user_id: i64) -> sqlx::Result<()>;
    async fn delete_org(&self, id: i64) -> sqlx::Result<()>;
    async fn list_org_members(&self, org_id: i64) -> sqlx::Result<Vec<crate::models::org::OrgMember>>;
    async fn get_org_member(&self, org_id: i64, user_id: i64) -> sqlx::Result<Option<crate::models::org::OrgMember>>;
    // Upsert on (org_id, user_id).
    async fn add_org_member(&self, org_id: i64, user_id: i64, role: &str, joined_at: i64) -> sqlx::Result<()>;
    async fn update_org_member_role(&self, org_id: i64, user_id: i64, role: &str) -> sqlx::Result<()>;
    // Also records org.member_removed with the reason ("none" when empty).
    async fn remove_org_member(&self, org_id: i64, user_id: i64, reason: &str) -> sqlx::Result<()>;
    async fn create_org_invite(&self, invite: &crate::models::org::OrgInvite) -> sqlx::Result<()>;
    // An unaccepted, unexpired invite of this address.
    async fn has_pending_org_invite(&self, org_id: i64, email: &str, now: i64) -> sqlx::Result<bool>;
    async fn get_org_invite(&self, token_hash: &str) -> sqlx::Result<Option<crate::models::org::OrgInvite>>;
    async fn mark_org_invite_accepted(&self, id: &str) -> sqlx::Result<()>;

    // Feature 5 — custom domains
    async fn list_domains(&self, owner_type: &str, owner_id: i64) -> sqlx::Result<Vec<crate::models::domain::CustomDomain>>;
    async fn get_domain(&self, domain: &str) -> sqlx::Result<Option<crate::models::domain::CustomDomain>>;
    // Stores every column of the new row and returns its id.
    async fn create_domain(&self, domain: &crate::models::domain::CustomDomain) -> sqlx::Result<i64>;
    // Also removes the names the domain covers.
    async fn delete_domain(&self, id: i64) -> sqlx::Result<()>;
    // Stores web_enabled; list_domains_for_renewal skips rows with it off.
    async fn set_domain_web(&self, id: i64, enabled: bool) -> sqlx::Result<()>;
    // What the domain serves; "" and None are the main namespace.
    async fn set_domain_target(&self, id: i64, target_type: &str, target_id: Option<&str>) -> sqlx::Result<()>;
    // Stores cover_subdomains and, on the covered names, in one transaction: off sets
    // suspended_reason 'covering_off' where it is empty; on clears it only where it is 'covering_off'.
    async fn set_domain_covering(&self, id: i64, cover: bool) -> sqlx::Result<()>;
    // set_domain_verified also clears parent_id and a 'covering_off' suspension: a name verified
    // with its own TXT record is no longer covered.
    async fn set_domain_verified(&self, id: i64, verified: bool, now: i64) -> sqlx::Result<()>;
    async fn set_domain_token(&self, id: i64, token: &str) -> sqlx::Result<()>;
    // Writes the ssl_* columns of the domain.
    async fn save_domain_ssl(&self, domain: &crate::models::domain::CustomDomain) -> sqlx::Result<()>;
    // Verified, SSL-enabled, web-enabled domains expiring before the time.
    async fn list_domains_for_renewal(&self, before: i64) -> sqlx::Result<Vec<crate::models::domain::CustomDomain>>;
}
```

`state.mailer` is the project's existing mail service behind this minimal contract — when the project has none yet, add it with an SMTP-backed implementation whose `is_configured()` returns false until SMTP settings are present:

```rust
use async_trait::async_trait;

#[async_trait]
pub trait Mailer: Send + Sync {
    fn is_configured(&self) -> bool;
    async fn send(&self, to: &str, subject: &str, body: &str) -> anyhow::Result<()>;
}
```

---

## Step 9 — Frontend HTML templates

Create under `{TEMPLATE_DIR}/auth/`. Discover the project's existing layout template from Step 1 and extend it. If no layout exists, create a minimal standalone `layouts/public.html` for the auth pages.

All templates use the `askama` crate (the project's default templating engine per its own AI.md, if present, otherwise this agent's default; if Step 1 found `tera` or `minijinja` in use instead, translate `{% extends %}`/`{% block %}`/`{{ var }}` to that engine's equivalent syntax — the page structure and field names below stay the same). All user-supplied values render through Askama's default auto-escaping — never wrap them with a raw/safe filter. Wrap the frontend route group in `middlewares::auth::csrf_double` (Step 6) so every GET issues a `csrf_token` cookie and every POST/PUT/PATCH/DELETE verifies it; each page handler reads the token back out of the request extensions (`req.extensions().get::<middlewares::auth::CsrfToken>()`) and sets it as `csrf_token` on the template struct before rendering. CSRF token is injected as `{{ csrf_token }}` on every form.

Each template is backed by a Rust struct deriving `askama::Template`, e.g.:

```rust
use askama::Template;

#[derive(Template)]
#[template(path = "auth/login.html")]
pub struct LoginTemplate {
    pub csrf_token: String,
    pub error: Option<String>,
    pub login: String,
    pub redirect: String,
    pub registration_open: bool,
}

#[derive(Template)]
#[template(path = "auth/passkey.html")]
pub struct PasskeyTemplate {
    pub csrf_token: String,
}

#[derive(Template)]
#[template(path = "auth/two_factor.html")]
pub struct TwoFactorTemplate {
    pub csrf_token: String,
}

#[derive(Template)]
#[template(path = "auth/verify_email.html")]
pub struct VerifyEmailTemplate {
    pub csrf_token: String,
    pub token: String,
}
```

### CSRF failure — `{TEMPLATE_DIR}/auth/csrf_error.html`

The themed 403 page `csrf_double` renders for browsers. `Accept: application/json` gets the envelope and plain-text clients get the message line instead.

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">403</h1>
    <div class="alert alert-error" role="alert">CSRF token validation failed</div>
    <p class="auth-footer"><a href="{{ back }}">Back to the form</a></p>
  </div>
</div>
{% endblock %}
```

### User registration — `{TEMPLATE_DIR}/auth/register.html`

**Only rendered when `user.registration.mode == "open"`** — the route handler returns 404 before this template is invoked when `mode == "private"`.

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">Create an account</h1>
    {% if let Some(error) = error %}<div class="alert alert-error" role="alert">{{ error }}</div>{% endif %}
    <form method="POST" action="/server/auth/register">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <div class="field">
        <label for="username">Username</label>
        <input id="username" type="text" name="username" value="{{ username }}"
               pattern="[a-z0-9]([a-z0-9\-]{0,37}[a-z0-9])" autocomplete="username" required autofocus>
        <span class="field-hint">2-39 characters: a-z, 0-9 and single hyphens</span>
      </div>
      <div class="field">
        <label for="email">Email</label>
        <input id="email" type="email" name="email" value="{{ email }}"
               autocomplete="email" required>
      </div>
      <div class="field">
        <label for="password">Password</label>
        <input id="password" type="password" name="password" minlength="8"
               autocomplete="new-password" required>
        <span class="field-hint">At least 8 characters</span>
      </div>
      <button type="submit" class="btn btn-primary btn-full">Create account</button>
    </form>
    <p class="auth-footer">Already have an account? <a href="/server/auth/login">Sign in</a></p>
  </div>
</div>
{% endblock %}
```

### Second factor — `{TEMPLATE_DIR}/auth/two_factor.html` (`GET /server/auth/2fa`)

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">Two-factor authentication</h1>
    <form method="POST" action="/server/auth/2fa">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <div class="field">
        <label for="code">Authenticator code</label>
        <input id="code" type="text" name="code" inputmode="numeric" pattern="[0-9]{6}"
               autocomplete="one-time-code" required autofocus>
      </div>
      <button type="submit" class="btn btn-primary btn-full">Verify</button>
    </form>
    <form method="POST" action="/server/auth/recovery/use">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <div class="field">
        <label for="recovery_key">Recovery key</label>
        <input id="recovery_key" type="text" name="recovery_key" autocomplete="off" required>
      </div>
      <button type="submit" class="btn btn-full">Use a recovery key</button>
    </form>
    <p><a href="/server/auth/passkey">Sign in with a passkey</a></p>
  </div>
</div>
{% endblock %}
```

### Passkey sign-in — `{TEMPLATE_DIR}/auth/passkey.html` (`GET /server/auth/passkey`)

WebAuthn needs JavaScript; without it the page links the password form. The script is a static
file, so a strict `script-src 'self'` policy holds.

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">Sign in with a passkey</h1>
    <input type="hidden" id="csrf_token" value="{{ csrf_token }}">
    <noscript><p>Passkeys need JavaScript. <a href="/server/auth/login">Sign in with a password</a>.</p></noscript>
    <p id="passkey-error" class="error" role="alert" hidden></p>
    <button type="button" id="passkey-signin" class="btn btn-primary btn-full">Use a passkey</button>
  </div>
</div>
<script src="/static/js/passkey.js" defer></script>
{% endblock %}
```

`{static dir}/js/passkey.js` (served at `/static/js/passkey.js`):

```js
'use strict';
const button = document.getElementById('passkey-signin');
const error = document.getElementById('passkey-error');

async function post(path, body) {
  const res = await fetch(path, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-CSRF-Token': document.getElementById('csrf_token').value,
    },
    body: body ? JSON.stringify(body) : null,
  });
  const answer = await res.json();
  if (!answer.ok) {
    throw new Error(answer.message);
  }
  return answer.data;
}

button.addEventListener('click', async () => {
  button.disabled = true;
  error.hidden = true;
  try {
    const challenge = await post('/server/auth/passkey/challenge');
    const publicKey = PublicKeyCredential.parseRequestOptionsFromJSON(challenge.options);
    const credential = await navigator.credentials.get({ publicKey });
    const data = await post('/server/auth/passkey/verify', {
      challenge_id: challenge.challenge_id,
      credential: credential.toJSON(),
    });
    window.location.assign(data.redirect || '/users');
  } catch (e) {
    error.textContent = e.message;
    error.hidden = false;
    button.disabled = false;
  }
});
```

### Login (admins and users) — `{TEMPLATE_DIR}/auth/login.html`

The ONE login page for Server Admins and regular users: `GET /server/auth/login`. There is no admin-specific login template. After success the response's `redirect` sends admins to `/server/{admin_path}` and users to `/users`.

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">Sign in</h1>
    {% if let Some(error) = error %}<div class="alert alert-error" role="alert">{{ error }}</div>{% endif %}
    <form method="POST" action="/server/auth/login">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <input type="hidden" name="redirect" value="{{ redirect }}">
      <div class="field">
        <label for="login">Username or email</label>
        <input id="login" type="text" name="login" value="{{ login }}"
               autocomplete="username" required autofocus>
      </div>
      <div class="field">
        <label for="password">
          Password
          <a href="/server/auth/password/forgot" class="field-label-action">Forgot password?</a>
        </label>
        <input id="password" type="password" name="password"
               autocomplete="current-password" required>
      </div>
      <button type="submit" class="btn btn-primary btn-full">Sign in</button>
    </form>
    {% if registration_open %}<p class="auth-footer">No account? <a href="/server/auth/register">Create one</a></p>{% endif %}
  </div>
</div>
{% endblock %}
```

### Forced password change — `{TEMPLATE_DIR}/auth/password_change_required.html`

```html
{% extends "layouts/public.html" %}
{% block content %}
<h1>Set a new password</h1>
<form method="POST" action="/server/auth/password/change-required">
  <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
  <label for="new_password">New password</label>
  <input id="new_password" type="password" name="new_password" autocomplete="new-password" required>
  <label for="confirm_password">Confirm password</label>
  <input id="confirm_password" type="password" name="confirm_password" autocomplete="new-password" required>
  <button type="submit" class="btn btn-primary">Save password</button>
</form>
{% endblock %}
```

Its `askama` struct carries `csrf_token: String`.

### Password reset request — `{TEMPLATE_DIR}/auth/password_reset_request.html`

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">Reset your password</h1>
    {% if success %}
    <div class="alert alert-success" role="status">
      If an account exists for that email, a reset link has been sent.
    </div>
    {% else %}
    {% if let Some(error) = error %}<div class="alert alert-error" role="alert">{{ error }}</div>{% endif %}
    <form method="POST" action="/server/auth/password/forgot">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <div class="field">
        <label for="email">Email address</label>
        <input id="email" type="email" name="email" value="{{ email }}"
               autocomplete="email" required autofocus>
      </div>
      <button type="submit" class="btn btn-primary btn-full">Send reset link</button>
    </form>
    {% endif %}
    <p class="auth-footer"><a href="/server/auth/login">Back to sign in</a></p>
  </div>
</div>
{% endblock %}
```

### Password reset confirm — `{TEMPLATE_DIR}/auth/password_reset_confirm.html`

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">Set new password</h1>
    {% if let Some(error) = error %}<div class="alert alert-error" role="alert">{{ error }}</div>{% endif %}
    <form method="POST" action="/server/auth/password/reset/{{ token }}">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <div class="field">
        <label for="password">New password</label>
        <input id="password" type="password" name="password"
               minlength="8" autocomplete="new-password" required autofocus>
        <span class="field-hint">At least 8 characters</span>
      </div>
      <div class="field">
        <label for="confirm_password">Confirm new password</label>
        <input id="confirm_password" type="password" name="confirm_password"
               minlength="8" autocomplete="new-password" required>
      </div>
      <button type="submit" class="btn btn-primary btn-full">Set password</button>
    </form>
  </div>
</div>
{% endblock %}
```

### Email verification — `{TEMPLATE_DIR}/auth/verify_email.html`

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">Confirm your email address</h1>
    <form method="POST" action="/server/auth/verify/{{ token }}">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <button type="submit" class="btn btn-primary btn-full">Verify email</button>
    </form>
  </div>
</div>
{% endblock %}
```

### Invite / activation accept — `{TEMPLATE_DIR}/auth/invite_accept.html`

Rendered for both the admin-invite and direct-create private-mode flows (Step 4/8) — the token identifies which; the pure-invite page also asks for the email address (`ask_email`), and `action` is the page's own path. If the token is invalid/expired/used, render the generic invalid state instead of this form (never distinguish the reason).

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    {% if invite_valid %}
    <h1 class="auth-title">Welcome, {{ username }}</h1>
    <p>Set a password to activate your account.</p>
    {% if let Some(error) = error %}<div class="alert alert-error" role="alert">{{ error }}</div>{% endif %}
    <form method="POST" action="{{ action }}">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <div class="field">
        <label for="password">Password</label>
        <input id="password" type="password" name="password" minlength="8"
               autocomplete="new-password" required autofocus>
        <span class="field-hint">At least 8 characters</span>
      </div>
      {% if ask_email %}
      <div class="field">
        <label for="email">Email address</label>
        <input id="email" type="email" name="email" autocomplete="email" required>
      </div>
      {% endif %}
      <button type="submit" class="btn btn-primary btn-full">Activate account</button>
    </form>
    {% else %}
    <h1 class="auth-title">This invite link is no longer valid</h1>
    <p class="auth-footer">Ask your administrator for a new invite.</p>
    {% endif %}
  </div>
</div>
{% endblock %}
```

### User profile — `{TEMPLATE_DIR}/auth/profile.html`

`format_datetime` is an askama filter the project provides beside `ProfileTemplate`: it renders with the locale's
`format.datetime` in the request's zone, never a date-only layout; the account's
`date_format`/`time_format`, when not `auto`, replaces the date or time part.

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="profile-container">
  <h1 class="page-title">Profile</h1>
  {% if let Some(success) = success %}<div class="alert alert-success" role="status">{{ success }}</div>{% endif %}
  {% if let Some(error) = error %}<div class="alert alert-error" role="alert">{{ error }}</div>{% endif %}

  <section class="profile-section">
    <h2>Account</h2>
    <dl class="profile-info">
      <dt>Username</dt><dd>{{ user.username }}</dd>
      <dt>Email</dt>
      <dd>{{ user.email }}
        {% if !user.email_verified %}
        <span class="badge badge-warning">unverified</span>
        {% endif %}
      </dd>
      <dt>Member since</dt><dd>{{ user.created_at|format_datetime }}</dd>
    </dl>
  </section>

  <section class="profile-section">
    <h2>Edit profile</h2>
    <form method="POST" action="/users">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <input type="hidden" name="_method" value="PATCH">
      <div class="field">
        <label for="display_name">Display name</label>
        <input id="display_name" type="text" name="display_name"
               value="{{ user.display_name }}" maxlength="100">
      </div>
      <div class="field">
        <label for="bio">Bio</label>
        <textarea id="bio" name="bio" rows="3" maxlength="500">{{ user.bio }}</textarea>
      </div>
      <button type="submit" class="btn btn-primary">Save changes</button>
    </form>
  </section>

  <section class="profile-section">
    <h2>API tokens</h2>
    {% if !tokens.is_empty() %}
    <table class="table">
      <thead><tr><th>Name</th><th>Token</th><th>Scope</th><th>Created</th><th>Last used</th><th></th></tr></thead>
      <tbody>
        {% for token in tokens %}
        <tr>
          <td>{{ token.name }}</td>
          <td><code>{{ token.token_prefix }}…</code></td>
          <td>{{ token.scope }}</td>
          <td>{{ token.created_at|format_datetime }}</td>
          <td>{% if let Some(last_used) = token.last_used_at %}{{ last_used|format_datetime }}{% else %}Never{% endif %}</td>
          <td>
            <form method="POST" action="/users/tokens/{{ token.id }}/delete"
                  data-confirm="revoke-token-{{ token.id }}">
              <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
              <input type="hidden" name="_method" value="DELETE">
              <button type="submit" class="btn btn-danger btn-sm">Revoke</button>
            </form>
            <!-- Native dialog: focus trap, Escape, and ::backdrop are built in; Cancel closes with zero JS via form method="dialog". -->
            <!-- External JS (addEventListener on [data-confirm]) intercepts submit and calls showModal(); without JS the form submits directly — never inline onclick/confirm() (blocked by CSP). -->
            <dialog id="revoke-token-{{ token.id }}" class="modal" aria-labelledby="revoke-token-title-{{ token.id }}">
              <div class="modal-body">
                <p id="revoke-token-title-{{ token.id }}">Revoke this token? Applications using it will stop working immediately.</p>
              </div>
              <div class="modal-actions">
                <form method="dialog">
                  <button value="cancel" class="btn btn-secondary btn-sm">Cancel</button>
                  <button value="confirm" class="btn btn-danger btn-sm">Revoke</button>
                </form>
              </div>
            </dialog>
          </td>
        </tr>
        {% endfor %}
      </tbody>
    </table>
    {% else %}
    <p class="empty-state">No API tokens yet.</p>
    {% endif %}
    <form method="POST" action="/users/tokens" class="inline-form">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <input type="text" name="name" placeholder="Token name" required>
      <select name="scope" aria-label="Scope">
        <option value="global">Global</option>
        <option value="read-write">Read and write</option>
        <option value="read">Read only</option>
      </select>
      <button type="submit" class="btn btn-secondary">Create token</button>
    </form>
    {% if let Some(new_token) = new_token %}
    <div class="alert alert-info token-reveal" role="status">
      <strong>Copy this token now — it will not be shown again:</strong>
      <code class="token-value">{{ new_token }}</code>
    </div>
    {% endif %}
  </section>
</div>
{% endblock %}
```

### Org creation — `{TEMPLATE_DIR}/auth/org_new.html`

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">Create an organization</h1>
    {% if let Some(error) = error %}<div class="alert alert-error" role="alert">{{ error }}</div>{% endif %}
    <form method="POST" action="/api/{{ api_version }}/orgs">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <div class="field">
        <label for="slug">Organization name (URL slug)</label>
        <input id="slug" type="text" name="slug" value="{{ slug }}"
               pattern="[a-z0-9][a-z0-9\-]*[a-z0-9]" minlength="2" maxlength="39"
               autocomplete="off" required autofocus>
        <span class="field-hint">2-39 lowercase letters, digits, or hyphens</span>
      </div>
      <div class="field">
        <label for="name">Name</label>
        <input id="name" type="text" name="name"
               value="{{ name }}" required>
      </div>
      <div class="field">
        <label for="description">Description <span class="optional">(optional)</span></label>
        <textarea id="description" name="description" rows="2">{{ description }}</textarea>
      </div>
      <button type="submit" class="btn btn-primary btn-full">Create organization</button>
    </form>
  </div>
</div>
{% endblock %}
```

### Custom domain add — `{TEMPLATE_DIR}/auth/domain_add.html`

```html
{% extends "layouts/public.html" %}
{% block content %}
<div class="auth-container">
  <div class="auth-card">
    <h1 class="auth-title">Add custom domain</h1>
    {% if let Some(error) = error %}<div class="alert alert-error" role="alert">{{ error }}</div>{% endif %}
    <form method="POST" action="/api/{{ api_version }}/domains">
      <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
      <div class="field">
        <label for="domain">Domain name</label>
        <input id="domain" type="text" name="domain" value="{{ domain }}"
               placeholder="example.com" autocomplete="off" required autofocus>
        <span class="field-hint">Enter the domain without https://</span>
      </div>
      <button type="submit" class="btn btn-primary btn-full">Add domain</button>
    </form>
    {% if let Some(verify_token) = verify_token %}
    <div class="alert alert-info">
      <strong>DNS verification required.</strong>
      Add this TXT record to your domain:
      <dl class="dns-record">
        <dt>Name</dt><dd><code>_verify.{{ domain }}</code></dd>
        <dt>Value</dt><dd><code>{{ verify_token }}</code></dd>
      </dl>
      <form method="POST" action="/api/{{ api_version }}/domains/{{ domain }}/verify">
        <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
        <button type="submit" class="btn btn-secondary">Verify DNS</button>
      </form>
    </div>
    {% endif %}
  </div>
</div>
{% endblock %}
```

---

## Step 10 — Frontend routes (HTML page routes)

Register HTML-serving routes alongside the API routes. Each HTML route renders the corresponding template with a page-data struct. These are GET routes; POST submits go to the matching browser route under `/server/auth/*` or `/users/*` (same handler as its `/api/{api_version}/server/auth/*` mirror) layered with `web_form` (Step 8, "Browser form answers").

| Method | Path | Template | Auth |
|--------|------|----------|------|
| GET | `/server/auth/login` | `auth/login.html` (shared by admins and users) | none |
| GET | `/server/{admin_path}` | redirects to `/server/auth/login` when there is no admin session | none |
| GET | `/server/auth/register` | `auth/register.html` (404 when `user.registration.mode == "private"`) | none |
| GET | `/server/auth/password/forgot` | `auth/password_reset_request.html` | none |
| GET | `/server/auth/password/reset/{token}` | `auth/password_reset_confirm.html` (does not consume the token) | none |
| GET | `/server/auth/2fa` | `auth/two_factor.html` | partial session |
| GET | `/server/auth/passkey` | `auth/passkey.html` | none |
| GET | `/server/auth/verify/{token}` | `auth/verify_email.html` (does not consume the token) | none |
| GET | `/server/auth/activate/{token}` | `auth/invite_accept.html` | none |
| GET | `/server/auth/invite/user/{token}` | `auth/invite_accept.html` | none |
| GET | `/users` | `auth/profile.html` | require_user |
| GET | `/orgs/new` | `auth/org_new.html` | require_user |
| GET | `/users/domains/add` | `auth/domain_add.html` | require_user |

---

## Step 11 — Route registration

Find the router assembly file (`src/routes/mod.rs`). Add these route groups, and layer middleware in this order (remember: in axum/tower the **last** `.layer()` call is **outermost** and runs **first**, so `.layer()` calls must be added in the *reverse* of the desired execution order below):

```
Allowlist → Blocklist → RateLimit → GeoIP → CSRF → Auth → Handler
```

Shared auth routes (no auth middleware, rate limited, CSRF on the browser forms): `/server/auth/{login,logout,register,verify/{token},password/forgot,password/reset/{token},activate/{token},2fa,recovery/use,passkey/challenge,passkey/verify,invite/user/{token}}` and their `/api/{api_version}/server/auth/*` mirrors. `login` and `logout` are mounted ONCE each and serve admins and users. Mount `require_token` on token-protected API groups. `GET /server/{admin_path}` redirects to `/server/auth/login` when `require_admin` finds no session.

Admin routes use `require_admin`. User routes use `require_user` or `require_token`. Public auth routes (login, register, reset) have no auth middleware but do have `rate_limit_for(...)` applied per-route. `middlewares::auth::csrf_double` wraps every route in Step 9's frontend group (everything that renders or accepts a cookie-authenticated HTML form), outside the session middleware. It is never mounted on `/api/**`: no CSRF token is issued, required or checked there. Set `CSRF_SECRET` from the stored `csrf_token_secret`, `CSRF_EXEMPT` for setup-token, SAML and declared callback paths and `SERVES_TLS` at startup, mount `secure_cookies` on the whole router, and serve with connect info so trusted proxies are recognized.

---

## Step 12 — Config

Extend the project's config struct (`src/config/mod.rs`) and YAML, using `serde::Deserialize` to match the project's existing config-loading pattern. Config layers follow SERVER.md PART 5 ("Configuration Files"): defaults, `server.yml`, `server.d/*` drop-ins (byte-wise order), `secrets.yml`, every-start environment, flags. There are no area files. A changed setting is written back to the file that supplies the key; in cluster mode shared keys come from the database through the generated `server.d/cluster.yml`.

Config keys follow the template layout (durations are written like `30d`, `24h`; the loader converts them to the seconds `AuthConfig` holds). There is no `server.users` and no plural `users:` section: the user configuration lives under `user`.

| Template key | `AuthConfig` field | Default |
|--------------|--------------------|---------|
| `session.admin.expiry` | admin session lifetime | `30d` |
| `session.admin.idle_timeout` | admin idle timeout | `24h` |
| `mfa.admin_required` | admin MFA required | `false` |
| `user.registration.mode` | registration mode (`open`, `private`) | `open` |
| `user.registration.require_email_verification` | email verification | `true` |
| `session.user.expiry` | user session lifetime | `7d` |
| `session.user.idle_timeout` | user idle timeout | `24h` |
| `security.tokens.default_expiry` | expiry of a new token | `0` (never) |
| `domains.max_per_user` | domains a user may verify | `5` |
| `domains.max_per_org` | domains an organization may verify | `20` |
| `security.password.max_age` | forced password change age | `0` (never) |
| `security.password.history` | old passwords refused | `0` |

`server.admin_path` (default `administration`; `admin` is reserved) stays under `server`. The login, password-reset and registration limits are fixed; `security.account_lockout.*` tunes account lockout and `limit.rate.auth_failures.per_ip` the per-IP lock. The partial session (5 minutes), organization invitation (7 days by default) and email verification (48 hours) lifetimes are not keys; a user invitation lifetime is chosen per invite (1h, 6h, 24h, 48h or 7d, default 7d).

`AuthConfig` is assembled by the config loader from the merged layers (the code in Steps 8 and 14 reads it as `cfg.server.auth.{admin,users,tokens}`):

```rust
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct AuthConfig {
    pub admin: AdminAuthConfig,
    pub users: UsersAuthConfig,
    pub tokens: TokensAuthConfig,
    // 300; fixed at 5 minutes, not a config key
    pub partial_session_ttl: i64,
    // security.encryption_key, 32 bytes; encrypts TOTP secrets
    pub encryption_key: Vec<u8>,
    pub domains: DomainsConfig,
    // security.account_lockout; a zero value takes the default
    pub lockout: LockoutConfig,
    // security.password
    pub password: PasswordConfig,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct PasswordConfig {
    // 0 = never; 90 under a compliance standard
    pub max_age_days: i64,
    // 0 = none; 12 under a compliance standard
    pub history_count: i64,
}

// Attempts and, in seconds, the windows and durations of account lockout (defaults: 5 in 900
// locks 900, 10 in 3600 locks 3600, 15 in 86400 locks until unlock or reset).
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct LockoutConfig {
    pub soft_attempts: i64,
    pub soft_window: i64,
    pub soft_duration: i64,
    pub hard_attempts: i64,
    pub hard_window: i64,
    pub hard_duration: i64,
    pub permanent_attempts: i64,
    pub permanent_window: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct DomainsConfig {
    // default: 5; 0 = unlimited
    pub max_per_user: usize,
    // default: 20; 0 = unlimited
    pub max_per_org: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct AdminAuthConfig {
    // default: 2592000 (30d)
    pub session_timeout: i64,
    // default: 86400 (24h idle)
    pub session_idle_timeout: i64,
    // default: false
    pub require_totp: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct UsersAuthConfig {
    pub registration: RegistrationConfig,
    // default: true
    pub require_email_verification: bool,
    // default: 604800 (7d)
    pub session_timeout: i64,
    // default: 86400 (24h)
    pub session_idle_timeout: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct RegistrationConfig {
    // "open" (anyone can self-register, default) or "private" (admin invite/create only —
    // /server/auth/register returns 404). There is no "disabled" mode: to stop growth under
    // "private", the admin simply stops inviting/creating users. Admin invite and direct-create
    // are available in BOTH modes — this setting only gates the public self-registration form.
    pub mode: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct TokensAuthConfig {
    // default: 0 (never); seconds
    pub default_expiry: i64,
}
```

```yaml
# server.yml (auth keys)
server:
  admin_path: administration
session:
  admin:
    expiry: 30d
    idle_timeout: 24h
  user:
    expiry: 7d
    idle_timeout: 24h
user:
  registration:
    # open | private
    mode: open
    require_email_verification: true
mfa:
  admin_required: false
security:
  tokens:
    default_expiry: 0
```

---

## Step 13 — i18n strings

Find the project's i18n translation files (`find src -name "*.json" -path "*/i18n/*" -o -name "*.json" -path "*/locales/*"`). Add an `"auth"` key to `en.json` (and stub the same keys into the other locale files if they exist — leave translation to a human/translation pipeline, just make the keys present):

```json
"auth": {
  "invalid_credentials":          "Invalid credentials",
  "account_suspended":            "Your account has been suspended",
  "email_not_verified":           "Please verify your email address before signing in",
  "session_expired":              "Your session has expired. Please sign in again",
  "rate_limited":                 "Too many attempts. Try again in {minutes} minutes",
  "password_too_short":           "Password must be at least 8 characters",
  "password_whitespace":          "Password cannot start or end with whitespace",
  "username_invalid":             "Username must be 2-39 characters: a-z, 0-9 and single hyphens",
  "email_invalid":                "Please enter a valid email address",
  "email_taken":                  "An account with that email already exists",
  "username_taken":               "That username is already taken",
  "registration_closed":          "Registration is currently by invitation only",
  "invite_invalid":               "This invite link is no longer valid",
  "invite_sent":                  "Invite created — share the link with the new user",
  "invite_username_taken":        "That username already has a pending or active account",
  "password_reset_sent":          "If an account exists for that email, a reset link has been sent",
  "password_reset_expired":       "This reset link has expired. Please request a new one",
  "password_reset_used":          "This reset link has already been used",
  "email_verification_sent":      "Verification email sent. Check your inbox",
  "email_verification_expired":   "This verification link has expired. Please request a new one",
  "email_verification_success":   "Email address verified",
  "totp_required":                "Two-factor authentication code required",
  "totp_invalid":                 "Invalid authenticator code",
  "totp_enabled":                 "Two-factor authentication enabled",
  "totp_disabled":                "Two-factor authentication disabled",
  "token_created":                "API token created. Copy it now — it will not be shown again",
  "token_revoked":                "Token revoked",
  "token_not_found":              "Token not found",
  "org_slug_invalid":             "Organization name must be 2-39 lowercase letters, digits, or hyphens",
  "org_slug_taken":               "That organization name is already taken",
  "org_not_found":                "Organization not found",
  "org_member_not_found":         "Member not found",
  "org_invite_expired":           "This invite has expired",
  "org_invite_accepted":          "Invite accepted. Welcome to the organization",
  "domain_invalid":               "Please enter a valid domain name (e.g. example.com)",
  "domain_taken":                 "That domain is already registered",
  "domain_not_verified":          "Domain ownership not yet verified",
  "domain_verify_success":        "Domain verified",
  "domain_verify_failed":         "DNS verification failed. Check the TXT record and try again"
}
```

---

## Step 14 — Tests

Create `src/handlers/{feature}_test.rs` (or `tests/{feature}_handler.rs` under the crate's `tests/` integration-test directory, matching whichever pattern the project already uses) alongside each handler. Drive the real router with `tower::ServiceExt::oneshot` so the middleware from Steps 6 and 7 runs exactly as it does in production.

Every handler test suite covers the same six categories: happy path, invalid input, auth failure, wrong credentials, rate limit, and (for token routes) scope check. The two suites below apply them to the most security-sensitive handlers — admin login and user login/register. Copy the same harness and the same six cases for every other handler in Step 8: swap the route, the body, and the seeded fixture; the structure does not change.

### Shared test harness (`tests/common/mod.rs`)

```rust
use axum::{
    body::Body,
    extract::ConnectInfo,
    http::{HeaderMap, Request, StatusCode},
    middleware,
    routing::{get, post},
    Router,
};
use serde_json::Value;
use std::{
    net::SocketAddr,
    sync::{
        atomic::{AtomicU8, Ordering},
        Arc,
    },
};
use tower::ServiceExt;

use {project_name}::config::Config;
use {project_name}::db::Db;
use {project_name}::handlers::{admin_auth, mfa, token, user_auth};
use {project_name}::middlewares::auth::{require_admin, require_scope, require_token, require_user};
use {project_name}::middlewares::rate_limit::rate_limit_for;
use {project_name}::state::AppState;

pub struct TestResponse {
    pub status: StatusCode,
    pub headers: HeaderMap,
    pub body: Value,
}

impl TestResponse {
    // set_cookie returns the first Set-Cookie header, if any.
    pub fn set_cookie(&self) -> Option<String> {
        self.headers
            .get(axum::http::header::SET_COOKIE)
            .and_then(|v| v.to_str().ok())
            .map(str::to_string)
    }
}

// test_state builds an AppState over a fresh in-memory database. Substitute the
// project's own connect/migrate entry points from Step 1 if they are named
// differently — everything else in these tests is unchanged.
pub async fn test_state() -> Arc<AppState> {
    let db = Db::connect("sqlite::memory:").await.expect("open test db");
    db.migrate().await.expect("apply schema");
    let mut cfg = Config::default();
    cfg.server.admin_path = "administration".to_string();
    // The Bearer challenge realm is the project name.
    cfg.server.name = "{project_name}".to_string();
    cfg.server.base_url = "https://test.local".to_string();
    cfg.server.auth.users.registration.mode = "open".to_string();
    Arc::new(AppState::for_tests(cfg, db))
}

// test_router mounts the routes under test with the same middleware stack and
// rate-limit keys Step 11 registers in production.
pub fn test_router(state: Arc<AppState>) -> Router {
    Router::new()
        .route(
            "/server/auth/login",
            post(admin_auth::login).layer(middleware::from_fn_with_state(
                state.clone(),
                rate_limit_for("server.auth.login", 5, 900),
            )),
        )
        .route(
            "/server/administration/{admin_username}/profile/security",
            get(mfa::admin_security)
                .layer(middleware::from_fn_with_state(state.clone(), require_admin)),
        )
        .route("/api/v1/server/auth/register", post(user_auth::register))
        // no route limiter here, so the account lockout is what answers
        .route("/api/v1/server/auth/login", post(admin_auth::login))
        .route(
            "/api/v1/users/tokens",
            post(token::create_token)
                .layer(middleware::from_fn(require_scope("write")))
                .layer(middleware::from_fn_with_state(state.clone(), require_token)),
        )
        .route(
            "/api/v1/users",
            get(user_auth::me)
                .layer(middleware::from_fn_with_state(state.clone(), require_user)),
        )
        .with_state(state)
}

// json_post builds a JSON request; `cookie` attaches a session when present.
pub fn json_post(path: &str, body: Value, cookie: Option<&str>) -> Request<Body> {
    let mut builder = Request::builder()
        .method("POST")
        .uri(path)
        .header(axum::http::header::CONTENT_TYPE, "application/json");
    if let Some(cookie) = cookie {
        builder = builder.header(axum::http::header::COOKIE, cookie);
    }
    builder.body(Body::from(body.to_string())).expect("build request")
}

pub fn get_request(path: &str, cookie: Option<&str>) -> Request<Body> {
    let mut builder = Request::builder().method("GET").uri(path);
    if let Some(cookie) = cookie {
        builder = builder.header(axum::http::header::COOKIE, cookie);
    }
    builder.body(Body::empty()).expect("build request")
}

// Each test runs on its own thread and gets its own client address, so the process-wide
// failed-authentication budget of one test never reaches another.
static NEXT_PEER: AtomicU8 = AtomicU8::new(1);
thread_local! {
    static PEER: u8 = NEXT_PEER.fetch_add(1, Ordering::Relaxed);
}

// call runs one request through the router. ConnectInfo is injected directly
// because oneshot bypasses into_make_service_with_connect_info.
pub async fn call(app: &Router, mut req: Request<Body>) -> TestResponse {
    req.extensions_mut()
        .insert(ConnectInfo(SocketAddr::from(([127, 0, 0, PEER.with(|p| *p)], 40000))));
    let res = app.clone().oneshot(req).await.expect("router call");
    let status = res.status();
    let headers = res.headers().clone();
    let bytes = axum::body::to_bytes(res.into_body(), 64 * 1024).await.expect("read body");
    let body = serde_json::from_slice(&bytes).unwrap_or(Value::Null);
    TestResponse { status, headers, body }
}
```

### Admin login suite (`tests/admin_auth_handler.rs`)

```rust
mod common;

use axum::{body::Body, http::{Request, StatusCode}};
use serde_json::json;

use common::{call, get_request, json_post, test_router, test_state};
use {project_name}::models::auth::hash_password;

// seed_admin inserts one admin with a known password.
async fn seed_admin(state: &{project_name}::state::AppState, username: &str, password: &str) {
    let hash = hash_password(password).expect("hash");
    let now = chrono::Utc::now().timestamp();
    state.db.create_admin(username, "admin@test.local", &hash, now).await.expect("seed admin");
}

#[tokio::test]
async fn admin_login_happy_path_sets_hardened_cookie() {
    let state = test_state().await;
    seed_admin(&state, "root", "correct-horse").await;
    let app = test_router(state);

    let res = call(
        &app,
        json_post(
            "/server/auth/login",
            json!({"username": "root", "password": "correct-horse"}),
            None,
        ),
    )
    .await;

    assert_eq!(res.status, StatusCode::OK);
    assert_eq!(res.body["ok"], json!(true));
    assert_eq!(res.body["data"]["username"], json!("root"));
    let cookie = res.set_cookie().expect("session cookie");
    assert!(cookie.starts_with("{internal_name}_admin_session="));
    assert!(cookie.contains("HttpOnly"));
    assert!(cookie.contains("Secure"));
    assert!(cookie.contains("SameSite=Strict"));
    assert!(cookie.contains("Path=/server;"));
}

#[tokio::test]
async fn admin_login_rejects_malformed_and_missing_fields() {
    let state = test_state().await;
    seed_admin(&state, "root", "correct-horse").await;
    let app = test_router(state);

    let cases = vec![
        ("malformed json", Body::from("{not json")),
        ("missing password", Body::from(json!({"username": "root"}).to_string())),
        ("wrong field types", Body::from(json!({"username": 1, "password": 2}).to_string())),
    ];
    for (name, body) in cases {
        let req = Request::builder()
            .method("POST")
            .uri("/server/auth/login")
            .header(axum::http::header::CONTENT_TYPE, "application/json")
            .body(body)
            .expect("build request");
        let res = call(&app, req).await;
        assert_eq!(res.status, StatusCode::BAD_REQUEST, "case: {name}");
    }
}

#[tokio::test]
async fn admin_profile_requires_authentication() {
    let state = test_state().await;
    let app = test_router(state);

    let no_cookie = call(&app, get_request("/server/administration/root/profile/security", None)).await;
    assert_eq!(no_cookie.status, StatusCode::UNAUTHORIZED);

    let bogus = call(
        &app,
        get_request("/server/administration/root/profile/security", Some("admin_session=deadbeef")),
    )
    .await;
    assert_eq!(bogus.status, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn admin_login_is_identical_for_unknown_user_and_wrong_password() {
    let state = test_state().await;
    seed_admin(&state, "root", "correct-horse").await;
    let app = test_router(state);

    let unknown = call(
        &app,
        json_post(
            "/server/auth/login",
            json!({"username": "nobody", "password": "correct-horse"}),
            None,
        ),
    )
    .await;
    let wrong = call(
        &app,
        json_post(
            "/server/auth/login",
            json!({"username": "root", "password": "wrong-password"}),
            None,
        ),
    )
    .await;

    assert_eq!(unknown.status, StatusCode::UNAUTHORIZED);
    assert_eq!(wrong.status, unknown.status);
    assert_eq!(wrong.body, unknown.body);
    assert_eq!(unknown.body["message"], json!("Invalid credentials"));
    assert!(unknown.set_cookie().is_none());
}

#[tokio::test]
async fn admin_login_rate_limits_after_five_attempts() {
    let state = test_state().await;
    seed_admin(&state, "throttled", "correct-horse").await;
    let app = test_router(state);

    // The limiter allows 5 per 900s; the sixth call is refused. The per-identifier budget is
    // process-wide, so this test signs in as a name no other test uses.
    for _ in 0..5 {
        let res = call(
            &app,
            json_post(
                "/server/auth/login",
                json!({"username": "throttled", "password": "wrong-password"}),
                None,
            ),
        )
        .await;
        assert_eq!(res.status, StatusCode::UNAUTHORIZED);
    }
    let limited = call(
        &app,
        json_post(
            "/server/auth/login",
            json!({"username": "throttled", "password": "correct-horse"}),
            None,
        ),
    )
    .await;
    assert_eq!(limited.status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(limited.body["error"], json!("RATE_LIMITED"));
    assert!(limited.headers.contains_key("Retry-After"));
}

#[tokio::test]
async fn token_route_rejects_token_without_required_scope() {
    let state = test_state().await;
    seed_admin(&state, "root", "correct-horse").await;
    let raw = seed_token(&state, "admin", 1, "read").await;
    let app = test_router(state);

    let res = call(&app, token_post(Some(format!("Bearer {raw}")), None)).await;

    assert_eq!(res.status, StatusCode::FORBIDDEN);
    assert_eq!(res.body["error"], json!("FORBIDDEN"));
    assert_eq!(
        res.headers.get("WWW-Authenticate").and_then(|v| v.to_str().ok()),
        Some("Bearer error=\"insufficient_scope\"")
    );
}

#[tokio::test]
async fn token_route_accepts_global_and_read_write_scopes() {
    let state = test_state().await;
    seed_admin(&state, "root", "correct-horse").await;
    let global = seed_token(&state, "admin", 1, "global").await;
    let rw = seed_token(&state, "admin", 1, "read-write").await;
    let app = test_router(state);

    let a = call(&app, token_post(Some(format!("Bearer {global}")), None)).await;
    assert_eq!(a.status, StatusCode::CREATED);
    // The raw token is `adm_` + 32 alphanumeric and is only ever shown here.
    let raw = a.body["data"]["token"].as_str().expect("raw token");
    assert!(raw.starts_with("adm_") && raw.len() == 36);
    assert!(raw[4..].chars().all(|c| c.is_ascii_alphanumeric()));
    assert_eq!(a.body["data"]["token_prefix"], json!(&raw[..8]));
    assert!(a.body["data"].get("token_hash").is_none());

    let b = call(&app, token_post(Some(format!("Bearer {rw}")), None)).await;
    assert_eq!(b.status, StatusCode::CREATED);
}

// Bearer is the ONLY accepted credential form: every other header, Basic auth and a
// `?token=` query parameter leave the request anonymous, and the 401 carries the
// RFC 6750 challenge.
#[tokio::test]
async fn token_route_accepts_only_the_bearer_form() {
    let state = test_state().await;
    seed_admin(&state, "root", "correct-horse").await;
    let raw = seed_token(&state, "admin", 1, "global").await;
    let app = test_router(state);

    for (name, req) in [
        ("no credential", token_post(None, None)),
        ("X-API-Key", token_post(None, Some(("X-API-Key", raw.clone())))),
        ("X-Auth-Token", token_post(None, Some(("X-Auth-Token", raw.clone())))),
        ("Basic", token_post(Some("Basic dXNlcjpwYXNz".to_string()), None)),
    ] {
        let res = call(&app, req).await;
        assert_eq!(res.status, StatusCode::UNAUTHORIZED, "case: {name}");
        assert_eq!(
            res.headers.get("WWW-Authenticate").and_then(|v| v.to_str().ok()),
            Some("Bearer realm=\"{project_name}\""),
            "case: {name}"
        );
    }

    let query = Request::builder()
        .method("POST")
        .uri(format!("/api/v1/users/tokens?token={raw}"))
        .header(axum::http::header::CONTENT_TYPE, "application/json")
        .body(Body::from(json!({"name": "ci"}).to_string()))
        .expect("build request");
    assert_eq!(call(&app, query).await.status, StatusCode::UNAUTHORIZED);

    let bad = call(&app, token_post(Some("Bearer adm_doesnotexist".to_string()), None)).await;
    assert_eq!(bad.status, StatusCode::UNAUTHORIZED);
    assert_eq!(
        bad.headers.get("WWW-Authenticate").and_then(|v| v.to_str().ok()),
        Some("Bearer realm=\"{project_name}\", error=\"invalid_token\"")
    );
}

// An agent-scope token is rejected on every non-agent route, and a prefix must match its holder.
#[tokio::test]
async fn token_route_rejects_agent_scope_and_prefix_mismatch() {
    let state = test_state().await;
    seed_admin(&state, "root", "correct-horse").await;
    let agent = seed_token(&state, "admin", 1, "agent").await;
    // Owned by a user but carrying the `adm_` prefix: the prefix does not match the holder.
    let wrong_holder = seed_token(&state, "user", 1, "global").await;
    let app = test_router(state);

    let a = call(&app, token_post(Some(format!("Bearer {agent}")), None)).await;
    assert_eq!(a.status, StatusCode::FORBIDDEN);
    assert_eq!(
        a.headers.get("WWW-Authenticate").and_then(|v| v.to_str().ok()),
        Some("Bearer error=\"insufficient_scope\"")
    );

    let b = call(&app, token_post(Some(format!("Bearer {wrong_holder}")), None)).await;
    assert_eq!(b.status, StatusCode::UNAUTHORIZED);
}

// Token names are unique per owner, so every request asks for its own.
fn unique_name() -> String {
    static NEXT: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(1);
    format!("ci-{}", NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed))
}

// token_post builds POST /api/v1/users/tokens with an optional Authorization value or one extra header.
fn token_post(authorization: Option<String>, extra: Option<(&str, String)>) -> Request<Body> {
    let mut builder = Request::builder()
        .method("POST")
        .uri("/api/v1/users/tokens")
        .header(axum::http::header::CONTENT_TYPE, "application/json");
    if let Some(value) = authorization {
        builder = builder.header(axum::http::header::AUTHORIZATION, value);
    }
    if let Some((name, value)) = extra {
        builder = builder.header(name, value);
    }
    builder
        .body(Body::from(json!({"name": unique_name(), "scope": "read"}).to_string()))
        .expect("build request")
}

// seed_token inserts an admin-owned token with the given scope and returns the raw value.
async fn seed_token(
    state: &{project_name}::state::AppState,
    owner_type: &str,
    owner_id: i64,
    scope: &str,
) -> String {
    use {project_name}::models::auth::new_token_raw;
    use {project_name}::models::token::{Token, TOKEN_PREFIX_ADMIN};

    let (raw, token_hash) = new_token_raw(TOKEN_PREFIX_ADMIN).expect("token");
    let token = Token {
        id: 0,
        owner_type: owner_type.to_string(),
        owner_id,
        name: format!("seed-{scope}"),
        token_hash,
        token_prefix: raw.chars().take(8).collect(),
        token_last4: raw[raw.len() - 4..].to_string(),
        scope: scope.to_string(),
        expires_at: None,
        last_used_at: None,
        created_at: chrono::Utc::now().timestamp(),
    };
    state.db.create_token(&token).await.expect("seed token");
    raw
}

// seed_user inserts one user with a known password.
async fn seed_user(state: &{project_name}::state::AppState, username: &str, password: &str) {
    let hash = hash_password(password).expect("hash");
    let now = chrono::Utc::now().timestamp();
    state
        .db
        .create_user(username, &format!("{username}@test.local"), &hash, now)
        .await
        .expect("seed user");
}

// One login serves both account types: admins land on the admin panel, users on /users,
// and `?redirect=` is honoured only for same-site paths.
#[tokio::test]
async fn shared_login_redirects_by_account_type() {
    let state = test_state().await;
    seed_admin(&state, "root", "correct-horse").await;
    seed_user(&state, "alice", "hunter2-hunter2").await;
    let app = test_router(state);

    let admin = call(
        &app,
        json_post("/server/auth/login", json!({"login": "root", "password": "correct-horse"}), None),
    )
    .await;
    assert_eq!(admin.status, StatusCode::OK);
    assert_eq!(admin.body["data"]["account_type"], json!("admin"));
    assert_eq!(admin.body["data"]["redirect"], json!("/server/administration"));
    assert!(admin.set_cookie().expect("cookie").starts_with("{internal_name}_admin_session="));

    let user = call(
        &app,
        json_post("/server/auth/login", json!({"login": "alice", "password": "hunter2-hunter2"}), None),
    )
    .await;
    assert_eq!(user.status, StatusCode::OK);
    assert_eq!(user.body["data"]["account_type"], json!("user"));
    assert_eq!(user.body["data"]["redirect"], json!("/users"));
    assert!(user.set_cookie().expect("cookie").starts_with("{internal_name}_user_session="));

    let same_site = call(
        &app,
        json_post(
            "/server/auth/login?redirect=/users/tokens",
            json!({"login": "alice", "password": "hunter2-hunter2"}),
            None,
        ),
    )
    .await;
    assert_eq!(same_site.body["data"]["redirect"], json!("/users/tokens"));

    let offsite = call(
        &app,
        json_post(
            "/server/auth/login?redirect=//evil.test",
            json!({"login": "alice", "password": "hunter2-hunter2"}),
            None,
        ),
    )
    .await;
    assert_eq!(offsite.body["data"]["redirect"], json!("/users"));
}
```

### User register/login suite (`tests/user_auth_handler.rs`)

```rust
mod common;

use axum::{body::Body, http::{Request, StatusCode}};
use serde_json::json;

use common::{call, get_request, json_post, test_router, test_state};
use {project_name}::handlers::response::session_cookie;
use {project_name}::models::auth::hash_password;

fn register_body(username: &str, email: &str, password: &str) -> serde_json::Value {
    json!({"username": username, "email": email, "password": password})
}

#[tokio::test]
async fn register_happy_path_creates_session() {
    let state = test_state().await;
    let app = test_router(state);

    let res = call(
        &app,
        json_post(
            "/api/v1/server/auth/register",
            register_body("alice", "alice@test.local", "hunter2-hunter2"),
            None,
        ),
    )
    .await;

    assert_eq!(res.status, StatusCode::CREATED);
    assert_eq!(res.body["ok"], json!(true));
    assert_eq!(res.body["data"]["username"], json!("alice"));
    let cookie = res.set_cookie().expect("session cookie");
    assert!(cookie.starts_with("{internal_name}_user_session="));
    assert!(cookie.contains("HttpOnly"));
    assert!(cookie.contains("Secure"));
    assert!(cookie.contains("SameSite=Strict"));
    assert!(cookie.contains("Path=/"));
}

#[tokio::test]
async fn login_locks_the_account_after_five_failures() {
    let state = test_state().await;
    let app = test_router(state);
    call(
        &app,
        json_post(
            "/api/v1/server/auth/register",
            register_body("locky", "locky@test.local", "hunter2-hunter2"),
            None,
        ),
    )
    .await;

    // the per-identifier rate budget is separate for the username and the email
    let attempts = ["locky", "locky", "locky", "locky", "locky@test.local"];
    for identifier in attempts {
        let body = json!({"identifier": identifier, "password": "wrong-password-here"});
        let res = call(&app, json_post("/api/v1/server/auth/login", body, None)).await;
        assert_eq!(res.status, StatusCode::UNAUTHORIZED);
    }
    let body = json!({"identifier": "locky@test.local", "password": "hunter2-hunter2"});
    let res = call(&app, json_post("/api/v1/server/auth/login", body, None)).await;
    assert_eq!(res.status, StatusCode::FORBIDDEN);
    assert_eq!(res.body["error"], json!("ACCOUNT_LOCKED"));
}

#[tokio::test]
async fn register_rejects_invalid_input() {
    let state = test_state().await;
    let app = test_router(state);

    // A reserved name (listed, digit-suffixed, or NFKC-folded) is answered exactly like a taken one.
    for name in ["admin", "root2", "\u{ff41}dmin"] {
        let res = call(
            &app,
            json_post(
                "/api/v1/server/auth/register",
                register_body(name, "reserved@test.local", "hunter2-hunter2"),
                None,
            ),
        )
        .await;
        assert_eq!(res.status, StatusCode::CONFLICT, "reserved: {name}");
        assert_eq!(res.body["error"], json!("CONFLICT"), "reserved: {name}");
        assert_eq!(res.body["message"], json!("That username is already taken"), "reserved: {name}");
    }

    let cases = vec![
        ("short password", register_body("bob", "bob@test.local", "short"), StatusCode::UNPROCESSABLE_ENTITY),
        ("bad email", register_body("bob", "not-an-email", "hunter2-hunter2"), StatusCode::UNPROCESSABLE_ENTITY),
        ("bad username", register_body("b", "bob@test.local", "hunter2-hunter2"), StatusCode::UNPROCESSABLE_ENTITY),
    ];
    for (name, body, expected) in cases {
        let res = call(&app, json_post("/api/v1/server/auth/register", body, None)).await;
        assert_eq!(res.status, expected, "case: {name}");
        assert_eq!(res.body["ok"], json!(false), "case: {name}");
    }

    let malformed = Request::builder()
        .method("POST")
        .uri("/api/v1/server/auth/register")
        .header(axum::http::header::CONTENT_TYPE, "application/json")
        .body(Body::from("{"))
        .expect("build request");
    assert_eq!(call(&app, malformed).await.status, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn register_rejects_taken_username_and_email() {
    let state = test_state().await;
    let app = test_router(state);

    let first = call(
        &app,
        json_post(
            "/api/v1/server/auth/register",
            register_body("carol", "carol@test.local", "hunter2-hunter2"),
            None,
        ),
    )
    .await;
    assert_eq!(first.status, StatusCode::CREATED);

    let dup_username = call(
        &app,
        json_post(
            "/api/v1/server/auth/register",
            register_body("carol", "other@test.local", "hunter2-hunter2"),
            None,
        ),
    )
    .await;
    assert_eq!(dup_username.status, StatusCode::CONFLICT);
    assert_eq!(dup_username.body["error"], json!("CONFLICT"));

    let dup_email = call(
        &app,
        json_post(
            "/api/v1/server/auth/register",
            register_body("carol2", "carol@test.local", "hunter2-hunter2"),
            None,
        ),
    )
    .await;
    assert_eq!(dup_email.status, StatusCode::CONFLICT);
    assert_eq!(dup_email.body["error"], json!("CONFLICT"));
}

#[tokio::test]
async fn user_login_happy_path_and_me_route() {
    let state = test_state().await;
    let hash = hash_password("hunter2-hunter2").expect("hash");
    let now = chrono::Utc::now().timestamp();
    state
        .db
        .create_user("dave", "dave@test.local", &hash, now)
        .await
        .expect("seed user");
    let app = test_router(state);

    let login = call(
        &app,
        json_post(
            "/server/auth/login",
            json!({"login": "dave@test.local", "password": "hunter2-hunter2"}),
            None,
        ),
    )
    .await;
    assert_eq!(login.status, StatusCode::OK);
    let cookie = login.set_cookie().expect("session cookie");
    let cookie_pair = cookie.split(';').next().expect("cookie pair").to_string();

    let me = call(&app, get_request("/api/v1/users", Some(&cookie_pair))).await;
    assert_eq!(me.status, StatusCode::OK);
    assert_eq!(me.body["data"]["username"], json!("dave"));
    // The hash must never be serialized to a client.
    assert!(me.body["data"].get("password_hash").is_none());
}

#[tokio::test]
async fn user_login_is_identical_for_unknown_user_and_wrong_password() {
    let state = test_state().await;
    let hash = hash_password("hunter2-hunter2").expect("hash");
    let now = chrono::Utc::now().timestamp();
    state
        .db
        .create_user("erin", "erin@test.local", &hash, now)
        .await
        .expect("seed user");
    let app = test_router(state);

    let unknown = call(
        &app,
        json_post(
            "/server/auth/login",
            json!({"login": "nobody@test.local", "password": "hunter2-hunter2"}),
            None,
        ),
    )
    .await;
    let wrong = call(
        &app,
        json_post(
            "/server/auth/login",
            json!({"login": "erin@test.local", "password": "wrong-password"}),
            None,
        ),
    )
    .await;

    assert_eq!(unknown.status, StatusCode::UNAUTHORIZED);
    assert_eq!(wrong.status, unknown.status);
    assert_eq!(wrong.body, unknown.body);
    assert_eq!(unknown.body["message"], json!("Invalid credentials"));
}

#[tokio::test]
async fn me_route_rejects_missing_and_expired_sessions() {
    let state = test_state().await;
    let app = test_router(state);

    let missing = call(&app, get_request("/api/v1/users", None)).await;
    assert_eq!(missing.status, StatusCode::UNAUTHORIZED);

    let stale = call(&app, get_request("/api/v1/users", Some("user_session=deadbeef"))).await;
    assert_eq!(stale.status, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn user_login_rate_limits_after_five_attempts() {
    let state = test_state().await;
    let app = test_router(state);

    for _ in 0..5 {
        let res = call(
            &app,
            json_post(
                "/server/auth/login",
                json!({"login": "throttled@test.local", "password": "wrong-password"}),
                None,
            ),
        )
        .await;
        assert_eq!(res.status, StatusCode::UNAUTHORIZED);
    }
    let limited = call(
        &app,
        json_post(
            "/server/auth/login",
            json!({"login": "throttled@test.local", "password": "wrong-password"}),
            None,
        ),
    )
    .await;
    assert_eq!(limited.status, StatusCode::TOO_MANY_REQUESTS);
    assert!(limited.headers.contains_key("Retry-After"));
}

// Pure unit check — the cookie builder every session path shares.
#[test]
fn session_cookie_carries_all_security_attributes() {
    let cookie = session_cookie("{internal_name}_user_session", "abc123", "/", 2592000);
    assert!(cookie.contains("user_session=abc123"));
    assert!(cookie.contains("Path=/"));
    assert!(cookie.contains("Max-Age=2592000"));
    assert!(cookie.contains("HttpOnly"));
    assert!(cookie.contains("Secure"));
    assert!(cookie.contains("SameSite=Strict"));
}

// The signed cookie, the cross-site check and the backend exemption.
#[tokio::test]
async fn csrf_checks_frontend_posts_only() {
    use axum::{middleware::from_fn, routing::post, Router};
    use tower::ServiceExt;
    use {project_name}::middlewares::auth::{csrf_double, CSRF_SECRET};

    CSRF_SECRET.get_or_init(|| (b"test-secret".to_vec(), None));
    let app = Router::new()
        .route("/server/x", post(|| async {}).get(|| async {}))
        .route("/api/v1/x", post(|| async {}))
        .layer(from_fn(csrf_double));
    let got = app.clone().oneshot(get_request("/server/x", None)).await.unwrap();
    let cookie = got.headers()["set-cookie"].to_str().unwrap().to_string();
    assert!(cookie.contains("SameSite=Lax") && !cookie.contains("Secure"));
    let value = cookie.split(';').next().unwrap().split_once('=').unwrap().1.to_string();
    let send = |path: &str, held: &str, field: &str, site: &str| {
        let req = Request::post(path)
            .header("cookie", format!("{project_name}_csrf={held}"))
            .header("x-csrf-token", field)
            .header("sec-fetch-site", site)
            .body(Body::empty())
            .unwrap();
        let app = app.clone();
        async move { app.oneshot(req).await.unwrap().status() }
    };
    assert_eq!(send("/server/x", &value, &value, "same-origin").await, StatusCode::OK);
    assert_eq!(send("/server/x", &value, "other", "none").await, StatusCode::FORBIDDEN);
    assert_eq!(send("/server/x", "forged", "forged", "none").await, StatusCode::FORBIDDEN);
    assert_eq!(send("/server/x", &value, &value, "cross-site").await, StatusCode::FORBIDDEN);
    assert_eq!(send("/api/v1/x", "", "", "cross-site").await, StatusCode::OK);
}
```

Private-registration mode is covered the same way: build a second `test_state()` with `cfg.server.auth.users.registration.mode = "private"`, post the same register body, and assert `StatusCode::NOT_FOUND`. Every remaining handler in Step 8 — invite, accept-invite, password change, password reset (forgot/reset), email verify, token list/revoke (assert a duplicate token name is `409 CONFLICT` and the raw token is `{prefix}{32 alphanumeric}`), org CRUD and membership, domain add/verify — gets its own file following this exact harness and the same six categories.

---

## Step 15 — Final checks

Subagents never run these commands (`no-subagent-gates.sh` blocks `make`, tests, and gates): report back and list the commands below for the main session to run.

```bash
# Compile check
make build

# Tests
make test

# Confirm no raw tokens in DB (sanity)
# Confirm no bcrypt crate usage for password storage (a legacy-hash verify-then-rehash path for stored legacy hashes is the only allowed use)
grep -rn -- "bcrypt::hash\|bcrypt::verify\|use bcrypt" "{project_dir}/src" 2>/dev/null | grep -v "_test"
# Should return nothing
```

---

## Step 16 — Update IDEA.md

After all code is written and `make build` passes, record the auth implementation as constraints in
`{project_dir}/IDEA.md`.

If `IDEA.md` does not exist, create it with the required three-section layout:

```markdown
## What this project is

{project_name} — {one-sentence description inferred from Cargo.toml and module names}

## Project variables

project_name: {project_name}
internal_name: {project_name}
internal_org: {org inferred from repo path, e.g. github.com/{org}/{project_name}}
fqdn: {fqdn; omit this line when not discoverable, never localhost}
data_dir: {data_dir}
db_dir: {db_dir}

## Constraints and non-negotiables
```

If `IDEA.md` already exists, read it first. Locate the `## Constraints and non-negotiables` section
(or add it if missing). Append a block — never overwrite existing constraints:

```markdown
### Auth (built by rust-auth-builder)

Features installed: {comma-separated list of selected features}

Non-negotiable rules — must not be changed or removed:
- Password hashing: Argon2id only (time=3, memory=64MiB, parallelism=4, keyLen=32)
- API token storage: SHA-256 hex hash only; raw token shown once then discarded
- All password/token equality checks use argon2's constant-time verifier or `subtle::ConstantTimeEq`
- Auth error responses: identical body ("Invalid credentials") for wrong password and no-such-user
- Dummy hash is always evaluated even when the user record is not found (timing defence)
- Every auth endpoint is rate-limited with a sliding-window per-IP limiter
- All SQL queries are parameterized via sqlx; no string concatenation in query construction
- Session cookies: HttpOnly + Secure + SameSite=Strict always set
- No new bcrypt, scrypt, MD5, or any SHA variant password hash (a legacy bcrypt hash is only verified, then rehashed to Argon2id)
```

---

## Step 17 — Update SPEC.md

After IDEA.md is written, open `{project_dir}/SPEC.md`. If it does not exist, create it (empty is
fine — SPEC.md is allowed to exist with no content until a rule override is needed).

Locate or create a section headed `## Auth overrides (rust-auth-builder)`. Write the following block,
replacing the feature list and PART numbers with what was actually built. The PART numbers come from
grepping `{project_dir}/AI.md` for headers that match auth, users, admin, tokens, orgs, or domains:

```bash
# Identify which PARTs in AI.md cover the built auth features
grep -n "^# PART" "{project_dir}/AI.md" | grep -iE -- "auth|admin|user|token|org|domain|session"
```

If AI.md does not exist or has no matching PART headers, omit the PART-lock section and write only
the rule overrides below.

Write to SPEC.md:

```markdown
## Auth overrides (rust-auth-builder)

Features installed: {comma-separated list}
PARTs locked (do not modify without re-running rust-auth-builder): {PART numbers found above, or "n/a"}

### Non-negotiable rules — these override AI.md

These rules were established when rust-auth-builder scaffolded auth for this project. They must not
be contradicted by AI.md updates or future template copies.

- Password hashing: **Argon2id only** — never a new bcrypt, scrypt, or MD5/SHA variant hash (a legacy bcrypt hash is only verified, then rehashed)
- Token storage: SHA-256 hex hash only; raw token is single-use and never stored or logged
- Equality: argon2's constant-time verifier or `subtle::ConstantTimeEq` on every hash or token comparison — no `==`
- Anti-enumeration: identical 401 body and always-hash-on-miss regardless of lookup result
- Rate limiting: sliding-window per-IP on every auth endpoint (see src/middlewares/rate_limit.rs)
- SQL: parameterized queries via sqlx everywhere — no string interpolation in any query
- Session cookies: HttpOnly + Secure + SameSite=Strict — no exceptions
- Scope: token endpoints enforce explicit scope list; missing scope → 403, not 401
```

SPEC.md wins over AI.md by convention. Writing these rules here means template re-copies of AI.md
cannot silently revert these security decisions.

---

## Rules

- **Argon2id only** — never a new bcrypt, scrypt, MD5/SHA hash for passwords (a legacy bcrypt hash is only verified, then rehashed) (time=3, mem=64MiB, parallelism=4)
- **SHA-256 for tokens** — store only hex hash; raw token shown once then discarded
- **Constant-time comparison** — argon2's verifier or `subtle::ConstantTimeEq` on every hash or token equality check
- **Identical auth error messages** — `"Invalid credentials"` for wrong password AND no such user
- **Always hash even on miss** — call `check_password(dummy_password_hash(), input)` even when user not found
- **Rate limit every auth endpoint** — use the defaults in Step 7; wire rate limiter before handler
- **Parameterized queries** — never string concatenation in SQL, anywhere (sqlx bind parameters only)
- **HttpOnly + Secure + SameSite=Strict** — on every session cookie
- **No partial implementation** — no stubs, no TODOs in logic, no calls to non-existent functions, no `unwrap()`/`panic!()` on fallible auth paths
- **Discover before creating** — check whether files already exist; extend rather than overwrite
- **Build order** — 1 → 3 → 2 → 4 → 5 (respect dependencies)
- **Self-contained** — this agent carries its complete spec; never read any external spec or template file
- **Always write IDEA.md and SPEC.md** — Steps 16 and 17 are mandatory; never skip them even if build or tests fail (record what was built regardless)
- **Append, never overwrite** — both IDEA.md and SPEC.md may already have content; add to them, do not replace existing sections
