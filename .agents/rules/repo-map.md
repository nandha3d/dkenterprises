# Repository Map Rule

1. Before searching or exploring unfamiliar parts of this repository, read [REPO_MAP.md](../../REPO_MAP.md) first to locate folders, entry points, database schemas, and shared utilities without wasting context tokens.
2. When the `repomap` MCP server (`@sylphx/repomap`) is connected, use its `map`, `search`, `context`, `impact`, and `db` tools alongside [REPO_MAP.md](../../REPO_MAP.md) for AST-level call graphs and change-impact checks.
3. Whenever you add, rename, or remove a major backend controller group, route file, Flutter feature screen, database table, or shared utility, update [REPO_MAP.md](../../REPO_MAP.md) in the same change and keep it concise (under 150 lines).
