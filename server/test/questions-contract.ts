// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { newId } from "../src/core/ids";
import { json, type OpenDb, useHarness } from "./support/harness";
import { connectMembers, member } from "./support/members";

type Question = Schemas["Question"];
type Card = Schemas["QuestionCard"];

export const choiceCard = (to: string, overrides: Partial<Card> = {}): Card => ({
  kind: "choice",
  thread: { title: "Save button" },
  title: "Where should the save button go?",
  summary: "Two layouts fit the screen.",
  options: [
    {
      id: "A",
      label: "Full width at the bottom",
      tradeoff: "Easy to reach",
      recommended: true,
      recommendReason: "Thumb reach",
    },
    { id: "B", label: "Top right", tradeoff: "Matches other screens" },
  ],
  to,
  urgency: "blocking",
  ...overrides,
});

/** Creating questions (spec 4, 5, 6.3, 6.4). */
export function questionsContract(openDb: OpenDb): void {
  const h = useHarness(openDb);

  it("creates an open question for a connected user, in a new or an existing thread", async () => {
    const asker = await member(h, "asker_q1");
    const answerer = await member(h, "answerer_q1");
    await connectMembers(h, asker, answerer);

    const created = await h.call("POST", "/v1/questions", {
      token: asker.token,
      body: { card: choiceCard(answerer.handle), sessionId: "session-1" },
    });
    expect(created.status).toBe(201);
    const question = await json<Question>(created);
    expect(question).toMatchObject({
      id: expect.stringMatching(/^qst_/),
      threadId: expect.stringMatching(/^thr_/),
      state: "open",
      version: 1,
      asker: { userId: asker.userId, handle: asker.handle },
      recipient: { userId: answerer.userId, handle: answerer.handle },
      sessionId: "session-1",
    });
    expect(question.card.thread.id).toBe(question.threadId);

    const followUp = await json<Question>(
      await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: {
          card: choiceCard(answerer.handle, {
            thread: { id: question.threadId, title: "Save button", step: "2/3" },
          }),
        },
      }),
    );
    expect(followUp.threadId).toBe(question.threadId);

    const theirs = await h.call("POST", "/v1/questions", {
      token: answerer.token,
      body: { card: choiceCard(asker.handle, { thread: { id: question.threadId, title: "x" } }) },
    });
    expect(theirs.status).toBe(404);
  });

  it("only sends to connected users", async () => {
    const asker = await member(h, "asker_q2");
    const stranger = await member(h, "stranger_q2");
    const removed = await member(h, "removed_q2");
    const connectionId = await connectMembers(h, asker, removed);
    await h.call("DELETE", `/v1/connections/${connectionId}`, { token: removed.token });

    for (const to of [stranger.handle, removed.handle, asker.handle, "@nobody_q2"]) {
      const response = await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card: choiceCard(to) },
      });
      expect(response.status).toBe(422);
      expect(await response.json()).toMatchObject({ code: "recipient_not_connected" });
    }
  });

  it("rejects cards whose fields contradict each other", async () => {
    const asker = await member(h, "asker_q3");
    const answerer = await member(h, "answerer_q3");
    await connectMembers(h, asker, answerer);
    const [a, b] = choiceCard(answerer.handle).options!;
    const bad: Card[] = [
      choiceCard(answerer.handle, { options: undefined }),
      choiceCard(answerer.handle, { kind: "task" }),
      choiceCard(answerer.handle, { options: [a!, { ...b!, id: "A" }] }),
      choiceCard(answerer.handle, { options: [a!, { ...b!, recommended: true }] }),
      choiceCard(answerer.handle, { options: [{ ...a!, recommended: false }, b!] }),
    ];
    for (const card of bad) {
      const response = await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card },
      });
      expect(response.status).toBe(422);
      expect(await response.json()).toMatchObject({ code: "invalid_card" });
    }
  });

  it("enforces the contract's limits", async () => {
    const asker = await member(h, "asker_q4");
    const answerer = await member(h, "answerer_q4");
    await connectMembers(h, asker, answerer);
    const [a, b] = choiceCard(answerer.handle).options!;
    for (const card of [
      choiceCard(answerer.handle, { title: "x".repeat(61) }),
      choiceCard(answerer.handle, { summary: "x".repeat(301) }),
      choiceCard(answerer.handle, {
        options: [a!, b!, { ...b!, id: "C" }, { ...b!, id: "D" }, { ...b!, id: "E" }],
      }),
    ]) {
      const response = await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card },
      });
      expect(response.status).toBe(422);
      expect(await response.json()).toMatchObject({ code: "invalid_request" });
    }
  });

  it("accepts only the values it knows, though the contract leaves them open (D-129)", async () => {
    const asker = await member(h, "asker_open");
    const answerer = await member(h, "answerer_open");
    await connectMembers(h, asker, answerer);
    const known = choiceCard(answerer.handle);
    for (const card of [
      { ...known, kind: "poll" },
      { ...known, urgency: "someday" },
      { ...known, links: [{ url: "https://example.com/board", kind: "miro", title: "Board" }] },
    ]) {
      const response = await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card },
      });
      expect(response.status).toBe(422);
      expect(await response.json()).toMatchObject({ code: "invalid_request" });
    }
  });

  it("accepts only assets the asker uploaded, and ties them to the question", async () => {
    const asker = await member(h, "asker_q5");
    const answerer = await member(h, "answerer_q5");
    await connectMembers(h, asker, answerer);
    const assetId = newId("ast");
    const sha256 = "a".repeat(64);
    await h.db
      .insertInto("assets")
      .values({
        id: assetId,
        owner_id: asker.userId,
        question_id: null,
        kind: "html",
        media_type: "text/html",
        size: 1000,
        sha256,
        uploaded: 1,
        created_at: "2026-11-21T00:00:00.000Z",
      })
      .execute();
    const explainer = {
      id: assetId,
      kind: "html" as const,
      mediaType: "text/html" as const,
      size: 1000,
      sha256,
    };

    const unknown = await h.call("POST", "/v1/questions", {
      token: asker.token,
      body: {
        card: choiceCard(answerer.handle, { explainer: { ...explainer, id: newId("ast") } }),
      },
    });
    expect(unknown.status).toBe(422);

    // The card must describe the stored file, and an HTML file cannot fill an image slot.
    const imageId = newId("ast");
    await h.db
      .insertInto("assets")
      .values({
        id: imageId,
        owner_id: asker.userId,
        question_id: null,
        kind: "image",
        media_type: "image/png",
        size: 2000,
        sha256: "b".repeat(64),
        uploaded: 1,
        created_at: "2026-11-21T00:00:00.000Z",
      })
      .execute();
    const image = {
      id: imageId,
      kind: "image" as const,
      mediaType: "image/png" as const,
      size: 2000,
      sha256: "b".repeat(64),
    };
    const [a, b] = choiceCard(answerer.handle).options!;
    for (const card of [
      choiceCard(answerer.handle, { explainer: { ...explainer, size: 999 } }),
      choiceCard(answerer.handle, { explainer: { ...explainer, sha256: "c".repeat(64) } }),
      choiceCard(answerer.handle, {
        explainer: { ...image, kind: "html", mediaType: "text/html" },
      }),
      choiceCard(answerer.handle, {
        options: [{ ...a!, image: { ...explainer, kind: "image", mediaType: "image/png" } }, b!],
      }),
      choiceCard(answerer.handle, { options: [{ ...a!, html: image as never }, b!] }),
    ]) {
      const response = await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card },
      });
      expect(response.status).toBe(422);
    }

    const created = await json<Question>(
      await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card: choiceCard(answerer.handle, { explainer, options: [{ ...a!, image }, b!] }) },
      }),
    );
    const asset = await h.db
      .selectFrom("assets")
      .select("question_id")
      .where("id", "=", assetId)
      .executeTakeFirstOrThrow();
    expect(asset.question_id).toBe(created.id);
  });
}
