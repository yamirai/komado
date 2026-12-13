# 9. 開発に参加する

[ガイドの目次](./README.md) · 前へ：[8. 自前のサーバを動かす](./08-self-hosting.md) · [English](../09-contributing.md)

この章では、決定・用語・タスクの記録先、コードを書く前にすること、commit の書き方、送る前の確認を説明する。規則そのものは [`AGENTS.md`](../../../AGENTS.md) にある。この章では、それらがどう組み合わさるかを書く。

## 記録の置き場所

リポジトリには、存在するものを 1 行ずつ記録する短い**台帳**があり、理由は commit メッセージに書く。台帳と commit は ID でつなぐ。

| ファイル | 記録するもの | commit からのつなぎ方 |
| --- | --- | --- |
| [`docs/decisions/`](../../decisions/INDEX.md) | 決定 `D-NNN`（分野ごとに 1 ファイル）：`Proposed` → `Accepted` → `Superseded by D-NNN` | `Decision: D-NNN`、`Supersedes: D-NNN` |
| [`docs/glossary.md`](../../glossary.ja.md) | すべての用語、定義、コードでの名前、使わない言葉 | — |
| `docs/backlog/` | タスク `T-NNN`（Epic ごとに 1 ファイル。メンテナーの手元にあり、git には入れない） | `Task: T-NNN` |
| [`docs/spec.md`](../../spec.md) | komado がどう振る舞うべきか | — |

なぜそうなっているかを知るには、推測せずに履歴を検索する。

```sh
git log --grep='Decision: D-088'          # 1 つの決定に関するすべて
git log --grep='Task: T-131' --stat       # 1 つのタスクが変えたもの
```

## コードを書く前に

1. 変更に関わる**決定を読む**。変更が決定と食い違うなら、迂回せずに報告する。
2. アーキテクチャ、依存、データモデル、公開 API、認証に関する選択では、コードを書く前に**決定を提案する**。状態を `Proposed` にした行を追記し、承認されたら `Accepted` に変える。決定をくつがえすときは、新しい決定を追記して古いほうを `Superseded by D-NNN` にする。既存の行は書き換えない。
3. 何かに名前を付ける前に**用語集を確かめる**。既存の用語を使い、新しい用語は使う前に足し、「別名禁止」の列にある言葉は使わない（たとえば、本文では「ハンドル」でなく「ID」と書く）。
4. **利用者が気づく変更を書き留める。** 利用者や自前のサーバを運用する人が気づく変更は、同じ commit で [`CHANGELOG.md`](../../../CHANGELOG.md) の `## Unreleased` に 1 行足す（D-141）。
5. **振る舞いと一緒に spec を直す。** 振る舞いの変更は、同じ commit で [`docs/spec.md`](../../spec.md) と [`docs/spec.ja.md`](../../spec.ja.md) を直し、新しい用語は両方の用語集を直す。このガイドと日本語版も同じ規則に従う。

## commit を書く

すべての commit はこの形にする。

```text
feat(app): show the last user's cache when the server cannot be reached at launch

Why: <the background in one to three sentences>
How: <the approach and the core of the decision>
Alternatives: <options not taken and why; omit if none>
Impact: <debt or constraints this creates; omit if none>

Task: T-131
Decision: D-091
```

- type には Conventional Commits のもの（`feat`、`fix`、`docs`、`refactor`、`test`、`chore`、`ci`）を使い、`app`、`server`、`spec`、`decisions` などの scope は任意である。
- 1 commit は 1 つの目的にする。
- `Task:` はメンテナーのバックログを指す。バックログは git に入っていない。タスク ID がなければ省き、勝手に作らない。決定に関わる変更には必ず `Decision:` を付ける。
- エージェントが手伝った commit は、`Assisted-by: <agent>:<model ID>` を 1 行だけ末尾に付け、`Co-Authored-By` は付けない。

## 送る前に

| 確認 | コマンド |
| --- | --- |
| JavaScript のテストと型 | `pnpm test`、`pnpm typecheck` |
| lint と整形 | `pnpm lint`、`pnpm format:check` |
| 生成した API のファイルが最新 | `pnpm --dir spec check` |
| アプリ | `cd app && swift test`、続けて 3 章の `xcodebuild` |
| 同梱した GRDB が変わっていない | `scripts/vendor-grdb.sh --check` |
| ライセンスのヘッダ | `scripts/check-spdx.sh` |

CI は、変えた領域について同じ確認を実行する（3 章）。すべてのソースファイルは `SPDX-License-Identifier: Apache-2.0` で始める。

## すべてを公開のものとして扱う

ソース、例、commit メッセージ、issue は、誰が読んでもよいように書く（D-138）。

- 架空の例と、`example.com` のような予約済みのドメインを使う。勤務先や顧客の資料、社内のドメイン、認証情報、トークンは加えない。
- フィクスチャと文書に、個人のメールアドレス、ホームディレクトリのパス、マシンの詳細を入れない。
- 依存は、ライセンスを確かめてから足す。アプリがリンクするとき、またはサーバのバンドルに入るときは、その著作権表示と、Apache-2.0 の依存なら NOTICE の内容を [`NOTICE`](../../../NOTICE) に足す。依存を変えたら、`NOTICE` を `app/Package.resolved` と、`pnpm --dir server build` で作られる `server/dist/THIRD_PARTY_LICENSES.txt` の一覧と見比べる。アプリの依存を変えたら、`swift test` と Xcode でのビルドのあとに `scripts/app-third-party-licenses.sh` を実行し直す。

セキュリティの問題は、[`SECURITY.md`](../../../SECURITY.md) に書いたとおり、非公開で報告する。

## 一言でいうと

`docs/decisions/` で決め、用語集の言葉で名前を付け、理由は commit に書き、CI と同じ確認を通してから変更を送る。
