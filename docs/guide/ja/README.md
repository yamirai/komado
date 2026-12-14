# komado 開発者ガイド

komado は、エンジニアのエージェント（Claude Code）から、PdM やデザイナーなど判断する人に決定を仰ぎ、その決定を同じセッションに戻す仕組みである。このガイドでは、komado の構成、1 件の質問が通る道筋、コードの変更の進め方、自前のサーバの動かし方を順に説明する。

[English](../README.md)

## 想定する読者

- **開発者**：Mac アプリ、サーバ、API を変更する人。Swift か TypeScript、HTTP、Claude Code の基本は知っているが、komado は知らない人を想定する。
- **運営者**：組織のために自前のサーバを動かす人。

## 読み終えるとできること

読み終えると、次のことができる。

1. komado の部品（komado アプリ、`komado-mcp`、`komado-hook`、komado サーバ、API 仕様、非公開の `komado-ops` リポジトリ）の名前と役割、それぞれが外とやりとりする場所を言える。
2. Claude の `komado_ask` の呼び出しから、決定が同じ Claude Code セッションに届くまでを、ファイル単位でたどれる。
3. テストとビルドをローカルで動かし、リポジトリの流儀どおりに API を変更できる（TypeSpec、生成コード、サーバとアプリの順）。
4. Docker Compose で自前のサーバを起動し、ログインの方式、HTTPS、ファイルの保存先、データの保持期間を選べる。
5. 決定、用語、commit メッセージのルールに沿った変更を出せる。

## 全体像

```mermaid
flowchart LR
  subgraph mac["各利用者の Mac"]
    cc["Claude Code セッション"]
    mcp["komado-mcp<br/>(MCP サーバ)"]
    hook["komado-hook<br/>(Stop / UserPromptSubmit)"]
    app["komado アプリ<br/>(メニューバー)"]
    cc -- stdio --> mcp
    cc -- hooks --> hook
    mcp -- Unix ソケット --> app
    hook -- Unix ソケット --> app
  end
  server["komado サーバ<br/>(app.komado.dev か自前のサーバ)"]
  app -- HTTPS --> server
```

サーバと通信するのは komado アプリだけである。`komado-mcp` と `komado-hook` はアプリの中に入った小さな実行ファイルである。Unix ソケットでアプリにつながるだけで、ネットワークには出ない。

## 出てくる言葉

| 言葉 | このガイドでの意味 |
| --- | --- |
| エージェント | 利用者が一緒に作業する AI のコーディングエージェントで、komado で質問し、回答を受け取る。komado は Claude Code に対応する |
| MCP | Model Context Protocol。Claude Code が別のプログラムのツールを呼ぶ方式。`komado-mcp` は 7 つの `komado_*` ツールを持つ（6 章） |
| hooks | Claude Code が決まったタイミングで動かすコマンド。komado は `Stop`（Claude が作業を終えようとしたとき）と `UserPromptSubmit`（利用者がプロンプトを送ったとき）を使う |
| スキル | 関係するときに Claude Code が読み込む指示。komado スキルは、いつ、どう人に聞くかを教える |
| プラグイン | スキル、MCP サーバ、hooks を 1 回の操作で Claude Code に入れられるようにまとめたもの。komado アプリは komado プラグインを同梱する |
| エージェント用にコピー | 自分宛ての質問をデータとして包んでコピーし、自分のエージェントのセッションに貼って判断を手伝ってもらう操作 |
| OIDC | OpenID Connect。komado がパスワードの代わりに使うログインの標準 |
| TypeSpec | API を書く言語（7 章） |
| `komado-ops` | komado.dev の配備と署名つきアプリのビルドを行う非公開リポジトリ。komado のコードは置かない |
| spec 4、D-088 | 「spec 4」は [`docs/spec.ja.md`](../../spec.ja.md) の 4 節、`D-088` は [`docs/decisions/`](../../decisions/INDEX.md) の 1 行 |

これ以外の用語は [`docs/glossary.ja.md`](../../glossary.ja.md) の表記に従う。

## 章の一覧

| # | 章 | 読むとき |
| --- | --- | --- |
| 1 | [komado がすること](./01-what-komado-does.md) | 最初に必ず読む。質問、役割、状態と、それを支える原則 |
| 2 | [アーキテクチャ](./02-architecture.md) | 全体の地図（部品、リポジトリ、信頼の境界）が要るとき |
| 3 | [ローカル開発](./03-local-development.md) | ビルドやテストを始める前 |
| 4 | [1 つの質問の流れ](./04-a-question-end-to-end.md) | 各部品がどう連携するかを見たいとき |
| 5 | [サーバの中身](./05-server.md) | サーバを変更する、またはデータモデルが要るとき |
| 6 | [komado アプリの中身](./06-mac-app.md) | アプリ、`komado-mcp`、`komado-hook` を変更するとき |
| 7 | [API の契約](./07-api-contract.md) | エンドポイントやスキーマを足す、変えるとき |
| 8 | [自前のサーバを動かす](./08-self-hosting.md) | 自前のサーバを運用するとき |
| 9 | [開発に参加する](./09-contributing.md) | commit を出す前 |

開発者は 1 → 2 → 3 → 4 の順に読み、変更の内容に応じて 5、6、7 のどれかに進む。運営者は 1 → 2 → 8 の順に読めばよい。

## このガイドと他の文書の関係

このガイドは説明するもので、決めるものではない。他の文書と食い違うときは他の文書が正で、ガイドを直す。

- [`docs/spec.ja.md`](../../spec.ja.md)：実装の仕様。振る舞いの正本。
- [`docs/decisions/`](../../decisions/INDEX.md)：すべての決定（`D-NNN`）を、分野ごとのファイルに 1 行ずつ並べたもの。理由は `Decision: D-NNN` を持つ commit にある。
- [`docs/glossary.ja.md`](../../glossary.ja.md)：用語とコードでの名前。ガイドはこの表記を使う。
- [`README.md`](../../../README.md)：アプリのインストールと、自前のサーバの簡単な手順。

コードはファイル名と関数名で示し、よく変わる行番号は使わない。

## 通しで使う例

いくつかの章で、同じ質問を追う。

> エンジニアの @tanaka が Claude Code でインボックス画面を作っている。空のインボックスのデザインが決まっていないので、Claude が komado を通じてデザイナーの @sato に聞く。「インボックスが空のときは何を表示しますか」という質問で、選択肢は 2 つ、**A：イラストと短い文言**と **B：文言だけで、Claude Code をつなぐボタン付き**。Claude は B を推奨する。@sato は B を選び、「ボタンの文言は短くしてください」とメモを添える。
