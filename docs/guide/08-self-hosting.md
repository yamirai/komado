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
  data[("/data volume")]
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
- `postgres` (`postgres:19-bookworm`) with a health check; `komado` waits for it.

No public image of the server is released (D-139, D-140), so Compose builds it from the source. Set `KOMADO_IMAGE` to use an image you built elsewhere.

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

Images and one-pager HTML are kept as files under `ASSET_DIR` (`/data/assets` in the image), so a
self-hosted server runs as one container (D-122).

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

1. The user sets the server to `https://komado.example.com`.
2. The app reads `https://komado.example.com/.well-known/komado`. It must list API version `v1`
   and name the sign-in provider (`issuer` and `clientId`).
3. The app reads the provider's `/.well-known/openid-configuration`; the issuer, the authorization
   endpoint and the token endpoint must all be HTTPS.
4. The user signs in with PKCE, and the app exchanges the ID token at `POST /v1/auth/token`.

If any step fails, the first-run window says which one.

## Organizations

Every setting comes from `~/.komado/config.toml` on each Mac (D-120); komado reads no managed
preferences. For organizations that use Claude Code with zero data retention, the README describes fixing the
server and distributing the komado plugin through Claude Code's managed settings.

## Keeping it running

- **Upgrades:** rebuild from a newer `server-vX.Y.Z` tag and restart; migrations run at start. When the tag
  raises the PostgreSQL major version in `docker-compose.yml`, move the data first (below).
- **Health:** `GET /.well-known/komado` answers without signing in.
- **Logs:** the server keeps no access log of its own; errors go to the container's output.

### Moving to a new PostgreSQL major version

The data files of one PostgreSQL major version cannot be read by the next, so the `postgres` image
refuses to start on a volume written by the previous version (D-127). From the directory with
`docker-compose.yml`, still on the old version:

```sh
docker compose exec -T postgres pg_dump -U komado -d komado -Fc > komado.dump
docker compose down
```

Check that `komado.dump` is not empty and keep it until the new version runs. Then take the newer
`docker-compose.yml`, replace the volume and restore the dump before the server starts:

```sh
docker volume rm "$(basename "$PWD")_postgres-data"
docker compose up -d --wait postgres
docker compose exec -T postgres pg_restore -U komado -d komado < komado.dump
docker compose up -d
```

The volume name starts with the Compose project name, which is the directory name unless
`COMPOSE_PROJECT_NAME` or `-p` sets another; `docker volume ls` shows it. To go back, restore the
same dump into the previous version the same way.

## In one sentence

A self-hosted server is one Node.js container and PostgreSQL behind your HTTPS proxy; you choose
the sign-in provider, the origin, where files go and how long data stays, and the app finds the
rest through `/.well-known/komado`.

Next, [chapter 9](./09-contributing.md) covers how changes are made.
