---
paths:
  - "app/Sources/**"
  - "app/Komado/Bridge.swift"
  - "app/Tools/**"
  - "app/resources/ClaudePlugins/**"
---

# App: Claude Code integration and text that reaches Claude

`docs/guide/06-mac-app.md` ("The socket and who may call it", "Text that reaches Claude") and
`docs/spec.md` 8 and 9 explain the integration and the threats.

- **R-088** Wrap text written by another person with `KomadoMessage.wrap` before Claude reads it. Basis: D-017, D-028, `app/Sources/KomadoCore/Bridge/KomadoMessage.swift`
- **R-089** Pass every other string from the server that reaches Claude through `ServerText` (`id`, `handle`, `word`, `line`). Basis: D-129, `app/Sources/KomadoCore/Bridge/ServerText.swift`, `app/Sources/KomadoCore/Bridge/InboxReport.swift`
- **R-090** Write text for Claude (tool descriptions, reports, `BridgeError` messages) as fixed English, not localized. Basis: `app/Sources/KomadoMCP/KomadoMCPServer.swift`, `app/Sources/KomadoCore/Bridge/BridgeMessage.swift`
- **R-091** Keep the socket at mode 0600 under the 0700 `~/.komado/run`, and accept a peer only through the checks in `BridgePeer`. Basis: D-009, D-072, `app/Sources/KomadoCore/Bridge/UnixSocket.swift`, `app/Sources/KomadoCore/Bridge/BridgePeer.swift`
- **R-092** Let an action on a question the user asked (cancelling, adding information) come only from the session that asked it, with `AskerSession.check`. Basis: D-124, `app/Sources/KomadoCore/Bridge/AskerSession.swift`, `app/Komado/Bridge.swift`
- **R-093** Read a file named by Claude only through `AttachmentFile`: a regular file inside the session's directory after resolving links, within the size limit, with its type taken from its first bytes. Basis: D-073, D-074, `app/Sources/KomadoCore/Ask/AttachmentFile.swift`
- **R-094** Add no Claude Code permission rule for komado's tools, and write nothing to `~/.claude/CLAUDE.md`. Basis: D-116, D-119
