// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import type { Kysely } from "kysely";
import type { Database } from "../db/schema";

export function createApp(db: Kysely<Database>): Hono {
  const app = new Hono();

  app.post("/probes", async (c) => {
    const { id, label } = await c.req.json<{ id: string; label: string }>();
    await db
      .insertInto("probes")
      .values({ id, label, created_at: new Date().toISOString() })
      .execute();
    return c.json({ id }, 201);
  });

  app.get("/probes/:id", async (c) => {
    const row = await db
      .selectFrom("probes")
      .select(["id", "label"])
      .where("id", "=", c.req.param("id"))
      .executeTakeFirst();
    return row ? c.json(row) : c.json({ error: "not_found" }, 404);
  });

  return app;
}
