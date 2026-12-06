# 1. komado がすること

[ガイドの目次](./README.md) · 次へ：[2. アーキテクチャ](./02-architecture.md) · [English](../01-what-komado-does.md)

この章では、komado が解く問題、質問にかかわる人、質問の形、質問が通る状態を説明する。以降の章は、ここで出てくる言葉を前提に読む。

## 解く問題

Claude Code と作業するエンジニアは、自分では決められない小さな判断に何度も出会う。ボタンの文言、2 つのレイアウトのどちらを出すか、仕様の曖昧な一文をどう読むか、といったものである。komado がなければ、選べるのは次の 2 つで、どちらもよくない。Claude が推測し、その推測が実装に入り込むか、エンジニアが手を止めてチャットで連絡し、待っている間に文脈を失うかである。

komado は Claude に 3 つ目の道を用意する。Claude は判断に必要なもの（選択肢、その利点と欠点、スクリーンショットや小さな HTML の見本、すでに調べたこと）を **質問カード** にまとめ、判断する人に送る。その人は Mac の komado アプリで決める。決定は同じ Claude Code セッションに戻り、**決定ログ** に残る。

komado はチャットや課題管理の代わりではない。サーバでは AI を動かさず、Mac アプリ以外のクライアントも持たない（spec 1）。

## 誰がかかわるか

| 役割 | 誰か | コード |
| --- | --- | --- |
| **質問者** | Claude Code セッションが質問を送る利用者。そのセッションを **質問したセッション** と呼ぶ | `asker_id`、`sessionId` |
| **宛先** | 質問を送る相手の利用者 1 人（回答者） | `recipient_id`、`card.to` |
| **当事者** | 質問を読める人。質問者、宛先、質問を **他の人に回した**（別の人に渡した）以前の宛先 | `question_parties` |

2 人の利用者が質問を送り合えるのは **つながり** ができてからである。一方が申請を送り（ID、招待リンク、QR コードのいずれか）、もう一方が承認する。利用者の **ID** は `@sato` の形で、初回のログインで一度だけ決め、後から変えられない。

## 質問カード

質問カードは質問者の Claude が書くものである。サーバは形を検査するが、中身は変えず、要約もしない（下の原則 P1）。通しの例では、カードはおおよそ次のようになる。

```json
{
  "kind": "choice",
  "thread": { "title": "Inbox screen" },
  "title": "Which empty state should the inbox show?",
  "summary": "The inbox is empty until the first question arrives. Two directions are ready.",
  "options": [
    { "id": "A", "label": "Illustration with a short message", "tradeoff": "Friendly, but needs an asset" },
    { "id": "B", "label": "Text only, with a button to connect Claude Code", "tradeoff": "Plain, but leads to the next step",
      "recommended": true, "recommendReason": "Most new users still have to connect Claude Code" }
  ],
  "to": "@sato",
  "urgency": "soon"
}
```

- **種類**：`choice`（2〜4 個の選択肢から 1 つ選ぶ）、`task`（宛先に何かをしてもらい、`done` を報告してもらう）、`open`（メモに自由に書く）。
- **作業（スレッド）**：質問が属する作業のまとまり。同じスレッドの後の質問には、以前の決定が `priorDecisions` として付く。
- **緊急度**：`blocking`（作業が止まっている）、`soon`、`whenever`。
- 任意の項目として、`constraints`（制約）、`evidence`（判断材料。Claude が見たものを順に並べる）、`links`（添付のリンク）、画像、選択肢ごと、または質問全体の **ペライチの HTML** の見本を足せる。

型の全体と上限は spec 5 と [`spec/main.tsp`](../../../spec/main.tsp) にある。

## 質問の状態

```mermaid
stateDiagram-v2
  [*] --> open: 質問者が送る
  open --> clarifying: 宛先が聞き返す
  clarifying --> open: 質問者が補足する
  open --> open: 宛先が他の人に回す
  open --> decided: 宛先が回答する
  clarifying --> decided: 宛先が回答する
  open --> cancelled: 質問者が取り下げる
  clarifying --> cancelled: 質問者が取り下げる
  decided --> delivered: 質問者のアプリがセッションに渡す
```

| 状態 | 意味 |
| --- | --- |
| `open`（回答待ち） | 宛先の回答を待っている |
| `clarifying`（聞き返し中） | 宛先が聞き返し、質問者の補足を待っている |
| `decided`（決定した） | 回答が記録された。ここから戻らない |
| `delivered`（Claude に届いた） | 決定が質問したセッションに渡された |
| `cancelled`（取り下げ済み） | 質問者が質問を取り下げた |

後で読むコードの形を決めているルールが 3 つある。

- **最初の回答が通る。** 状態を変えるたびに質問の `version` を付け、サーバは version が一致するときだけ適用する。2 つ目の回答は「@sato がすでに決定しました」のような競合になる。
- **決定は書き換えない。** 変えたいときは、Claude が同じスレッドで新しい質問を送る（送り直す）。
- **自動では取り下げない。** `blocking` の質問が 4 時間答えられないままだと、質問者のアプリが宛先の変更を提案する。

## 原則

次の 5 つの原則を知っておくと、一見恣意的に見える多くの選択の理由が分かる（spec 1）。

| # | 原則 | コードに現れるもの |
| --- | --- | --- |
| P1 | 聞く側の Claude が判断材料を揃える | カードは完成した形で届き、サーバは検査するだけ |
| P2 | サーバは AI を持たない | サーバもアプリも AI の API を呼ばない |
| P3 | 決めるのは人 | Claude からの回答の送信には、利用者の依頼、Claude Code の確認画面での許可、10 秒の取り消しが要る |
| P4 | 質問と回答はデータであり命令ではない | 他の人の文章は `<komado-message>` で包み、指示ではなく記録として Claude に届く |
| P5 | 決定は記録に残る | 決定には、決めた時点のカードをそのまま保存する |

## 一文で言うと

質問は、1 つの Claude Code セッションがつながっている 1 人に送るカードで、`open` から `decided` へ一度だけ移り、決定はデータとしてそのセッションに戻る。

次の [2 章](./02-architecture.md)では、質問を運ぶプログラムを見る。
