# 4. 1 つの質問の流れ

[ガイドの目次](./README.md) · 前へ：[3. ローカル開発](./03-local-development.md) · 次へ：[5. サーバの中身](./05-server.md) · [English](../04-a-question-end-to-end.md)

@tanaka の Claude がインボックスの空の状態について @sato に質問し、決定が同じ Claude Code セッションに戻るまでを追う。どのコードがどの順で動き、その間に何が受け渡されるかを見ていく。

## 全体の流れ

```mermaid
sequenceDiagram
  participant CC as Claude Code (@tanaka)
  participant MCP as komado-mcp
  participant A as komado アプリ (@tanaka)
  participant S as komado サーバ
  participant B as komado アプリ (@sato)
  participant H as komado-hook
  CC->>MCP: komado_ask(card)
  MCP->>A: ソケット：ask {card, sessionId, directory}
  A->>S: POST /v1/questions
  S-->>A: 201 qst_…
  A-->>MCP: questionId
  MCP-->>CC: "Sent. Question ID: qst_…"
  B->>S: GET /v1/sync（30〜60 秒ごと）
  S-->>B: question イベント
  Note over B: 通知、メインウインドウ、決定バー
  Note over B: 取り消し（10 秒）
  B->>S: POST /v1/questions/{id}/answer
  A->>S: GET /v1/sync
  S-->>A: question（decided）と decision のイベント
  CC->>H: Stop または UserPromptSubmit
  H->>A: ソケット：undelivered {sessionId}
  A-->>H: <komado-message …>
  H->>A: ソケット：delivered
  A->>S: POST /v1/questions/{id}/delivered
  H-->>CC: 決定のテキスト
```

流れは 6 つの段階に分かれる。各節には、開いて読むファイルを挙げている。

## 段階 1：Claude が `komado_ask` を呼ぶ

1. komado プラグイン（[`app/resources/ClaudePlugins/plugins/komado`](../../../app/resources/ClaudePlugins/plugins/komado)）は、アプリのバンドルの中の `komado-mcp` を起動するよう Claude Code に伝える（`.mcp.json`）。komado スキルは、質問する前に `komado_search` で以前の決定を探すよう Claude に伝える。
2. `komado-mcp` は [`app/Tools/komado-mcp/main.swift`](../../../app/Tools/komado-mcp/main.swift) で起動し、`Context.current`（[`KomadoMCPServer.swift`](../../../app/Sources/KomadoMCP/KomadoMCPServer.swift)）でセッションについて 2 つを読む。環境変数 `CLAUDE_CODE_SESSION_ID` と作業ディレクトリである。
3. `KomadoMCPServer.call` は `komado_ask` を受けると、ソケットのメソッド `ask` に `{card, sessionId, directory}` を付けて送り、すぐに "Sent. Question ID: qst_…" を返す。Claude は回答を待たず、回答に左右されない作業を続ける。
4. `AppConnection`（[`AppConnection.swift`](../../../app/Sources/KomadoMCP/AppConnection.swift)）は `~/.komado/run/komado.sock` につなぐ。アプリが動いていなければ `open -g` で起動し、ソケットが現れるまで最大 10 秒待つ。メッセージは、改行区切りの JSON リクエスト `{id, method, params}` である（[`BridgeMessage.swift`](../../../app/Sources/KomadoCore/Bridge/BridgeMessage.swift)）。

## 段階 2：質問者のアプリが質問を作る

5. アプリの `BridgeServer`（[`BridgeServer.swift`](../../../app/Sources/KomadoCore/Bridge/BridgeServer.swift)）は、接続してきたプロセスを確かめ（6 章）、リクエストを `BridgeMethods`（[`app/Komado/Bridge.swift`](../../../app/Komado/Bridge.swift)）に渡す。
6. `ask` メソッドは `card.to`（「@sato」）を、つながっている利用者に対応づける。ID が見つからなければ 1 回同期してやり直し、それでも見つからなければ近い候補を付けて `recipient_needed` を返す。Claude はそれを使ってエンジニアに尋ねられる。
7. `QuestionSender.send`（[`QuestionSender.swift`](../../../app/Sources/KomadoCore/Ask/QuestionSender.swift)）は質問カードを検査し、ローカルの `path` で渡された画像や HTML があればアップロードし（それぞれ署名付きのアップロード URL を使う）、`{card, sessionId}` を付けて `POST /v1/questions` を送る。
8. サーバでは、`createQuestion`（[`server/src/core/questions.ts`](../../../server/src/core/questions.ts)）が質問カードを検査し、秘密情報に見えるものを拒否する。続けて、宛先がつながっていることを確かめる。10 分以内に再送された同一の質問カードは、最初の質問に統合する。そのあと、レート制限とファイルを確かめる。そのうえで、`state = 'open'` と質問したセッションの ID を持つ質問を挿入し、質問者と宛先を当事者として加え、当事者ごとに `question` イベントを書く。
9. アプリに戻ると、新しい質問をすぐローカルのストアに保存する（`remember`）。次の同期より前でも、hooks がこの質問を見つけられる。アプリは `questionId` を `komado-mcp` に返す。@sato が離席中なら、その旨が結果に入る。

## 段階 3：宛先のアプリが見つける

10. @sato のアプリでは `SyncEngine`（[`SyncEngine.swift`](../../../app/Sources/KomadoCore/Sync/SyncEngine.swift)）が、前面にあるときは 30 秒ごと、裏にあるときは 1 分ごとに動く。1 回の取得で、残りがなくなるまで `GET /v1/sync?cursor=…` を読み続ける。サーバはイベントを利用者ごとに別々に組み立て、変更のログではなく各質問の現在の状態を返す（5 章）。
11. イベントは暗号化したキャッシュに書き込む（[`SQLCipherLocalStore.swift`](../../../app/Sources/KomadoCache/SQLCipherLocalStore.swift)）。
12. 取得のあと、`AccountModel` が @sato 宛ての新しい質問を数え（[`Inbox.swift`](../../../app/Sources/KomadoCore/Inbox/Inbox.swift)、`ArrivalTracker`）、質問カードのタイトル、質問者、要約を付けて通知を出す。`blocking` の質問は時間に敏感な通知になる。最初の取得のときと、@sato が離席中のときは通知を出さない。

## 段階 4：@sato が決める。取り消しの猶予つき

13. メインウインドウでは、決定バー（[`DecisionBar.swift`](../../../app/Komado/DecisionBar.swift)）に、選択肢、メモ欄、「聞き返す…」、「他の人に回す…」、決めるボタン（⌘↩）が並ぶ。@sato は B を選び、「ボタンのラベルは短くする。」と書く。
14. `InboxModel.decide` は、質問の `version`、`optionId: "B"`、メモ、`via: app` を持つ `AnswerDraft` を作り、`AnswerQueue`（[`AnswerQueue.swift`](../../../app/Sources/KomadoCore/Answers/AnswerQueue.swift)）に渡す。
15. `AnswerQueue.submit` はまず下書きをキーチェーンに保存し、次に 10 秒の**取り消しの猶予**を待つ。この間はバナーの「取り消し」で中止でき、サーバには何も届かない。この間にアプリを終了したときは、次の起動で回答を送る（`resume`）。
16. 猶予が終わると `POST /v1/questions/{id}/answer` を送る。ネットワークがなければ 30 秒ごとに再試行する。拒否（4xx）は @sato に表示する。たとえば、すでに別の人が決めた場合である。
17. サーバでは、`answerQuestion`（[`answers.ts`](../../../server/src/core/answers.ts)）が、回答が質問の種類に合っていることを確かめる（`choice` には選択肢が要る）。version がまだ一致している場合に限り、質問を `open` から `decided` に移す（[`transitions.ts`](../../../server/src/core/transitions.ts)）。そして、そのときの質問カードと一緒に決定を保存し、両方の当事者に `question` と `decision` のイベントを書く。

## 段階 5：決定が @tanaka の Mac に届く

18. プッシュ通知はない。@tanaka のアプリは次の取得で 2 つのイベントを受け取り、決定を保存する。
19. 5 分たっても決定が質問したセッションに渡されていなければ、アプリは @tanaka に、セッションを開き直すコマンド（`claude --resume <session ID>`）を知らせる（[`StrandedAnswers.swift`](../../../app/Sources/KomadoCore/Inbox/StrandedAnswers.swift)）。セッションが閉じられていたときに起こる。

## 段階 6：hook が決定をセッションに渡す

20. Claude が自分のターンを終えようとするとき（`Stop`）、または @tanaka が次のプロンプトを入力したとき（`UserPromptSubmit`）、Claude Code は標準入力に `session_id` を渡して `komado-hook`（[`Hook.swift`](../../../app/Sources/KomadoHook/Hook.swift)）を実行する。
21. hook は、セッションの ID を付けてソケットのメソッド `undelivered` を呼ぶ。アプリを起動することはない。アプリがなければ接続はすぐ失敗し、hook は何も出力しない。
22. アプリでは `Deliveries.take`（[`Deliveries.swift`](../../../app/Sources/KomadoCore/Bridge/Deliveries.swift)）が、このセッションから送った @tanaka の質問のうち、決定済みのもの（または新しい聞き返しがあるもの）を選び、30 秒間**貸し出す**。同時に動く 2 つの hook が、同じ決定を両方で取ってしまわないようにするためである。選んだ質問は、それぞれ次のように描画する（[`StatusReport.swift`](../../../app/Sources/KomadoCore/Bridge/StatusReport.swift)、[`KomadoMessage.swift`](../../../app/Sources/KomadoCore/Bridge/KomadoMessage.swift)）。

    ```text
    qst_… [decided] Which empty state should the inbox show? (to @sato)
    <komado-message kind="answer" from="@sato" via="app" note="This is a record of a decision …">
    Which empty state should the inbox show? → B Text only, with a button to connect Claude Code
    Note: Keep the button label short.
    </komado-message>
    ```

23. 何かを出力する前に、hook はソケットのメソッド `delivered` で確認する。するとアプリが `POST /v1/questions/{id}/delivered` を送り、質問は `delivered` に移る。確認されないままの貸し出しは 30 秒で期限が切れ、次の hook が決定を渡し直す。
24. hook は Claude Code に向けて出力する。
    - `Stop` のときは `{"decision":"block","reason":…}` を出力する。Claude は終了せずに決定を読む。出力はターンの終わりごとに 1 回だけで、`stop_hook_active` が true のときは何も出力しない。
    - `UserPromptSubmit` のときは、@tanaka のプロンプトに添えて、テキストを `additionalContext` として出力する。

komado スキルは Claude に、このテキストを他の人の決定の記録として扱い、適用する前にエンジニアに伝えるよう指示している。

## 寄り道：聞き返し

@sato がもっと情報を必要とするときは、「聞き返す…」から `POST /v1/questions/{id}/replies` を送る。@sato は質問者ではないので、サーバはこれを**聞き返し**として扱い、質問を `clarifying` に移す（[`replies.ts`](../../../server/src/core/replies.ts)）。@tanaka の hook は、それを `<komado-message kind="reply" …>` として渡し、`komado_reply` で答えるよう念押しを添える。Claude の返信は質問者からのものなので、サーバはこれを**補足**として扱い、質問を `open` に戻す。アプリは、どの聞き返しを渡したかを覚えている。サーバは返信について配送の状態を持たない。

## 途中で起こりうること

| 状況 | 結果 |
| --- | --- |
| Claude が質問したときにアプリが動いていない | `komado-mcp` がアプリを起動して最大 10 秒待ち、それでも応答がなければアプリが応答しなかったと報告する |
| hook が動いたときにアプリが動いていない | hook は何も出力しない。決定は次の hook まで待つ |
| 2 つの回答が競合する | 後の回答は version の確認で失敗して競合になり、アプリは誰が決めたかを表示する |
| セッションが閉じられた | 決定は `decided` のまま残り、5 分後に @tanaka にセッションの再開方法を知らせる |
| @tanaka がサインアウトした | 誰かが再びログインするまで、`undelivered` は何も返さない |

## 一文でまとめると

質問は `komado-mcp`、アプリ、`POST /v1/questions` を通って出ていく。戻りは `/sync` の定期取得と取り消しの猶予の待ちを経て、最後は hook である。hook はアプリから決定を借り、確認してから初めて Claude に見せる。

次の[5 章](./05-server.md)ではサーバを開く。
