# 5. サーバの中身

[ガイドの目次](./README.md) · 前へ：[4. 1 つの質問の流れ](./04-a-question-end-to-end.md) · 次へ：[6. komado アプリの中身](./06-mac-app.md) · [English](../05-server.md)

この章では、リクエストがサーバを通る道筋、ログインとその維持、データベースの中身、`/sync` が各利用者に見せるものの決め方、毎日動く処理を見る。パスはすべて [`server/`](../../../server) の下にある。

## 1 つのコア、2 つの入口

```mermaid
flowchart TB
  workers["entry/workers.ts<br/>Cloudflare Workers"]
  node["entry/node.ts<br/>Node.js"]
  core["core/app.ts → createApp()<br/>ルート、ドメインロジック、認証、制限、保持期間"]
  d1[("D1")]
  r2[("R2")]
  sql[("SQLite または PostgreSQL")]
  files[("ディスク")]
  workers --> core
  node --> core
  workers -.-> d1
  workers -.-> r2
  node -.-> sql
  node -.-> files
```

`createApp`（[`src/core/app.ts`](../../../server/src/core/app.ts)）は、プラットフォームごとに違うものをすべて引数で受け取る。データベース、ファイルの保存先、ID トークンの検証器、署名鍵、制限、公開オリジンである。各入口がこれらを組み立てて渡す。

| | `workers.ts`（komado.dev） | `node.ts`（自前のサーバ） |
| --- | --- | --- |
| データベース | `kysely-d1` 経由の D1 | `DATABASE_URL` があれば PostgreSQL、なければ `SQLITE_PATH` の SQLite |
| ファイル | R2 | `ASSET_DIR` のディスク |
| マイグレーション | 配備時に `komado-ops` が適用する。D1 にはマイグレーションのロックがない | 起動時、待ち受ける前に適用する |
| 毎日の保持期間の処理 | Workers の cron トリガーが `scheduled()` を呼ぶ | 起動時に 1 回、その後 24 時間ごと |

## リクエストの流れ

1. **ルーティング。** `createApp` は `/v1` の下にリソースごとに 1 つのモジュールをマウントする。`auth`、`me`、`invites`、`connections`、`questions`、`decisions`、`sync`、`assets` である（[`src/core/routes`](../../../server/src/core/routes)）。バージョンのない唯一のルートは `GET /.well-known/komado` で、対応する API のバージョンとログインプロバイダーを返す。
2. **モジュールごとの認証。** 全体に効くミドルウェアはない。ほとんどのモジュールは `requireMember`（[`src/core/env.ts`](../../../server/src/core/env.ts)）を使い、有効な `Authorization: Bearer` のアクセストークンと、ID を選び終えた利用者を求める（そうでなければ 409 `handle_required`）。`/v1/me` は ID を選ぶ場所なので `requireUser` を使う。ファイルの中身はトークンではなく署名付き URL で扱う。
3. **検証。** `readBody` は、spec から生成したバリデータで JSON のボディを検査する（7 章）。JSON が不正なら 400 `invalid_json`、スキーマに合わなければ 422 `invalid_request` を返す。
4. **ドメインロジック。** ルートは `createQuestion` や `answerQuestion` のような素の関数を呼ぶ。関数はデータベース、ログイン中の利用者、入力を受け取る。
5. **エラー。** `ProblemError` は、安定した `code` を持つ RFC 9457 の `application/problem+json` のレスポンスになる。それ以外はログに残し、500 `internal` を返す（[`src/core/problem.ts`](../../../server/src/core/problem.ts)）。

## ログインとその維持

```mermaid
sequenceDiagram
  participant App as komado アプリ
  participant IdP as OIDC プロバイダー
  participant S as komado サーバ
  App->>IdP: PKCE 付きの認可
  IdP-->>App: ID トークン
  App->>S: POST /v1/auth/token {idToken}
  S->>IdP: JWKS（openid-configuration から）
  S-->>App: アクセストークン（1 時間）+ リフレッシュトークン（30 日）
  App->>S: POST /v1/auth/token {refreshToken}
  S-->>App: 新しい組（古いリフレッシュトークンは使えなくなる）
```

- サーバは、プロバイダーの鍵、設定した issuer、audience としてのクライアント ID で ID トークンを検証し、`sub` を必須とする（[`src/core/auth/oidc.ts`](../../../server/src/core/auth/oidc.ts)）。利用者は issuer と subject で識別し、メールアドレスは保存しない。
- `SIGN_IN_DOMAINS` を設定すると、トークンにそのドメインのいずれかの確認済みメールが必要になり、なければ 403 `domain_not_allowed` になる。
- komado 自身のトークンは 32 バイトの乱数で、データベースにはその SHA-256 のハッシュだけを保存する（[`tokens.ts`](../../../server/src/core/auth/tokens.ts)、[`sessions.ts`](../../../server/src/core/auth/sessions.ts)）。リフレッシュは 1 回の条件付き更新で 2 つのハッシュを入れ替えるので、リフレッシュトークンは 1 度しか使えない。

## データベースの中身

テーブルはすべて [`migrations/index.ts`](../../../server/migrations/index.ts) のマイグレーションで作る。Workers はマイグレーションのファイルを読めないので、コードで書いてある。列の型は D1、SQLite、PostgreSQL で共通に使えるものに揃えている。テキストの ID、ISO 形式のテキストのタイムスタンプ、0/1 の整数、テキストとしての JSON である。スキーマの変更は、`0008_event_entities` のような新しい項目として、このファイルの末尾に `up` の手順だけで足す。コミット済みの項目は、すでにサーバが適用しているので書き換えない。すべての Kysely のクエリの型になる [`schema.ts`](../../../server/src/core/schema.ts) の行の型も、同じコミットで変える。

| テーブル | 持つもの |
| --- | --- |
| `users` | issuer と subject、ID（`handle`）、表示名 |
| `connections` | つながった利用者の組（招待を作った人と、読み取った人） |
| `invites` | ハッシュにした招待トークン。有効期間は 7 日 |
| `threads` | 質問が属する作業 |
| `questions` | 作業、質問者、宛先、JSON の質問カード、状態、`version`、質問したセッションの ID |
| `decisions` | 質問ごとに 1 件：決定時点の質問カード、選んだ選択肢、done、メモ、`via`、誰がいつ決めたか |
| `replies` | 聞き返しと補足 |
| `assets` | アップロードした画像と HTML：持ち主、質問（添付されるまで空）、サイズ、ハッシュ |
| `events` | 変更を知らせるべき利用者ごとに 1 行（次の節を参照） |
| `sessions` | ハッシュにしたアクセストークンとリフレッシュトークンと、その有効期限 |
| `retired_handles` | 削除したアカウントの ID。二度と使えない |
| `request_counts` | 利用者ごと・1 時間ごとの決定の検索の回数。検索の上限に使う |

ID は種類の接頭辞と ULID で、`qst_01J…` のようになる（[`ids.ts`](../../../server/src/core/ids.ts)）。同じミリ秒に作った ID も、作成順に並ぶ。

## `/sync` が見せるものの決め方

変更のたびに**イベント**を書く。当事者ごとに 1 行で、種類（`question`、`decision`、`reply`、`connection`、`question_deleted`、`connection_removed`）と対象の ID だけを持つ（[`events.ts`](../../../server/src/core/events.ts)）。カーソルは `N.T` の形で、通り過ぎた最後の連番と、カーソルを出した時刻の 30 秒前 `T` を持つ。`GET /v1/sync?cursor=N.T`（[`routes/sync.ts`](../../../server/src/core/routes/sync.ts)）は次のように動く。

1. 連番 `N` より後の、その利用者のイベントを最大 100 件読む。
2. 対象ごとに最後のイベントだけを残し、利用者の範囲に絞ったローダーで各対象の**現在の**状態を読み込む。利用者がもう見られないものは除く。
3. `{events, cursor, hasMore}` を返す。

コードを読むときに大事な点が 1 つある。作成から 30 秒たっていないイベントは返すが、カーソルはそのイベントを越えて進めない。PostgreSQL では、先に始まったトランザクションが、あとから始まったトランザクションの結果が見えるようになってから、小さい連番をコミットすることがある。カーソルを止めておけば、そのようなイベントを読み飛ばさずに済む。アプリは同じイベントを 2 回見ることがあるが、現在の状態を保存するので問題ない。

イベントは保持期間のあいだだけ残る。ただし、まだ残っている質問・決定・返信のイベントは最新の 1 件を残す（D-136）ので、最初から同期しても、利用者が見られる質問はすべて届く。つながりのイベントは古くなれば消えるので、最初から同期するアプリは、先に接続の一覧（`GET /v1/connections`、仕様 6.4）を読む。カーソルの時刻 `T` が保持期間より古いと、410 `cursor_expired` を返す（D-133）。カーソルより後のイベント（質問が消されたという知らせを含む）が消えているかもしれないので、アプリは手元の内容を捨てて最初から同期する。保持期間の削除は保持期間より古いイベントしか消さないので、その期間のうちに使ったカーソルは、古いイベントをページごとに読み進めている途中でも、何も取りこぼさない。

## 質問の状態を安全に変える

状態の変更はすべて `transition()`（[`transitions.ts`](../../../server/src/core/transitions.ts)）を通り、次の 1 つの表で決まる。

| 操作 | 遷移元 | 遷移先 | 実行する人 |
| --- | --- | --- | --- |
| `answer` | open, clarifying | decided | 宛先 |
| `clarify` | open | clarifying | 宛先 |
| `supplement` | clarifying | open | 質問者 |
| `cancel` | open, clarifying | cancelled | 質問者 |
| `deliver` | decided | delivered | 質問者 |

変更は、役割、現在の状態、`version` を条件にした 1 回の `UPDATE` で行い、version を 1 つ増やす。どの行にも一致しなかったときは、サーバが理由を返す。409 なら `version_conflict`、`already_decided`、`cancelled` など、役割が違えば 403 `not_<role>`、当事者でなければ 404 である。D1 にはトランザクションがないので、同じリクエストの後の書き込みが失敗したときは、`undoTransition` が質問を元に戻す。

質問を 1 件だけ削除するエンドポイントはない。質問が削除されるのは、質問者がアカウントを削除したときと、保持期間の処理のときで、もう一方の当事者には `question_deleted` イベントが届く。

## ファイル

1. `POST /v1/assets` は、宣言された種類、型、サイズ、SHA-256 で行を作り、有効期間 15 分の署名付きアップロード URL を返す（`ASSET_SIGNING_KEY` による HMAC-SHA256、[`assets/signing.ts`](../../../server/src/core/assets/signing.ts)）。
2. `PUT /v1/assets/{id}/content` は、型、サイズ、ハッシュ、ファイルのマジックバイトを検査し、HTML に秘密情報が入っていれば拒否して、ファイルを保存する（[`assets/lifecycle.ts`](../../../server/src/core/assets/lifecycle.ts)）。
3. 質問を作るとファイルが添付される。1 日たっても添付されないアップロードは削除する。
4. ダウンロードは `nosniff` と `Content-Security-Policy: sandbox` を付けて返し、HTML は添付ファイルとして返す。見本がサーバのオリジンの一部として動くことはない。

## 制限

レート制限は、メモリではなく保存済みの行から数える。そのため、Workers のアイソレートをまたいでも、Node.js を再起動しても保たれる。自分の行を残さない決定の検索は、`request_counts` の 1 時間ごとの回数に足して数える（[`limits.ts`](../../../server/src/core/limits.ts)）。制限を超えたリクエストには、`retry-after` 付きで 429 `rate_limited` を返す。

| 制限 | 既定値 |
| --- | --- |
| 1 時間あたり / 1 日あたりの質問 | 60 / 600 |
| 10 分あたりの、セッションごとの質問 | 20 |
| 1 時間あたりの回答と聞き返し | 300 |
| 1 時間あたりのアップロード | 120 |
| 質問に付いていないアップロード（利用者ごと） | 50 |
| 24 時間に申告できるアップロードの合計（利用者ごと） | 200 MiB |
| 1 時間あたりの招待の発行 | 30 |
| 1 時間あたりの決定の検索 | 120 |
| 同一の質問カードを統合する時間枠 | 600 秒 |

どれも `LIMIT_…` の環境変数で変えられる（8 章）。

## 毎日の保持期間の処理

`runRetention`（[`retention.ts`](../../../server/src/core/retention.ts)）は、期限切れのセッションと招待、1 日添付されないままのアップロード、1 日より古い検索の回数を必ず削除する。`RETENTION_DAYS` を設定したときだけ、その日数のあいだ更新されていない質問（ファイルも含む）、古いイベント、空の作業も削除する（D-088）。komado.dev は 90 日にしており、自前のサーバは設定しない限りすべて残す。処理はバッチで行い、残りは翌日に続ける。

## テスト

[`server/vitest.config.ts`](../../../server/vitest.config.ts) には 2 つのプロジェクトがある。Node.js 上で動く `*.node.test.ts` と、Workers のランタイム内で動く `*.workers.test.ts` である。`*-contract.ts` は、すべてのデータベースに対して動く共有のスイートで、対象は PGlite、メモリ上の SQLite、`pg` ドライバー経由の PostgreSQL、D1 である（[`test/support/contracts.ts`](../../../server/test/support/contracts.ts)）。振る舞いを足すときは契約に足し、4 つのデータベースすべてで確かめる。

## 一文でまとめると

サーバは 1 つのコアと 2 つの入口でできている。読み取りはすべて当事者の範囲に絞る。状態の変更はすべて version を確かめる 1 回の更新で行う。`/sync` は各利用者に、その人に関わる変更の現在の状態を渡す。

次の[6 章](./06-mac-app.md)ではアプリを開く。
