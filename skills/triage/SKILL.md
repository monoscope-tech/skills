---
name: triage
description: Triage open issues, log patterns, and alert monitors in Monoscope. Use when asked to do an on-call sweep, review alerts, acknowledge issues, silence noisy monitors, bulk-dismiss log patterns, or clear the alert queue. Uses the hosted Monoscope MCP server (OAuth) when its tools are available, otherwise the `monoscope` CLI with MONOSCOPE_API_KEY and MONOSCOPE_PROJECT.
allowed-tools: Bash
---

# Monoscope: Triage

Sweep open issues, noisy log patterns and misfiring monitors — acknowledging, archiving, muting or resolving as appropriate.

**Prefer the Monoscope MCP server** (`https://api.monoscope.tech/api/v1/mcp`). Sign-in is OAuth: the user picks one project, or all of them, on the consent page and every call runs with their role in that project — viewers are read-only, so write tools fail for them. Clients may prefix the tool names, e.g. `mcp__monoscope__list_issues` in Claude Code. If no Monoscope MCP tools are available, use the CLI section below. The investigate skill covers searching and diagnosis; this one covers the disposition.

**Changes need confirmation.** Listing and reading are free. Before any ack, archive, merge, mute, resolve, toggle or bulk action (MCP or CLI), act only on what the user asked for: list exactly which issues, patterns or monitors will change and how, and get the user's confirmation before calling it.

**Several projects.** If the tools include `list_projects`, every other tool requires `project` (a name or id): pass the one the user means, and ask if it is unclear. If the project is not listed, it may belong to another of their accounts: call `add_account` only when they agree, and give them the url and code it returns. With the CLI, use `-p <name>`; `monoscope projects list` shows them all.

## With the MCP server

Start with `whoami` to confirm which project you are acting on.

### 1. Issues

- `list_issues` `{status: "open", service: "payment-api", type: "runtime_exception", per_page: 100}` — returns `{items, total_count, page, per_page, has_more}`; `page` is 0-based. Check `has_more` before treating a page as the whole queue. `status` is `open` (default), `acknowledged`, `archived` or `all`.
- `get_issue` `{issue_id}` — stack trace, sample request, recommended action, activity history. `analyze_issue` `{issue_id}` adds an LLM diagnosis (costs one LLM call).
- `list_incidents` `{phase: "active"}` — what is firing now; each links an `issue_id`.
- Act on one: `ack_issue` `{issue_id, duration_minutes: 120}` (omit the duration to stay acknowledged until it regresses), `archive_issue` `{issue_id}`. Undo with `unack_issue` / `unarchive_issue`.
- Act on many: `bulk_issues` `{body: {action: "acknowledge", ids: [...]}}`. Actions: `acknowledge`, `unacknowledge`, `archive`, `unarchive`, `merge` (folds duplicates into the earliest-seen issue; pass `reason`, the shared root cause), `unmerge`. Returns `{succeeded, failed: [{id, error}]}` — report any failures.

### 2. Log patterns

- `list_log_patterns` `{per_page: 50}` — template, occurrence count, level, service, state. `get_log_pattern` `{pattern_id}` (numeric id) for a sample message.
- `ack_log_pattern` `{pattern_id}`, or `bulk_log_patterns` `{body: {action: "acknowledge" | "ignore", ids: [1, 2, 3]}}`.

### 3. Monitors

- `list_monitors` (not paginated) shows query, thresholds, last triggered, muted and active state; `get_monitor` `{monitor_id}` for one.
- `mute_monitor` `{monitor_id, duration_minutes: 30}` — keeps evaluating, silences notifications. Omitting `duration_minutes` mutes indefinitely, so always pass it. Undo with `unmute_monitor`.
- `resolve_monitor` `{monitor_id}` — clears the current alert once the condition is gone.
- `toggle_monitor_active` `{monitor_id}` — stops evaluation entirely (call again to reactivate).
- `bulk_monitors` `{body: {action, ids, duration_minutes}}` — `mute`, `unmute`, `resolve`, `activate`, `deactivate`, `delete` (permanent; avoid during triage).

### 4. Endpoints (optional)

`list_endpoints` `{search: "/payments"}` and `get_endpoint` `{endpoint_id}` when triage involves endpoint-level anomalies.

Before a bulk action, show the target ids with their titles and wait for the user's go-ahead. To create or edit monitors, use the manage skill. Annotating the timeline (`send-event`) is CLI only.

## Without the MCP server: CLI

### Setup

```bash
export MONOSCOPE_API_KEY=<your-api-key>
export MONOSCOPE_PROJECT=<project-name-or-uuid>
# Optional: target a self-hosted/dev server
export MONOSCOPE_API_URL=http://localhost:8080
```

Verify with: `monoscope auth status` (when piped or run with `--json` this returns
`{authenticated, method, api_url, project}` JSON).

Resource list commands return a uniform envelope — `{data: [...], pagination: {has_more, total, cursor, page, per_page}}`.
Use `.data[]` in jq pipelines. Check `.pagination.has_more` before treating a
page as the full queue; issues, endpoints, and log patterns accept `--page` and
`--per-page`. A bulk action affects only the IDs supplied.

#### Output envelopes

| Command | Shape |
|---|---|
| `facets [FIELD]` | `{<field_path>: [{value, count}, ...]}` |
| `issues list`, `monitors list`, ... | `{data: [...], pagination: {has_more, total, cursor, page, per_page}}` |
| `events search` (and `logs`/`traces`) | `{events: [...], count, has_more, cursor}` |

For triage specifically the chain is **discover → list → bulk-act**:

```bash
# Discover what services have open issues, then (once the user confirms the list)
# bulk-acknowledge the noisiest one.
SVC=$(monoscope facets resource.service.name --top 1 \
        | jq -r '.["resource.service.name"][0].value')

IDS=$(monoscope issues list --status open --service "$SVC" \
        | jq -r '.data[].id' | paste -sd, -)

monoscope issues bulk acknowledge --ids "$IDS"
```

#### 1. Review open issues

```bash
# All open issues — uniform envelope: {data: [...], pagination: {...}}
monoscope issues list --status open | jq '.data[] | {id, title, severity, service}'

# Count and pagination state
monoscope issues list --status open | jq '{count: (.data | length), has_more: .pagination.has_more, total: .pagination.total}'

# Filter by service or type
monoscope issues list --status open --service payment-api
monoscope issues list --status open --type runtime_exception

# Get full detail on a specific issue
monoscope issues get <issue-id>
```

**Disposition options:**
- **Acknowledge** — you've seen it and are working on it
- **Archive** — not actionable, resolved externally, or won't fix

```bash
monoscope issues ack <issue-id>
monoscope issues archive <issue-id>

# Bulk operations (comma-separated IDs)
monoscope issues bulk acknowledge --ids id1,id2,id3
monoscope issues bulk archive --ids id4,id5
```

#### 2. Review log patterns

Log patterns are automatically extracted recurring patterns in your logs. Noisy or expected patterns should be acknowledged or ignored:

```bash
# List patterns (most frequent first) — same {data, pagination} envelope
monoscope log-patterns list --per-page 50 | jq '.data[] | {id, frequency: .occurrence_count, service: .service_name, level: .log_level}'

# Inspect a specific pattern
monoscope log-patterns get <pattern-id>

# Acknowledge (mark as seen/known)
monoscope log-patterns ack <pattern-id>

# Bulk acknowledge or ignore
monoscope log-patterns bulk ack --ids 1,2,3
monoscope log-patterns bulk ignore --ids 4,5,6
```

#### 3. Review monitors and alerts

```bash
# See all monitors and their current state
monoscope monitors list

# Check a specific monitor
monoscope monitors get <monitor-id>
```

**Mute a flapping monitor:**

```bash
# Mute for 30 minutes while investigating
monoscope monitors mute <monitor-id> --for 30

# Mute multiple monitors
monoscope monitors bulk mute --ids id1,id2 --duration 60

# Unmute when resolved
monoscope monitors unmute <monitor-id>
```

**Resolve a firing monitor:**

```bash
monoscope monitors resolve <monitor-id>
```

**Disable a monitor that's no longer relevant:**

```bash
monoscope monitors toggle-active <monitor-id>
```

**Bulk actions on monitors:**

```bash
# Bulk resolve, activate, deactivate, mute, or unmute
monoscope monitors bulk resolve --ids id1,id2,id3
monoscope monitors bulk deactivate --ids id4,id5
```

#### 4. Review API endpoints (optional)

If triage involves endpoint-level anomalies:

```bash
monoscope endpoints list --search '/payments' | jq '.data[]'
monoscope endpoints get <endpoint-id>
```

#### 5. Verify before mutating in bulk

Before changing lots of issues at once, verify the IDs by piping through `jq`.
Prefer `--first`/`--id-only` on `events search` when chaining lookups:

```bash
# Preview what you're about to acknowledge
monoscope issues list --status open --service legacy-billing \
  | jq -r '.data[] | "\(.id)\t\(.title)"'

# Then, after the user confirms, bulk-acknowledge
IDS=$(monoscope issues list --status open --service legacy-billing | jq -r '.data[].id' | paste -sd, -)
monoscope issues bulk acknowledge --ids "$IDS"
```

`--debug` (or `MONOSCOPE_DEBUG=1`) prints the outgoing request URL — use it when
the result of a bulk action is surprising.

#### 6. Mark mitigations on the timeline

`send-event` writes a real event into the project — when the user wants it, use it to annotate what
you actioned, so the incident timeline shows the mitigation next to the
symptoms:

```bash
monoscope send-event -m "muted checkout-api error monitor for 30m, deploying fix" \
  --service on-call -t incident:inc-2026-0611
```

To **create or modify** monitors (not just mute/resolve them), use the
`manage` skill — monitors-as-code with `monitors apply`.

## Output

After triage, produce a structured summary:

1. **Issues** — count reviewed, how many acknowledged vs archived, any that need follow-up
2. **Log patterns** — patterns silenced or acknowledged, any new patterns worth investigating
3. **Monitors** — muted/resolved/toggled, and why
4. **Needs human review** — anything too complex or ambiguous to action automatically

## Guidelines

- **Acknowledge** issues you're actively working; **archive** those that are resolved or noise
- **Ignore** log patterns that are expected background noise (health checks, periodic jobs); **ack** known issues being tracked
- Only **mute** a monitor with a time limit (`duration_minutes`, or `--for N` on the CLI) — never silence indefinitely without a reason
- **Resolve** a monitor only when you've confirmed the underlying condition is gone
- Bulk operations suit clear-cut cases once the user has confirmed the list; use single operations for anything ambiguous
- Always produce a triage summary so the team knows what was actioned
