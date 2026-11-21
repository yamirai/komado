// SPDX-License-Identifier: Apache-2.0
import { beforeAll, expect, it } from "vitest";
import type { components } from "@komado/spec/api";
import type { Schemas } from "../src/core/contract";
import { choiceCard } from "./questions-contract";
import { type Harness, json, type OpenDb, useHarness } from "./support/harness";
import { ask, connectMembers, type Member, member } from "./support/members";

type Reply = Schemas["Reply"];
type Detail = Schemas["QuestionDetail"];
type SyncEvent = components["schemas"]["V1.SyncEvent"] & Record<string, unknown>;

async function syncEvents(h: Harness, who: Member): Promise<SyncEvent[]> {
  return (
    await json<{ events: SyncEvent[] }>(await h.call("GET", "/v1/sync", { token: who.token }))
  ).events;
}

/** Clarification requests and supplements (spec 4, 6.4, 6.5). */
export function repliesContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  let asker: Member;
  let answerer: Member;
  let stranger: Member;

  beforeAll(async () => {
    asker = await member(h, "asker_r");
    answerer = await member(h, "answerer_r");
    stranger = await member(h, "stranger_r");
    await connectMembers(h, asker, answerer);
  });

  const reply = (id: string, who: Member, body: Record<string, unknown>) =>
    h.call("POST", `/v1/questions/${id}/replies`, { token: who.token, body });

  it("puts a question on hold for a clarification and back with a supplement", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle, { title: "r1 replies" }));

    const asked = await reply(question.id, answerer, {
      version: 1,
      body: "Which screen is this for?",
    });
    expect(asked.status).toBe(201);
    expect(await json<Reply>(asked)).toMatchObject({
      id: expect.stringMatching(/^rep_/),
      questionId: question.id,
      kind: "clarification",
      author: { userId: answerer.userId },
      body: "Which screen is this for?",
    });
    const held = await json<Detail>(
      await h.call("GET", `/v1/questions/${question.id}`, { token: asker.token }),
    );
    expect(held.question).toMatchObject({ state: "clarifying", version: 2 });
    expect(held.replies.map((r) => r.kind)).toEqual(["clarification"]);
    expect((await syncEvents(h, asker)).some((e) => e.type === "reply")).toBe(true);

    const supplemented = await reply(question.id, asker, {
      version: 2,
      body: "The book list screen.",
    });
    expect(supplemented.status).toBe(201);
    expect(await json<Reply>(supplemented)).toMatchObject({
      kind: "supplement",
      author: { userId: asker.userId },
    });
    const reopened = await json<Detail>(
      await h.call("GET", `/v1/questions/${question.id}`, { token: answerer.token }),
    );
    expect(reopened.question).toMatchObject({ state: "open", version: 3 });
    expect(reopened.replies.map((r) => r.kind)).toEqual(["clarification", "supplement"]);

    const answered = await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 3, optionId: "A", via: "app" },
    });
    expect(answered.status).toBe(200);
  });

  it("allows each reply only to its side, in its state, and hides the question from others", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle, { title: "r2 replies" }));
    // Only the recipient asks for clarification, and only the asker supplements a held question.
    expect((await reply(question.id, asker, { version: 1, body: "More context" })).status).toBe(
      409,
    );
    expect((await reply(question.id, stranger, { version: 1, body: "Hi" })).status).toBe(404);
    // Not even a secret in the body tells a non-party that the question exists.
    expect(
      (await reply(question.id, stranger, { version: 1, body: `ghp_${"a".repeat(36)}` })).status,
    ).toBe(404);
    expect((await reply(question.id, answerer, { version: 1, body: "Which one?" })).status).toBe(
      201,
    );
    expect((await reply(question.id, answerer, { version: 2, body: "And?" })).status).toBe(409);
    const stale = await reply(question.id, asker, { version: 1, body: "Old" });
    expect(stale.status).toBe(409);
    expect(await stale.json()).toMatchObject({ code: "version_conflict" });

    const decided = await ask(h, asker, choiceCard(answerer.handle, { title: "r3 replies" }));
    await h.call("POST", `/v1/questions/${decided.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", via: "app" },
    });
    const late = await reply(decided.id, answerer, { version: 2, body: "Wait" });
    expect(late.status).toBe(409);
    expect(await late.json()).toMatchObject({ code: "already_decided" });
  });

  it("refuses secrets and keeps no reply after its question is gone", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle, { title: "r4 replies" }));
    const secret = await reply(question.id, answerer, {
      version: 1,
      body: `token ghp_${"a".repeat(36)}`,
    });
    expect(secret.status).toBe(422);
    expect(await secret.json()).toMatchObject({ code: "secret_detected" });
    const detail = await json<Detail>(
      await h.call("GET", `/v1/questions/${question.id}`, { token: asker.token }),
    );
    expect(detail.question.state).toBe("open");

    await reply(question.id, answerer, { version: 1, body: "Which one?" });
    await h.db.deleteFrom("questions").where("id", "=", question.id).execute();
    const left = await h.db
      .selectFrom("replies")
      .select("id")
      .where("question_id", "=", question.id)
      .execute();
    expect(left).toEqual([]);
  });

  it("refuses replies between users who are no longer connected", async () => {
    const asker = await member(h, "asker_r9");
    const removed = await member(h, "removed_r9");
    const blocked = await member(h, "blocked_r9");
    const removedId = await connectMembers(h, asker, removed);
    const blockedId = await connectMembers(h, asker, blocked);
    const toRemoved = await ask(h, asker, choiceCard(removed.handle));
    const toBlocked = await ask(h, asker, choiceCard(blocked.handle));

    // A supplement goes from the asker to a recipient they removed.
    expect((await reply(toRemoved.id, removed, { version: 1, body: "Which screen?" })).status).toBe(
      201,
    );
    await h.call("DELETE", `/v1/connections/${removedId}`, { token: removed.token });
    const supplement = await reply(toRemoved.id, asker, { version: 2, body: "The list." });
    expect(supplement.status).toBe(422);
    expect(await supplement.json()).toMatchObject({ code: "not_connected" });

    // A clarification goes from a recipient the asker blocked.
    await h.call("DELETE", `/v1/connections/${blockedId}?block=true`, { token: asker.token });
    const clarification = await reply(toBlocked.id, blocked, { version: 1, body: "Which one?" });
    expect(clarification.status).toBe(403);
    expect(await clarification.json()).toMatchObject({ code: "blocked" });
  });
}
