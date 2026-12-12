# Decisions

> **Rules** (read before editing)
> - Decisions are kept by area in the files listed below. Before implementing, read the files of every area the work touches
> - One decision per line: `- **D-NNN** (YYYY-MM-DD, Status) decision`. **Append only**, at the end of the file of the area it mainly constrains
> - Numbers are consecutive from D-001 across all files with no gaps. Take the number after the highest in any file:
>   `rg -o --no-filename '^- \*\*D-\d+' docs/decisions | sort | tail -1`. Never renumber
> - The status is `Proposed`, `Accepted` or `Superseded by D-NNN`. Append as `Proposed` and change it to `Accepted` once approved
> - Never rewrite, move or delete an existing line. Only the status may change
> - To overturn a decision, append a new line and change the old line's status to `Superseded by D-NNN`. The new line goes in its own area's file, which may differ from the old one's
> - **Don't write reasons, rejected options or impact.** Put them in the commit message with a `Decision: D-NNN` trailer,
>   and look up the history with `git log --grep='Decision: D-NNN'`
> - Write: choices of language, framework, database and external services / the shape of public APIs and the data model / authentication and authorization /
>   error handling and retry policy / directory layout principles / **options deliberately not adopted**
> - Don't write: variable names / changes confined to one file that can be reverted at any time / patch version updates
> - A new area gets a new file only when no listed area fits; add it to the list below in the same commit

---

- [scope.md](scope.md) Scope and repository: what komado does and does not do, the rules for questions, connections and decisions shared by the app and the server, the repository layout, the API contract and its generated code, languages, tools, CI and pinned build inputs
- [server.md](server.md) Server and data: the server's stack, API shape, data model, limits, retention, file storage and self-hosted configuration
- [security.md](security.md) Sign-in and security: sign-in, tokens, who may read what, socket peer checks, which files may be read, and vulnerability handling
- [app.md](app.md) Mac app: the Mac app's frameworks, local cache, windows, settings and data export
- [claude-code.md](claude-code.md) Claude Code integration: komado-mcp, komado-hook, the plugin and skill, the socket protocol and how text reaches Claude
- [distribution.md](distribution.md) Distribution and operations: tags, signing, downloads, updates, komado.dev, the server image and dependency updates
