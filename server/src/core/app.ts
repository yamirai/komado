// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import type { Kysely } from "kysely";
import { ProblemError, problemResponse } from "./problem";
import type { Database } from "./schema";

export interface AppDeps {
  db: Kysely<Database>;
}

export function createApp({ db }: AppDeps): Hono {
  const app = new Hono();

  app.notFound((c) => problemResponse(c, new ProblemError(404, "not_found", "Not found")));

  app.onError((err, c) => {
    if (err instanceof ProblemError) return problemResponse(c, err);
    console.error(err);
    return problemResponse(c, new ProblemError(500, "internal", "Internal error"));
  });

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
    if (!row) throw new ProblemError(404, "not_found", "Not found");
    return c.json(row);
  });

  return app;
}
