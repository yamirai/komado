# 8. Running your own server

[Guide index](./README.md) · Previous: [7. The API contract](./07-api-contract.md) · Next: [9. Contributing](./09-contributing.md)

This chapter answers: what a self-hosted komado server consists of, which choices you have to
make before starting it, how the app finds it, and what an organization can enforce on its Macs.
The exact `.env` and the full list of settings are in the [README](../../README.md#running-your-own-server);
this chapter explains what to choose and why.

## What you run

```mermaid
flowchart LR
  app["komado app<br/>(each Mac)"]
  proxy["HTTPS reverse proxy<br/>PUBLIC_ORIGIN"]
  komado["komado container<br/>Node.js, port 8787"]
  pg[("PostgreSQL")]
  data[("/data volume<br/>or S3 bucket")]
  idp["Your OIDC provider"]
  app -- HTTPS --> proxy --> komado
  komado --> pg
  komado --> data
  app -- sign-in --> idp
  komado -- token keys --> idp
```

[`server/docker-compose.yml`](../../server/docker-compose.yml) starts two services:

- `komado`, built from [`server/Dockerfile`](../../server/Dockerfile): the Node.js entry bundled
  with esbuild, running as the unprivileged `node` user and speaking plain HTTP on port 8787, which
  Compose publishes only on the host's `127.0.0.1:8787`. It applies the database migrations at
  start.
- `postgres` (`postgres:18-bookworm`) with a health check; `komado` waits for it.

No image is published while the repository is private (D-095, D-097), so Compose builds it from
the source. Set `KOMADO_IMAGE` to use an image you built elsewhere.

## The choices to make first

### 1. Sign-in provider

komado has no passwords; people sign in with your OpenID Connect provider. Register a **public
native client** (no client secret) that allows PKCE and the redirect URI
`dev.komado.app:/oauth2redirect`, with the scopes `openid` and `email`. Give the server its
issuer (`OIDC_ISSUER`) and client ID (`OIDC_CLIENT_ID`).

- The server identifies a user by issuer and subject and never stores the e-mail address.
- To let only your organization's accounts in, set `SIGN_IN_DOMAINS` (comma-separated). The
  server then requires a verified e-mail address in one of those domains.

### 2. HTTPS and the public origin

The app connects only over HTTPS, so put a reverse proxy with a certificate in front of port 8787
and set `PUBLIC_ORIGIN` to its address. The server uses it for invite links and for the signed URLs
of images and HTML, and does not start without it (D-104): the request's own origin would be the
proxy's internal one, and a client could choose it.

### 3. Database

Compose uses PostgreSQL through `DATABASE_URL`. Without `DATABASE_URL` the server uses a SQLite
file (`SQLITE_PATH`, `/data/komado.db` in the image), which is fine for a small team on one
machine. Both are covered by the same contract tests (chapter 5).

### 4. File storage

Images and one-pager HTML go to `/data/assets` by default. Set `S3_BUCKET` with `S3_ENDPOINT`,
`S3_REGION`, `S3_ACCESS_KEY_ID` and `S3_SECRET_ACCESS_KEY` to keep them in an S3-compatible bucket
instead, so several containers can share them. The server signs requests itself (AWS Signature
Version 4) and uses path-style URLs, which most S3-compatible services accept (D-090).

### 5. How long data is kept

Without `RETENTION_DAYS`, questions, decisions and sync events are kept without limit. With it,
the server deletes questions not updated for that many days, their files and older events once a
day, starting at launch (D-088). komado.dev uses 90 days. Expired sessions and invites, and
uploads never attached to a question, are always cleaned up.

### 6. Limits

The send-rate limits (chapter 5) can be changed with `LIMIT_<NAME>`, for example
`LIMIT_QUESTIONS_PER_HOUR=120`. An unknown `LIMIT_…` name stops the server at start, so a typo
does not go unnoticed. The Compose file passes only the variables it lists, so add any `LIMIT_…`
you use to the `environment` of the `komado` service.

### 7. Secrets and backups

`ASSET_SIGNING_KEY` and `POSTGRES_PASSWORD` should be long random values kept outside the
repository (`.env` next to `docker-compose.yml`, never committed). Keep `/data` and the PostgreSQL
data on encrypted storage and back them up; komado.dev takes no backups, but a self-hosted server
is yours to protect.

## How the app finds your server

1. The user (or an MDM profile) sets the server to `https://komado.example.com`.
2. The app reads `https://komado.example.com/.well-known/komado`. It must list API version `v1`
   and name the sign-in provider (`issuer` and `clientId`).
3. The app reads the provider's `/.well-known/openid-configuration`; the issuer, the authorization
   endpoint and the token endpoint must all be HTTPS.
4. The user signs in with PKCE, and the app exchanges the ID token at `POST /v1/auth/token`.

If any step fails, the first-run window says which one.

## What an organization can enforce

An MDM configuration profile sets managed preferences in the `dev.komado.app` domain. The app
reads them only when they are enforced, once at launch
([`ManagedSettings.swift`](../../app/Sources/KomadoCore/Home/ManagedSettings.swift)):

| Key | Effect |
| --- | --- |
| `Server` | Replaces the user's server; the app hides **Change…** |
| `HTMLNetwork`, `HTMLAllowlist` | What one-pager HTML may load; the stricter of the profile and the user's setting applies, and two allowlists are intersected |
| `ClaudeIntegration` | Which parts connecting Claude Code turns on: `plugin`, `guidance` |

For organizations that use Claude Code with zero data retention, the README describes fixing the
server, distributing the komado plugin through Claude Code's managed settings, and what still works
without background sessions.

## Keeping it running

- **Upgrades:** rebuild from a newer `server-vX.Y.Z` tag and restart; migrations run at start.
- **Health:** `GET /.well-known/komado` answers without signing in.
- **Metrics:** `pnpm --dir server metrics [since] [until]` prints the spec 10 metrics for a period as JSON, from the
  database the Node.js server uses (`DATABASE_URL` or `SQLITE_PATH`)
  ([`src/entry/metrics.ts`](../../server/src/entry/metrics.ts)).
- **Logs:** the server keeps no access log of its own; errors go to the container's output.

## In one sentence

A self-hosted server is one Node.js container and PostgreSQL behind your HTTPS proxy; you choose
the sign-in provider, the origin, where files go and how long data stays, and the app finds the
rest through `/.well-known/komado`.

Next, [chapter 9](./09-contributing.md) covers how changes are made.
