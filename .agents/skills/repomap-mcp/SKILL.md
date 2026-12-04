---
name: repomap-mcp
description: >-
  Use when navigating unfamiliar modules, tracing call paths, analyzing blast
  radius before editing, or querying database table usage via `@sylphx/repomap`
  MCP tools (`map`, `search`, `context`, `trace`, `impact`, `db`) or its CLI.
---

# RepoMap MCP Guide (`@sylphx/repomap`)

## Registered MCP Server
- Global Antigravity config: `~/.gemini/antigravity/mcp_config.json` (`repomap`)
- Workspace config: `.vscode/mcp.json` (`repomap`)
- Command: `npx.cmd -y @sylphx/repomap mcp`

## MCP Tools (6 Tools)
1. `map`: Module overview, central files, and key symbols (use `--focus` / token cap for targeted areas).
2. `search`: Hybrid AST + BM25 + code embedding search by identifier or natural language.
3. `context`: 360° view of a symbol or file (source, callers with `file:line`, callees, subtypes, tests).
4. `trace`: Shortest call path between two symbols/files (`from` -> `to`) or callers tree.
5. `impact`: Blast radius analysis for a target symbol/file or current git diff (`changed: true`).
6. `db`: Maps database tables, keys, indexes, and where controllers/models query each table (`file:line`).

## CLI Fallback
If MCP tools are not yet loaded in the active session, run directly from the repo root:
- `npx.cmd -y @sylphx/repomap map --tokens 2000`
- `npx.cmd -y @sylphx/repomap search "<query>"`
- `npx.cmd -y @sylphx/repomap impact --changed`
