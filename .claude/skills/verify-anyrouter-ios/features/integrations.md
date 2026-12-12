# Integrations

The Settings page for tools: a switch per tool source (on-device, web sources such as DeepWiki, the signed-in AnyRouter tools), a detail page per source with its tools, and Add MCP server.

## Sub-features

- `integrations-source` a source switch (`tools.source.<id>`) flips and persists; `tools.detail.<id>` opens the source's tool list.
- `integrations-add` Add MCP server opens a sheet; Add stays disabled until the address field (`mcp.add.url`) has text; Cancel closes it.
- `integrations-signed-out` signed out, the page says to sign in to use those tools.

## How to get to it (user POV)

- Settings, `Integrations`.

## Driving it with the journeys harness

Preconditions:

- Demo launch. No journey drives this page. Flow `IntegrationsSettingsTests` does.

- **Source.** Open Integrations. `tools.source.deepwiki` and `tools.source.device` exist. Tap `tools.detail.deepwiki`: the navigation bar `DeepWiki` shows and a label containing "Ask about a repository" exists. Go back and flip `tools.source.deepwiki`: its value changes.
- **Add server.** Scroll to `Add MCP server` and tap it. `Add` is disabled. Type `https://example.com/mcp` in `mcp.add.url`: `Add` is enabled. `Cancel` closes the sheet.
- **Proof.** Flow result lines only. The flow saves no screenshots.

## Gotchas

- Demo data has no connected MCP server, so no real tool call runs and no server status is shown. A source's tools can be listed without a connection.
- The switch proof here is the value flipping. It is not proven to persist across a relaunch.
- A custom server's token goes to the Keychain, which is not exercised on the Simulator build.
