// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { expect, it } from "vitest";
import { createApp } from "../src/core/app";
import { migrateToLatest } from "../src/db/migrations";
import type { Database } from "../src/db/schema";

// Runs the same assertions against every database the server supports (D-006).
export function probeContract(openDb: () => Promise<Kysely<Database>>): void {
  it("migrates, writes and reads through the same app code", async () => {
    const db = await openDb();
    await migrateToLatest(db);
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
    const db = await openDb();
    await migrateToLatest(db);
    await expect(migrateToLatest(db)).resolves.toBeUndefined();
  });
}
