// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import type { components } from "@komado/spec/api";
import type { Schemas } from "../src/core/contract";
import { SETTLE_MS } from "../src/core/routes/sync";
import { choiceCard } from "./questions-contract";
import { type Harness, json, type OpenDb, useHarness } from "./support/harness";
import { ask, connectMembers, type Member, member } from "./support/members";

type Sync = {
  events: (components["schemas"]["V1.SyncEvent"] & Record<string, unknown>)[];
  cursor: string;
  hasMore: boolean;
};

async function sync(h: Harness, who: Member, cursor?: string): Promise<Sync> {
  const response = await h.call(
    "GET",
    `/v1/sync${cursor === undefined ? "" : `?cursor=${cursor}`}`,
    {
      token: who.token,
    },
  );
  expect(response.status).toBe(200);
  return json<Sync>(response);
}

/** Incremental sync: each user sees only events about what they may see (spec 6.4, 6.5). */
export function syncContract(openDb: OpenDb): void {
  const h = useHarness(openDb, { retentionDays: 90 });

  it("keeps the cursor behind recent events so one that shows up late is still delivered", async () => {
    const asker = await member(h, "asker_settle");
    const answerer = await member(h, "answerer_settle");
    await connectMembers(h, asker, answerer);
    const recent = await sync(h, answerer);
    expect(recent.events.map((e) => e.type)).toEqual(["connection"]);
    expect(recent.hasMore).toBe(false);
    // Not settled yet: the same event comes again from the returned cursor.
    expect((await sync(h, answerer, recent.cursor)).events.map((e) => e.type)).toEqual([
      "connection",
    ]);
    h.advance(SETTLE_MS);
    const settled = await sync(h, answerer, recent.cursor);
    expect((await sync(h, answerer, settled.cursor)).events).toEqual([]);
  });

  it("delivers connections, questions and decisions to the parties, and nothing to others", async () => {
    const asker = await member(h, "asker_s1");
    const answerer = await member(h, "answerer_s1");
    const stranger = await member(h, "stranger_s1");
    await connectMembers(h, asker, answerer);

    h.advance(SETTLE_MS);
    const first = await sync(h, answerer);
    expect(first.events.map((e) => e.type)).toEqual(["connection"]);
    expect(first.events[0]).toMatchObject({
      connection: { user: { userId: asker.userId } },
    });

    const question = await ask(h, asker, choiceCard(answerer.handle));
    const afterAsk = await sync(h, answerer, first.cursor);
    expect(afterAsk.events).toEqual([
      expect.objectContaining({
        type: "question",
        question: expect.objectContaining({ id: question.id, state: "open" }),
      }),
    ]);

    await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", via: "app" },
    });
    const forAsker = await sync(h, asker);
    const types = forAsker.events.map((e) => e.type);
    expect(types).toContain("decision");
    // Two changes to the question are returned once, as it is now.
    const questionEvents = forAsker.events.filter((e) => e.type === "question");
    expect(questionEvents).toEqual([
      expect.objectContaining({ question: expect.objectContaining({ state: "decided" }) }),
    ]);

    expect((await sync(h, stranger)).events).toEqual([]);
    h.advance(SETTLE_MS);
    const unchanged = await sync(h, answerer, (await sync(h, answerer)).cursor);
    expect(unchanged.events).toEqual([]);

    const bad = await h.call("GET", "/v1/sync?cursor=abc", { token: answerer.token });
    expect(bad.status).toBe(422);
  });

  it("tells connections about a new display name", async () => {
    const a = await member(h, "name_s3");
    const b = await member(h, "peer_s3");
    await connectMembers(h, a, b);
    const cursor = (await sync(h, b)).cursor;
    await h.call("PATCH", "/v1/me", { token: a.token, body: { displayName: "New name" } });
    expect((await sync(h, b, cursor)).events).toEqual([
      expect.objectContaining({
        connection: expect.objectContaining({
          user: expect.objectContaining({ displayName: "New name" }),
        }),
      }),
    ]);
  });

  it("tells the others when an account is deleted", async () => {
    const leaver = await member(h, "leaver_s4");
    const asker = await member(h, "asker_s4");
    const recipient = await member(h, "recipient_s4");
    const toAsker = await connectMembers(h, asker, leaver);
    await connectMembers(h, leaver, recipient);
    const received = await ask(h, asker, choiceCard(leaver.handle));
    const sent = await ask(h, leaver, choiceCard(recipient.handle));
    const [ca, cr] = [(await sync(h, asker)).cursor, (await sync(h, recipient)).cursor];

    await h.call("DELETE", "/v1/me", { token: leaver.token });

    const forAsker = await sync(h, asker, ca);
    expect(forAsker.events).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ type: "connection_removed", connectionId: toAsker }),
        expect.objectContaining({
          type: "question",
          question: expect.objectContaining({ id: received.id }),
        }),
      ]),
    );
    const left = forAsker.events.find((e) => e.type === "question") as unknown as {
      question: Schemas["Question"];
    };
    expect(left.question.recipient).toBeUndefined();
    expect((await sync(h, recipient, cr)).events).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ type: "question_deleted", questionId: sent.id }),
      ]),
    );
  });

  it("pages through more than 100 events", async () => {
    const who = await member(h, "pager_s5");
    const rows = Array.from({ length: 101 }, (_, i) => ({
      user_id: who.userId,
      type: "question_deleted",
      entity_id: `qst_${i}`,
      created_at: "2026-11-21T00:00:00.000Z",
    }));
    // D1 binds at most 100 values per statement.
    for (let i = 0; i < rows.length; i += 20) {
      await h.db
        .insertInto("events")
        .values(rows.slice(i, i + 20))
        .execute();
    }
    const first = await sync(h, who);
    expect(first.events).toHaveLength(100);
    expect(first.hasMore).toBe(true);
    const second = await sync(h, who, first.cursor);
    expect(second.events).toHaveLength(1);
    expect(second.hasMore).toBe(false);
  });

  it("pages through events older than the retention period that the daily run has not deleted yet", async () => {
    const who = await member(h, "backfill_s10");
    const rows = Array.from({ length: 101 }, (_, i) => ({
      user_id: who.userId,
      type: "question_deleted",
      entity_id: `qst_old_${i}`,
      created_at: "2026-11-21T00:00:00.000Z",
    }));
    // D1 binds at most 100 values per statement.
    for (let i = 0; i < rows.length; i += 20) {
      await h.db
        .insertInto("events")
        .values(rows.slice(i, i + 20))
        .execute();
    }
    h.setNow(new Date("2027-03-01T00:00:00.000Z"));
    const token = await h.signIn("backfill_s10");
    const first = await sync(h, { ...who, token });
    expect(first.hasMore).toBe(true);
    // The cursor was issued now, so the next page is not refused for the old events behind it.
    const second = await sync(h, { ...who, token }, first.cursor);
    expect(second.events).toHaveLength(1);
  });

  it("expires a cursor from before the retention period, but not one that keeps syncing (D-133)", async () => {
    const day = 24 * 60 * 60 * 1000;
    const a = await member(h, "expiry_s9");
    const b = await member(h, "peer_s9");
    await connectMembers(h, a, b);
    h.advance(SETTLE_MS);
    const idle = (await sync(h, b)).cursor;
    // A client that syncs within the period, even with nothing new, keeps its cursor current.
    h.advance(60 * day);
    const later = await sync(h, { ...b, token: await h.signIn("peer_s9") }, idle);
    h.advance(60 * day);
    const token = await h.signIn("peer_s9");
    expect((await sync(h, { ...b, token }, later.cursor)).events).toEqual([]);

    const expired = await h.call("GET", `/v1/sync?cursor=${idle}`, { token });
    expect(expired.status).toBe(410);
    expect(await expired.json()).toMatchObject({ code: "cursor_expired" });
    // A cursor without its time is not one this server gave.
    expect((await h.call("GET", "/v1/sync?cursor=5", { token })).status).toBe(422);
  });
}
