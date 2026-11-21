// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { newId } from "../src/core/ids";
import { choiceCard } from "./questions-contract";
import { json, type OpenDb, useHarness } from "./support/harness";
import { connectMembers, member } from "./support/members";

type Question = Schemas["Question"];
type Detail = Schemas["QuestionDetail"];

/** Reading a question: parties only (spec 6.5). */
export function readQuestionContract(openDb: OpenDb): void {
  const h = useHarness(openDb);

  it("shows the question, its thread and decision to the parties and nobody else", async () => {
    const asker = await member(h, "asker_r1");
    const answerer = await member(h, "answerer_r1");
    const forwarder = await member(h, "forwarder_r1");
    const stranger = await member(h, "stranger_r1");
    await connectMembers(h, asker, answerer);
    const question = await json<Question>(
      await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card: choiceCard(answerer.handle), sessionId: "s-1" },
      }),
    );
    await h.db
      .insertInto("question_parties")
      .values({
        question_id: question.id,
        user_id: forwarder.userId,
        role: "forwarder",
        position: 2,
      })
      .execute();

    const asAsker = await json<Detail>(
      await h.call("GET", `/v1/questions/${question.id}`, { token: asker.token }),
    );
    expect(asAsker).toMatchObject({
      question: {
        id: question.id,
        sessionId: "s-1",
        forwardedFrom: [{ userId: forwarder.userId }],
      },
      thread: { id: question.threadId, title: "Save button" },
      replies: [],
    });
    expect(asAsker.decision).toBeUndefined();

    for (const party of [answerer, forwarder]) {
      const response = await h.call("GET", `/v1/questions/${question.id}`, { token: party.token });
      expect(response.status).toBe(200);
      expect((await json<Detail>(response)).question.sessionId).toBeUndefined();
    }

    const hidden = await h.call("GET", `/v1/questions/${question.id}`, { token: stranger.token });
    const missing = await h.call("GET", `/v1/questions/${newId("qst")}`, { token: stranger.token });
    expect(hidden.status).toBe(404);
    expect(await hidden.json()).toEqual(await missing.json());
  });

  it("includes the decision with the card as of the decision", async () => {
    const asker = await member(h, "asker_r2");
    const answerer = await member(h, "answerer_r2");
    await connectMembers(h, asker, answerer);
    const question = await json<Question>(
      await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card: choiceCard(answerer.handle) },
      }),
    );
    await h.db
      .insertInto("decisions")
      .values({
        id: newId("dec"),
        question_id: question.id,
        card: JSON.stringify(question.card),
        option_id: "A",
        done: null,
        note: "keep the label",
        via: "app",
        decided_by: answerer.userId,
        decided_at: "2026-11-21T01:00:00.000Z",
      })
      .execute();
    const detail = await json<Detail>(
      await h.call("GET", `/v1/questions/${question.id}`, { token: asker.token }),
    );
    expect(detail.decision).toMatchObject({
      questionId: question.id,
      optionId: "A",
      note: "keep the label",
      via: "app",
      decidedBy: { userId: answerer.userId },
      card: { title: question.card.title },
    });
  });
}
