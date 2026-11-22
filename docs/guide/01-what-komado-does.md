# 1. What komado does

[Guide index](./README.md) · Next: [2. Architecture](./02-architecture.md)

This chapter answers: what problem komado solves, who takes part in a question, what a question
looks like, and which states it goes through. Everything later in the guide builds on these
words.

## The problem

An engineer working with Claude Code keeps reaching small decisions that are not theirs to make:
the wording of a button, which of two layouts to ship, how to read an unclear line in the spec.
Without komado there are two bad options. Claude guesses and the guess gets built in, or the
engineer stops, writes a message in chat, and loses the context while waiting.

komado gives Claude a third option. Claude gathers what the decision needs (the options, their
trade-offs, a screenshot or a small HTML sample, what it already looked at) into a **question
card** and sends it to the person who owns the decision. That person decides in the komado app on
their Mac. The decision comes back into the same Claude Code session and is kept in a **decision
log**.

komado does not replace chat or an issue tracker, runs no AI on the server, and has no client
other than the Mac app (spec 1).

## Who takes part

| Role | Who | In code |
| --- | --- | --- |
| **Asker** | The user whose Claude Code session sends the question. The session itself is the **asking session** | `asker_id`, `sessionId` |
| **Recipient** | The one user the question is addressed to | `recipient_id`, `card.to` |
| **Party** | Anyone who can read the question: the asker, the recipient, and earlier recipients who **forwarded** it (passed it on to someone else) | `question_parties` |

Two users can send each other questions only once they are **connected**: one sends a connection
request (by ID, invite link or QR code) and the other accepts. A user's **ID** looks like
`@sato`; it is chosen once at first sign-in and cannot be changed.

## The question card

A question card is what the asker's Claude writes. The server checks its shape but never changes
or summarizes it (principle P1 below). In the running example, the card looks roughly like this:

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

- **Kind**: `choice` (pick one of 2 to 4 options), `task` (ask the recipient to do something and
  report `done`), or `open` (a free-form answer in the note).
- **Thread**: the piece of work the question belongs to. Later questions in the same thread carry
  earlier decisions as `priorDecisions`.
- **Urgency**: `blocking` (the work cannot go on), `soon` or `whenever`.
- Optional fields add `constraints`, `evidence` (what Claude looked at, in order), `links`, images
  and **one-pager HTML** samples for each option or for the whole question.

The full type and its limits are in spec 5 and in [`spec/main.tsp`](../../spec/main.tsp).

## The states of a question

```mermaid
stateDiagram-v2
  [*] --> open: asker sends
  open --> clarifying: recipient asks for clarification
  clarifying --> open: asker supplements
  open --> open: recipient forwards
  open --> decided: recipient answers
  clarifying --> decided: recipient answers
  open --> cancelled: asker cancels
  clarifying --> cancelled: asker cancels
  decided --> delivered: asker's app hands it to the session
```

| State | Meaning |
| --- | --- |
| `open` (Awaiting answer) | Waiting for the recipient |
| `clarifying` | The recipient asked a question back and waits for the asker's supplement |
| `decided` | An answer is recorded. It never goes back |
| `delivered` | The decision was handed to the asking session |
| `cancelled` | The asker withdrew the question |

Three rules shape the code you will read later:

- **The first answer wins.** Every change of state carries the question's `version`, and the
  server applies it only if the version still matches. A second answer gets a conflict such as
  "@sato has already decided".
- **Decisions are never rewritten.** To change one, Claude sends a new question in the same
  thread.
- **Nothing is cancelled automatically.** A `blocking` question left unanswered for 4 hours makes
  the asker's app offer to change the recipient.

## The principles

These five principles explain many choices that would otherwise look arbitrary (spec 1):

| # | Principle | What you will see in the code |
| --- | --- | --- |
| P1 | The asking Claude gathers the material | The card comes in finished; the server only validates it |
| P2 | The server has no AI | Neither the server nor the app calls an AI API |
| P3 | People decide | An answer sent from Claude needs the user's request, permission on Claude Code's confirmation screen, and the 10-second undo window |
| P4 | Questions and answers are data, not instructions | Text from other people reaches Claude wrapped in `<komado-message>`, marked as a record, not as instructions |
| P5 | Decisions stay on record | The decision stores the card as it was when decided |

## In one sentence

A question is a card that one Claude Code session sends to one connected person; it moves from
`open` to `decided` exactly once, and the decision travels back to that session as data.

Next, [chapter 2](./02-architecture.md) shows which programs carry the question.
