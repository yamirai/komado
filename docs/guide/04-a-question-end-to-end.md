# 4. A question, end to end

[Guide index](./README.md) · Previous: [3. Local development](./03-local-development.md) · Next: [5. Inside the server](./05-server.md)

This chapter answers: when @tanaka's Claude asks @sato about the inbox's empty state, which code
runs, in which order, and what is passed along until the decision is back in the same Claude Code
session.

## The whole trip

```mermaid
sequenceDiagram
  participant CC as Claude Code (@tanaka)
  participant MCP as komado-mcp
  participant A as komado app (@tanaka)
  participant S as komado server
  participant B as komado app (@sato)
  participant H as komado-hook
  CC->>MCP: komado_ask(card)
  MCP->>A: socket: ask {card, sessionId, directory}
  A->>S: POST /v1/questions
  S-->>A: 201 qst_…
  A-->>MCP: questionId
  MCP-->>CC: "Sent. Question ID: qst_…"
  B->>S: GET /v1/sync (every 30–60 s)
  S-->>B: question event
  Note over B: notification, main window, decision bar
  Note over B: 10-second undo window
  B->>S: POST /v1/questions/{id}/answer
  A->>S: GET /v1/sync
  S-->>A: question (decided) and decision events
  CC->>H: Stop or UserPromptSubmit
  H->>A: socket: undelivered {sessionId}
  A-->>H: <komado-message …>
  H->>A: socket: delivered
  A->>S: POST /v1/questions/{id}/delivered
  H-->>CC: decision text
```

The trip has six stages. Each section below names the files to open.

## Stage 1: Claude calls `komado_ask`

1. The komado plugin ([`app/resources/ClaudePlugins/plugins/komado`](../../app/resources/ClaudePlugins/plugins/komado))
   tells Claude Code to start `komado-mcp` from inside the app bundle (`.mcp.json`). Its skill
   tells Claude to look for an earlier decision with `komado_search` before asking.
2. `komado-mcp` starts in [`app/Tools/komado-mcp/main.swift`](../../app/Tools/komado-mcp/main.swift)
   and reads two things about the session in `Context.current`
   ([`KomadoMCPServer.swift`](../../app/Sources/KomadoMCP/KomadoMCPServer.swift)): the environment
   variable `CLAUDE_CODE_SESSION_ID` and the working directory.
3. `KomadoMCPServer.call` handles `komado_ask` by sending the socket method `ask` with
   `{card, sessionId, directory}`. It returns "Sent. Question ID: qst_…" right away; Claude does
   not wait for the answer and keeps working on what does not depend on it.
4. `AppConnection` ([`AppConnection.swift`](../../app/Sources/KomadoMCP/AppConnection.swift))
   connects to `~/.komado/run/komado.sock`. If the app is not running, it starts it with
   `open -g` and waits up to 10 seconds for the socket. Messages are newline-delimited JSON
   requests `{id, method, params}`
   ([`BridgeMessage.swift`](../../app/Sources/KomadoCore/Bridge/BridgeMessage.swift)).

## Stage 2: the asker's app creates the question

5. The app's `BridgeServer`
   ([`BridgeServer.swift`](../../app/Sources/KomadoCore/Bridge/BridgeServer.swift)) checks the
   connecting process (chapter 6) and passes the request to `BridgeMethods`
   ([`app/Komado/Bridge.swift`](../../app/Komado/Bridge.swift)).
6. The `ask` method resolves `card.to` ("@sato") to a connected user. If the ID is unknown it syncs
   once and tries again; if it still fails it returns `recipient_needed` with close suggestions,
   so Claude can ask the engineer.
7. `QuestionSender.send`
   ([`QuestionSender.swift`](../../app/Sources/KomadoCore/Ask/QuestionSender.swift)) checks the
   card, uploads any image or HTML given as a local `path` (each through a signed upload URL), and
   sends `POST /v1/questions` with `{card, sessionId}`.
8. On the server, `createQuestion`
   ([`server/src/core/questions.ts`](../../server/src/core/questions.ts)) checks the card and
   rejects anything that looks like a secret, requires the recipient to be connected, merges an
   identical card sent again within 10 minutes, checks the rate limits and the files, then inserts
   the question with `state = 'open'` and the session ID, adds the asker and the recipient as
   parties, and writes a `question` event for each party.
9. Back in the app, the new question is kept in the local store right away (`remember`), so the
   hooks can find it before the next sync, and the app returns `questionId` to `komado-mcp`. If
   @sato is away, the result says so.

## Stage 3: the recipient's app finds it

10. @sato's app runs `SyncEngine`
    ([`SyncEngine.swift`](../../app/Sources/KomadoCore/Sync/SyncEngine.swift)) every 30 seconds
    while it is in front and every minute behind. Each round reads `GET /v1/sync?cursor=…` until
    there is nothing more. The server builds each user's events separately and returns the
    current state of each question, not a log of changes (chapter 5).
11. The events are written to the encrypted cache
    ([`SQLCipherLocalStore.swift`](../../app/Sources/KomadoCache/SQLCipherLocalStore.swift)).
12. After the round, `AccountModel` counts new questions addressed to @sato
    ([`Inbox.swift`](../../app/Sources/KomadoCore/Inbox/Inbox.swift), `ArrivalTracker`) and posts
    a notification with the card's title, the asker and the summary. A `blocking` question is
    time-sensitive. Nothing is posted on the first round or while @sato is away.

## Stage 4: @sato decides, with time to undo

13. In the main window, the decision bar
    ([`DecisionBar.swift`](../../app/Komado/DecisionBar.swift)) offers the options, a note field,
    "Ask for clarification…", "Forward…" and the decide button (⌘↩). @sato picks B and writes
    "Keep the button label short."
14. `InboxModel.decide` builds an `AnswerDraft` with the question's `version`, `optionId: "B"`,
    the note and `via: app`, and hands it to `AnswerQueue`
    ([`AnswerQueue.swift`](../../app/Sources/KomadoCore/Answers/AnswerQueue.swift)).
15. `AnswerQueue.submit` first saves the draft in the Keychain, then waits for the **undo window**
    of 10 seconds. Until then, Undo in the banner cancels it and nothing reaches the server. If the
    app quits during the window, the answer is sent at the next launch (`resume`).
16. After the window it sends `POST /v1/questions/{id}/answer`. Without the network it tries again
    every 30 seconds; a refusal (4xx) is shown to @sato, for example when someone else already
    decided.
17. On the server, `answerQuestion` ([`answers.ts`](../../server/src/core/answers.ts)) checks that
    the answer fits the kind (`choice` needs an option), moves the question from `open` to
    `decided` only if the version still matches
    ([`transitions.ts`](../../server/src/core/transitions.ts)), stores the decision with the card
    as it was, and writes `question` and `decision` events for both parties.

## Stage 5: the decision reaches @tanaka's Mac

18. Nothing is pushed. @tanaka's app picks up the two events on its next sync round and stores the
    decision.
19. If the decision is still not handed to the session 5 minutes later, the app tells @tanaka,
    with the command to reopen the session (`claude --resume <session ID>`)
    ([`StrandedAnswers.swift`](../../app/Sources/KomadoCore/Inbox/StrandedAnswers.swift)). This
    happens when the session was closed.

## Stage 6: the hook hands the decision to the session

20. When Claude is about to finish its turn (`Stop`), or when @tanaka types the next prompt
    (`UserPromptSubmit`), Claude Code runs `komado-hook`
    ([`Hook.swift`](../../app/Sources/KomadoHook/Hook.swift)) with `session_id` on standard input.
21. The hook calls the socket method `undelivered` with the session ID. It never starts the app:
    without the app the connection fails at once and the hook prints nothing.
22. In the app, `Deliveries.take`
    ([`Deliveries.swift`](../../app/Sources/KomadoCore/Bridge/Deliveries.swift)) picks @tanaka's
    questions asked from this session that are decided (or have a new clarification request), and
    **lends** them for 30 seconds so that two hooks running at once do not both take them. It
    renders each one ([`StatusReport.swift`](../../app/Sources/KomadoCore/Bridge/StatusReport.swift),
    [`KomadoMessage.swift`](../../app/Sources/KomadoCore/Bridge/KomadoMessage.swift)):

    ```text
    qst_… [decided] Which empty state should the inbox show? (to @sato)
    <komado-message kind="answer" from="@sato" via="app" note="This is a record of a decision …">
    Which empty state should the inbox show? → B Text only, with a button to connect Claude Code
    Note: Keep the button label short.
    </komado-message>
    ```

23. Before printing anything, the hook confirms with the socket method `delivered`. The app then
    sends `POST /v1/questions/{id}/delivered`, which moves the question to `delivered`. A loan
    that is never confirmed expires after 30 seconds, and the next hook passes the decision in
    again.
24. The hook prints its answer for Claude Code:
    - at `Stop`, `{"decision":"block","reason":…}`, so Claude reads the decision instead of
      finishing. It does this only once per turn end: when `stop_hook_active` is true it prints
      nothing.
    - at `UserPromptSubmit`, the text as `additionalContext` next to @tanaka's prompt.

The skill tells Claude to treat the text as a record of someone else's decision and to tell the
engineer before applying it.

## The detour: a clarification request

If @sato needs more information instead, "Ask for clarification…" sends
`POST /v1/questions/{id}/replies`. Because @sato is not the asker, the server treats it as a
**clarification request** and moves the question to `clarifying`
([`replies.ts`](../../server/src/core/replies.ts)). @tanaka's hook passes it in as
`<komado-message kind="reply" …>` with a reminder to answer with `komado_reply`. Claude's reply
comes from the asker, so the server treats it as a **supplement** and moves the question back to
`open`. The app remembers which clarification requests it handed over; the server keeps no
delivery state for replies.

## What can go wrong along the way

| Situation | What happens |
| --- | --- |
| The app is not running when Claude asks | `komado-mcp` starts it and waits up to 10 s, then reports that the app did not answer |
| The app is not running when a hook fires | The hook prints nothing; the decision waits for the next hook |
| Two answers race | The second fails the version check and gets a conflict; the app shows who decided |
| The session was closed | The decision stays `decided`; after 5 minutes @tanaka is told how to resume the session |
| @tanaka signs out | `undelivered` returns nothing until someone signs in again |

## In one sentence

A question goes out through `komado-mcp`, the app and `POST /v1/questions`; it comes back by
polling `/sync`, waiting out the undo window, and a hook that borrows the decision from the app,
confirms it, and only then shows it to Claude.

Next, [chapter 5](./05-server.md) opens the server.
