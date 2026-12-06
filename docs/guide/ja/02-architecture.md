# 2. アーキテクチャ

[ガイドの目次](./README.md) · 前へ：[1. komado がすること](./01-what-komado-does.md) · 次へ：[3. ローカル開発](./03-local-development.md) · [English](../02-architecture.md)

この章では、komado を構成するプログラム、それぞれの役割、境界、コードの置き場所を説明する。

## 部品

```mermaid
flowchart LR
  subgraph asker["質問者の Mac"]
    cc["Claude Code"]
    plugin["komado プラグイン<br/>(スキル、MCP、hooks)"]
    mcp["komado-mcp"]
    hook["komado-hook"]
    appA["komado アプリ"]
    cc --- plugin
    plugin -- stdio --> mcp
    plugin -- hooks --> hook
    mcp -- ソケット --> appA
    hook -- ソケット --> appA
  end
  subgraph recipient["宛先の Mac"]
    appB["komado アプリ"]
  end
  server[("komado サーバ")]
  appA -- HTTPS --> server
  appB -- HTTPS --> server
```

| 部品 | 動く場所 | 役割 | コード |
| --- | --- | --- | --- |
| **komado アプリ** | 各利用者の Mac のメニューバー | ログイン、サーバとの同期、通知、メインウインドウ、つながり、暗号化したローカルのキャッシュ、`komado-mcp` と `komado-hook` へのソケットでの応答 | [`app/Komado`](../../../app/Komado)、[`app/Sources/KomadoCore`](../../../app/Sources/KomadoCore)、[`app/Sources/KomadoCache`](../../../app/Sources/KomadoCache) |
| **komado-mcp** | アプリの中。Claude Code が起動する | 7 つの `komado_*` ツールを持つ stdio の MCP サーバ。呼び出しをアプリに転送する | [`app/Sources/KomadoMCP`](../../../app/Sources/KomadoMCP)、[`app/Tools/komado-mcp`](../../../app/Tools/komado-mcp) |
| **komado-hook** | アプリの中。Claude Code が `Stop` と `UserPromptSubmit` で実行する | セッション宛ての回答と聞き返しをアプリから受け取り、Claude に渡す | [`app/Sources/KomadoHook`](../../../app/Sources/KomadoHook)、[`app/Tools/komado-hook`](../../../app/Tools/komado-hook) |
| **komado プラグイン** | アプリの中。Claude Code に入れる | komado スキル、MCP サーバの登録、hooks の登録を持つ | [`app/resources/ClaudePlugins`](../../../app/resources/ClaudePlugins) |
| **相談セッション** | 宛先の Mac のバックグラウンドの Claude Code セッション | 宛先が読んで決めるのを手伝う。自分では回答しない | [`app/Sources/KomadoCore/ConsultSession`](../../../app/Sources/KomadoCore/ConsultSession) |
| **komado サーバ** | komado.dev（Cloudflare Workers）か自前のサーバ（Node.js） | 質問、回答、決定ログ、つながり、ファイルを保存して配送する | [`server/src`](../../../server/src) |
| **API 仕様** | ビルド時 | アプリとサーバの契約。TypeSpec で書き、両側のコードを生成する | [`spec`](../../../spec) |

## 押さえておく 3 つの境界

1. **サーバと通信するのは komado アプリだけである。** `komado-mcp` と `komado-hook` はネットワーク接続を開かない。トークンとキャッシュを持つアプリを必ず経由する。
2. **ソケットを使えるのはアプリ自身の実行ファイルだけである。** ソケット `~/.komado/run/komado.sock` は権限が 0600 で、アプリは接続してきたプロセスのコード署名を検査する。通るのは、同じチームの `dev.komado.app.mcp` か `dev.komado.app.hook` だけである（D-072）。署名のない開発ビルドの扱いは 6 章で説明する。
3. **サーバは当事者にしか見せない。** 質問、決定、聞き返し、ファイルを読むクエリはすべて、ログイン中の利用者を受け取る関数を通るので、当事者でない人には「見つからない」と返る（[`server/src/core/scope.ts`](../../../server/src/core/scope.ts)）。

## アプリの中

Swift のコードは、ほとんどのロジックを Xcode なしで `swift test` でテストできるように分けてある（[`app/Package.swift`](../../../app/Package.swift)）。

| ターゲット | 持つもの | 依存先 |
| --- | --- | --- |
| `KomadoAPI` | API のクライアントと型。ビルド時に `spec/generated/openapi.yaml` から生成する | swift-openapi-generator |
| `KomadoCore` | アプリのロジック（ログイン、同期、メインウインドウ、回答、ソケットの橋渡し、Claude Code 連携、`~/.komado`） | `KomadoAPI`、TOMLKit |
| `KomadoCache` | 暗号化したローカルのキャッシュ（同梱の GRDB を通した SQLCipher） | `KomadoCore`、`Vendor/GRDB` |
| `KomadoMCP`、`KomadoHook` | 2 つの実行ファイルのロジック | `KomadoCore` |
| `Komado`（Xcode） | SwiftUI のアプリの殻（ウィンドウ、メニュー、モデル） | 上のすべて、SwiftTerm、Sparkle |

Xcode プロジェクトは [`app/project.yml`](../../../app/project.yml) から XcodeGen で生成し、commit しない。アプリのターゲットは `komado-mcp` と `komado-hook` を `Contents/MacOS` に、プラグインのフォルダを `Contents/Resources/ClaudePlugins` に埋め込む。SQLCipher と Sparkle をリンクするのはアプリだけで、2 つの実行ファイルは小さいままにしている。

## サーバの中

1 つの TypeScript のコードが 2 つのプラットフォームで動く。

| 層 | 持つもの | コード |
| --- | --- | --- |
| `core` | ルート（Hono）、ドメインのロジック、認証、制限、保持。プラットフォームのコードは持たない | [`server/src/core`](../../../server/src/core) |
| `adapters` | データベース（D1、SQLite、Kysely 経由の PostgreSQL）、ファイルの保存先（R2、ディスク、S3 互換）、マイグレーション | [`server/src/adapters`](../../../server/src/adapters) |
| `entry` | Cloudflare Workers（komado.dev）用の `workers.ts` と、自前のサーバ用の `node.ts` | [`server/src/entry`](../../../server/src/entry) |

## 2 つのリポジトリ

| リポジトリ | 公開範囲 | 持つもの |
| --- | --- | --- |
| `komado`（このリポジトリ） | OSS として公開するまでは非公開（Apache License 2.0） | アプリ、サーバ、仕様 |
| `komado-ops` | 非公開 | komado.dev の配備、公式ビルドの署名と公証、ダウンロードのサイト、運用手順書、秘密情報 |

`komado-ops` に komado のコードはない。このリポジトリの `app-vX.Y.Z` か `server-vX.Y.Z` のタグを取り込み、そこからビルドする（D-095、D-096）。Developer ID の証明書、Sparkle の署名鍵、Google のクライアント ID などの秘密情報は、このリポジトリには入らない。アプリは、既定では空のビルド設定からそれらを読む。

## 一文で言うと

Mac アプリが中心で、Claude Code は同梱の 2 つの実行ファイルから、守られたソケットを通してアプリにつながる。サーバと通信するのはアプリだけで、サーバは同じ core を Workers か Node.js で動かす。

次の [3 章](./03-local-development.md)では、手元の Mac でコードをビルドする。
