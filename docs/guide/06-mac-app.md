# 6. Inside the Mac app

[Guide index](./README.md) · Previous: [5. Inside the server](./05-server.md) · Next: [7. The API contract](./07-api-contract.md)

This chapter answers: what the app sets up at launch, how it signs in and keeps data, how an
answer waits out the undo window, how the socket decides who may call it, and how the consult
session, the Claude Code plugin and updates fit in. All paths are under [`app/`](../../app).

## Launch

[`Komado/KomadoApp.swift`](../../app/Komado/KomadoApp.swift) declares the menu bar popover (`MenuPopover`) and the
windows: the main window, the first-run window, the Settings window (General, Account,
Connections, Claude Code, Advanced) and one terminal window per session.
[`Komado/AppDelegate.swift`](../../app/Komado/AppDelegate.swift) builds the models:

1. Registers the app to open at login on first launch.
2. Prepares `~/.komado` and reads `config.toml` (below). If the file cannot be read, the app runs
   with defaults and HTML kept off the network, and the first-run window and the Advanced tab of
   the Settings window say why.
3. Applies the organization's managed preferences, if an MDM profile sets any (chapter 8).
4. Creates `AccountModel`, `ConnectionsModel`, `InboxModel`, `IntegrationModel`, `SessionsModel`,
   `ConsultSessionModel` and `Updates`.
5. After launch, starts the socket server and the hourly checks of the Claude Code integration and
   the consult session.

The app starts in the menu bar only (`LSUIElement`). `DockPresence`
([`Komado/DockPresence.swift`](../../app/Komado/DockPresence.swift)) switches it to a regular app,
with a Dock icon and the app menu (`KomadoCommands`), while one of its windows is open (D-109).

## `~/.komado`

[`KomadoHome.swift`](../../app/Sources/KomadoCore/Home/KomadoHome.swift) owns the folder, created
with mode 0700:

| Path | Holds |
| --- | --- |
| `config.toml` | `server` (an HTTPS URL, default `https://app.komado.dev`) and `[html] network = any / allowlist / none` with `allowlist` |
| `cache.db` | The encrypted local cache |
| `run/komado.sock` | The socket for `komado-mcp` and `komado-hook` (mode 0600) |
| `CLAUDE.md`, `.claude/` | The consult session's instructions and settings |

## Signing in

`AccountModel` ([`Komado/AccountModel.swift`](../../app/Komado/AccountModel.swift)) walks through
five steps: `terms` → `signIn` → `setUp` (choose an ID) → `done`, or `unreachable`.

- **Which provider.** On komado.dev the app uses the Google client built in by `komado-ops`.
  Any other server is asked for `/.well-known/komado`, and then the provider's
  `/.well-known/openid-configuration`
  ([`ServerDiscovery.swift`](../../app/Sources/KomadoCore/SignIn/ServerDiscovery.swift)).
- **How.** An authorization request with PKCE (S256) and a random `state` in
  `ASWebAuthenticationSession`, then the provider's ID token is exchanged for komado tokens
  ([`OIDCAuthorization.swift`](../../app/Sources/KomadoCore/SignIn/OIDCAuthorization.swift)).
- **Tokens.** `KomadoSession` ([`KomadoSession.swift`](../../app/Sources/KomadoCore/SignIn/KomadoSession.swift))
  keeps them in the Keychain (service `dev.komado.app.tokens`, one item per server), adds the
  bearer token to every request, and refreshes 60 seconds before expiry, sharing one refresh
  between concurrent calls.
- **Signing out** stops syncing and sending, deletes the cache file and its key, and clears the
  tokens. Answers still in the undo window stay saved for the same user.

## Sync and the encrypted cache

```mermaid
flowchart LR
  sync["SyncEngine<br/>30 s front / 60 s behind"] --> store["LocalStore"]
  store --> mem["MemoryLocalStore<br/>before sign-in, tests"]
  store --> sql["SQLCipherLocalStore<br/>~/.komado/cache.db"]
  views["Main window, notifications,<br/>socket methods"] --> store
```

- `SyncEngine` ([`SyncEngine.swift`](../../app/Sources/KomadoCore/Sync/SyncEngine.swift)) runs
  one round at a time. Without a cursor it first replaces the connections with the list from the
  server; then it reads `/v1/sync` pages until there are no more. A failed round is tried again at
  the next interval; a sign-in error stops the loop.
- `LocalStore` ([`LocalStore.swift`](../../app/Sources/KomadoCore/Sync/LocalStore.swift)) is the
  one interface everything reads. Each batch of events and the cursor are written together, so
  the cursor never moves past events that were not stored.
- `SQLCipherLocalStore`
  ([`KomadoCache/SQLCipherLocalStore.swift`](../../app/Sources/KomadoCache/SQLCipherLocalStore.swift))
  is one SQLite file encrypted as a whole with SQLCipher, opened through a vendored GRDB (D-091).
  Its 32-byte random key is in the Keychain (`dev.komado.app.cache-key`). The cache belongs to one
  server and one user: opening it for anyone else empties it first. A cache the key cannot open is
  recreated, since the server has everything again.
- **Offline launch.** The cache also keeps the signed-in user and the last sync time. When `/me`
  cannot be reached at launch, the app shows the last user's cache and keeps trying the server;
  the first successful round reads `/me` again.

## Answering, with the undo window

`AnswerQueue` ([`AnswerQueue.swift`](../../app/Sources/KomadoCore/Answers/AnswerQueue.swift)) is
where principle P3 lives:

1. `submit` saves the answer in the Keychain (`dev.komado.app.waiting-answers`, per server and
   user) before anything else, so a crash cannot lose it.
2. It waits 10 seconds. `undo` works only during this time.
3. It sends the answer. Network errors are retried every 30 seconds; a sign-in error keeps the
   answer for later; a 4xx refusal is reported to the user.
4. At the next launch, `resume` sends whatever was left waiting.

Answers from three places share this queue, told apart by `via`: the decision bar (`app`), a
Claude session sending directly with `komado_answer` (`claude_session`, with an Undo action in the
notification), and a draft Claude saved for the user to confirm (`claude_draft`,
[`ClaudeDrafts.swift`](../../app/Sources/KomadoCore/Answers/ClaudeDrafts.swift)).

## The socket and who may call it

`BridgeServer` ([`BridgeServer.swift`](../../app/Sources/KomadoCore/Bridge/BridgeServer.swift))
listens on `~/.komado/run/komado.sock`, one thread per connection, newline-delimited JSON. Before
serving a connection it asks `CodeSignaturePeerVerifier`
([`BridgePeer.swift`](../../app/Sources/KomadoCore/Bridge/BridgePeer.swift)):

- the peer must run as the same user, and
- in a signed build, its code signature must satisfy `anchor apple generic`, the app's own team,
  and the identifier `dev.komado.app.mcp` or `dev.komado.app.hook`, checked against the
  connection's audit token;
- in an unsigned development build, the peer's executable must be `komado-mcp` or `komado-hook`
  inside this app's `Contents/MacOS`.

The methods are in [`Komado/Bridge.swift`](../../app/Komado/Bridge.swift):

| Method | Called by | Does |
| --- | --- | --- |
| `ask` | `komado_ask` | Resolves the recipient and sends the question |
| `status` | `komado_status` | One question, or this session's recent ones |
| `cancel` | `komado_cancel` | Cancels the user's own question |
| `inbox` | `komado_inbox` | Questions waiting for the user, or one in full |
| `search` | `komado_search` | Searches the decision log and suggests recipients |
| `reply` | `komado_reply` | A clarification request or a supplement |
| `answer` | `komado_answer` | Queues an answer behind the undo window, or saves a draft |
| `undelivered` | `komado-hook` | Lends the session's decisions and clarification requests |
| `delivered` | `komado-hook` | Confirms a hand-off |

To add a tool: add it to `KomadoMCPServer`, add a method to `BridgeMethods`, and test both
(`KomadoMCPTests`, `KomadoCoreTests`).

## The consult session and the sessions view

- The **consult session** is a background Claude Code session in `~/.komado` that helps the recipient
  read and decide, started with `claude --bg` and `/loop 10m`
  ([`ConsultSessionLauncher.swift`](../../app/Sources/KomadoCore/ConsultSession/ConsultSessionLauncher.swift)).
  It gets only komado's MCP server (`--strict-mcp-config`), and its `.claude/settings.json` allows
  reading tools, asks before every `komado_answer` and `komado_reply`, and denies the rest. A file
  the user edited is never overwritten; the app shows the difference instead.
- The **sessions view**, the Sessions box of the main window, lists `claude agents --json` every 15 seconds and opens a session with
  `claude attach` in a terminal view (SwiftTerm).

## The Claude Code plugin and the CLAUDE.md guidance

The settings window has two parts (D-092):

- **komado plugin.** The app runs `claude plugin marketplace add --scope user
  <app>/Contents/Resources/ClaudePlugins` and `claude plugin install --scope user komado@komado`.
  Claude Code reads a plugin from a local folder in place, so updating the app updates the plugin.
  The plugin's `.mcp.json` and `hooks/hooks.json` reach the executables through
  `${CLAUDE_PLUGIN_ROOT}/../../../../MacOS/`
  ([`ClaudeIntegration.swift`](../../app/Sources/KomadoCore/Integration/ClaudeIntegration.swift)).
- **Guidance in CLAUDE.md.** A short block between `<!-- komado:begin -->` and
  `<!-- komado:end -->` in `~/.claude/CLAUDE.md`
  ([`ClaudeGuidance.swift`](../../app/Sources/KomadoCore/Integration/ClaudeGuidance.swift)).

`IntegrationModel` checks every hour, with `claude --version` and `claude plugin list --json`,
that the plugin is still installed, enabled and read from this copy of the app, and that the hooks
actually run.

## Updates

Official builds update themselves with Sparkle from `https://komado.dev/download/appcast.xml`
(D-098). [`Updates.swift`](../../app/Komado/Updates.swift) creates the updater only when the build
carries the public update key (`SUPublicEDKey`, set by `komado-ops`); a build from source has
none, shows no "Check for Updates…" and never checks.

## Tests

Every SwiftPM target has a test target using Swift Testing. Most of the app's behavior is in
`KomadoCoreTests`; `Support/MockTransport.swift` answers API calls and `Support/Fixtures.swift`
builds questions. The cache, the hook and the MCP server have their own targets. The SwiftUI views
in `Komado/` have no unit tests, which is one more reason to keep logic in `KomadoCore`.

## In one sentence

The app is a set of small models around one encrypted store: it syncs into the store, answers
through a queue that waits 10 seconds, and serves its own two executables over a socket that
checks their signatures.

Next, [chapter 7](./07-api-contract.md) shows how the app and the server agree on the API.
