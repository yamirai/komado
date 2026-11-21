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
- **D-023** (2026-11-21, Accepted) In v0.1, install the MCP server and hooks in one step at first launch after showing what will be written; per-item toggles come with the integration settings in v0.3
- **D-024** (2026-11-21, Accepted) Add `POST /auth/token`, `GET`/`PATCH`/`DELETE /me`, `GET /users/{handle}`, `POST /questions/{id}/delivered` and `GET /assets/{id}` to the API
- **D-025** (2026-11-21, Accepted) Deliver the connection list and incoming connection requests through `/sync`
- **D-026** (2026-11-21, Accepted) Question state identifiers are `open`, `clarifying`, `decided`, `delivered` and `cancelled`
- **D-027** (2026-11-21, Accepted) Put the reason for a recommendation in `options[].recommendReason`
- **D-028** (2026-11-21, Accepted) The `kind` of `<komado-message>` is `answer`, `reply` or `question`
- **D-029** (2026-11-21, Accepted) Bundle the hooks executable as `komado-hook`
- **D-030** (2026-11-21, Accepted) Add a `version` column to `questions` and check it when writing an answer
- **D-031** (2026-11-21, Accepted) Name the asker, the answerer and the ID `asker`, `answerer` and `handle` in code
- **D-032** (2026-11-21, Superseded by D-033) Use Hono for routing and Drizzle for the schema, if the D1 and PostgreSQL trial (T-006) passes
- **D-033** (2026-11-21, Accepted) Use Hono for routing (`@hono/node-server` on Node.js) and Kysely for types, queries and migrations shared across D1, PostgreSQL and SQLite; Drizzle is not used
- **D-034** (2026-11-21, Accepted) `AssetRef` is `{ id, kind: 'image' or 'html', mediaType, size, sha256 }` with `ast_…` IDs
- **D-035** (2026-11-21, Accepted) API errors are RFC 9457 Problem Details (`application/problem+json`) with an added machine-readable `code`
- **D-036** (2026-11-21, Accepted) Default send-rate limits, configurable: questions 60 per hour and 600 per day per user and 20 per 10 minutes per session; answers, clarification requests and supplements 300 per hour per user; uploads 120 per hour per user; identical questions within 10 minutes are merged
- **D-037** (2026-11-21, Accepted) The app sends no crash reports
- **D-038** (2026-11-21, Accepted) Write the API contract in TypeSpec in `spec/` and commit the emitted OpenAPI 3.1 and JSON Schema; CI fails when the emitted files are out of date
- **D-039** (2026-11-21, Accepted) Generate the server's TypeScript types with openapi-typescript and validate requests with Ajv against the emitted JSON Schema
- **D-040** (2026-11-21, Accepted) Test the server with Vitest, on Workers with `@cloudflare/vitest-pool-workers` and on PostgreSQL with PGlite; the Node.js entry uses better-sqlite3 and `pg`
- **D-041** (2026-11-21, Accepted) Lint and format TypeScript with oxlint and oxfmt; Biome is not used
- **D-042** (2026-11-21, Accepted) Manage JavaScript packages with pnpm; npm and Vite+ are not used
- **D-043** (2026-11-21, Accepted) Put the app's logic in SwiftPM packages tested with `swift test`, and generate the app shell from `project.yml` with XcodeGen
- **D-044** (2026-11-21, Accepted) Generate the app's API client with swift-openapi-generator and swift-openapi-urlsession
- **D-045** (2026-11-21, Accepted) Build `komado-mcp` on the official MCP Swift SDK (`modelcontextprotocol/swift-sdk`)
- **D-046** (2026-11-21, Accepted) Store the local cache with GRDB on SQLCipher, with the key in the Keychain
- **D-047** (2026-11-21, Accepted) Parse TOML (`config.toml`, `.komado.toml`) with TOMLKit
- **D-048** (2026-11-21, Accepted) Embed SwiftTerm as the terminal emulator
- **D-049** (2026-11-21, Accepted) Use system frameworks for sign-in (`ASWebAuthenticationSession` with PKCE), QR codes (CoreImage, Vision) and the Keychain (Security); the Google Sign-In SDK is not used
- **D-050** (2026-11-21, Accepted) Run CI on GitHub Actions, with macOS runners for the app
- **D-051** (2026-11-21, Superseded by D-052) Connect Kysely to D1 with `kysely-d1` and to PGlite with `kysely-pglite-dialect`, and keep Vitest on 4.x, the range `@cloudflare/vitest-pool-workers` supports
- **D-052** (2026-11-21, Proposed) Connect Kysely to D1 with `kysely-d1` and to PGlite with `kysely-pglite-dialect`, and test the Workers side with `@cloudflare/vitest-plugin` (the renamed `@cloudflare/vitest-pool-workers` of D-040) on Vitest 5
- **D-053** (2026-11-21, Superseded by D-063) Resource IDs are a type prefix (`usr_`, `qst_`, `thr_`, `rep_`, `dec_`, `con_`, `ast_`) followed by a ULID; a user's ID is `@` and 3 to 30 lowercase letters, digits or `_`
- **D-054** (2026-11-21, Proposed) API paths start with the major version (`/v1`); `/.well-known/komado` stays unversioned and lists the supported versions
- **D-055** (2026-11-21, Proposed) `spec/main.tsp` defines the detailed request and response shapes, including the `/sync` event types and the field length limits
- **D-056** (2026-11-21, Proposed) Generate the TypeScript types in the spec package (`spec/generated/typescript`) with openapi-typescript on TypeScript 5.9, which still has the JavaScript compiler API that TypeScript 7 lacks, and import them in the server as `@komado/spec/api`; keep the Swift shared libraries in `app/Package.swift` under `app/Sources/<name>`
- **D-057** (2026-11-21, Proposed) Store data in types common to D1, PostgreSQL and SQLite: text IDs, ISO 8601 text timestamps, 0/1 integers for booleans and JSON as text; give `events` a database-assigned sequence (the only dialect-specific column) as the `/sync` cursor; store invite tokens only as hashes and identify users by OIDC issuer and subject
- **D-058** (2026-11-21, Proposed) Access and refresh tokens are opaque random values stored only as SHA-256 hashes in a `sessions` table; access tokens last 1 hour and refresh tokens 30 days, rotated on every use; ID tokens are verified with `jose` against the issuer's JWKS found through OIDC discovery
- **D-059** (2026-11-21, Proposed) Precompile the Ajv validators from the JSON Schema at spec build time (`spec/generated/validators`), because Workers forbid generating code at runtime
- **D-060** (2026-11-21, Proposed) Deleting an account deletes the questions the user sent (with their threads), connections, sessions, invites, assets and events; questions sent to the user stay with the recipient cleared and shown as an invalid recipient; decisions the user recorded stay in the asker's decision log with the decider and the note cleared
- **D-061** (2026-11-21, Proposed) Invite tokens expire after 7 days and are deleted once used; the invite link is `komado://invite?token=<token>&server=<origin>` so the app also learns the server; both sides need an ID before they can connect, because connections show the other user by ID
- **D-062** (2026-11-21, Proposed) The ID of a deleted account is kept in `retired_handles` and can never be set again, so nobody can take over an ID that askers or `.komado.toml` still point to
- **D-063** (2026-11-21, Proposed) Resource IDs are a type prefix (`usr_`, `qst_`, `thr_`, `rep_`, `dec_`, `con_`, `ast_`, and `ses_` for server-side sessions) followed by a ULID; a user's ID is `@` and 3 to 30 lowercase letters, digits or `_`
- **D-064** (2026-11-21, Proposed) Keep the parties of a question in a `question_parties` table (asker, current recipient, and former recipients who forwarded it, in order) instead of a JSON column, so that reads can be limited to the parties inside SQL
- **D-065** (2026-11-21, Proposed) Signed asset URLs point to the komado server (`/v1/assets/{id}/content`, HMAC-signed, valid for 15 minutes), which checks the format, size and hash before storing the file; storage is the R2 binding on Workers and the filesystem on Node.js until S3-compatible storage arrives with self-hosted settings (T-112); HTML is served as a sandboxed attachment
- **D-066** (2026-11-21, Proposed) A daily retention run (a Workers cron trigger; at start and every 24 hours on Node.js) deletes questions not updated for the retention period (90 days by default, configurable) with their files and tells the parties, and deletes expired sessions and invites, unattached uploads older than 24 hours and events older than the retention period; the server keeps no access log of its own, and the platform log retention is set to at most 30 days in komado-ops
- **D-067** (2026-11-21, Proposed) Test the `pg` adapter against PGlite served over the PostgreSQL wire protocol (`@electric-sql/pglite-socket`) on developer machines, and against a PostgreSQL service container in CI
- **D-068** (2026-11-21, Proposed) The app's bundle identifiers use the prefix `dev.komado` (the reversed komado.dev domain): `dev.komado.app` for the Mac app; generated Xcode projects are not committed
- **D-069** (2026-11-21, Proposed) GRDB cannot use SQLCipher through SwiftPM without a modified copy of its manifest (D-046): use the official GRDB and encrypt the sensitive columns (cards, notes, display names) with AES-GCM under a key kept in the Keychain; this needs D-046 to be superseded, which only the maintainer can accept
- **D-070** (2026-11-21, Proposed) Answers waiting out the undo window, or waiting for the server, are kept in the Keychain per server until sent or undone, so they survive a quit without depending on the cache.db encryption still open in D-069
- **D-071** (2026-11-21, Proposed) The app, `komado-mcp` and `komado-hook` talk over `~/.komado/run/komado.sock` with newline-delimited JSON: a request is `{ id, method, params }` and a response `{ id, result }` or `{ id, error: { code, message } }`, several requests per connection
- **D-072** (2026-11-21, Proposed) The app accepts a socket peer only if, from its audit token, its code signature has the app's team ID and the identifier `dev.komado.app.mcp` or `dev.komado.app.hook`; an unsigned development build instead requires the peer's executable to be inside the app bundle and run by the same user
- **D-073** (2026-11-21, Proposed) In `komado_ask`, Claude puts `{ "path": "<file>" }` where the card takes an image or HTML; komado-mcp makes the path absolute and the app reads the file, checks its format by its first bytes and its size against the contract limits (images 5 MiB, HTML 2 MiB), uploads it through the signed URL and replaces the path with the `AssetRef`
- **D-074** (2026-11-21, Proposed) A file named in `komado_ask` is read only if, with symbolic links resolved, it is a regular file inside the Claude Code session's working directory (sent by komado-mcp) and within the size limit, so the app never reads other files on the user's behalf
- **D-075** (2026-11-21, Proposed) The v0.1 install (D-023) adds Stop and UserPromptSubmit entries to `~/.claude/settings.json` whose command is the bundled `komado-hook` path, which marks them as komado's since JSON has no comments, keeps every other entry, and registers the MCP server with `claude mcp add --scope user komado -- <komado-mcp path>`; it runs after the user approves a sheet showing the file, the entries and the command
- **D-076** (2026-11-21, Superseded by D-077) The metrics of spec 10 are computed by a server function that an operator runs with `node server/src/entry/metrics.ts` against the server's PostgreSQL or SQLite (DATABASE_URL or SQLITE_PATH, as the server) for a period; it prints counts, shares and durations as JSON and never IDs or user data, and a "resent" question is one followed in its thread by another from the same asker without having been decided
- **D-077** (2026-11-21, Proposed) The spec 10 metrics are computed by a server function that an operator runs with `pnpm --dir server metrics [since] [until]`, which bundles the entry with esbuild (a dev dependency of the server, as of the spec package) because Node cannot run the extensionless TypeScript sources directly; it reads the server's PostgreSQL or SQLite (DATABASE_URL or SQLITE_PATH), prints counts, shares and durations as JSON and never IDs or user data, and counts a question as resent when its asker sends another in its thread before it is decided
- **D-078** (2026-11-21, Proposed) "Resend to another recipient" sends the same card as a new question in the same thread to the chosen connection; an original not yet decided is cancelled first so only one person is asked at a time, and a decided original's decision is added to the new card's `priorDecisions` as one line, as spec 4 resends to change a decision
- **D-079** (2026-11-21, Proposed) The self-hosted server image is built from `server/Dockerfile`: the Node.js entry bundled with esbuild (as in D-077) with only `better-sqlite3` and `pg` left as installed packages, on `node:26-bookworm-slim`, run as the non-root `node` user with SQLite and files under the `/data` volume by default; a workflow publishes it to GHCR as `ghcr.io/<owner>/komado-server` on `server-v*` tags, and `server/docker-compose.yml` runs it with PostgreSQL
- **D-080** (2026-11-21, Proposed) A self-hosted server restricts sign-in to the domains in `SIGN_IN_DOMAINS` (comma-separated) by the ID token's `email` claim, which must come with `email_verified` true; the address is checked at sign-in and never stored, a refused sign-in is a 403 `domain_not_allowed`, and komado.dev sets no restriction (D-007)
- **D-081** (2026-11-21, Proposed) `/sync` returns every event after the cursor but advances the cursor only past events recorded at least 30 seconds earlier, so an event whose sequence number became visible after a later one (PostgreSQL) is still delivered; events carry current state, so a client applies a repeated one as an update
- **D-082** (2026-11-21, Proposed) For a custom server the app reads `/.well-known/komado` (it must list `v1`), then the issuer's OpenID discovery document, and signs in as a public native client with PKCE and the redirect URI `dev.komado.app:/oauth2redirect`, which the organization registers with its provider; komado.dev keeps the built-in Google client. Changing the server writes `server` in `~/.komado/config.toml` and takes effect when komado is reopened
- **D-083** (2026-11-21, Proposed) An MDM configuration profile sets managed preferences in the `dev.komado.app` domain: `Server` (an HTTPS URL that replaces `server` in config.toml and cannot be changed in the app), `HTMLNetwork` (`any`, `allowlist` or `none`) with `HTMLAllowlist` (domains), where the stricter of the profile and config.toml applies and two allowlists intersect, and `ClaudeIntegration` (the parts of the Claude Code integration turned on when the user connects it: `mcp`, `skill`, `guidance`, `hooks`)
- **D-084** (2026-11-21, Proposed) The user exports their data from the app as one JSON file (`format` `komado-export/1`) holding the questions they are a party to, with their replies, and the decisions on them, as the API returns them; the app writes it from what it has synced from the server, which `/sync` delivers in full from the start of each launch, so no export endpoint is added
- **D-085** (2026-11-21, Proposed) komado.dev is the name of the hosted service and the domain of its site (landing page, terms, privacy policy, downloads); the hosted API server is `app.komado.dev`, which is the app's default server (`https://app.komado.dev`)
- **D-086** (2026-11-21, Accepted) The app passes the fixed text `/loop 10m` as the startup prompt when it starts or continues the side window with `claude --bg`; it passes no other text to a Claude session, and the embedded terminal only relays the user's keys. When the side window still runs but its `/loop` has ended, the app puts `/loop 10m` on the clipboard for the user to paste
