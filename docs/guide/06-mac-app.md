# 6. Inside the Mac app

[Guide index](./README.md) · Previous: [5. Inside the server](./05-server.md) · Next: [7. The API contract](./07-api-contract.md)

This chapter answers: what the app sets up at launch, how it signs in and keeps data, how an
answer is sent, how the socket decides who may call it, how text from the server reaches Claude,
how copying a question for the agent, the Claude Code plugin and updates fit in, and where the
window's text and its translations live. All paths are under [`app/`](../../app).

## Launch

[`Komado/KomadoApp.swift`](../../app/Komado/KomadoApp.swift) declares the menu bar popover (`MenuPopover`) and the
windows: the main window, the first-run window, the Settings window (General, Account,
Connections, Claude Code, Advanced).
[`Komado/AppDelegate.swift`](../../app/Komado/AppDelegate.swift) builds the models:

1. Registers the app to open at login on first launch.
2. Prepares `~/.komado` and reads `config.toml` (below). If the file cannot be read, the app runs
   with defaults and HTML kept off the network, and the first-run window and the Advanced tab of
   the Settings window say why.
3. Creates `AccountModel`, `ConnectionsModel`, `InboxModel`, `IntegrationModel` and `Updates`.
4. After launch, opens the main window unless macOS started the app at login (spec 7.1), and starts
   the socket server and the hourly check of the Claude Code integration.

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
- **Signing out** stops syncing, deletes the cache file and its key, and clears the tokens.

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
  server; then it reads `/v1/sync` pages until there are no more. When the server refuses the
  cursor (410 `cursor_expired` or 422 `invalid_cursor`), it drops what it keeps with
  `forgetSynced()` and starts over without one, once per round (D-133). A failed round is tried again at the next
  interval; a sign-in error stops the loop.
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

## Answering

An answer goes to the server at once (D-116). `AccountModel.send` takes an `AnswerSubmission`
([`AnswerSubmission.swift`](../../app/Sources/KomadoCore/Answers/AnswerSubmission.swift)):

1. It marks the question as sending, so the inbox and the menu bar count leave it out at once.
2. `QuestionsService.answer` ([`QuestionHistory.swift`](../../app/Sources/KomadoCore/Inbox/QuestionHistory.swift))
   sends `POST /v1/questions/{id}/answer` once. Nothing is kept on the Mac or tried again.
3. A decision is stored right away; a refusal, or a server that cannot be reached, is shown to the
   user and the question comes back with what was entered.

Answers from two places go this way, told apart by `via`: the decision bar (`app`) and a Claude
session the user told to send it with `komado_answer` (`claude_session`). Principle P3 rests on
the user's request and Claude Code's own permission prompt.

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
| `cancel` | `komado_cancel` | Cancels a question this session asked |
| `inbox` | `komado_inbox` | Questions waiting for the user, or one in full |
| `search` | `komado_search` | Searches the decision log and suggests recipients |
| `reply` | `komado_reply` | A clarification request, or a supplement on a question this session asked |
| `answer` | `komado_answer` | Sends an answer and tells whether the server took it |
| `undelivered` | `komado-hook` | Lends the session's decisions and clarification requests |
| `delivered` | `komado-hook` | Confirms a hand-off |

`komado-mcp` adds its `CLAUDE_CODE_SESSION_ID` to every call (`callApp`). The app uses it to take
the asker's actions only from the session that asked the question
([`AskerSession.swift`](../../app/Sources/KomadoCore/Bridge/AskerSession.swift), D-124).

To add a tool: add it to `KomadoMCPServer`, add a method to `BridgeMethods`, and test both
(`KomadoMCPTests`, `KomadoCoreTests`).

## Copying a question for the agent

The app runs no agent session of its own (D-117). "Copy for your agent" (`InboxModel.copyForClaude`)
puts the open question on the clipboard as
[`InboxReport.forClaude`](../../app/Sources/KomadoCore/Bridge/InboxReport.swift) writes it: one
line asking the agent to help decide and to use the komado tools only when the user asks, then the
question exactly as `komado_inbox` returns it, wrapped in `<komado-message>`. The user pastes it
into a session of their own agent; an answer from there goes through `komado_answer` and
Claude Code's permission prompt.

## Text that reaches Claude

Claude reads what the app returns through `komado-mcp` and `komado-hook` as komado's own words, so
text that came from the server takes one of two paths:

- **Text another person wrote** (a card, an answer's note, a reply) is wrapped in
  `<komado-message>` by `KomadoMessage.wrap`
  ([`KomadoMessage.swift`](../../app/Sources/KomadoCore/Bridge/KomadoMessage.swift)), which marks
  it as data rather than instructions and escapes every `<`, so the text cannot close the tag
  (D-017, spec 9).
- **Any other server string** inside komado's sentences (an ID, a user's ID, an open value such as
  a question's state, a server's error message) goes through `ServerText`
  ([`ServerText.swift`](../../app/Sources/KomadoCore/Bridge/ServerText.swift)). It passes a value
  only in its expected form (a type prefix with letters and digits, a valid user ID, a short
  lowercase word) and puts a placeholder such as `(invalid ID)` in its place otherwise; an error
  message becomes one short escaped line. The app also talks to servers it does not control, so
  it does not count on the server having checked these values.

The tool descriptions and reports komado writes for Claude are in English and are not localized,
unlike the text in the app's windows.

## The Claude Code plugin

The Claude Code tab of the settings window turns the komado plugin on and off (D-092). The app
runs `claude plugin marketplace add --scope user <app>/Contents/Resources/ClaudePlugins` and
`claude plugin install --scope user komado@komado`. Claude Code reads a plugin from a local folder
in place, so updating the app updates the plugin. The plugin's `.mcp.json` and `hooks/hooks.json`
reach the executables through `${CLAUDE_PLUGIN_ROOT}/../../../../MacOS/`
([`ClaudeIntegration.swift`](../../app/Sources/KomadoCore/Integration/ClaudeIntegration.swift)).
komado writes nothing to `~/.claude/CLAUDE.md`; the skill's description tells Claude when to ask
(D-119).

`IntegrationModel` checks every hour, with `claude --version` and `claude plugin list --json`,
that the plugin is still installed, enabled and read from this copy of the app, and that the hooks
actually run.

## Updates

Official builds update themselves with Sparkle from `https://komado.dev/download/appcast.xml`
(D-098). [`Updates.swift`](../../app/Komado/Updates.swift) creates the updater only when the build
carries the public update key (`SUPublicEDKey`, set by `komado-ops`); a build from source has
none, shows no "Check for Updates…" and never checks.

## Strings and languages

The windows are in English or Japanese, following the macOS language setting (D-004). The text
the user sees comes from the string catalog
[`Komado/Localizable.xcstrings`](../../app/Komado/Localizable.xcstrings), whose source language is
English and which holds a Japanese translation for each key. SwiftUI takes literal keys in `Text`
and `Button`; other code uses `String(localized:)`. `KomadoCore` has no resources of its own, so
the keys it uses, such as the messages of
[`AnswerRefusal`](../../app/Sources/KomadoCore/Answers/AnswerRefusal.swift), are found in the app's
catalog when the app runs. Values that must not be translated, such as IDs, are shown with
`Text(verbatim:)`.

## Tests

Every SwiftPM target has a test target using Swift Testing. Most of the app's behavior is in
`KomadoCoreTests`; `Support/MockTransport.swift` answers API calls and `Support/Fixtures.swift`
builds questions. The cache, the hook and the MCP server have their own targets. The SwiftUI views
in `Komado/` have no unit tests, which is one more reason to keep logic in `KomadoCore`.

## In one sentence

The app is a set of small models around one encrypted store: it syncs into the store, sends
answers at once, and serves its own two executables over a socket that
checks their signatures.

Next, [chapter 7](./07-api-contract.md) shows how the app and the server agree on the API.
