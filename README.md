# Monoscope for Claude

Observability that autofixes and autoimproves your systems. With this plugin, Claude can investigate
production incidents, triage issues and alerts, write KQL over your logs and traces, manage monitors
and dashboards, and help instrument apps with OpenTelemetry, using your Monoscope project.

It bundles five skills (`investigate`, `triage`, `kql-reference`, `manage`, `instrument`) and connects to
Monoscope's hosted MCP server at `https://api.monoscope.tech/api/v1/mcp`. You sign in with OAuth and pick one
project on Monoscope's consent page; every tool runs with your role in that project, so a viewer can only read.

## What the server's tools can do

Most tools read: they search logs, traces and API payloads, query metrics, and list issues, monitors,
dashboards, endpoints and incidents. Some tools **change things in your Monoscope project**, and Claude
calls them only when you ask:

- **Change** issues (acknowledge, archive, bulk updates), monitors (create, update, mute, resolve,
  enable or disable) and dashboards (create, update, duplicate, add or remove widgets).
- **Delete** monitors, dashboards, dashboard widgets, teams and API keys.
- **Change access**: create, activate, deactivate or delete project API keys; add, update or remove
  project members; create, update or delete teams; update project settings.
- **Publish**: `create_share_link` makes one log, span or request publicly readable by anyone with the
  link for 48 hours.

- **Send**: monitors you create or edit send alert notifications to the email addresses, Slack and
  Discord channels, phone numbers and PagerDuty services configured on them or on a team.

No tool makes payments or deletes stored logs, traces or metrics.

## Another model writes some answers

Two tools pass part of your request to an AI model run by **OpenAI**, through Monoscope:
`search_events_nl` sends your plain-English question to turn it into a KQL query, and `analyze_issue`
sends an issue's stack trace and sample request to write a diagnosis. OpenAI is listed as a
sub-processor in Monoscope's [privacy policy](https://monoscopehq.com/privacy-policy/).

## Set up

Install the plugin, then connect the Monoscope server when Claude asks, and sign in. To create an account or
set up the optional `monoscope` CLI, follow https://monoscopehq.com/docs/ai/.

## Links

- Docs: https://monoscopehq.com/docs/ai/mcp/
- Privacy policy: https://monoscopehq.com/privacy-policy/ · Terms: https://monoscopehq.com/terms-and-conditions/
- Support: https://github.com/monoscope-tech/skills/issues · hello@monoscope.tech
- License: Apache-2.0
