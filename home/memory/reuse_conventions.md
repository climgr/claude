---
name: Reuse-before-creating conventions
description: search-before-write rules for variables/constants, functions, UI components, and host-level system configuration entries
type: user
---

# Reuse Before Creating

Before writing a new function, variable/constant, UI component, or system
configuration entry, search for an existing one that already covers the
need and reuse or extend it. Only create something new when nothing existing
fits.

## Variables/Constants ("search before write")

Before adding a value, enumerate every place it could already live (config
files, env files, code constants, docs — not just the one you thought of
first) and grep each one; only after all are checked and come up empty is
create/append allowed; replace in place if found in any of them.

## Functions

Grep for an existing function with the same or similar behavior (same
package/module, existing helpers/handlers/validators) before writing a new
one; two near-identical functions differing only by a hardcoded value should
be one function taking that value as a parameter.

## UI Components/Styling

Full rules, including the "everything must be styled, reuse existing
classes/tokens before writing new CSS" convention:
`~/.claude/memory/ui_ux_conventions.md`.

## System Configuration Entries (repos, services, jobs, rules)

Before adding or modifying a host-level config entry, search existing
config by the identifying value for that config's type, not by filename
alone:

- **Package-repo definition** (`/etc/yum.repos.d/*.repo`,
  `/etc/apt/sources.list.d/*`) — grep every existing repo file for the
  **URL/hostname** first, since a custom mirror can live under any filename
- **A service like fail2ban** (`/etc/fail2ban/jail.d/*`) — grep by the
  **jail/section name** or **service filename** it targets
- **A systemd unit or cron/timer entry** — check
  `systemctl list-unit-files`/existing crontabs for the **unit name or
  command** before adding a duplicate
- **A firewall rule** — check the live ruleset (see
  `~/.claude/memory/firewall_conventions.md`) for the **port/service name**
  before adding a redundant or conflicting one

Only create a new entry when the search comes up empty; edit the existing
entry in place otherwise.

## Whole-Topic Inventory ("search and read before every change")

A change to a rule, value, name, limit or behavior is never only the place the
task names. The same topic is stated in several places, and fixing one leaves
the rest contradicting it. Before the first edit:

1. **List the topic's terms** — the name, synonyms, file names and paths,
   numbers and limits, and the wording that states it ("only", "all", "one",
   "never more than").
2. **Grep each term across the whole project** — code, tests, docs, config,
   i18n catalogs, templates, examples, directory trees, checklists, CI and
   Makefile steps, rule files (`.claude/rules/*.md`), `IDEA.md`, `TODO.AI.md`
   — and the project spec.
3. **Read every hit in its section** and classify it: change, keep (with the
   reason) or reference.
4. **Change every place that states the rule**, then grep again; every
   remaining hit is a deliberate keep.
5. **Verify every claim of new text against its owner** — for each table, file,
   key, route, section, role, command or ordering the text names or relies on,
   grep its definition and confirm the property you assert (the store or file
   it lives in, who owns it, its type, which step runs first, what happens on a
   crash between two steps); never assume two things named in one sentence live
   together, and write no claim the definitions do not confirm.
6. **State the inventory** in the report: terms, hit counts, places kept and
   why.

This is the same topic, not a drive-by: places that merely look similar but
state a different rule stay untouched (Working-set discipline still applies).
Sibling copies of a rule (for example a `home/**` rule and its templates)
count as part of the topic.
