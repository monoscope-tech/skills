#!/usr/bin/env bash
# Builds the Claude directory variant of the plugin into $1: no AGENTS.md or helper scripts, skills without
# allowed-tools pre-approval, and the hosted MCP server (OAuth) declared in plugin.json.
# The directory only accepts those from Verified organizations.
set -euo pipefail
out=${1:?usage: build-claude-directory.sh <out-dir>}
rm -rf "$out" && mkdir -p "$out/.claude-plugin" "$out/skills"
cp LICENSE "$out/" && cp directory/README.md "$out/README.md"
cp .claude-plugin/icon.png "$out/.claude-plugin/"
jq '. + {
    displayName: "Monoscope",
    description: "Observability that autofixes and autoimproves your systems. Investigate incidents, triage alerts, write KQL and instrument apps with OpenTelemetry, from your logs, traces and metrics in Monoscope.",
    documentationUrl: "https://monoscopehq.com/docs/ai/mcp/",
    supportUrl: "https://github.com/monoscope-tech/skills/issues",
    termsOfServiceUrl: "https://monoscopehq.com/terms-and-conditions/",
    mcpServers: {monoscope: {type: "http", url: "https://api.monoscope.tech/api/v1/mcp"}}
  }' \
  .claude-plugin/plugin.json > "$out/.claude-plugin/plugin.json"
for f in skills/*/SKILL.md; do
  mkdir -p "$out/$(dirname "$f")"
  awk 'NR==1 && /^---$/ {fm=1} fm && /^allowed-tools:/ {next} fm && NR>1 && /^---$/ {fm=0} {print}' "$f" > "$out/$f"
done
