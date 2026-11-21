// SPDX-License-Identifier: Apache-2.0
import { validateUpdateMeRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import type { Kysely, Updateable } from "kysely";
import { type AppEnv, requireUser } from "../env";
import type { Schemas } from "../contract";
import { isUniqueViolation } from "../db-errors";
import { ProblemError } from "../problem";
import type { Database, UserTable } from "../schema";
import { readBody } from "../validate";

async function loadMe(db: Kysely<Database>, userId: string): Promise<Schemas["Me"]> {
  const user = await db
    .selectFrom("users")
    .select(["id", "handle", "display_name", "away", "discoverable"])
    .where("id", "=", userId)
    .executeTakeFirstOrThrow();
  return {
    userId: user.id,
    ...(user.handle === null ? {} : { handle: user.handle }),
    ...(user.display_name === null ? {} : { displayName: user.display_name }),
    away: user.away === 1,
    discoverable: user.discoverable === 1,
  };
}

export const meRoutes = new Hono<AppEnv>()
  .use(requireUser)
  .get("/", async (c) => c.json(await loadMe(c.var.deps.db, c.var.userId)))
  .patch("/", async (c) => {
    const { db, clock } = c.var.deps;
    const userId = c.var.userId;
    const body = await readBody(c, validateUpdateMeRequest);
    const now = clock().toISOString();

    if (body.handle !== undefined) {
      // The ID is set once and never changes (D-013), and IDs of deleted accounts stay retired (D-062).
      const retired = await db
        .selectFrom("retired_handles")
        .select("handle")
        .where("handle", "=", body.handle)
        .executeTakeFirst();
      if (retired) throw new ProblemError(409, "handle_taken", "This ID is already in use");
      let result;
      try {
        result = await db
          .updateTable("users")
          .set({ handle: body.handle, updated_at: now })
          .where("id", "=", userId)
          .where("handle", "is", null)
          .executeTakeFirst();
      } catch (error) {
        if (isUniqueViolation(error)) {
          throw new ProblemError(409, "handle_taken", "This ID is already in use");
        }
        throw error;
      }
      if (Number(result.numUpdatedRows) === 0) {
        const current = await loadMe(db, userId);
        if (current.handle !== body.handle) {
          throw new ProblemError(409, "handle_immutable", "The ID cannot be changed once set");
        }
      }
    }

    const changes: Updateable<UserTable> = {};
    if (body.displayName !== undefined) changes.display_name = body.displayName;
    if (body.away !== undefined) changes.away = body.away ? 1 : 0;
    if (body.discoverable !== undefined) changes.discoverable = body.discoverable ? 1 : 0;
    if (Object.keys(changes).length > 0) {
      await db
        .updateTable("users")
        .set({ ...changes, updated_at: now })
        .where("id", "=", userId)
        .execute();
    }
    return c.json(await loadMe(db, userId));
  })
  .delete("/", async (c) => {
    const { db, clock } = c.var.deps;
    const userId = c.var.userId;
    const { handle } = await db
      .selectFrom("users")
      .select("handle")
      .where("id", "=", userId)
      .executeTakeFirstOrThrow();
    if (handle !== null) {
      await db
        .insertInto("retired_handles")
        .values({ handle, retired_at: clock().toISOString() })
        .execute();
    }
    // The decider and the note go with the account; the decision stays for the asker (D-060).
    await db
      .updateTable("decisions")
      .set({ note: null })
      .where("decided_by", "=", userId)
      .execute();
    await db.deleteFrom("users").where("id", "=", userId).execute();
    return c.body(null, 204);
  });
