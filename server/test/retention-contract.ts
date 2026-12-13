// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import { readStored } from "../src/core/assets/lifecycle";
import { runRetention } from "../src/core/retention";
import { choiceCard } from "./questions-contract";
import { json, type OpenDb, useHarness } from "./support/harness";
import { answer, ask, connectMembers, member, uploadHtml } from "./support/members";

const start = new Date("2026-11-21T00:00:00.000Z");
const days = (n: number) => new Date(start.getTime() + n * 24 * 60 * 60 * 1000);

/** The daily retention run (spec 6.6, D-088). */
export function retentionContract(openDb: OpenDb): void {
  const h = useHarness(openDb);

  it("deletes questions and their files after the retention period and tells the parties", async () => {
    h.setNow(start);
    const asker = await member(h, "asker_t");
    const answerer = await member(h, "answerer_t");
    await connectMembers(h, asker, answerer);
    const explainer = await uploadHtml(h, asker, "<p>old</p>");
    const old = await ask(h, asker, {
      ...choiceCard(answerer.handle, { title: "old" }),
      explainer,
    });
    // Access tokens last an hour, so both sign in again after the clock moves.
    h.setNow(days(80));
    const fresh = await ask(
      h,
      { ...asker, token: await h.signIn("asker_t") },
      choiceCard(answerer.handle, { title: "fresh" }),
    );
    h.setNow(new Date(days(80).getTime() + 31_000));
    const cursor = (
      await json<{ cursor: string }>(
        await h.call("GET", "/v1/sync", { token: await h.signIn("answerer_t") }),
      )
    ).cursor;

    const result = await runRetention(
      { db: h.db, storage: h.storage, retentionDays: 90 },
      days(91),
    );
    // Other tests may share the database (D1 in Workers), so only a lower bound holds here.
    expect(result.questions).toBeGreaterThanOrEqual(1);
    expect(result.assets).toBeGreaterThanOrEqual(1);

    const left = await h.db
      .selectFrom("questions")
      .select("id")
      .where("id", "in", [old.id, fresh.id])
      .execute();
    expect(left.map((q) => q.id)).toEqual([fresh.id]);
    expect(await readStored(h.storage, explainer.id)).toBeUndefined();

    h.setNow(days(91));
    const token = await h.signIn("answerer_t");
    const sync = await json<{ events: Record<string, unknown>[] }>(
      await h.call("GET", `/v1/sync?cursor=${cursor}`, { token }),
    );
    expect(sync.events).toEqual([
      expect.objectContaining({ type: "question_deleted", questionId: old.id }),
    ]);
    h.setNow(start);
  });

  it("removes expired sessions and invites, abandoned uploads and old events", async () => {
    h.setNow(start);
    const who = await member(h, "cleanup_t");
    await h.call("POST", "/v1/invites", { token: who.token });
    const abandoned = await uploadHtml(h, who, "<p>never attached</p>");

    await runRetention({ db: h.db, storage: h.storage, retentionDays: 90 }, days(100));

    const count = async (table: "sessions" | "invites" | "events", column: "user_id") =>
      (await h.db.selectFrom(table).select(column).where(column, "=", who.userId).execute()).length;
    expect(await count("sessions", "user_id")).toBe(0);
    expect(await count("invites", "user_id")).toBe(0);
    expect(await count("events", "user_id")).toBe(0);
    const asset = await h.db
      .selectFrom("assets")
      .select("id")
      .where("id", "=", abandoned.id)
      .execute();
    expect(asset).toEqual([]);
    expect(await readStored(h.storage, abandoned.id)).toBeUndefined();
  });

  it("keeps the latest event of each question, decision and reply that remains (D-136)", async () => {
    h.setNow(start);
    const asker = await member(h, "keeper_a");
    const answerer = await member(h, "keeper_b");
    await connectMembers(h, asker, answerer);
    const kept = await ask(h, asker, choiceCard(answerer.handle, { title: "kept" }));
    const gone = await ask(h, asker, choiceCard(answerer.handle, { title: "gone" }));
    const reply = (who: typeof asker, version: number, body: string) =>
      h.call("POST", `/v1/questions/${kept.id}/replies`, {
        token: who.token,
        body: { version, body },
      });
    expect((await reply(answerer, 1, "Which screen?")).status).toBe(201);
    expect((await reply(asker, 2, "The settings screen")).status).toBe(201);
    expect((await answer(h, answerer, kept.id, 3)).status).toBe(200);
    // Delivered long after the decision: only the question's own event is recent.
    h.setNow(days(85));
    const delivered = await h.call("POST", `/v1/questions/${kept.id}/delivered`, {
      token: await h.signIn("keeper_a"),
    });
    expect(delivered.status).toBe(200);

    await runRetention({ db: h.db, storage: h.storage, retentionDays: 90 }, days(91));

    h.setNow(days(91));
    const token = await h.signIn("keeper_b");
    const sync = await json<{ events: { type: string }[] }>(
      await h.call("GET", "/v1/sync", { token }),
    );
    expect(sync.events.map((e) => e.type).sort()).toEqual(
      ["decision", "question", "question_deleted", "reply", "reply"].sort(),
    );
    // Older events of the kept question, and every event about the deleted one but the news.
    const left = await h.db
      .selectFrom("events")
      .select(["type", "entity_id"])
      .where("user_id", "=", answerer.userId)
      .where("entity_id", "in", [kept.id, gone.id])
      .execute();
    expect(
      left.map((e) => `${e.type}:${e.entity_id === kept.id ? "kept" : "gone"}`).sort(),
    ).toEqual(["decision:kept", "question:kept", "question_deleted:gone"].sort());
    h.setNow(start);
  });

  it("still lists a connection after the retention run deleted its events", async () => {
    h.setNow(start);
    const a = await member(h, "old_friend_a");
    const b = await member(h, "old_friend_b");
    const id = await connectMembers(h, a, b);

    await runRetention({ db: h.db, storage: h.storage, retentionDays: 90 }, days(100));

    h.setNow(days(100));
    const token = await h.signIn("old_friend_a");
    const sync = await json<{ events: Record<string, unknown>[] }>(
      await h.call("GET", "/v1/sync", { token }),
    );
    expect(sync.events.some((e) => e.type === "connection")).toBe(false);
    const { connections } = await json<{ connections: { id: string; state: string }[] }>(
      await h.call("GET", "/v1/connections", { token }),
    );
    expect(connections).toEqual([expect.objectContaining({ id })]);
    h.setNow(start);
  });

  it("keeps posts and events without a retention period but still removes expired sessions", async () => {
    h.setNow(start);
    const asker = await member(h, "keeper_a");
    const answerer = await member(h, "keeper_b");
    await connectMembers(h, asker, answerer);
    const old = await ask(h, asker, choiceCard(answerer.handle, { title: "kept" }));

    const result = await runRetention(
      { db: h.db, storage: h.storage, retentionDays: undefined },
      days(1000),
    );
    expect(result.questions).toBe(0);

    const kept = await h.db.selectFrom("questions").select("id").where("id", "=", old.id).execute();
    expect(kept).toHaveLength(1);
    const events = await h.db
      .selectFrom("events")
      .select("seq")
      .where("user_id", "=", asker.userId)
      .execute();
    expect(events.length).toBeGreaterThan(0);
    const sessions = await h.db
      .selectFrom("sessions")
      .select("id")
      .where("user_id", "=", asker.userId)
      .execute();
    expect(sessions).toEqual([]);
  });

  it("removes search counts older than a day, without a retention period too", async () => {
    h.setNow(start);
    const searcher = await member(h, "counter_a");
    await h.call("GET", "/v1/decisions?q=x", { token: searcher.token });
    const counted = () =>
      h.db
        .selectFrom("request_counts")
        .select("count")
        .where("user_id", "=", searcher.userId)
        .execute();
    expect(await counted()).toHaveLength(1);
    await runRetention({ db: h.db, storage: h.storage, retentionDays: undefined }, days(0.5));
    expect(await counted()).toHaveLength(1);
    await runRetention({ db: h.db, storage: h.storage, retentionDays: undefined }, days(2));
    expect(await counted()).toEqual([]);
  });

  it("keeps a session that is still valid and an upload younger than a day", async () => {
    h.setNow(start);
    const who = await member(h, "kept_t");
    const recent = await uploadHtml(h, who, "<p>just uploaded</p>");
    await runRetention(
      { db: h.db, storage: h.storage, retentionDays: 90 },
      new Date(start.getTime() + 60 * 60 * 1000),
    );
    expect(
      (await h.db.selectFrom("sessions").select("id").where("user_id", "=", who.userId).execute())
        .length,
    ).toBe(1);
    expect(await readStored(h.storage, recent.id)).toBeDefined();
  });
}
