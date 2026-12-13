---
paths:
  - "app/**"
---

# App: targets, API client, concurrency and errors

`docs/guide/02-architecture.md` ("Inside the app") lists the targets and `docs/guide/06-mac-app.md`
explains launch, sign-in, sync and the cache.

## Targets

- **R-064** Put logic in the SwiftPM targets under `app/Sources`, where `swift test` covers it, and keep `app/Komado` to the SwiftUI shell: views, `@Observable` models, the app delegate and the socket method handlers. Basis: D-043, `app/Package.swift`, `docs/guide/06-mac-app.md` ("Tests")
- **R-065** Keep the direction `KomadoAPI` ← `KomadoCore` ← `KomadoCache`, `KomadoMCP`, `KomadoHook` ← the app, with no SwiftUI or AppKit in `app/Sources`; SQLCipher (through the vendored GRDB) is linked only into `KomadoCache` and the app, and Sparkle only into the app. Basis: D-091, D-098, `app/Package.swift`, `app/project.yml`
- **R-066** Keep the executables in `app/Tools` to a `main.swift` that calls into their library target. Basis: `app/Tools/komado-mcp/main.swift`, `app/Tools/komado-hook/main.swift`

## API client

- **R-067** Use the generated `Components.Schemas` types and `Client` directly. Keep `KomadoAPI` to the generated code plus its small additions, and write a local `Decodable` only for a format outside the OpenAPI document (OIDC discovery, hook input, `claude` output). Basis: D-044, `app/Sources/KomadoAPI/Client+Komado.swift`, `app/Sources/KomadoCore/SignIn/ServerDiscovery.swift`
- **R-068** Read an open value through `OpenValue`: compare `.known`, handle `nil` (a value added by a later version) explicitly, and build a value with `.init(.x)`; give a new open schema an `OpenValue` conformance in `OpenValue.swift`. Basis: D-129, `app/Sources/KomadoAPI/OpenValue.swift`, `app/Sources/KomadoCore/Answers/AnswerSubmission.swift`
- **R-069** Skip a `/sync` event or file kind the app does not know instead of failing. Basis: D-129, `app/Sources/KomadoCore/Sync/SyncEngine.swift`
- **R-070** Handle a response with a `switch` over its cases: map `.unauthorized` to signing out, check a problem by `code.known`, and end with a `default` that throws the type's failure. Basis: `app/Sources/KomadoCore/Inbox/QuestionHistory.swift`, `app/Sources/KomadoCore/Connections/ConnectionsService.swift`, `app/Sources/KomadoCore/Sync/SyncEngine.swift`

## Errors

- **R-071** Give a type that can fail a nested `Failure` (an enum, or a struct with a message) that is `Error` and `Equatable`; use an empty struct for a marker error. Basis: `app/Sources/KomadoCore/SignIn/KomadoSession.swift`, `app/Sources/KomadoCore/Inbox/QuestionHistory.swift`, `app/Sources/KomadoCore/Sync/SyncEngine.swift` (`CursorRefused`)
- **R-072** Recognise an expired sign-in with `catch where KomadoSession.requiresSignIn(error)`. Basis: `app/Sources/KomadoCore/SignIn/KomadoSession.swift`, `app/Komado/AccountModel.swift`

## Concurrency

- **R-073** Make a service with shared mutable state an `actor`, and other types `Sendable` structs or enums. Use `@unchecked Sendable` only for state guarded by a lock or confined to a socket thread, with a comment that says which. Basis: `app/Sources/KomadoCore/Sync/SyncEngine.swift`, `app/Sources/KomadoCore/SignIn/KomadoSession.swift`, `app/Sources/KomadoCore/Bridge/BridgeServer.swift`
- **R-074** Run blocking socket I/O on its own threads, not in Swift's cooperative thread pool. Basis: `app/Sources/KomadoCore/Bridge/BridgeServer.swift`, `app/Sources/KomadoMCP/KomadoMCPServer.swift`
- **R-075** After awaiting the network, call `try Task.checkCancellation()` before writing what arrived, so a result that comes back after sign-out is not stored. Basis: `app/Sources/KomadoCore/Sync/SyncEngine.swift`, `app/Komado/AccountModel.swift`
- **R-076** Inject what a test must replace (`transport`, `store`, `now`, `sleep`, `defaults: UserDefaults = .standard`, `KomadoHome(root:)`) as an init parameter with the production default, and hold the cache as `any LocalStore`. Basis: `app/Sources/KomadoCore/SignIn/KomadoSession.swift`, `app/Sources/KomadoCore/Sync/SyncEngine.swift`, `app/Sources/KomadoCore/Sync/LocalStore.swift`

## Style and storage

- **R-077** Make a library's API `public` with an explicit `public init`, and leave helpers internal or `private`. Basis: `app/Sources/KomadoCore/Sync/SyncEngine.swift`, `app/Sources/KomadoCore/Bridge/InboxReport.swift`
- **R-078** Write `///` doc comments as prose about behaviour and the reason for it, without `- Parameter:` sections or `MARK:` lines. Basis: `app/Sources/KomadoCore/Sync/SyncEngine.swift`, `app/Sources/KomadoCore/Bridge/KomadoMessage.swift`
- **R-079** Group `KomadoCore` by feature folder (`Sync/`, `Inbox/`, `Bridge/`, …), name extension files `Type+Topic.swift`, keep stateless logic in a namespace `enum`, and name app files `*Model.swift` and `*View.swift`. Basis: `app/Sources/KomadoCore`, `app/Sources/KomadoCore/URL+Secure.swift`, `app/Sources/KomadoCore/Bridge/ServerText.swift`, `app/Komado`
- **R-080** Keep tokens and keys in the Keychain through `KeychainItem`, never in `~/.komado`. Basis: D-007, D-046, `app/Sources/KomadoCore/KeychainItem.swift`, `docs/spec.md` 7.8
- **R-081** Connect only over HTTPS, or HTTP to localhost, checked with `isSecureTransport`. Basis: `app/Sources/KomadoCore/URL+Secure.swift`, `app/Sources/KomadoCore/SignIn/ServerDiscovery.swift`
