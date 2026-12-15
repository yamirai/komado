# 3. Local development

[Guide index](./README.md) · Previous: [2. Architecture](./02-architecture.md) · Next: [4. A question, end to end](./04-a-question-end-to-end.md)

This chapter answers: what to install, which commands build and test each part, what CI runs, and
how far you can get without a real sign-in provider.

## Tools

| Tool | Version | Used for |
| --- | --- | --- |
| Node.js | 26 (`engines` in [`package.json`](../../package.json)) | The server and the spec |
| pnpm | 12.29.0 (`packageManager` in `package.json`) | The JavaScript workspace (`server`, `spec`) |
| Xcode 26 (Swift 6.2 or later, which the app's packages require) | macOS 14 is the deployment target | The app |
| XcodeGen | any recent | Generating `app/Komado.xcodeproj` |

The repository has no `.nvmrc`; CI reads the Node version from `package.json`.

```sh
pnpm install            # at the repository root: installs server and spec
brew install xcodegen   # once, for the app
```

## Commands by area

| Area | Command (from the repository root unless noted) | What it does |
| --- | --- | --- |
| All JS | `pnpm test` / `pnpm typecheck` | Runs `test` and `typecheck` in `server` (`spec` has neither) |
| All JS | `pnpm lint` / `pnpm format:check` | oxlint and oxfmt (Markdown and `spec/generated` are skipped) |
| Spec | `pnpm --dir spec build` | TypeSpec → OpenAPI, JSON Schema, TypeScript types and validators in `spec/generated` |
| Spec | `pnpm --dir spec check` | Builds and fails if `spec/generated` differs from what is committed |
| Server | `pnpm --dir server test` | Vitest: the `node` project and the `workers` project |
| Server | `pnpm --dir server typecheck` | `tsc` against the generated API types |
| Server | `pnpm --dir server build` then `pnpm --dir server start` | Bundles and runs the Node.js server (`dist/node.mjs`) |
| App | `cd app && swift test` | Builds every SwiftPM target, including the generated API client, and runs the Swift Testing suites |
| App | `cd app && xcodegen generate` | Generates `Komado.xcodeproj` from `project.yml` |
| App | `cd app && xcodebuild -project Komado.xcodeproj -scheme Komado -destination 'platform=macOS' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO build` | Builds the app the way CI does |
| App | `scripts/vendor-grdb.sh --check` | Checks that the upstream tag is still at the commit the script records, and that `app/Vendor/GRDB` matches it plus `app/Vendor/GRDB.patch` |
| Repository | `scripts/check-spdx.sh` | Lists source files without the `SPDX-License-Identifier: Apache-2.0` header |

Notes:

- **Swift package plugins.** The first `xcodebuild` asks Xcode to trust the OpenAPI generator
  plugin. Pass `-skipPackagePluginValidation` (and `-skipMacroValidation` if Xcode asks) on the
  command line, or trust the plugin once in Xcode.
- **PostgreSQL in server tests.** The contract tests run against PGlite, SQLite, PostgreSQL and
  D1. Without `TEST_DATABASE_URL` the PostgreSQL run uses PGlite behind a socket, so no database
  server is needed. CI sets `TEST_DATABASE_URL` to a real `postgres:19` service.
- **No `wrangler dev`.** [`server/wrangler.jsonc`](../../server/wrangler.jsonc) exists only so that
  the Workers tests run under `@cloudflare/vitest-plugin`. komado.dev's real configuration lives
  in `komado-ops`.

## Running the server on your Mac

```sh
export OIDC_CLIENT_ID=local-development          # required
export ASSET_SIGNING_KEY=local-development-only  # required
export PUBLIC_ORIGIN=http://127.0.0.1:8787       # required
export SQLITE_PATH="$TMPDIR/komado-dev.db"       # keep the database out of the repository
export ASSET_DIR="$TMPDIR/komado-dev-assets"
pnpm --dir server build && pnpm --dir server start
curl http://127.0.0.1:8787/.well-known/komado
```

The server applies its migrations at start and listens on port 8787 (`PORT`). Without
`OIDC_ISSUER` it trusts Google's sign-in; without `DATABASE_URL` it uses SQLite. It stores files
on disk under `ASSET_DIR`. Chapter 8 explains each setting.

### Why the app cannot simply use `http://localhost`

The app accepts only an HTTPS server: `server` in `~/.komado/config.toml` must be an `https://` URL
([`KomadoHome.swift`](../../app/Sources/KomadoCore/Home/KomadoHome.swift)), and the discovery step
requires HTTPS for the server and for the sign-in provider's endpoints
([`ServerDiscovery.swift`](../../app/Sources/KomadoCore/SignIn/ServerDiscovery.swift)). To sign in
to a local server from the app you need:

1. an HTTPS reverse proxy in front of port 8787, with a certificate your Mac trusts, and
2. a real OpenID Connect client registered with the redirect URI `dev.komado.app:/oauth2redirect`,
   whose issuer and client ID you pass as `OIDC_ISSUER` and `OIDC_CLIENT_ID`. Chapter 8, "The
   choices to make first", describes both the client and the proxy.

Most changes do not need this. The server's test harness
([`server/test/support/harness.ts`](../../server/test/support/harness.ts)) builds the whole app
with an in-memory file store, a verifier that accepts any ID token and a controllable clock. The
app's tests use `MockTransport`
([`app/Tests/KomadoCoreTests/Support/MockTransport.swift`](../../app/Tests/KomadoCoreTests/Support/MockTransport.swift))
to answer API calls without a server.

### Keep your real `~/.claude` and `~/.komado` out of experiments

The app writes to `~/.komado`, and the Claude Code integration runs `claude plugin` commands that
change `~/.claude`. When you try integration changes by hand, point Claude Code at a throwaway
directory with `CLAUDE_CONFIG_DIR`, as in:

```sh
export CLAUDE_CONFIG_DIR="$(mktemp -d)"
claude plugin validate app/resources/ClaudePlugins
claude plugin marketplace add --scope user "$PWD/app/resources/ClaudePlugins"
```

## What CI runs

[`.github/workflows/ci.yml`](../../.github/workflows/ci.yml) runs on pushes to `main` and on pull
requests. A first job, [`scripts/ci-changes.sh`](../../scripts/ci-changes.sh), decides which areas
changed, and only those jobs run:

| Job | Runs when | Steps |
| --- | --- | --- |
| `spdx` | always | `scripts/check-spdx.sh` |
| `spec` | `spec/` changed | `pnpm --dir spec check` |
| `lint` | `spec/` or `server/` changed | `pnpm lint`, `pnpm format:check` |
| `server` | `server/`, the generated TypeScript types or `spec/package.json` changed | typecheck and tests, with a PostgreSQL service |
| `app` | `app/` or `spec/generated/openapi.yaml` changed | `vendor-grdb.sh --check`, `swift test`, XcodeGen, `xcodebuild` (macOS 26 runner) |
| `ci-ok` | always | The single required check: a job whose area changed must succeed, and a job skipped because its area did not change counts as passed. It prints the result each job handed over |

Changes to the workflow, the actions or `ci-changes.sh` run every job. Changes to the root
JavaScript files (`package.json`, `pnpm-lock.yaml` and the lint and format settings) run `spec`
and `server`.

The actions the workflow uses are locked to commits in
[`.github/workflows/actions.lock`](../../.github/workflows/actions.lock) (D-103). After adding or
changing a `uses:` line, run `gh actions-lock` (the `github/gh-actions-lock` extension) and commit
the lockfile with it; `gh actions-lock --verify` checks it without writing. The repository's own
action is referenced as `$/.github/actions/setup-pnpm`, so it is locked too. Container images, in
the workflow and in `server/Dockerfile`, are pinned by digest.

## In one sentence

`pnpm test`, `pnpm --dir spec check` and `swift test` cover most of the code without any service;
signing in from the app needs HTTPS and a real OpenID Connect client.

Next, [chapter 4](./04-a-question-end-to-end.md) follows the running example through the code.
