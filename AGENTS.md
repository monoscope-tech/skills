# Monoscope Skills

This repo provides agent skills (Agent Skills `SKILL.md` format, packaged for Claude Code, Codex, Gemini CLI, and Pi — see README for install) for working with the Monoscope observability platform via its hosted MCP server (`https://api.monoscope.tech/api/v1/mcp`, OAuth) or, as a fallback, the `monoscope` CLI.

## Available Skills

### `kql-reference`

Full reference for Monoscope's KQL dialect — operators, aggregations, time binning, string functions, scalar functions, schema fields, and example queries. Consult this before writing any KQL query. This skill is the source of truth for query syntax.

**Triggers:** any time you need to write, read, or explain a KQL query in monoscope

---

### `investigate`

Use when debugging a production incident, searching logs, inspecting traces, or checking metrics. Teaches the agent to orient with `services list`, search with `logs search`, read a trace with `traces get --tree` (a waterfall on a terminal, span JSON when piped), pull a whole dashboard's resolved data with `dashboards render`, follow live output with `logs tail`, plot with `chart`, and check SLOs with `metrics query --assert`.

**Triggers:** "investigate the error in...", "look into why...", "find logs for...", "what happened at...", "check the error rate for..."

### `triage`

Use for on-call sweeps: reviewing open issues, silencing noisy log patterns, muting flapping monitors, and bulk-actioning alert queues.

**Triggers:** "triage open issues", "do an on-call sweep", "acknowledge the alerts", "silence the noisy monitors", "clear the issue queue"

### `manage`

Create and manage alert monitors and dashboards as code: write monitor/dashboard YAML, apply it idempotently (`monitors apply` keys on title, `dashboards apply` on file_path), and round-trip live resources through `yaml` dumps. Use for "alert me when...", dashboard creation, widget edits, and GitOps observability config.

Also covers verifying a dashboard after an apply: `dashboards render` runs every widget's query and reports which ones error or come back empty.

**Triggers:** "alert me when...", "create a monitor for...", "make a dashboard...", "add a widget...", "apply our monitors from CI", "show me the dashboard"

### `instrument`

Instrument an application with OpenTelemetry so traces, logs, and metrics flow into Monoscope. Detects the language and framework, installs the appropriate Monoscope SDK or OTel packages, writes the SDK init/middleware code, configures OTLP exporter env vars, and verifies data is flowing with the CLI.

Native Monoscope SDKs (richer: request/response capture, error reporting, outgoing request monitoring) are available for: Express, Fastify, NestJS, FastAPI, Django, Gin, Echo, Chi, Fiber, Spring Boot, Laravel. Standard OTel auto-instrumentation is used for Ruby, Rust, .NET, Flask, and other languages.

Key Monoscope-specific details this skill knows:
- Endpoint: `https://otel.monoscopehq.com` (port 443, gRPC or HTTP/protobuf)
- Auth via `OTEL_RESOURCE_ATTRIBUTES="x-api-key={API_KEY}"` — not headers
- Native SDK packages: `@monoscopetech/express`, `monoscope-fastapi`, `github.com/monoscope-tech/monoscope-go/gin`, `io.monoscope.springboot:monoscope-springboot`, `monoscope/laravel`
- Redaction: JSONPath expressions for request/response body fields

**Triggers:** "instrument my app", "add OpenTelemetry", "set up tracing", "wire up observability", "get data into Monoscope", "configure the OTLP exporter", "add the monoscope SDK"

## Prerequisites

With the MCP server connected nothing else is needed. The CLI fallback requires:

```bash
export MONOSCOPE_API_KEY=<your-api-key>
export MONOSCOPE_PROJECT=<project-name-or-uuid>
```

The agent will remind you if these are missing. You can also set them permanently:

```bash
monoscope config set api_key <your-api-key>
monoscope config set project <project-name-or-uuid>
```

## Installing the CLI

```bash
curl -fsSL https://monoscopehq.com/install.sh | sh
monoscope auth login
```
