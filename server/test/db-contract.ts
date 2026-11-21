// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { afterAll, beforeAll, expect, it } from "vitest";
import { migrations } from "../migrations";
import { migrateToLatest } from "../src/adapters/migrate";
import { newId } from "../src/core/ids";
import type { Database } from "../src/core/schema";

const now = "2026-11-21T00:00:00.000Z";

// Runs the same assertions against every database the server supports (D-006).
export function dbContract(openDb: () => Kysely<Database>): void {
  let db: Kysely<Database>;

  beforeAll(async () => {
    db = openDb();
    await migrateToLatest(db);
  });

  afterAll(() => db.destroy());

  async function addUser(handle: string | null) {
    const id = newId("usr");
    await db
      .insertInto("users")
      .values({
        id,
        oidc_issuer: "https://accounts.google.com",
        oidc_subject: `sub-${id}`,
        handle,
        display_name: handle,
        created_at: now,
        updated_at: now,
      })
      .execute();
    return id;
  }

  it("applies migrations only once", async () => {
    await migrateToLatest(db);
    const applied = await db
      .withTables<{ kysely_migration: { name: string } }>()
      .selectFrom("kysely_migration")
      .select("name")
      .execute();
    expect(applied.map((m) => m.name)).toEqual(Object.keys(migrations));
  });

  it("stores a question and its decision, and keeps one decision per question", async () => {
    const asker = await addUser("@asker_q");
    const answerer = await addUser("@answerer_q");
    const threadId = newId("thr");
    await db
      .insertInto("threads")
      .values({
        id: threadId,
        owner_id: asker,
        title: "Save button",
        created_at: now,
        updated_at: now,
      })
      .execute();
    const questionId = newId("qst");
    const card = JSON.stringify({ kind: "choice", title: "Where?" });
    await db
      .insertInto("questions")
      .values({
        id: questionId,
        thread_id: threadId,
        asker_id: asker,
        recipient_id: answerer,
        card,
        card_hash: "h",
        state: "open",
        created_at: now,
        updated_at: now,
      })
      .execute();
    const decision = {
      question_id: questionId,
      card,
      option_id: "A",
      via: "app" as const,
      decided_by: answerer,
      decided_at: now,
    };
    await db
      .insertInto("decisions")
      .values({ id: newId("dec"), ...decision })
      .execute();

    const stored = await db
      .selectFrom("questions")
      .select(["version", "forwarded_from", "card"])
      .where("id", "=", questionId)
      .executeTakeFirstOrThrow();
    expect(stored).toEqual({ version: 1, forwarded_from: "[]", card });

    await expect(
      db
        .insertInto("decisions")
        .values({ id: newId("dec"), ...decision })
        .execute(),
    ).rejects.toThrow();
  });

  it("rejects a second user with the same ID and a second row for the same pair", async () => {
    await addUser("@unique_one");
    await expect(addUser("@unique_one")).rejects.toThrow();

    const a = await addUser(null);
    const b = await addUser(null);
    const pair = {
      requester_id: a,
      addressee_id: b,
      pair_key: [a, b].sort().join(":"),
      state: "requested" as const,
      created_at: now,
      updated_at: now,
    };
    await db
      .insertInto("connections")
      .values({ id: newId("con"), ...pair })
      .execute();
    await expect(
      db
        .insertInto("connections")
        .values({ id: newId("con"), ...pair })
        .execute(),
    ).rejects.toThrow();
  });

  it("numbers events in increasing order", async () => {
    const user = await addUser(null);
    for (const type of ["question", "decision", "connection"]) {
      await db
        .insertInto("events")
        .values({ user_id: user, type, entity_id: "x", created_at: now })
        .execute();
    }
    const rows = await db
      .selectFrom("events")
      .select(["seq", "type"])
      .where("user_id", "=", user)
      .orderBy("seq")
      .execute();
    expect(rows.map((r) => r.type)).toEqual(["question", "decision", "connection"]);
    const seqs = rows.map((r) => Number(r.seq));
    expect(seqs).toEqual([...seqs].sort((x, y) => x - y));
    expect(new Set(seqs).size).toBe(3);
  });

  it("deletes a user's connections, threads, questions and events with the account", async () => {
    const gone = await addUser(null);
    const other = await addUser(null);
    await db
      .insertInto("connections")
      .values({
        id: newId("con"),
        requester_id: gone,
        addressee_id: other,
        pair_key: [gone, other].sort().join(":"),
        state: "connected",
        created_at: now,
        updated_at: now,
      })
      .execute();
    const threadId = newId("thr");
    await db
      .insertInto("threads")
      .values({ id: threadId, owner_id: gone, title: "t", created_at: now, updated_at: now })
      .execute();
    await db
      .insertInto("questions")
      .values({
        id: newId("qst"),
        thread_id: threadId,
        asker_id: gone,
        recipient_id: other,
        card: "{}",
        card_hash: "h",
        state: "open",
        created_at: now,
        updated_at: now,
      })
      .execute();
    await db
      .insertInto("events")
      .values({ user_id: gone, type: "question", entity_id: "x", created_at: now })
      .execute();

    await db.deleteFrom("users").where("id", "=", gone).execute();

    const remaining = await Promise.all([
      db.selectFrom("connections").select("id").where("requester_id", "=", gone).execute(),
      db.selectFrom("threads").select("id").where("owner_id", "=", gone).execute(),
      db.selectFrom("questions").select("id").where("asker_id", "=", gone).execute(),
      db.selectFrom("events").select("seq").where("user_id", "=", gone).execute(),
    ]);
    expect(remaining.map((rows) => rows.length)).toEqual([0, 0, 0, 0]);
  });
}
