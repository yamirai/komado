# 7. API の契約

[ガイドの目次](./README.md) · 前へ：[6. komado アプリの中身](./06-mac-app.md) · 次へ：[8. 自前のサーバを動かす](./08-self-hosting.md) · [English](../07-api-contract.md)

この章では、API をどこで定義し、そこから何を生成し、サーバとアプリが生成物をどう使うかを説明する。あわせて、エンドポイントやスキーマを変える手順を示す。

## 1 つの定義から 4 つの生成物

```mermaid
flowchart LR
  tsp["spec/main.tsp<br/>(TypeSpec)"]
  oa["generated/openapi.yaml"]
  js["generated/json-schema/*.json"]
  ts["generated/typescript/api.ts"]
  val["generated/validators/"]
  server["サーバ：型と<br/>リクエストの検証"]
  app["アプリ：KomadoAPI<br/>クライアントと型"]
  tsp --> oa
  tsp --> js
  oa --> ts
  js --> val
  ts --> server
  val --> server
  oa --> app
```

- API を書く場所は [`spec/main.tsp`](../../../spec/main.tsp) だけである（D-002）。
- `pnpm --dir spec build`（[`spec/package.json`](../../../spec/package.json)）を実行すると、定義が OpenAPI 3.1 と JSON Schema にコンパイルされる。続けて、コンポーネントのスキーマを TypeScript の型として書き出し（[`spec/scripts/build-types.mjs`](../../../spec/scripts/build-types.mjs)、D-128）、Ajv で単体のバリデータを生成する（[`spec/scripts/build-validators.mjs`](../../../spec/scripts/build-validators.mjs)）。型は文字列として書き出すので、TypeScript のコンパイラの API は要らず、リポジトリは TypeScript 7 だけを使う。スクリプトが知らないスキーマのキーワードがあると、ビルドを止める。Workers は実行時のコード生成を禁じるので、バリデータは事前にコンパイルする。型とバリデータは、開いた値を閉じたスキーマから作る（[`spec/scripts/close-schemas.mjs`](../../../spec/scripts/close-schemas.mjs)、D-129）。そのためサーバは、自分の知っている値だけを受け付け、送る。
- `spec/generated` の中身はすべてコミットする。

## それぞれの使い方

| 側 | 使うもの | 方法 |
| --- | --- | --- |
| サーバ | `@komado/spec/api`（型）と `@komado/spec/validators` | ルートのハンドラは生成された型で型付けし、`readBody` がすべてのリクエストボディを検証する |
| アプリ | `spec/generated/openapi.yaml` | `app/Sources/KomadoAPI/openapi.yaml` がそのシンボリックリンクで、swift-openapi-generator のプラグインがビルド時にクライアントと型を生成する |

両側が同じファイルから生成されるので、片方を壊す変更は、その側のビルド（サーバの型検査か、アプリの `swift test`）が失敗して見つかる。

## API が守る決まり

- **バージョン付きのパス。** すべて `/v1` の下にある。`GET /.well-known/komado` は対応するバージョンを新しい順に返し、新しいバージョンが出ても前のバージョンは使い続けられる（D-020）。アプリは `v1` を返さないサーバを拒否する。v1.0 の後に足した機能は `features` に名前が載り、アプリはその名前を載せたサーバでだけ使う（D-132）。
- **エラー**は `application/problem+json`（RFC 9457）で、アプリが分岐に使える `code` を持つ。`already_decided`、`recipient_not_connected`、`rate_limited` などである。すべてのコードは [`spec/main.tsp`](../../../spec/main.tsp) の `ProblemCode` に並んでいる（D-130）。サーバの `ProblemError` は一覧にあるコードしか受け付けないので、新しいコードは、そこに足すまでサーバの型検査で失敗する。
- **開いた値。** 列挙された値（カードの `kind` や質問の `state` など）と、ファイルや `/sync` のイベントの種類は開いている（D-129）。v1 の後の版で値が増えることがある。アプリは [`app/Sources/KomadoAPI/OpenValue.swift`](../../../app/Sources/KomadoAPI/OpenValue.swift) の `OpenValue` を通して読む。知らない値では `known` が nil になり、アプリは失敗せずに、読み飛ばすか、そのまま表示する。
- **質問カードと回答**は spec 5 の形に従う。複数の項目にまたがる決まり（たとえば推奨にできる選択肢は 1 つだけ）は、サーバがコードで検査し、422 の `invalid_card` か `invalid_answer` を返す。
- **ID** は、型の接頭辞を持つ不透明な文字列である（`qst_`、`usr_` など）。

## API を変える手順

レスポンスに項目を足す場合を考える。

1. **まず公開 API の変更かどうかを決める。** 新しいエンドポイント、形の変更、新しいエラーコードは公開 API の選択である。[`docs/decisions/`](../../decisions/INDEX.md) の該当する分野のファイルに `Proposed` の行を足し、承認を待ってから、それに依存するコードを書く（9 章）。
2. **[`spec/main.tsp`](../../../spec/main.tsp) を編集する。** `/v1` の中では、[spec 6.8](../../spec.ja.md#68-v1-の互換性) の決まりに従って互換を保つ。エンドポイント、任意の項目、開いた union の値は足してよい。名前の変更、削除、必須にすること、制限を厳しくすることはしない。
3. **再生成する。** `pnpm --dir spec build` を実行し、`spec/generated` の差分を確かめる。
4. **サーバ。** `pnpm --dir server typecheck` が、新しい型が関わる箇所をすべて示す。実装したら、対応する契約テスト `server/test/<area>-contract.ts`（たとえば [`server/test/retention-contract.ts`](../../../server/test/retention-contract.ts)）でテストする。[`test/support/contracts.ts`](../../../server/test/support/contracts.ts) がこれをすべてのデータベースで実行する。
5. **アプリ。** `cd app && swift test` が `KomadoAPI` を再生成し、コンパイルできなくなった箇所を示す。`KomadoCore` で新しい項目を使い、`MockTransport` を通すテストを書く。
6. **仕様の文書を直す。** [`docs/spec.md`](../../spec.md) と [`docs/spec.ja.md`](../../spec.ja.md) の該当する節を同じ commit で直し、新しい用語は先に用語集へ足す。
7. **CI と同じ確認をする。** `pnpm --dir spec check` は、コミットした生成ファイルが古いと失敗する。

## 一言でいうと

API は TypeSpec で 1 回だけ書く。サーバとアプリはそこから生成されたものに対してコンパイルされるので、食い違いは本番の不具合ではなくビルドの失敗として現れる。

次の [8 章](./08-self-hosting.md)では、組織のためにサーバを動かす手順に進む。
