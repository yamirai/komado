# 6. komado アプリの中身

[ガイドの目次](./README.md) · 前へ：[5. サーバの中身](./05-server.md) · 次へ：[7. API の契約](./07-api-contract.md) · [English](../06-mac-app.md)

この章では、起動時にアプリが用意するもの、ログインとデータの持ち方、回答が取り消しの 10 秒を待つ仕組み、ソケットが呼び出し元を判定する方法、相談セッション・Claude Code プラグイン・更新の組み合わせを見る。パスはすべて [`app/`](../../../app) の下である。

## 起動

[`Komado/KomadoApp.swift`](../../../app/Komado/KomadoApp.swift) がメニューバーのポップオーバー（`MenuPopover`）とウィンドウ（メインウインドウ、初回の手順の窓、設定ウインドウ（一般・アカウント・つながり・Claude Code・詳細）、セッションごとの端末の窓）を宣言する。
[`Komado/AppDelegate.swift`](../../../app/Komado/AppDelegate.swift) がモデルを組み立てる。

1. 初回の起動で、ログイン時にアプリを開く設定を登録する。
2. `~/.komado` を用意し、`config.toml`（後述）を読む。ファイルを読めないときは、既定値と HTML のネットワーク遮断で動き、初回の手順の窓と、設定ウインドウの詳細のタブが理由を示す。
3. MDM プロファイルが設定していれば、組織の管理された設定を適用する（8 章）。
4. `AccountModel`、`ConnectionsModel`、`InboxModel`、`IntegrationModel`、`SessionsModel`、`ConsultSessionModel`、`Updates` を作る。
5. 起動後に、ソケットサーバと、Claude Code 連携および相談セッションの 1 時間ごとの確認を始める。

アプリはメニューバーだけで起動する（`LSUIElement`）。窓をどれか開いている間は、`DockPresence`（[`Komado/DockPresence.swift`](../../../app/Komado/DockPresence.swift)）が通常のアプリに切り替え、Dock のアイコンとアプリのメニュー（`KomadoCommands`）を出す（D-109）。

## `~/.komado`

[`KomadoHome.swift`](../../../app/Sources/KomadoCore/Home/KomadoHome.swift) がこのフォルダを管理し、権限 0700 で作る。

| パス | 中身 |
| --- | --- |
| `config.toml` | `server`（HTTPS の URL。既定は `https://app.komado.dev`）と、`[html] network = any / allowlist / none` および `allowlist` |
| `cache.db` | 暗号化したローカルのキャッシュ |
| `run/komado.sock` | `komado-mcp` と `komado-hook` 用のソケット（権限 0600） |
| `CLAUDE.md`、`.claude/` | 相談セッションへの指示と設定 |

## ログイン

`AccountModel`（[`Komado/AccountModel.swift`](../../../app/Komado/AccountModel.swift)）は 5 つの段階を進む。`terms` → `signIn` → `setUp`（ID を選ぶ）→ `done`、または `unreachable` である。

- **どのプロバイダか。** komado.dev では、`komado-ops` が組み込んだ Google のクライアントを使う。それ以外のサーバには `/.well-known/komado` を問い合わせ、続けてプロバイダの `/.well-known/openid-configuration` を読む（[`ServerDiscovery.swift`](../../../app/Sources/KomadoCore/SignIn/ServerDiscovery.swift)）。
- **どうやって。** `ASWebAuthenticationSession` で PKCE（S256）とランダムな `state` を付けた認可リクエストを送り、プロバイダの ID トークンを komado のトークンに交換する（[`OIDCAuthorization.swift`](../../../app/Sources/KomadoCore/SignIn/OIDCAuthorization.swift)）。
- **トークン。** `KomadoSession`（[`KomadoSession.swift`](../../../app/Sources/KomadoCore/SignIn/KomadoSession.swift)）がキーチェーンに保存し（サービス名は `dev.komado.app.tokens`、サーバごとに 1 項目）、すべてのリクエストにベアラートークンを付ける。有効期限の 60 秒前に更新し、更新は 1 回にまとめ、同時に来た呼び出しで共有する。
- **ログアウト**すると、同期と送信を止め、キャッシュのファイルとその鍵を消し、トークンを消す。取り消しの 10 秒の中にある回答は、同じ利用者のために残る。

## 同期と暗号化したキャッシュ

```mermaid
flowchart LR
  sync["SyncEngine<br/>前面 30 秒 / 裏 60 秒"] --> store["LocalStore"]
  store --> mem["MemoryLocalStore<br/>ログイン前、テスト"]
  store --> sql["SQLCipherLocalStore<br/>~/.komado/cache.db"]
  views["メインウインドウ、通知、<br/>ソケットのメソッド"] --> store
```

- `SyncEngine`（[`SyncEngine.swift`](../../../app/Sources/KomadoCore/Sync/SyncEngine.swift)）は一度に 1 ラウンドだけ動く。カーソルがなければ、まずつながりをサーバの一覧で置き換え、続けて `/v1/sync` のページを最後まで読む。失敗したラウンドは次の間隔で再試行し、ログインのエラーでループを止める。
- `LocalStore`（[`LocalStore.swift`](../../../app/Sources/KomadoCore/Sync/LocalStore.swift)）は、すべてが読む唯一のインターフェースである。出来事のまとまりとカーソルは一緒に書くので、保存されていない出来事の先へカーソルが進むことはない。
- `SQLCipherLocalStore`（[`KomadoCache/SQLCipherLocalStore.swift`](../../../app/Sources/KomadoCache/SQLCipherLocalStore.swift)）は、SQLCipher で丸ごと暗号化した 1 つの SQLite ファイルで、同梱した GRDB を通して開く（D-091）。32 バイトのランダムな鍵はキーチェーンにある（`dev.komado.app.cache-key`）。キャッシュは 1 つのサーバと 1 人の利用者のものとし、別の人のために開くときは先に空にする。鍵で開けないキャッシュは作り直す。サーバにすべてが残っているためである。
- **オフラインでの起動。** キャッシュはログイン中の利用者と最後の同期時刻も持つ。起動時に `/me` へ届かないときは、最後の利用者のキャッシュを表示してサーバへの接続を試み続け、最初に成功したラウンドで `/me` を読み直す。

## 回答と取り消しの 10 秒

原則 P3 の実装は `AnswerQueue`（[`AnswerQueue.swift`](../../../app/Sources/KomadoCore/Answers/AnswerQueue.swift)）にある。

1. `submit` は何よりも先に回答をキーチェーンに保存する（`dev.komado.app.waiting-answers`、サーバと利用者ごと）。クラッシュしても失わないためである。
2. 10 秒待つ。`undo` が効くのはこの間だけである。
3. 回答を送る。ネットワークのエラーは 30 秒ごとに再試行する。ログインのエラーでは回答を残して後に回し、4xx の拒否は利用者に知らせる。
4. 次の起動で、`resume` が待ちのまま残ったものを送る。

3 か所からの回答がこのキューを共有し、`via` で区別する。決定バー（`app`）、`komado_answer` で直接送信する Claude のセッション（`claude_session`。通知に「取り消し」の操作が付く）、Claude が保存して本人が確定する下書き（`claude_draft`、[`ClaudeDrafts.swift`](../../../app/Sources/KomadoCore/Answers/ClaudeDrafts.swift)）である。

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
| `cancel` | `komado_cancel` | 本人の質問を取り下げる |
| `inbox` | `komado_inbox` | 本人の回答待ちの質問、または 1 件の全文 |
| `search` | `komado_search` | 決定ログを検索し、宛先を提案する |
| `reply` | `komado_reply` | 聞き返し、または補足 |
| `answer` | `komado_answer` | 取り消しの 10 秒の後ろに回答を積む、または下書きを保存する |
| `undelivered` | `komado-hook` | セッションの決定と聞き返しを貸し出す |
| `delivered` | `komado-hook` | 渡し終えたことを確認する |

ツールを足すには、`KomadoMCPServer` に足し、`BridgeMethods` にメソッドを足し、両方をテストする（`KomadoMCPTests`、`KomadoCoreTests`）。

## 相談セッションとセッションの表示

- **相談セッション**は、`~/.komado` で動くバックグラウンドの Claude Code セッションで、宛先の人が読んで決めるのを助ける。`claude --bg` と `/loop 10m` で起動する（[`ConsultSessionLauncher.swift`](../../../app/Sources/KomadoCore/ConsultSession/ConsultSessionLauncher.swift)）。使えるのは komado の MCP サーバだけである（`--strict-mcp-config`）。`.claude/settings.json` は読み取りのツールを許可し、`komado_answer` と `komado_reply` は毎回確認し、それ以外は拒否する。利用者が編集したファイルは上書きせず、アプリが差分を示す。
- **セッションの表示**は、メインウインドウのセッションのボックスで、15 秒ごとに `claude agents --json` でセッションを一覧し、端末のビュー（SwiftTerm）で `claude attach` を実行してセッションを開く。

## Claude Code プラグインと CLAUDE.md の案内

連携設定には 2 つの部分がある（D-092）。

- **komado プラグイン。** アプリが `claude plugin marketplace add --scope user
  <app>/Contents/Resources/ClaudePlugins` と `claude plugin install --scope user komado@komado` を実行する。Claude Code はローカルのフォルダにあるプラグインをその場で読むので、アプリを更新するとプラグインも更新される。プラグインの `.mcp.json` と `hooks/hooks.json` は、`${CLAUDE_PLUGIN_ROOT}/../../../../MacOS/` を通して実行ファイルに届く（[`ClaudeIntegration.swift`](../../../app/Sources/KomadoCore/Integration/ClaudeIntegration.swift)）。
- **CLAUDE.md の案内。** `~/.claude/CLAUDE.md` の `<!-- komado:begin -->` と `<!-- komado:end -->` の間にある短いブロック（[`ClaudeGuidance.swift`](../../../app/Sources/KomadoCore/Integration/ClaudeGuidance.swift)）。

`IntegrationModel` は 1 時間ごとに `claude --version` と `claude plugin list --json` を実行し、プラグインが入ったまま有効で、このアプリのコピーから読まれていることを確かめる。あわせて、hooks が実際に動くことも確かめる。

## 更新

公式ビルドは、`https://komado.dev/download/appcast.xml` から Sparkle で自分を更新する（D-098）。[`Updates.swift`](../../../app/Komado/Updates.swift) は、ビルドに更新の公開鍵（`SUPublicEDKey`。`komado-ops` が設定する）があるときだけ更新機能を作る。ソースからのビルドは鍵を持たず、「アップデートを確認…」を出さず、確認もしない。

## テスト

SwiftPM のターゲットにはそれぞれ Swift Testing を使うテストのターゲットがある。アプリの振る舞いの大半は `KomadoCoreTests` にあり、`Support/MockTransport.swift` が API の呼び出しに答え、`Support/Fixtures.swift` が質問を組み立てる。キャッシュ、hook、MCP サーバは専用のターゲットを持つ。`Komado/` の SwiftUI のビューにはユニットテストがなく、ロジックを `KomadoCore` に置く理由の 1 つになっている。

## 一言でいうと

アプリは、暗号化した 1 つのストアのまわりにある小さなモデルの集まりである。ストアに同期し、10 秒待つキューを通して回答し、署名を確かめるソケットで自分の 2 つの実行ファイルに応える。

次の [7 章](./07-api-contract.md)で、アプリとサーバが API をどう合わせるかを見る。
