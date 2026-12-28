---
name: investigate
description: Investigate production incidents and debug issues in Monoscope. Use when asked to look into an error, find logs, search traces, check metrics, debug a service, investigate an anomaly, or understand what happened during an incident. Uses the hosted Monoscope MCP server (OAuth) when its tools are available, otherwise the `monoscope` CLI with MONOSCOPE_API_KEY and MONOSCOPE_PROJECT. For KQL query syntax, see the kql-reference skill.
allowed-tools: Bash
---

# Monoscope: Investigate

Search logs, inspect traces, check metrics and correlate events across services.

**Prefer the Monoscope MCP server** (`https://api.monoscope.tech/api/v1/mcp`). Sign-in is OAuth: the user picks one project, or all of them, on the consent page and every call runs with their role in that project (viewers are read-only). Clients may prefix the tool names, e.g. `mcp__monoscope__list_events` in Claude Code. If no Monoscope MCP tools are available, use the CLI section below.

**This skill is read-only.** Do not acknowledge issues, change monitors or create share links unless the user explicitly asks; then say exactly what will change (or become public) and get their confirmation first.

**Several projects.** If the tools include `list_projects`, every other tool requires `project` (a name or id): pass the one the user means, and ask if it is unclear. If the project is not listed, it may belong to another of their accounts: call `add_account` only when they agree, and give them the url and code it returns. With the CLI, use `-p <name>`; `monoscope projects list` shows them all.

## With the MCP server

Every query argument is KQL (see kql-reference). Time windows are `since` (`15m`, `1h`, `24h`, `7d`; default `1h`) or absolute ISO-8601 `from`/`to` — never filter on timestamp inside the KQL.

1. **Confirm the project**: `whoami` returns the project id, title and host.
2. **Orient**:
   - `find_error_patterns` `{limit: 10}` — top log patterns by current-hour count; the quickest "what is blowing up right now".
   - `list_facets` `{field: "resource.service.name", since: "24h"}` — services and other filter values that actually exist (`{field: [{value, count}]}`). Omit `field` for all faceted fields.
   - `get_schema` — every queryable field with type and examples. Do not invent field names.
   - Not sure how to phrase the filter? `search_events_nl` `{input: "failed payments in the last hour for checkout"}` returns a suggested KQL query and time range; run it with `search_events`.
3. **Search**: `list_events` `{query: "level == \"ERROR\"", service: "checkout-api", since: "1h", limit: 50}`. Returns `{cols, logsData, hasMore, traces}`: `cols` names the columns of each `logsData` row; `traces` holds the span trees. Add `include_attributes: true` for full attribute maps, `environment` to scope a deployment. Use `search_events` (same arguments in a `body` object) when the KQL is long.
4. **Inspect one event**: `get_event_context` `{event_id, timestamp}` — both from the same row's `id` and `timestamp` columns; the timestamp must be exact.
5. **Follow a trace**: there is no get-trace tool. Use `list_events` `{query: "context.trace_id == \"<trace-id>\""}` (the `traces` field holds the span tree), or `with_children: true` on a query that matches a span to get its descendants.
6. **Temporal context**: run `list_events` over a narrow absolute window (`from`/`to` a few minutes either side of the event), without a service filter to see what else broke.
7. **Metrics**: KQL with `summarize`.
   - Over logs/spans: `query_metrics` `{query: "level == \"ERROR\" | summarize count() by bin_auto(timestamp)", source: "spans", since: "2h"}`.
   - A single number (e.g. an SLO check): an ungrouped `summarize` with `data_type: "float"`.
   - OTel metrics: `list_metrics` `{search: "http.server"}` for exact names and types, then `query_metrics` `{query: "metrics | where metric_name == \"http.server.requests\" | summarize rate(value) by bin_auto(timestamp)"}`. Counters: `rate`/`increase`; gauges: `last`.
8. **Dashboards**: `list_dashboards`, then `get_dashboard_data` `{dashboard_id, since: "6h"}` runs every widget server-side and returns per-widget `value`, `rows` and `error`. Narrow with `widget` (id or slugified title) or `tab`. Report widgets that error or come back empty.
9. **Related issues and incidents**: `list_issues` `{status: "open", service: "checkout-api"}` (paginated: `{items, total_count, page, per_page, has_more}`, `page` is 0-based); `get_issue` for the stack trace and sample request; `analyze_issue` for an LLM diagnosis (costs one LLM call); `list_incidents` `{phase: "active"}` / `get_incident`. Acknowledging is covered by the triage skill.
10. **Share the evidence (only when the user asks)**: `create_share_link` `{body: {event_id, event_created_at, event_type: "log" | "span" | "request"}}` — id and timestamp from a `list_events` row. It makes that event publicly readable by anyone with the URL for 48 hours, so name the event and confirm before calling. Returns `{id, url}`.

No MCP equivalent: live tail, terminal charts, `--assert` exit codes. Use the CLI for those.

## Without the MCP server: CLI

### Setup

```bash
export MONOSCOPE_API_KEY=<your-api-key>
export MONOSCOPE_PROJECT=<project-name-or-uuid>
# Optional: point at a self-hosted/dev server for testing
export MONOSCOPE_API_URL=http://localhost:8080
```

Verify with: `monoscope auth status` (when piped this returns
`{authenticated, method, api_url, project}` JSON — `monoscope auth status | jq -r .authenticated`).

Output format is auto-detected from stdout: TTY → table, pipe/redirect → JSON —
so invocations from this skill already get JSON. Force a format with the global
`--json`, `--yaml`, or `--table` flags (precedence `--json` > `--yaml` > `--table`).

### The full pipeline (TL;DR)

Search and resource commands emit stable JSON envelopes, so you can chain discovery →
search → context without manual munging. Follow this shape unless the user's
question requires a different ordering:

```bash
# 1. Discover. Facets are precomputed top-N values per field — cheaper than
#    running `summarize count() by ...` and tells you which equality checks
#    will actually match data.
SVC=$(monoscope facets resource.service.name --top 1 \
        | jq -r '.["resource.service.name"][0].value')

# 2. Search. Use --first --id-only when you only need the first event id to
#    chain into another command.
ID=$(monoscope logs search 'severity.text=="error"' \
        --service "$SVC" --first --id-only)

# 3. Context. Pull the surrounding window with --summary for a per-trace
#    breakdown — answers "which other services were affected at the same time?".
monoscope events context --window 5m --summary \
  --at "$(monoscope events get "$ID" | jq -r '.events[0].timestamp')" \
  | jq '.traces | sort_by(-.error_count) | .[0:3]'

# 4. Related issues (acknowledging them is the triage skill's job).
monoscope issues list --service "$SVC" --status open | jq -r '.data[] | [.id, .title] | @tsv'
```

#### Output envelopes

| Command | Shape |
|---|---|
| `facets [FIELD]` | `{<field_path>: [{value, count}, ...]}` |
| `events search`, `events get` (and `logs`/`traces`) | `{events: [...], count, has_more, cursor}` |
| `events context --summary` | `{events, count, traces: [{trace_id, services, span_count, error_count}]}` |
| `issues list`, `monitors list`, ... | `{data: [...], pagination: {has_more, total, cursor, page, per_page}}` |
| `auth status` (piped or `--json`) | `{authenticated, method, api_url, project}` |

Use `.events[]` for event-shaped responses and `.data[]` for resource lists —
**not** `.items[]` (legacy shape; the CLI normalises it to `.data`).

#### 1. Orient — discover active services and schema

Before searching, understand what's running and what fields are available:

```bash
# See which services reported activity recently
monoscope services list --since 24h

# Discover available telemetry fields for this project. The full schema is
# large — narrow with --search and --limit so you don't dump 600 fields into
# context.
monoscope schema --search service --limit 20
monoscope schema --search http
monoscope schema --json | jq '.fields | keys[]' | head -50

# Discover what *values* exist for those fields (precomputed, fast).
# Far cheaper than running `summarize count() by ...` yourself — and
# answers "what services / severities / status codes does this project
# actually have?" in one round-trip.
monoscope facets                                      # all faceted fields
monoscope facets resource.service.name --top 10       # top services
monoscope facets attributes.http.response.status_code  # which 4xx/5xx?
```

Note: `.fields` is an **object** keyed by field name, not an array — use
`jq '.fields | keys[]'` (not `.fields[]`).

Use `facets` *before* writing a KQL query — it tells you which equality
checks will actually match data. If `severity.text` only ever has `"INFO"`
and `"ERROR"` in this project, don't waste a query on `=="DEBUG"`.

#### 2. Search logs

Use a positive `--limit`; zero and negative values are rejected.

Use KQL queries. The query argument is positional. KQL uses `==`/`!=` (not
Lucene `:`); `--service` and `--level` are shorthands that expand to
`resource.service.name=="X"` and `severity.text=="Y"`:

```bash
# Recent errors across all services
monoscope logs search 'severity.text=="error"' --since 1h
# or equivalently:
monoscope logs search "" --since 1h --level error

# Errors in a specific service
monoscope logs search 'body has "payment failed"' --service checkout-api --since 2h

# Time-bounded window
monoscope logs search 'body has "timeout"' --from 2026-04-15T10:00:00Z --to 2026-04-15T11:00:00Z

# Limit results and pipe to jq. The JSON envelope is stable:
#   {events: [{id, timestamp, service, summary, ...}], count, has_more, cursor}
monoscope logs search 'attributes.exception.type != null' --since 30m --limit 50 \
  | jq '.events[] | {id, service: .["resource.service.name"], summary}'

# Pagination: feed cursor back in
CURSOR=$(monoscope logs search "" --since 1h --limit 100 | jq -r .cursor)
monoscope logs search "" --since 1h --limit 100 --cursor "$CURSOR"
```

**Pipeline shortcut** — when you only need one event id to chain into another
command, use `--first --id-only`:

```bash
ID=$(monoscope logs search 'severity.text=="error"' --since 30m --first --id-only)
monoscope events get "$ID"
```

#### 3. Inspect a specific trace

If you have a trace ID or event ID from a log entry:

```bash
# Every span of the trace. Piped (as here) this is JSON; on a terminal it draws
# a waterfall — one row per span, indented by depth, bar sized by duration.
monoscope traces get <trace-id> --tree

# Get a single event
monoscope events get <event-id>
```

To find the slow span programmatically, sort the spans by duration rather than
reading the waterfall:

```bash
monoscope traces get <trace-id> --tree \
  | jq -r '.events[] | [.duration, .service, .span_name] | @tsv' \
  | sort -rn | head -5
```

#### 4. Get temporal context

Understand what was happening around a specific moment:

```bash
# Five-minute window centered on the timestamp (2m30s on either side)
monoscope events context --at 2026-04-15T10:34:22Z --service checkout-api --window 5m

# Wider window across all services
monoscope events context --at 2026-04-15T10:34:22Z --window 15m

# **Best for triage**: --summary adds a per-trace breakdown
# {events: [...], traces: [{trace_id, services, span_count, error_count}, ...]}
monoscope events context --at 2026-04-15T10:34:22Z --window 10m --summary \
  | jq '.traces | sort_by(-.error_count) | .[0:5]'
```

#### 5. Live tail (if the issue is ongoing)

```bash
# Follow a service
monoscope logs tail --service payment-api

# Errors only
monoscope logs tail --service payment-api --level error

# Substring filter over message, span name and service
monoscope logs tail --grep "connection refused"

# Show the last 15 minutes first, then follow — the usual incident opener
monoscope logs tail --service payment-api --since 15m

# key=value output, easy to grep or feed to another tool
monoscope logs tail --format logfmt
```

`tail` never terminates. When running it from a tool call, always bound it —
`timeout 60 monoscope logs tail ...` — or you will hang the session. For a
one-shot look at recent activity prefer `logs search --since 5m`.

#### 6. Check metrics

The expression is the same KQL dialect as search (see kql-reference) — a
filter piped into `summarize`. A summarize **without** a `by` clause returns a
single scalar, which is what `--assert` evaluates. Grouped or empty results
cannot establish that a threshold passed; use an ungrouped scalar for CI gates:

```bash
# Error count in the last hour (scalar)
monoscope metrics query 'severity.text == "ERROR" | summarize count()' --since 1h

# p99 latency by service
monoscope metrics query '| summarize percentile(duration, 99) by resource.service.name' --since 1h

# SLO gate — exits non-zero when the assertion fails (use in CI / runbooks)
monoscope metrics query 'severity.text == "ERROR" | summarize count()' --since 30m --assert "< 100"

# Draw it. On a terminal this is a real chart (braille line plot with axes);
# piped, it is the underlying JSON.
monoscope chart '| summarize count() by bin_auto(timestamp)' --since 2h

# OTel/Prometheus metrics: counters as a per-second rate, gauges as their newest value
monoscope chart 'metrics | where metric_name == "http.server.requests" | summarize rate(value) by bin_auto(timestamp), resource.service.name' --source metrics --since 2h
monoscope chart 'metrics | where metric_name == "process.memory.usage" | summarize last(value) by bin_auto(timestamp)' --source metrics
```

For counters use `rate(value)`/`increase(value)` — never `sum(value)` or
`range(value)`, which read running totals (see kql-reference).

#### 6b. Read a dashboard

A project's dashboards already encode what its owners consider worth watching,
which is usually a better starting point than inventing queries:

```bash
# What dashboards exist
monoscope dashboards list | jq -r '.data[] | [.id, .title] | @tsv'

# Every widget's resolved data in one request — no per-widget round trips.
# Widgets carry: title, w_type, unit, headers, rows (numeric), text_rows,
# stats {min,max,mean,sum,count}, value (stats widgets) and error.
monoscope dashboards render <dashboard-id> --since 6h \
  | jq -r '.widgets[] | select(.stats) | [.title, .stats.max, .stats.mean] | @tsv'

# Anything broken or empty on the dashboard is worth saying out loud
monoscope dashboards render <dashboard-id> --json \
  | jq -r '.widgets[] | select(.error) | "\(.title): \(.error)"'

# One widget, a different window, with a dashboard variable bound
monoscope dashboards render <id> --widget p95-latency --since 24h --var service=checkout
```

Use `--tab <slug>` for multi-tab dashboards; `.tabs` in the JSON lists them.

#### 7. Check for related issues

The CLI normalises every list response to `{data: [...], pagination: {...}}`,
so use `.data[]` (not `.items[]`) when piping to jq:

```bash
# Open issues for the service
monoscope issues list --status open --service checkout-api \
  | jq '.data[] | {id, title, severity, service}'

# Pagination metadata is in `.pagination`
monoscope issues list --status open | jq '.pagination'

# Get full details on a specific issue
monoscope issues get <issue-id>
```

#### 8. Inspect outgoing requests when debugging

`--debug` (or `MONOSCOPE_DEBUG=1`) prints every outgoing request to stderr — useful
when a 4xx surprises you:

```bash
monoscope --debug events search 'severity.text=="error"' --since 1h --limit 1 2>&1 | head
```

Server-side validation errors (KQL parse errors, bad params) are surfaced
verbatim from the response body — including line/column markers — so a 400
will tell you what to fix.

#### 9. Share the smoking gun (only when the user asks)

A share link makes the event publicly viewable for 48 hours without an account,
so create one only on request, after confirming which event:

```bash
TS=$(monoscope events get "$ID" | jq -r '.events[0].timestamp')
monoscope share-link create --event-id "$ID" --created-at "$TS" --type span
# → {id, url} — the url is publicly viewable for 48 hours
```

## Output

After investigation, produce a structured summary:

1. **What was searched** — time range, services, queries used
2. **What was found** — key log lines, error patterns, affected trace IDs
3. **Metrics state** — error rate, latency, any SLO breaches
4. **Likely cause** — hypothesis based on evidence
5. **Recommended action** — fix, escalate, or monitor
6. **Key event** — its id and timestamp; offer a share link (`create_share_link` /
   `share-link create`) rather than creating one unasked

## Guidelines

- Always time-bound searches (`since`, or `--since` on the CLI) rather than open-ended queries
- Find field names with `get_schema` / `monoscope schema` and values with `list_facets` / `monoscope facets` before writing KQL
- When a trace ID appears in logs, pull the whole trace (`context.trace_id` query, or `traces get --tree`)
- If the issue is ongoing, `monoscope logs tail` gives a live view (CLI only); use `--grep` to reduce noise
- Check metrics alongside logs — a spike in error rate often pinpoints the blast radius
