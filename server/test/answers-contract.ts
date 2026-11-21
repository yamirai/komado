// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { choiceCard } from "./questions-contract";
import { type Harness, json, type OpenDb, useHarness } from "./support/harness";
import { connectMembers, type Member, member } from "./support/members";

type Question = Schemas["Question"];
type Decision = Schemas["Decision"];
type Card = Schemas["QuestionCard"];

async function ask(h: Harness, asker: Member, card: Card): Promise<Question> {
  return json<Question>(
    await h.call("POST", "/v1/questions", { token: asker.token, body: { card } }),
  );
}

/** Answering and recording the decision (spec 4, 6.4, 6.5, D-015, D-016, D-030). */
export function answersContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  let asker: Member;
  let answerer: Member;
  let stranger: Member;

  it("sets up an asker, an answerer and a stranger", async () => {
    asker = await member(h, "asker_a");
    answerer = await member(h, "answerer_a");
    stranger = await member(h, "stranger_a");
    await connectMembers(h, asker, answerer);
  });

  it("records the recipient's answer with the card as of the decision", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle));
    const response = await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", note: "Keep the label", via: "app" },
    });
    expect(response.status).toBe(200);
    expect(await json<Decision>(response)).toMatchObject({
      id: expect.stringMatching(/^dec_/),
      questionId: question.id,
      optionId: "A",
      note: "Keep the label",
      via: "app",
      decidedBy: { userId: answerer.userId },
      card: question.card,
    });
    const detail = await json<Schemas["QuestionDetail"]>(
      await h.call("GET", `/v1/questions/${question.id}`, { token: asker.token }),
    );
    expect(detail.question).toMatchObject({ state: "decided", version: 2 });

    const second = await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 2, optionId: "B", via: "app" },
    });
    expect(second.status).toBe(409);
    expect(await second.json()).toMatchObject({
      code: "already_decided",
      detail: `${answerer.handle} has already decided`,
    });
  });

  it("rejects an answer against an old version, and one to a cancelled question", async () => {
    const stale = await ask(h, asker, choiceCard(answerer.handle));
    await h.db.updateTable("questions").set({ version: 3 }).where("id", "=", stale.id).execute();
    const old = await h.call("POST", `/v1/questions/${stale.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", via: "app" },
    });
    expect(old.status).toBe(409);
    expect(await old.json()).toMatchObject({ code: "version_conflict" });

    const cancelled = await ask(h, asker, choiceCard(answerer.handle));
    await h.db
      .updateTable("questions")
      .set({ state: "cancelled" })
      .where("id", "=", cancelled.id)
      .execute();
    const late = await h.call("POST", `/v1/questions/${cancelled.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", via: "app" },
    });
    expect(late.status).toBe(409);
    expect(await late.json()).toMatchObject({ code: "cancelled" });
  });

  it("lets only the recipient answer", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle));
    const body = { version: 1, optionId: "A", via: "app" };
    const own = await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: asker.token,
      body,
    });
    expect(own.status).toBe(403);
    const foreign = await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: stranger.token,
      body,
    });
    expect(foreign.status).toBe(404);
  });

  it("checks the answer against the kind of question", async () => {
    const choice = await ask(h, asker, choiceCard(answerer.handle));
    const task = await ask(h, asker, {
      ...choiceCard(answerer.handle),
      kind: "task",
      options: undefined,
    } as Card);
    const open = await ask(h, asker, {
      ...choiceCard(answerer.handle),
      kind: "open",
      options: undefined,
    } as Card);
    for (const [id, body] of [
      [choice.id, { version: 1, optionId: "D", via: "app" }],
      [choice.id, { version: 1, done: true, via: "app" }],
      [task.id, { version: 1, via: "app" }],
      [open.id, { version: 1, via: "app" }],
    ] as const) {
      const response = await h.call("POST", `/v1/questions/${id}/answer`, {
        token: answerer.token,
        body,
      });
      expect(response.status).toBe(422);
      expect(await response.json()).toMatchObject({ code: "invalid_answer" });
    }
    const done = await h.call("POST", `/v1/questions/${task.id}/answer`, {
      token: answerer.token,
      body: { version: 1, done: true, via: "claude_session" },
    });
    expect(await json<Decision>(done)).toMatchObject({ done: true, via: "claude_session" });
    const noted = await h.call("POST", `/v1/questions/${open.id}/answer`, {
      token: answerer.token,
      body: { version: 1, note: "Use the shorter label", via: "app" },
    });
    expect(noted.status).toBe(200);
  });

  it("lets only the first of two simultaneous answers become the decision", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle));
    const send = (optionId: string) =>
      h.call("POST", `/v1/questions/${question.id}/answer`, {
        token: answerer.token,
        body: { version: 1, optionId, via: "app" },
      });
    const statuses = (await Promise.all([send("A"), send("B")])).map((r) => r.status).sort();
    expect(statuses).toEqual([200, 409]);
    const decisions = await h.db
      .selectFrom("decisions")
      .select("id")
      .where("question_id", "=", question.id)
      .execute();
    expect(decisions).toHaveLength(1);
  });
}
