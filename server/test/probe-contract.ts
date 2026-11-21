// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { afterAll, beforeAll, expect, it } from "vitest";
import { migrateToLatest } from "../src/adapters/migrate";
import { createApp } from "../src/core/app";
import type { Database } from "../src/core/schema";

// Runs the same assertions against every database the server supports (D-006).
export function probeContract(openDb: () => Kysely<Database>): void {
  let db: Kysely<Database>;

  beforeAll(async () => {
    db = openDb();
    await migrateToLatest(db);
  });

  afterAll(() => db.destroy());

  it("writes and reads through the same app code", async () => {
    const app = createApp(db);

    const created = await app.request("/probes", {
      method: "POST",
      body: JSON.stringify({ id: "p1", label: "first" }),
      headers: { "content-type": "application/json" },
    });
    expect(created.status).toBe(201);

    const found = await app.request("/probes/p1");
    expect(found.status).toBe(200);
    expect(await found.json()).toEqual({ id: "p1", label: "first" });

    const missing = await app.request("/probes/none");
    expect(missing.status).toBe(404);
  });

  it("applies migrations only once", async () => {
    await db
      .insertInto("probes")
      .values({ id: "kept", label: "kept", created_at: new Date().toISOString() })
      .execute();

    await migrateToLatest(db);

    const applied = await db
      .withTables<{ kysely_migration: { name: string } }>()
      .selectFrom("kysely_migration")
      .select("name")
      .execute();
    expect(applied.map((m) => m.name)).toEqual(["0001_probes"]);
    const kept = await db.selectFrom("probes").select("id").where("id", "=", "kept").execute();
    expect(kept).toHaveLength(1);
  });
}
