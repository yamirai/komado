# 3. ローカル開発

[ガイドの目次](./README.md) · 前へ：[2. アーキテクチャ](./02-architecture.md) · 次へ：[4. 1 つの質問の流れ](./04-a-question-end-to-end.md) · [English](../03-local-development.md)

この章では、何をインストールするか、各部分をビルドしてテストするコマンド、CI が何を実行するか、本物のログインプロバイダーなしでどこまで試せるかを説明する。

## ツール

| ツール | バージョン | 用途 |
| --- | --- | --- |
| Node.js | 26（[`package.json`](../../../package.json) の `engines`） | サーバと spec |
| pnpm | 12.29.0（`package.json` の `packageManager`） | JavaScript のパッケージ（`server`、`spec`） |
| Xcode 26（Swift 6.2 以降。アプリのパッケージが要求する） | 配備対象は macOS 14 | アプリ |
| XcodeGen | 最近のものなら何でもよい | `app/Komado.xcodeproj` の生成 |

リポジトリに `.nvmrc` はなく、CI は `package.json` から Node のバージョンを読む。

```sh
pnpm install            # リポジトリのルートで実行する。server と spec を入れる
brew install xcodegen   # アプリ用に 1 回だけ実行する
```

## 領域別のコマンド

| 領域 | コマンド（記載がなければリポジトリのルートで実行） | 内容 |
| --- | --- | --- |
| JS 全体 | `pnpm test` / `pnpm typecheck` | `server` で `test` と `typecheck` を実行する（`spec` にはどちらもない） |
| JS 全体 | `pnpm lint` / `pnpm format:check` | oxlint と oxfmt（Markdown と `spec/generated` は対象外） |
| spec | `pnpm --dir spec build` | TypeSpec から OpenAPI、JSON Schema、TypeScript の型とバリデータを `spec/generated` に生成する |
| spec | `pnpm --dir spec check` | ビルドし、`spec/generated` がコミット済みの内容と違えば失敗する |
| サーバ | `pnpm --dir server test` | Vitest：`node` プロジェクトと `workers` プロジェクト |
| サーバ | `pnpm --dir server typecheck` | 生成した API の型に対する `tsc` |
| サーバ | `pnpm --dir server build` のあと `pnpm --dir server start` | Node.js サーバをバンドルして実行する（`dist/node.mjs`） |
| アプリ | `cd app && swift test` | 生成した API クライアントを含む SwiftPM のターゲットをすべてビルドし、Swift Testing のスイートを実行する |
| アプリ | `cd app && xcodegen generate` | `project.yml` から `Komado.xcodeproj` を生成する |
| アプリ | `cd app && xcodebuild -project Komado.xcodeproj -scheme Komado -destination 'platform=macOS' -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO build` | CI と同じ方法でアプリをビルドする |
| アプリ | `scripts/vendor-grdb.sh --check` | 上流のタグがスクリプトに書いた commit のままか、`app/Vendor/GRDB` がそれに `app/Vendor/GRDB.patch` を当てたものと一致するかを確かめる |
| リポジトリ | `scripts/check-spdx.sh` | `SPDX-License-Identifier: Apache-2.0` のヘッダがないソースファイルを一覧にする |

補足：

- **Swift のパッケージプラグイン。** 最初の `xcodebuild` では、Xcode が OpenAPI ジェネレータのプラグインを信頼するか尋ねる。コマンドラインに `-skipPackagePluginValidation` を付ける（Xcode が求めれば `-skipMacroValidation` も付ける）か、Xcode で 1 回だけプラグインを信頼する。
- **サーバのテストでの PostgreSQL。** 契約テストは PGlite、SQLite、PostgreSQL、D1 に対して実行する。`TEST_DATABASE_URL` がなければ、PostgreSQL の実行はソケット越しの PGlite を使うので、データベースサーバは要らない。CI は `TEST_DATABASE_URL` に本物の `postgres:19` サービスを設定する。
- **`wrangler dev` は使わない。** [`server/wrangler.jsonc`](../../../server/wrangler.jsonc) は、Workers のテストを `@cloudflare/vitest-plugin` で動かすためだけに置いている。komado.dev の実際の設定は `komado-ops` にある。

## Mac でサーバを動かす

```sh
export OIDC_CLIENT_ID=local-development          # 必須
export ASSET_SIGNING_KEY=local-development-only  # 必須
export PUBLIC_ORIGIN=http://127.0.0.1:8787       # 必須
export SQLITE_PATH="$TMPDIR/komado-dev.db"       # データベースをリポジトリの外に置く
export ASSET_DIR="$TMPDIR/komado-dev-assets"
pnpm --dir server build && pnpm --dir server start
curl http://127.0.0.1:8787/.well-known/komado
```

サーバは起動時にマイグレーションを適用し、8787 番ポート（`PORT`）で待ち受ける。`OIDC_ISSUER` がなければ Google のログインを信頼する。`DATABASE_URL` がなければ SQLite を使う。ファイルは `ASSET_DIR` の下のディスクに置く。各設定は 8 章で説明する。

### アプリが `http://localhost` をそのまま使えない理由

アプリは HTTPS のサーバしか受け付けない。`~/.komado/config.toml` の `server` は `https://` の URL でなければならず（[`KomadoHome.swift`](../../../app/Sources/KomadoCore/Home/KomadoHome.swift)）、ディスカバリの手順もサーバとログインプロバイダーのエンドポイントに HTTPS を求める（[`ServerDiscovery.swift`](../../../app/Sources/KomadoCore/SignIn/ServerDiscovery.swift)）。アプリからローカルのサーバにログインするには、次の 2 つが要る。

1. 8787 番ポートの前に置く HTTPS のリバースプロキシと、Mac が信頼する証明書。
2. リダイレクト URI を `dev.komado.app:/oauth2redirect` にして登録した本物の OpenID Connect クライアント。その issuer とクライアント ID を `OIDC_ISSUER` と `OIDC_CLIENT_ID` に渡す。クライアントとプロキシの両方を、8 章の「最初に決めること」で説明する。

多くの変更ではこの準備は要らない。サーバのテストハーネス（[`server/test/support/harness.ts`](../../../server/test/support/harness.ts)）は、メモリ上のファイルストア、どの ID トークンも受け付ける検証器、操作できる時計を使ってアプリ全体を組み立てる。アプリのテストは `MockTransport`（[`app/Tests/KomadoCoreTests/Support/MockTransport.swift`](../../../app/Tests/KomadoCoreTests/Support/MockTransport.swift)）を使い、サーバなしで API 呼び出しに応答する。

### 本物の `~/.claude` と `~/.komado` を実験に使わない

アプリは `~/.komado` に書き込み、Claude Code 連携は `~/.claude` を変える `claude plugin` コマンドを実行する。連携の変更を手で試すときは、`CLAUDE_CONFIG_DIR` で Claude Code を使い捨てのディレクトリに向ける。

```sh
export CLAUDE_CONFIG_DIR="$(mktemp -d)"
claude plugin validate app/resources/ClaudePlugins
claude plugin marketplace add --scope user "$PWD/app/resources/ClaudePlugins"
```

## CI が実行すること

[`.github/workflows/ci.yml`](../../../.github/workflows/ci.yml) は `main` への push とプルリクエストで動く。最初のジョブ [`scripts/ci-changes.sh`](../../../scripts/ci-changes.sh) がどの領域が変わったかを判定し、該当するジョブだけが動く。

| ジョブ | 実行条件 | 手順 |
| --- | --- | --- |
| `spdx` | 常に | `scripts/check-spdx.sh` |
| `spec` | `spec/` が変わったとき | `pnpm --dir spec check` |
| `lint` | `spec/` か `server/` が変わったとき | `pnpm lint`、`pnpm format:check` |
| `server` | `server/`、生成した TypeScript の型、`spec/package.json` のいずれかが変わったとき | 型チェックとテスト（PostgreSQL サービス付き） |
| `app` | `app/` か `spec/generated/openapi.yaml` が変わったとき | `vendor-grdb.sh --check`、`swift test`、XcodeGen、`xcodebuild`（macOS 26 のランナー） |
| `ci-ok` | 常に | 必須の唯一のチェック。変更のあった領域のジョブは成功していなければならず、変更がなくてスキップされたジョブは成功とみなす。各ジョブから渡された結果をログに出す |

ワークフロー、アクション、`ci-changes.sh` を変えると全ジョブが動く。ルートの JavaScript ファイル（`package.json`、`pnpm-lock.yaml`、lint と format の設定）を変えると `spec` と `server` が動く。

ワークフローが使うアクションは、[`.github/workflows/actions.lock`](../../../.github/workflows/actions.lock) で commit に固定している（D-103）。`uses:` の行を足したり変えたりしたら、`gh actions-lock`（拡張 `github/gh-actions-lock`）を実行し、lockfile も一緒にコミットする。書き込まずに確かめるには `gh actions-lock --verify` を使う。リポジトリの中のアクションは `$/.github/actions/setup-pnpm` と書くので、これも固定される。コンテナのイメージは、ワークフローでも `server/Dockerfile` でもダイジェストで固定する。

## 一文で言うと

`pnpm test`、`pnpm --dir spec check`、`swift test` で、サービスなしでもコードの大部分を確かめられる。アプリからのログインには、HTTPS と本物の OpenID Connect クライアントが要る。

次の [4 章](./04-a-question-end-to-end.md)では、通しの例に沿ってコードを追う。
