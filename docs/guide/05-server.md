# 5. Inside the server

[Guide index](./README.md) · Previous: [4. A question, end to end](./04-a-question-end-to-end.md) · Next: [6. Inside the Mac app](./06-mac-app.md)

This chapter answers: how a request travels through the server, how users sign in and stay
signed in, what the database holds, how `/sync` decides what each user sees, and what runs every
day. All paths are under [`server/`](../../server).

## One core, two entries

```mermaid
flowchart TB
  workers["entry/workers.ts<br/>Cloudflare Workers"]
  node["entry/node.ts<br/>Node.js"]
  core["core/app.ts → createApp()<br/>routes, domain logic, auth, limits, retention"]
  d1[("D1")]
  r2[("R2")]
  sql[("SQLite or PostgreSQL")]
  files[("disk")]
  workers --> core
  node --> core
  workers -.-> d1
  workers -.-> r2
  node -.-> sql
  node -.-> files
```

`createApp` ([`src/core/app.ts`](../../server/src/core/app.ts)) takes everything platform-specific
as arguments: the database, the file storage, the ID token verifier, the signing key, the limits
and the public origin. Each entry builds those and hands them over.

| | `workers.ts` (komado.dev) | `node.ts` (self-hosted) |
| --- | --- | --- |
| Database | D1 through `kysely-d1` | PostgreSQL when `DATABASE_URL` is set, otherwise SQLite at `SQLITE_PATH` |
| Files | R2 | Disk at `ASSET_DIR` |
| Migrations | Applied by `komado-ops` at deploy time; D1 has no migration lock | Applied at start, before listening |
| Daily retention | The Workers cron trigger calls `scheduled()` | Once at start, then every 24 hours |

## A request, step by step

1. **Routing.** `createApp` mounts one module per resource under `/v1`: `auth`, `me`, `invites`,
   `connections`, `questions`, `decisions`, `sync`, `assets`
   ([`src/core/routes`](../../server/src/core/routes)). The only unversioned route is
   `GET /.well-known/komado`, which returns the supported API versions and the sign-in provider.
2. **Authentication per module.** There is no global middleware. Most modules use
   `requireMember` ([`src/core/env.ts`](../../server/src/core/env.ts)): a valid
   `Authorization: Bearer` access token, and a user who has already chosen an ID (otherwise 409
   `handle_required`). `/v1/me` uses `requireUser`, because the ID is chosen through it. File
   contents use signed URLs instead of tokens.
3. **Validation.** `readBody` checks the JSON body with validators generated from the spec
   (chapter 7): bad JSON is 400 `invalid_json`, a schema mismatch is 422 `invalid_request`.
4. **Domain logic.** Routes call plain functions such as `createQuestion` or `answerQuestion` that
   take the database, the signed-in user and the input.
5. **Errors.** A `ProblemError` becomes an RFC 9457 `application/problem+json` response with a
   stable `code`; anything else is logged and returned as 500 `internal`
   ([`src/core/problem.ts`](../../server/src/core/problem.ts)).

## Signing in and staying signed in

```mermaid
sequenceDiagram
  participant App as komado app
  participant IdP as OIDC provider
  participant S as komado server
  App->>IdP: authorization with PKCE
  IdP-->>App: ID token
  App->>S: POST /v1/auth/token {idToken}
  S->>IdP: JWKS (from openid-configuration)
  S-->>App: access token (1 h) + refresh token (30 d)
  App->>S: POST /v1/auth/token {refreshToken}
  S-->>App: new pair (the old refresh token stops working)
```

- The server verifies the ID token against the provider's keys, with the configured issuer and the
  client ID as audience, and requires `sub`
  ([`src/core/auth/oidc.ts`](../../server/src/core/auth/oidc.ts)). A user is identified by issuer
  and subject; the e-mail address is never stored.
- With `SIGN_IN_DOMAINS` set, the token must carry a verified e-mail in one of those domains,
  otherwise 403 `domain_not_allowed`.
- komado's own tokens are 32 random bytes; the database keeps only their SHA-256 hashes
  ([`tokens.ts`](../../server/src/core/auth/tokens.ts),
  [`sessions.ts`](../../server/src/core/auth/sessions.ts)). A refresh replaces both hashes in one
  conditional update, so each refresh token works once.

## What the database holds

All tables are created by the migrations in
[`migrations/index.ts`](../../server/migrations/index.ts), written as code because Workers cannot
read migration files. Column types are kept portable across D1, SQLite and PostgreSQL: text IDs,
ISO text timestamps, 0/1 integers and JSON as text. A schema change is a new entry at the end of
that file, such as `0008_event_entities`, with only an `up` step; entries already committed are
never edited, since servers have applied them. The row types in
[`schema.ts`](../../server/src/core/schema.ts), which type every Kysely query, change in the same
commit.

| Table | Holds |
| --- | --- |
| `users` | Issuer and subject, ID (`handle`), display name |
| `connections` | A pair of connected users: who made the invite and who read it |
| `invites` | Hashed invite tokens, valid 7 days |
| `threads` | The piece of work questions belong to |
| `questions` | Thread, asker, recipient, the card as JSON, state, `version`, session ID |
| `decisions` | One per question: the card as decided, the option, done, note, `via`, who and when |
| `replies` | Clarification requests and supplements |
| `assets` | Uploaded images and HTML: owner, question (empty until attached), size, hash |
| `events` | One row per user who should hear about a change (see below) |
| `sessions` | Hashed access and refresh tokens with their expiry |
| `retired_handles` | IDs of deleted accounts, which can never be taken again |
| `request_counts` | Decision searches per user and hour, for the search limit |

IDs are a type prefix and a ULID, such as `qst_01J…` ([`ids.ts`](../../server/src/core/ids.ts));
IDs made in the same millisecond still sort in creation order.

## How `/sync` decides what you see

Every change writes **events**: one row per party, holding only the type (`question`, `decision`,
`reply`, `connection`, `question_deleted`, `connection_removed`) and the entity's ID
([`events.ts`](../../server/src/core/events.ts)). A cursor is `N.T`: the last sequence number it
passed and the time `T` it was issued, less 30 seconds. `GET /v1/sync?cursor=N.T`
([`routes/sync.ts`](../../server/src/core/routes/sync.ts)) then:

1. reads up to 100 of the user's events after sequence number `N`;
2. keeps only the last event per entity, and loads each entity's **current** state through the
   user-scoped loaders, dropping what the user can no longer see;
3. returns `{events, cursor, hasMore}`.

One detail matters when you read the code: events younger than 30 seconds are returned, but the
cursor does not move past them. On PostgreSQL a transaction that started earlier can commit a
lower sequence number after a later one is visible; holding the cursor back keeps such an event
from being skipped. The app may see the same event twice, which is harmless because it stores
current states.

Events are kept only for the retention period, except the latest one of each question, decision
and reply that still exists (D-136), so a sync from the beginning still brings every question the
user can see. Connection events go by age, so an app that syncs from the beginning reads the
connection list first (`GET /v1/connections`, spec 6.4). A cursor whose time `T` is
older than the retention period gets 410 `cursor_expired` (D-133): events after it, including
news of deleted questions, may be gone, so the app drops what it keeps and syncs from the
beginning. The retention run deletes only events older than the retention period, so a cursor
used within that period, even in the middle of reading old events page by page, misses none.

## Changing a question's state safely

All state changes go through `transition()`
([`transitions.ts`](../../server/src/core/transitions.ts)), driven by one table:

| Action | From | To | Who |
| --- | --- | --- | --- |
| `answer` | open, clarifying | decided | recipient |
| `clarify` | open | clarifying | recipient |
| `supplement` | clarifying | open | asker |
| `cancel` | open, clarifying | cancelled | asker |
| `deliver` | decided | delivered | asker |

The change is a single conditional `UPDATE` on the role, the current state and the `version`, and
it increments the version. When it matches no row, the server explains why: 409 with
`version_conflict`, `already_decided`, `cancelled` and so on; 403 `not_<role>` for the wrong
role; 404 for a non-party. D1 has no transactions, so when a later write in the same request
fails, `undoTransition` puts the question back.

There is no endpoint to delete a single question. Questions are deleted when the asker deletes
their account or by the retention run, and the other party gets a `question_deleted` event.

## Files

1. `POST /v1/assets` creates a row with the declared kind, type, size and SHA-256 and returns a
   signed upload URL, valid 15 minutes (HMAC-SHA256 with `ASSET_SIGNING_KEY`,
   [`assets/signing.ts`](../../server/src/core/assets/signing.ts)).
2. `PUT /v1/assets/{id}/content` checks the type, the size, the hash and the file's magic bytes,
   rejects secrets inside HTML, and stores the file
   ([`assets/lifecycle.ts`](../../server/src/core/assets/lifecycle.ts)).
3. Creating the question attaches the file. Uploads still unattached after a day are deleted.
4. Downloads are served with `nosniff` and `Content-Security-Policy: sandbox`, and HTML as an
   attachment, so a sample can never run as part of the server's origin.

## Limits

Rate limits are counted from stored rows, not from memory, so they hold across Workers isolates
and Node.js restarts; a decision search, which stores nothing of its own, adds to a per-hour count
in `request_counts` ([`limits.ts`](../../server/src/core/limits.ts)). A request over a limit gets
429 `rate_limited` with `retry-after`.

| Limit | Default |
| --- | --- |
| Questions per hour / per day | 60 / 600 |
| Questions per session per 10 minutes | 20 |
| Answers and replies per hour | 300 |
| Uploads per hour | 120 |
| Uploads not yet attached to a question, per user | 50 |
| Bytes of uploads declared in 24 hours, per user | 200 MiB |
| Invites per hour | 30 |
| Decision searches per hour | 120 |
| Window for merging an identical card | 600 seconds |

Each can be changed with a `LIMIT_…` environment variable (chapter 8).

## The daily retention run

`runRetention` ([`retention.ts`](../../server/src/core/retention.ts)) always deletes expired
sessions and invites, uploads left unattached for a day and search counts older than a day. Only
when `RETENTION_DAYS` is set does it also delete questions not updated for that many days (with
their files), older events and empty threads (D-088). komado.dev sets 90 days; a self-hosted
server keeps everything unless you set it. Work is done in batches, and what is left over
continues the next day.

## Tests

[`server/vitest.config.ts`](../../server/vitest.config.ts) has two projects: `*.node.test.ts` on
Node.js and `*.workers.test.ts` inside the Workers runtime. The `*-contract.ts` files are shared
suites that run against every database: PGlite, SQLite in memory, PostgreSQL through the `pg`
driver, and D1 ([`test/support/contracts.ts`](../../server/test/support/contracts.ts)). When you add
behavior, add it to a contract so all four databases are covered.

## In one sentence

The server is one core with two entries; every read is scoped to the parties, every state change
is a single version-checked update, and `/sync` gives each user the current state of what changed
for them.

Next, [chapter 6](./06-mac-app.md) opens the app.
