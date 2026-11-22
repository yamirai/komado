# 8. 自前のサーバを動かす

[ガイドの目次](./README.md) · 前へ：[7. API の契約](./07-api-contract.md) · 次へ：[9. 開発に参加する](./09-contributing.md) · [English](../08-self-hosting.md)

この章では、自前の komado サーバの構成、起動の前に決めておく選択、アプリがサーバを見つける方法、組織が Mac に強制できることを説明する。`.env` と設定の正確な全一覧は [README](../../../README.md#running-your-own-server) にある。この章では、何を選ぶか、なぜそうするかを書く。

## 動かすもの

```mermaid
flowchart LR
  app["komado アプリ<br/>(各 Mac)"]
  proxy["HTTPS のリバースプロキシ<br/>PUBLIC_ORIGIN"]
  komado["komado コンテナ<br/>Node.js、ポート 8787"]
  pg[("PostgreSQL")]
  data[("/data ボリューム<br/>または S3 バケット")]
  idp["自組織の OIDC プロバイダ"]
  app -- HTTPS --> proxy --> komado
  komado --> pg
  komado --> data
  app -- ログイン --> idp
  komado -- トークンの鍵 --> idp
```

[`server/docker-compose.yml`](../../../server/docker-compose.yml) は 2 つのサービスを起動する。

- `komado`：[`server/Dockerfile`](../../../server/Dockerfile) からビルドする。esbuild でまとめた Node.js のエントリを、権限のない `node` ユーザーで動かし、ポート 8787 で平文の HTTP を待ち受ける。Compose はこれをホストの `127.0.0.1:8787` にだけ公開する。起動時にデータベースのマイグレーションを適用する。
- `postgres`（`postgres:18-bookworm`）：ヘルスチェックを持ち、`komado` はこれが通るまで待つ。

リポジトリが非公開の間はイメージを公開しない（D-095、D-097）ので、Compose はソースからビルドする。別の場所でビルドしたイメージを使うときは `KOMADO_IMAGE` を設定する。

## 先に決めること

### 1. ログインのプロバイダ

komado にパスワードはなく、利用者は自組織の OpenID Connect プロバイダでログインする。プロバイダには、PKCE とリダイレクト URI `dev.komado.app:/oauth2redirect` を許可し、スコープ `openid` と `email` を持つ**パブリックなネイティブクライアント**（クライアントシークレットなし）を登録する。サーバには、そのプロバイダのイシュア（`OIDC_ISSUER`）とクライアント ID（`OIDC_CLIENT_ID`）を渡す。

- サーバはイシュアとサブジェクトで利用者を識別し、メールアドレスは保存しない。
- ログインを自組織のアカウントに限るには、`SIGN_IN_DOMAINS`（カンマ区切り）を設定する。サーバはそのいずれかのドメインで確認済みのメールアドレスを要求する。

### 2. HTTPS と公開のオリジン

アプリは HTTPS でしかつながらないので、証明書を持つリバースプロキシをポート 8787 の前に置き、`PUBLIC_ORIGIN` にそのアドレスを設定する。サーバはこれを、招待リンクと、画像や HTML の署名付き URL に使い、設定しないと起動しない（D-104）。リクエストのオリジンを使わないのは、プロキシの内側では内部向けのオリジンになり、利用者が選ぶこともできるためである。

### 3. データベース

Compose では `DATABASE_URL` で PostgreSQL につなぐ。`DATABASE_URL` がなければ、サーバは SQLite のファイル（`SQLITE_PATH`。イメージでは `/data/komado.db`）を使う。1 台のマシンで動かす小さなチームならこれで足りる。どちらも同じ契約テストの対象である（5 章）。

### 4. ファイルの保存先

画像とペライチの HTML は、既定で `/data/assets` に入る。代わりに S3 互換のバケットに置くには、`S3_BUCKET` と、`S3_ENDPOINT`、`S3_REGION`、`S3_ACCESS_KEY_ID`、`S3_SECRET_ACCESS_KEY` を設定する。複数のコンテナで共有できる。サーバは自分でリクエストに署名し（AWS Signature Version 4）、パス形式の URL を使う。S3 互換のサービスの多くが受け付ける形式である（D-090）。

### 5. データを残す期間

`RETENTION_DAYS` がなければ、質問、決定、同期の出来事は無期限に残る。設定すると、サーバは起動時から 1 日 1 回、その日数のあいだ更新のない質問とそのファイル、および古い出来事を削除する（D-088）。komado.dev は 90 日である。期限切れのセッションと招待、質問に付かなかったアップロードは、常に片づける。

### 6. 上限

送信の頻度の上限（5 章）は `LIMIT_<NAME>` で変えられる。たとえば `LIMIT_QUESTIONS_PER_HOUR=120` である。知らない `LIMIT_…` の名前があるとサーバは起動時に止まるので、打ち間違いに気づける。Compose のファイルが渡すのは、列挙した変数だけである。使う `LIMIT_…` は `komado` サービスの `environment` に足す。

### 7. 秘密情報とバックアップ

`ASSET_SIGNING_KEY` と `POSTGRES_PASSWORD` は、リポジトリの外に置く長いランダムな値にする（`docker-compose.yml` の隣の `.env` で、コミットしない）。`/data` と PostgreSQL のデータは暗号化したストレージに置いてバックアップする。komado.dev はバックアップを取らないが、自前のサーバのデータは自分で守る。

## アプリがサーバを見つける方法

1. 利用者（または MDM プロファイル）が、接続先を `https://komado.example.com` に設定する。
2. アプリが `https://komado.example.com/.well-known/komado` を読む。API のバージョン `v1` を含み、ログインのプロバイダ（`issuer` と `clientId`）を示している必要がある。
3. アプリがプロバイダの `/.well-known/openid-configuration` を読む。イシュア、認可エンドポイント、トークンエンドポイントはすべて HTTPS でなければならない。
4. 利用者が PKCE でログインし、アプリが `POST /v1/auth/token` で ID トークンを交換する。

どの段階で失敗しても、アカウントのウィンドウに、失敗した段階が表示される。

## 組織が強制できること

MDM の構成プロファイルは、`dev.komado.app` のドメインに管理された設定を置く。アプリは、設定が強制されているときだけ、起動時に 1 回読む（[`ManagedSettings.swift`](../../../app/Sources/KomadoCore/Home/ManagedSettings.swift)）。

| キー | 効果 |
| --- | --- |
| `Server` | 利用者の接続先を置き換え、アプリは **変更…** を隠す |
| `HTMLNetwork`、`HTMLAllowlist` | ペライチの HTML が読み込めるもの。プロファイルと利用者の設定のうち厳しいほうが効き、2 つの許可リストは共通部分を取る |
| `ClaudeIntegration` | Claude Code とつなぐときに入れる部分：`plugin`、`guidance` |

Claude Code をゼロデータ保持（ZDR）で使う組織向けに、README は接続先の固定、Claude Code の管理された設定による komado プラグインの配布、バックグラウンドのセッションなしで使える機能を説明している。

## 動かし続ける

- **アップグレード：** 新しい `server-vX.Y.Z` のタグからビルドし直して再起動する。マイグレーションは起動時に走る。
- **ヘルス：** `GET /.well-known/komado` は、ログインなしで応答する。
- **メトリクス：** `pnpm --dir server metrics [since] [until]` は、期間の spec 10 のメトリクスを JSON で出す。Node.js サーバが使うデータベース（`DATABASE_URL` か `SQLITE_PATH`）から集計する（[`src/entry/metrics.ts`](../../../server/src/entry/metrics.ts)）。
- **ログ：** サーバは自前のアクセスログを持たない。エラーはコンテナの出力に出る。

## 一言でいうと

自前のサーバは、自組織の HTTPS のプロキシの後ろにある 1 つの Node.js コンテナと PostgreSQL である。ログインのプロバイダ、オリジン、ファイルの置き場所、データを残す期間を選べば、残りはアプリが `/.well-known/komado` から見つける。

次の [9 章](./09-contributing.md)では、変更の進め方を説明する。
