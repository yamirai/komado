# Decisions

> **Rules** (read before editing)
> - One decision per line: `- **D-NNN** (YYYY-MM-DD, Status) decision`. **Append only, at the end**
> - The status is `Proposed`, `Accepted` or `Superseded by D-NNN`. Append as `Proposed` and change it to `Accepted` once approved
> - Never rewrite or delete an existing line. Only the status may change
> - To overturn a decision, append a new line and change the old line's status to `Superseded by D-NNN`
> - Numbers are consecutive from D-001 with no gaps. Never renumber
> - **Don't write reasons, rejected options or impact.** Put them in the commit message with a `Decision: D-NNN` trailer,
>   and look up the history with `git log --grep='Decision: D-NNN'`
> - Write: choices of language, framework, database and external services / the shape of public APIs and the data model / authentication and authorization /
>   error handling and retry policy / directory layout principles / **options deliberately not adopted**
> - Don't write: variable names / changes confined to one file that can be reverted at any time / patch version updates
>
> **Split signals** (if any applies, split into `docs/decisions/`; the procedure is in AGENTS.md):
> more than 200 decisions / more than 1000 lines excluding the rules / more than 20 superseded decisions

---

- **D-001** (2026-11-21, Accepted) Split the code into the public repository `komado` (Apache License 2.0, `SPDX-License-Identifier` in each file) and the private repository `komado-ops` (komado.dev deployment, official build signing, runbooks, secrets); `komado-ops` holds no komado code
- **D-002** (2026-11-21, Accepted) Keep the app in `app/`, the server in `server/` and the contract in `spec/` (OpenAPI and JSON Schema) in one repository; generate Swift and TypeScript types from `spec/` and fail CI on a mismatch
- **D-003** (2026-11-21, Accepted) Tag the app and the server separately (`app-vX.Y.Z`, `server-vX.Y.Z`); each server tag publishes an npm package and a GHCR container image
- **D-004** (2026-11-21, Accepted) The only client is a macOS 14+ menu bar app in Swift / SwiftUI, with a Japanese and English UI that follows the macOS language setting
- **D-005** (2026-11-21, Accepted) Write the server in TypeScript so that the same code runs on Cloudflare Workers (komado.dev) and in a Node.js container (self-hosted)
- **D-006** (2026-11-21, Accepted) Store data in D1 and R2 on komado.dev, and in PostgreSQL or SQLite and S3-compatible storage when self-hosted; use only features common to D1 and PostgreSQL and no Cloudflare-specific features such as Durable Objects
- **D-007** (2026-11-21, Accepted) Sign in with Google OIDC via PKCE on komado.dev (any Google account, no `hd` restriction, no stored email address) and with the organization's OIDC when self-hosted; the app keeps tokens in the macOS Keychain
- **D-008** (2026-11-21, Accepted) Neither the server nor the app calls an AI API; the asker's Claude prepares the question card and komado does not process it
- **D-009** (2026-11-21, Accepted) Only the app talks to the server; `komado-mcp` (bundled stdio MCP server) and the hooks reach the app over a 0600 Unix socket, and the app verifies their code signature
- **D-010** (2026-11-21, Accepted) The app fetches changes by polling `/sync` (30 s in the foreground, 1 min in the background); no APNs push and no WebSocket
- **D-011** (2026-11-21, Accepted) Users exchange questions only with connected users; they connect by invite token (QR code or link) or by an ID request the other side accepts, and the server enforces blocks
- **D-012** (2026-11-21, Accepted) A question has exactly one recipient; no group questions, workspaces, admin roles or exchange across servers
- **D-013** (2026-11-21, Accepted) An ID (`@name`) is unique within a server and cannot be changed
- **D-014** (2026-11-21, Accepted) Only the parties of a question can read it and its answers, replies, decision and attachments; every query goes through functions that take the signed-in user
- **D-015** (2026-11-21, Accepted) The decision log is append-only and stores the question card as of the decision; a decision is changed only by sending a new question in the same thread
- **D-016** (2026-11-21, Accepted) When answers collide, only the first to arrive becomes the decision and later answers are rejected
- **D-017** (2026-11-21, Accepted) Wrap text written by others in `<komado-message>` before passing it to Claude
- **D-018** (2026-11-21, Accepted) An answer sent from Claude requires the user's request, the confirmation screen and the 10-second undo window
- **D-019** (2026-11-21, Accepted) On komado.dev, delete posts at most 90 days after their last update, keep no backups, and keep access logs for 30 days
- **D-020** (2026-11-21, Accepted) Version the API and keep the previous version usable
- **D-021** (2026-11-21, Accepted) Distribute the app signed and notarized with Developer ID (not the App Store) through komado.dev downloads and Homebrew Cask, update it with Sparkle, and build official releases in `komado-ops` from `komado` tags
- **D-022** (2026-11-21, Accepted) Take vulnerability reports through GitHub private vulnerability reporting, fix them in a private fork and apply the fix to komado.dev before disclosure
- **D-023** (2026-11-21, Proposed) In v0.1, install the MCP server and hooks in one step at first launch after showing what will be written; per-item toggles come with the integration settings in v0.3
- **D-024** (2026-11-21, Proposed) Add `POST /auth/token`, `GET`/`PATCH`/`DELETE /me`, `GET /users/{handle}`, `POST /questions/{id}/delivered` and `GET /assets/{id}` to the API
- **D-025** (2026-11-21, Proposed) Deliver the connection list and incoming connection requests through `/sync`
- **D-026** (2026-11-21, Proposed) Question state identifiers are `open`, `clarifying`, `decided`, `delivered` and `cancelled`
- **D-027** (2026-11-21, Proposed) Put the reason for a recommendation in `options[].recommendReason`
- **D-028** (2026-11-21, Proposed) The `kind` of `<komado-message>` is `answer`, `reply` or `question`
- **D-029** (2026-11-21, Proposed) Bundle the hooks executable as `komado-hook`
- **D-030** (2026-11-21, Proposed) Add a `version` column to `questions` and check it when writing an answer
- **D-031** (2026-11-21, Proposed) Name the asker, the answerer and the ID `asker`, `answerer` and `handle` in code
- **D-032** (2026-11-21, Proposed) Use Hono for routing and Drizzle for the schema, if the D1 and PostgreSQL trial (T-006) passes
