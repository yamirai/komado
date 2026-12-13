# 6. komado アプリの中身

[ガイドの目次](./README.md) · 前へ：[5. サーバの中身](./05-server.md) · 次へ：[7. API の契約](./07-api-contract.md) · [English](../06-mac-app.md)

この章では、起動時にアプリが用意するもの、ログインとデータの持ち方、回答の送り方、ソケットが呼び出し元を判定する方法、サーバ由来の文字列が Claude に届くまで、Claude 用のコピー・Claude Code プラグイン・更新の組み合わせ、ウィンドウの文字列とその翻訳の置き場所を見る。パスはすべて [`app/`](../../../app) の下である。

## 起動

[`Komado/KomadoApp.swift`](../../../app/Komado/KomadoApp.swift) がメニューバーのポップオーバー（`MenuPopover`）とウィンドウ（メインウインドウ、初回の手順の窓、設定ウインドウ（一般・アカウント・つながり・Claude Code・詳細））を宣言する。
[`Komado/AppDelegate.swift`](../../../app/Komado/AppDelegate.swift) がモデルを組み立てる。

1. 初回の起動で、ログイン時にアプリを開く設定を登録する。
2. `~/.komado` を用意し、`config.toml`（後述）を読む。ファイルを読めないときは、既定値と HTML のネットワーク遮断で動き、初回の手順の窓と、設定ウインドウの詳細のタブが理由を示す。
3. `AccountModel`、`ConnectionsModel`、`InboxModel`、`IntegrationModel`、`Updates` を作る。
4. 起動後に、macOS がログイン時に起動したのでなければメインウインドウを開き（spec 7.1）、ソケットサーバと、Claude Code 連携の 1 時間ごとの確認を始める。

アプリはメニューバーだけで起動する（`LSUIElement`）。窓をどれか開いている間は、`DockPresence`（[`Komado/DockPresence.swift`](../../../app/Komado/DockPresence.swift)）が通常のアプリに切り替え、Dock のアイコンとアプリのメニュー（`KomadoCommands`）を出す（D-109）。

## `~/.komado`

[`KomadoHome.swift`](../../../app/Sources/KomadoCore/Home/KomadoHome.swift) がこのフォルダを管理し、権限 0700 で作る。

| パス | 中身 |
| --- | --- |
| `config.toml` | `server`（HTTPS の URL。既定は `https://app.komado.dev`）と、`[html] network = any / allowlist / none` および `allowlist` |
| `cache.db` | 暗号化したローカルのキャッシュ |
| `run/komado.sock` | `komado-mcp` と `komado-hook` 用のソケット（権限 0600） |

## ログイン

`AccountModel`（[`Komado/AccountModel.swift`](../../../app/Komado/AccountModel.swift)）は 5 つの段階を進む。`terms` → `signIn` → `setUp`（ID を選ぶ）→ `done`、または `unreachable` である。

- **どのプロバイダか。** komado.dev では、`komado-ops` が組み込んだ Google のクライアントを使う。それ以外のサーバには `/.well-known/komado` を問い合わせ、続けてプロバイダの `/.well-known/openid-configuration` を読む（[`ServerDiscovery.swift`](../../../app/Sources/KomadoCore/SignIn/ServerDiscovery.swift)）。
- **どうやって。** `ASWebAuthenticationSession` で PKCE（S256）とランダムな `state` を付けた認可リクエストを送り、プロバイダの ID トークンを komado のトークンに交換する（[`OIDCAuthorization.swift`](../../../app/Sources/KomadoCore/SignIn/OIDCAuthorization.swift)）。
- **トークン。** `KomadoSession`（[`KomadoSession.swift`](../../../app/Sources/KomadoCore/SignIn/KomadoSession.swift)）がキーチェーンに保存し（サービス名は `dev.komado.app.tokens`、サーバごとに 1 項目）、すべてのリクエストにベアラートークンを付ける。有効期限の 60 秒前に更新し、更新は 1 回にまとめ、同時に来た呼び出しで共有する。
- **ログアウト**すると、同期を止め、キャッシュのファイルとその鍵を消し、トークンを消す。

## 同期と暗号化したキャッシュ

```mermaid
flowchart LR
  sync["SyncEngine<br/>前面 30 秒 / 裏 60 秒"] --> store["LocalStore"]
  store --> mem["MemoryLocalStore<br/>ログイン前、テスト"]
  store --> sql["SQLCipherLocalStore<br/>~/.komado/cache.db"]
  views["メインウインドウ、通知、<br/>ソケットのメソッド"] --> store
```

- `SyncEngine`（[`SyncEngine.swift`](../../../app/Sources/KomadoCore/Sync/SyncEngine.swift)）は一度に 1 ラウンドだけ動く。カーソルがなければ、まずつながりをサーバの一覧で置き換え、続けて `/v1/sync` のページを最後まで読む。サーバがカーソルを受け付けないとき（410 `cursor_expired` か 422 `invalid_cursor`）は、`forgetSynced()` で手元の内容を捨て、カーソルなしでやり直す。やり直すのは 1 ラウンドに 1 回まで（D-133）。失敗したラウンドは次の間隔で再試行し、ログインのエラーでループを止める。
- `LocalStore`（[`LocalStore.swift`](../../../app/Sources/KomadoCore/Sync/LocalStore.swift)）は、すべてが読む唯一のインターフェースである。出来事のまとまりとカーソルは一緒に書くので、保存されていない出来事の先へカーソルが進むことはない。
- `SQLCipherLocalStore`（[`KomadoCache/SQLCipherLocalStore.swift`](../../../app/Sources/KomadoCache/SQLCipherLocalStore.swift)）は、SQLCipher で丸ごと暗号化した 1 つの SQLite ファイルで、同梱した GRDB を通して開く（D-091）。32 バイトのランダムな鍵はキーチェーンにある（`dev.komado.app.cache-key`）。キャッシュは 1 つのサーバと 1 人の利用者のものとし、別の人のために開くときは先に空にする。鍵で開けないキャッシュは作り直す。サーバにすべてが残っているためである。
- **オフラインでの起動。** キャッシュはログイン中の利用者と最後の同期時刻も持つ。起動時に `/me` へ届かないときは、最後の利用者のキャッシュを表示してサーバへの接続を試み続け、最初に成功したラウンドで `/me` を読み直す。

## 回答

回答はすぐにサーバへ送る（D-116）。`AccountModel.send` は `AnswerSubmission`（[`AnswerSubmission.swift`](../../../app/Sources/KomadoCore/Answers/AnswerSubmission.swift)）を受け取る。

1. 質問を送信中にする。あなた宛ての一覧とメニューバーの件数から、すぐに外れる。
2. `QuestionsService.answer`（[`QuestionHistory.swift`](../../../app/Sources/KomadoCore/Inbox/QuestionHistory.swift)）が `POST /v1/questions/{id}/answer` を 1 回送る。Mac に残したり、再試行したりはしない。
3. 決定はすぐに保存する。拒否されたときやサーバに届かなかったときは、利用者に知らせ、入力した内容ごと質問を戻す。

2 か所からの回答がこの道を通り、`via` で区別する。決定バー（`app`）と、本人に頼まれて `komado_answer` で送る Claude のセッション（`claude_session`）である。原則 P3 は、本人の依頼と Claude Code 自身の許可の確認で守る。

## ソケットと呼び出せる相手

`BridgeServer`（[`BridgeServer.swift`](../../../app/Sources/KomadoCore/Bridge/BridgeServer.swift)）は `~/.komado/run/komado.sock` で待ち受ける。接続ごとに 1 スレッドで、改行区切りの JSON を使う。接続を受ける前に、`CodeSignaturePeerVerifier`（[`BridgePeer.swift`](../../../app/Sources/KomadoCore/Bridge/BridgePeer.swift)）が次を確かめる。

- 相手が同じユーザーで動いていること。
- 署名済みのビルドでは、相手のコード署名が `anchor apple generic`、アプリ自身のチーム、識別子 `dev.komado.app.mcp` か `dev.komado.app.hook` を満たすこと。接続の監査トークンで検査する。
- 署名なしの開発ビルドでは、相手の実行ファイルがこのアプリの `Contents/MacOS` にある `komado-mcp` か `komado-hook` であること。

メソッドは [`Komado/Bridge.swift`](../../../app/Komado/Bridge.swift) にある。

| メソッド | 呼び出し元 | 動作 |
| --- | --- | --- |
| `ask` | `komado_ask` | 宛先を解決して質問を送る |
| `status` | `komado_status` | 1 件の質問、またはこのセッションの最近の質問 |
| `cancel` | `komado_cancel` | このセッションが送った質問を取り下げる |
| `inbox` | `komado_inbox` | 本人の回答待ちの質問、または 1 件の全文 |
| `search` | `komado_search` | 決定ログを検索し、宛先を提案する |
| `reply` | `komado_reply` | 聞き返し、またはこのセッションが送った質問への補足 |
| `answer` | `komado_answer` | 回答を送り、サーバが受け付けたかを返す |
| `undelivered` | `komado-hook` | セッションの決定と聞き返しを貸し出す |
| `delivered` | `komado-hook` | 渡し終えたことを確認する |

`komado-mcp` は、すべての呼び出しに自分の `CLAUDE_CODE_SESSION_ID` を付ける（`callApp`）。アプリはそれを使い、質問者としての操作を、その質問を送ったセッションからだけ受け付ける（[`AskerSession.swift`](../../../app/Sources/KomadoCore/Bridge/AskerSession.swift)、D-124）。

ツールを足すには、`KomadoMCPServer` に足し、`BridgeMethods` にメソッドを足し、両方をテストする（`KomadoMCPTests`、`KomadoCoreTests`）。

## Claude 用のコピー

アプリは自分では Claude のセッションを動かさない（D-117）。「Claude 用にコピー」（`InboxModel.copyForClaude`）は、開いている質問を [`InboxReport.forClaude`](../../../app/Sources/KomadoCore/Bridge/InboxReport.swift) が書く形でクリップボードに置く。中身は、判断を手伝ってほしいことと、komado のツールは利用者に頼まれたときだけ使うことを伝える 1 行と、`komado_inbox` が返すのと同じ `<komado-message>` で包んだ質問である。利用者はこれを自分の Claude Code セッションに貼る。そこからの回答は `komado_answer` を通り、Claude Code の権限の確認を経る。

## Claude に届く文字列

Claude は、アプリが `komado-mcp` と `komado-hook` を通して返すものを komado 自身の言葉として読む。そのため、サーバから来た文字列は次の 2 つのどちらかを通る。

- **他人が書いた文**（カード、回答のメモ、返信）は、`KomadoMessage.wrap`（[`KomadoMessage.swift`](../../../app/Sources/KomadoCore/Bridge/KomadoMessage.swift)）が `<komado-message>` で包む。包むことで指示ではなくデータだと示し、すべての `<` をエスケープして、文がタグを閉じられないようにする（D-017、仕様 9）。
- **それ以外のサーバの文字列**で komado の文の中に入るもの（ID、ユーザーの ID、質問の状態のような開いた値、サーバのエラーメッセージ）は `ServerText`（[`ServerText.swift`](../../../app/Sources/KomadoCore/Bridge/ServerText.swift)）を通る。期待する形（型の接頭辞と英数字、正しいユーザーの ID、短い小文字の語）の値だけを通し、それ以外は `(invalid ID)` のような代わりの文字列に置き換える。エラーメッセージは、エスケープした短い 1 行にする。アプリは自分が管理していないサーバともやりとりするので、サーバがこれらの値を確かめていることを当てにしない。

komado が Claude に向けて書くツールの説明と報告は英語で、ウィンドウの文字列と違って翻訳しない。

## Claude Code プラグイン

設定ウインドウの Claude Code のタブで、komado プラグインをオン・オフする（D-092）。アプリが `claude plugin marketplace add --scope user <app>/Contents/Resources/ClaudePlugins` と `claude plugin install --scope user komado@komado` を実行する。Claude Code はローカルのフォルダにあるプラグインをその場で読むので、アプリを更新するとプラグインも更新される。プラグインの `.mcp.json` と `hooks/hooks.json` は、`${CLAUDE_PLUGIN_ROOT}/../../../../MacOS/` を通して実行ファイルに届く（[`ClaudeIntegration.swift`](../../../app/Sources/KomadoCore/Integration/ClaudeIntegration.swift)）。komado は `~/.claude/CLAUDE.md` に何も書かない。いつ聞くかは、スキルの説明文が Claude に伝える（D-119）。

`IntegrationModel` は 1 時間ごとに `claude --version` と `claude plugin list --json` を実行し、プラグインが入ったまま有効で、このアプリのコピーから読まれていることを確かめる。あわせて、hooks が実際に動くことも確かめる。

## 更新

公式ビルドは、`https://komado.dev/download/appcast.xml` から Sparkle で自分を更新する（D-098）。[`Updates.swift`](../../../app/Komado/Updates.swift) は、ビルドに更新の公開鍵（`SUPublicEDKey`。`komado-ops` が設定する）があるときだけ更新機能を作る。ソースからのビルドは鍵を持たず、「アップデートを確認…」を出さず、確認もしない。

## 文字列と言語

ウィンドウは macOS の言語設定に従って英語か日本語で表示する（D-004）。利用者が見る文字列は、文字列カタログ [`Komado/Localizable.xcstrings`](../../../app/Komado/Localizable.xcstrings) から取る。カタログの元の言語は英語で、キーごとに日本語の訳を持つ。SwiftUI は `Text` と `Button` の文字列リテラルをキーとして使い、それ以外のコードは `String(localized:)` を使う。`KomadoCore` は自分のリソースを持たないので、そこで使うキー（[`AnswerRefusal`](../../../app/Sources/KomadoCore/Answers/AnswerRefusal.swift) のメッセージなど）は、アプリの実行時にアプリのカタログから引かれる。ID のように訳してはいけない値は `Text(verbatim:)` で表示する。

## テスト

SwiftPM のターゲットにはそれぞれ Swift Testing を使うテストのターゲットがある。アプリの振る舞いの大半は `KomadoCoreTests` にあり、`Support/MockTransport.swift` が API の呼び出しに答え、`Support/Fixtures.swift` が質問を組み立てる。キャッシュ、hook、MCP サーバは専用のターゲットを持つ。`Komado/` の SwiftUI のビューにはユニットテストがなく、ロジックを `KomadoCore` に置く理由の 1 つになっている。

## 一言でいうと

アプリは、暗号化した 1 つのストアのまわりにある小さなモデルの集まりである。ストアに同期し、回答をすぐに送り、署名を確かめるソケットで自分の 2 つの実行ファイルに応える。

次の [7 章](./07-api-contract.md)で、アプリとサーバが API をどう合わせるかを見る。
