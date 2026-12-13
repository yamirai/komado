---
paths:
  - "docs/**"
  - "README.md"
  - "AGENTS.md"
  - ".claude/rules/**"
---

# Documentation and these rules

`AGENTS.md` holds the rules for the ledgers and which documents exist; `docs/guide/README.md`
explains how the guide relates to the other documents.

- **R-104** Write the guide to explain, not to decide: point to the spec section, `D-NNN` or glossary term that settles a matter instead of stating a new rule. Basis: `AGENTS.md` (Files), `docs/guide/README.md`
- **R-105** Link code from a document with a relative path from the document, such as `../../server/src/core/scope.ts`. Basis: `docs/guide/02-architecture.md`
- **R-106** Keep the shape of a guide chapter: the navigation line under the title, "This chapter answers: …", and the closing "In one sentence" section. Basis: `docs/guide/05-server.md`, `docs/guide/06-mac-app.md`
- **R-107** In `.claude/rules/`, write each rule as one imperative line with its `R-NNN` and a basis (a path or a `D-NNN`). State what to do and what it rests on, and point to `docs/` for explanations instead of repeating them. Basis: `AGENTS.md` (Files)
