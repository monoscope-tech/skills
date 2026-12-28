---
name: manage
description: Create and manage Monoscope alert monitors and dashboards as code. Use when asked to set up an alert ("alert me when..."), create or edit a dashboard, add a widget, or keep monitors/dashboards in version control (GitOps). Uses the hosted Monoscope MCP server (OAuth) when its tools are available, otherwise the `monoscope` CLI with MONOSCOPE_API_KEY and MONOSCOPE_PROJECT. For KQL query syntax, see the kql-reference skill.
allowed-tools: Bash, Read, Write, Edit
---

# Monoscope: Manage monitors & dashboards as code

**Prefer the Monoscope MCP server** (`https://api.monoscope.tech/api/v1/mcp`). Sign-in is OAuth: the user picks one project, or all of them, on the consent page and every call runs with their role in that project — viewers are read-only, so these write tools fail for them. Clients may prefix the tool names, e.g. `mcp__monoscope__apply_monitor` in Claude Code. If no Monoscope MCP tools are available, use the CLI section below.

**Changes need confirmation.** Reading and exporting are free. Before any create, apply, update, patch or delete (MCP or CLI), show the user the exact definition or diff you will send and which resource it affects, and get their confirmation. Make only the changes they asked for.

Both resources follow the same as-code loop: export the applyable document, edit it, apply it. Apply is an upsert — **monitors key on `title`, dashboards on `file_path`** — so re-applying updates the same resource, and changing the key creates a new one.

**Several projects.** If the tools include `list_projects`, every other tool requires `project` (a name or id): pass the one the user means, and ask if it is unclear. If the project is not listed, it may belong to another of their accounts: call `add_account` only when they agree, and give them the url and code it returns. With the CLI, use `-p <name>`; `monoscope projects list` shows them all.

## With the MCP server

Start with `whoami` to confirm which project you are changing.

### Monitors

A monitor runs a KQL query on a schedule and fires when its value crosses `alert_threshold` (`trigger_less_than: true` inverts). Check the query returns data first: `query_metrics` `{query: "<filter> | summarize count()", source: "spans", since: "1h", data_type: "float"}` (fields from `get_schema`, values from `list_facets`).

- Create or update by title: `apply_monitor` `{body: {title: "High error rate on checkout", query: "resource.service.name == \"checkout\" and level == \"ERROR\" | summarize count()", alert_threshold: 10, trigger_less_than: false, check_interval_mins: 5, time_window_mins: 15, emails: [], slack_channels: [], teams: []}}`. Optional: `warning_threshold`, `severity`, `subject`, `message`, `service`, `environment`, `active`. `teams` are team UUIDs from `list_teams`.
- Round-trip an existing one: `get_monitor_yaml` `{monitor_id}` returns `{title, severity, condition, evaluation, notify}`; edit it and pass it as the `body` of `apply_monitor` (or `update_monitor`).
- Change a few fields: `patch_monitor` `{monitor_id, body: {alert_threshold: 50}}`. `update_monitor` replaces the whole definition and clears omitted optional fields. `create_monitor` always creates a new one.
- `list_monitors` / `get_monitor` to verify; `delete_monitor` is permanent. Silencing (`mute_monitor`, `toggle_monitor_active`) belongs to the triage skill.

### Dashboards

- Create or update by file_path: `apply_dashboard` `{body: {file_path: "dashboards/checkout.yaml", title: "Checkout overview", schema: {widgets: [{type: "timeseries", title: "Errors", query: "level == \"ERROR\" | summarize count() by bin_auto(timestamp)"}]}}}`. It replaces the title, schema and tags of the dashboard with that `file_path`.
- Round-trip: `get_dashboard_yaml` `{dashboard_id}` → edit → `apply_dashboard`. The schema is large; edit the export rather than writing it from scratch.
- One widget: `upsert_dashboard_widget` `{dashboard_id, body: {id, type, title, query, unit, layout: {x, y, w, h}}}` — set `id` to replace an existing widget; others are unchanged. Widget types include `timeseries`, `timeseries_line`, `stat`, `table`, `logs`, `top_list`. `delete_dashboard_widget` removes one; `reorder_dashboard_widgets` moves/resizes.
- Other: `get_dashboard` (definition), `patch_dashboard`, `duplicate_dashboard`, `star_dashboard`, `delete_dashboard` (permanent — export the YAML first).
- **Verify by rendering, not by re-reading**: `get_dashboard_data` `{dashboard_id, since: "1h"}` runs every widget's query and returns per-widget `value`, `rows` and `error`. Report any widget with an `error` or no rows.

If the user wants the definitions in their repo, write the exported documents as YAML files there (e.g. `observability/monitors/`) and apply them with the CLI from CI.

## Without the MCP server: CLI

```bash
export MONOSCOPE_API_KEY=<your-api-key>
export MONOSCOPE_PROJECT=<project-name-or-uuid>
```

YAML is the user-facing format (JSON is accepted):

```bash
monoscope <resource> yaml <id> > thing.yaml   # dump the applyable shape
$EDITOR thing.yaml                            # edit
monoscope <resource> apply thing.yaml         # upsert (idempotent)
```

`apply` accepts a file or a directory of `.yaml`/`.yml`/`.json` files and is
**idempotent**: monitors upsert by `title`, dashboards by `file_path`.
Re-applying updates the same resource; it can change update timestamps even
when the configuration is unchanged.

### Monitors (alerts)

When the user says "alert me when X", write a monitor YAML and apply it.
The `query` is KQL (see kql-reference); the monitor fires when the query's
scalar value crosses `alert_threshold` (`trigger_less_than: true` inverts).

```yaml
# alert.yaml — minimal required fields
title: High error rate on checkout
query: 'resource.service.name == "checkout" and severity.text == "ERROR"'
alert_threshold: 10        # events per time window
trigger_less_than: false
check_interval_mins: 5
time_window_mins: 15
emails: []                 # notification targets
slack_channels: []
teams: []
```

Optional fields (all omittable): `severity` (`error` default), `subject`,
`message`, `warning_threshold`, `threshold_sustained_for_mins`,
`notify_after_mins`, `stop_after_count`, `email_all`, `visualization_type`,
`alert_recovery_threshold`, `warning_recovery_threshold`, `active`.

```bash
monoscope monitors apply alert.yaml      # create or update (keyed by title)
monoscope monitors apply monitors/       # apply a whole directory
monoscope monitors yaml <id>             # dump in exactly this shape
monoscope monitors list
monoscope monitors mute <id> --for 30    # triage ops — see the triage skill
monoscope monitors delete <id>
```

`monitors yaml` emits the applyable input shape (not the full API row), so
dump → apply round-trips cleanly.

### Dashboards

```yaml
# dash.yaml — create a dashboard shell, then manage widgets
title: Checkout overview
file_path: dashboards/checkout.yaml   # the apply natural key — always set it
```

```bash
monoscope dashboards create dash.yaml
monoscope dashboards yaml <id> > dash.yaml   # full dump incl. widget schema
monoscope dashboards apply dash.yaml         # upsert by file_path
monoscope dashboards widget upsert <id> widget.yaml
monoscope dashboards duplicate <id>
monoscope dashboards star <id>
monoscope dashboards delete <id>
```

The dashboard `schema` (widgets, layout) is large — prefer round-tripping the
`yaml` dump over writing it from scratch. Each widget's `query` is KQL.

**Verify a dashboard by rendering it, not by re-reading the YAML.**
`dashboards render` runs every widget's query server-side and returns the
results, which is the only way to find out that a widget you just wrote returns
nothing or fails:

```bash
# Anything broken after an apply
monoscope dashboards render <id> --since 1h \
  | jq -r '.widgets[] | select(.error) | "BROKEN \(.title): \(.error)"'

# Anything silently empty (query is valid but matches nothing)
monoscope dashboards render <id> --since 1h \
  | jq -r '.widgets[] | select((.rows | length) == 0 and (.text_rows | length) == 0) | .title'

# On a terminal, the same command draws the dashboard — useful to eyeball layout
monoscope dashboards render <id> --since 6h
```

## Guidelines

- Always set an explicit natural key: `title` for monitors, `file_path` for
  dashboards, and keep it stable across edits.
- Keep the YAML files in the user's repo (e.g. `observability/monitors/`) and
  apply from CI — that's the point of the as-code flow.
- Before creating a monitor, sanity-check the query returns data
  (`query_metrics`, or `monoscope metrics query '<query> | summarize count()' --since 1h`).
- Verify after apply: `list_monitors` / `monoscope monitors list` should show
  exactly one entry per title; duplicates mean the title drifted.
