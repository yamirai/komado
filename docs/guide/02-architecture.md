# 2. Architecture

[Guide index](./README.md) · Previous: [1. What komado does](./01-what-komado-does.md) · Next: [3. Local development](./03-local-development.md)

This chapter answers: which programs make up komado, what each is responsible for, where the
boundaries between them are, and where their code lives.

## Components

```mermaid
flowchart LR
  subgraph asker["Asker's Mac"]
    cc["Claude Code"]
    plugin["komado plugin<br/>(skill, MCP, hooks)"]
    mcp["komado-mcp"]
    hook["komado-hook"]
    appA["komado app"]
    cc --- plugin
    plugin -- stdio --> mcp
    plugin -- hooks --> hook
    mcp -- socket --> appA
    hook -- socket --> appA
  end
  subgraph recipient["Recipient's Mac"]
    appB["komado app"]
  end
  server[("komado server")]
  appA -- HTTPS --> server
  appB -- HTTPS --> server
```

| Component | Runs where | Responsible for | Code |
| --- | --- | --- | --- |
| **komado app** | Each user's Mac, in the menu bar | Sign-in, syncing with the server, notifications, the main window, connections, the encrypted local cache, and serving `komado-mcp` and `komado-hook` over a socket | [`app/Komado`](../../app/Komado), [`app/Sources/KomadoCore`](../../app/Sources/KomadoCore), [`app/Sources/KomadoCache`](../../app/Sources/KomadoCache) |
| **komado-mcp** | Inside the app bundle; Claude Code starts it | The stdio MCP server with the seven `komado_*` tools; forwards each call to the app | [`app/Sources/KomadoMCP`](../../app/Sources/KomadoMCP), [`app/Tools/komado-mcp`](../../app/Tools/komado-mcp) |
| **komado-hook** | Inside the app bundle; Claude Code runs it at `Stop` and `UserPromptSubmit` | Takes answers and clarification requests for the session from the app and passes them to Claude | [`app/Sources/KomadoHook`](../../app/Sources/KomadoHook), [`app/Tools/komado-hook`](../../app/Tools/komado-hook) |
| **komado plugin** | Inside the app bundle; installed into Claude Code | Holds the komado skill, the MCP server entry and the hooks entry | [`app/resources/ClaudePlugins`](../../app/resources/ClaudePlugins) |
| **Consult session** | The recipient's Mac, as a background Claude Code session | Helps the recipient read and decide; never answers on its own | [`app/Sources/KomadoCore/ConsultSession`](../../app/Sources/KomadoCore/ConsultSession) |
| **komado server** | komado.dev (Cloudflare Workers) or a self-hosted server (Node.js) | Stores and delivers questions, answers, the decision log, connections and files | [`server/src`](../../server/src) |
| **API spec** | Build time | The contract between the app and the server, written in TypeSpec; generated code on both sides | [`spec`](../../spec) |

## Three boundaries to keep in mind

1. **Only the app talks to the server.** `komado-mcp` and `komado-hook` never open a network
   connection. Everything goes through the app, which holds the tokens and the cache.
2. **Only the app's own executables may use the socket.** The socket
   `~/.komado/run/komado.sock` has mode 0600, and the app checks the code signature of each
   process that connects: it must be `dev.komado.app.mcp` or `dev.komado.app.hook` from the same
   team (D-072). Chapter 6 shows how unsigned development builds are handled.
3. **The server sees only parties.** Every query that reads questions, decisions, replies or files
   goes through functions that take the signed-in user, so a non-party gets "not found"
   ([`server/src/core/scope.ts`](../../server/src/core/scope.ts)).

## Inside the app

The Swift code is split so that almost all logic can be tested with `swift test`, without Xcode
([`app/Package.swift`](../../app/Package.swift)):

| Target | Holds | Depends on |
| --- | --- | --- |
| `KomadoAPI` | The API client and types, generated from `spec/generated/openapi.yaml` at build time | swift-openapi-generator |
| `KomadoCore` | The app's logic: sign-in, sync, the main window, answers, the socket bridge, Claude Code integration, `~/.komado` | `KomadoAPI`, TOMLKit |
| `KomadoCache` | The encrypted local cache (SQLCipher through a vendored GRDB) | `KomadoCore`, `Vendor/GRDB` |
| `KomadoMCP`, `KomadoHook` | The logic of the two executables | `KomadoCore` |
| `Komado` (Xcode) | The SwiftUI app shell: windows, menu, models | all of the above, SwiftTerm, Sparkle |

The Xcode project is generated from [`app/project.yml`](../../app/project.yml) with XcodeGen and is
not committed. The app target embeds `komado-mcp` and `komado-hook` in `Contents/MacOS` and the
plugin folder in `Contents/Resources/ClaudePlugins`. Only the app links SQLCipher and Sparkle; the
two executables stay small.

## Inside the server

One TypeScript code base runs on two platforms:

| Layer | Holds | Code |
| --- | --- | --- |
| `core` | Routes (Hono), domain logic, auth, limits, retention; no platform code | [`server/src/core`](../../server/src/core) |
| `adapters` | Databases (D1, SQLite, PostgreSQL through Kysely), file storage (R2, disk, S3-compatible), migrations | [`server/src/adapters`](../../server/src/adapters) |
| `entry` | `workers.ts` for Cloudflare Workers (komado.dev) and `node.ts` for self-hosting | [`server/src/entry`](../../server/src/entry) |

## Two repositories

| Repository | Visibility | Holds |
| --- | --- | --- |
| `komado` (this one) | Private until it is published as OSS (Apache License 2.0) | The app, the server, the spec |
| `komado-ops` | Private | The komado.dev deployment, signing and notarizing official builds, the download site, runbooks, secrets |

`komado-ops` holds no komado code. It takes this repository at an `app-vX.Y.Z` or
`server-vX.Y.Z` tag and builds from it (D-095, D-096). Secrets such as the Developer ID
certificate, the Sparkle signing key and the Google client ID never appear here; the app reads
them from build settings that are empty by default.

## In one sentence

The Mac app is the hub: Claude Code reaches it through two bundled executables over a guarded
socket, and only the app talks to the server, which runs the same core on Workers or Node.js.

Next, [chapter 3](./03-local-development.md) gets the code building on your Mac.
