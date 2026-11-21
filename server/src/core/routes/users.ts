// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import type { Kysely } from "kysely";
import { pairKey } from "../connections";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { ProblemError } from "../problem";
import type { Database } from "../schema";
import { type UserRow, toUserSummary, userColumns } from "../users";

/**
 * The user with this ID if others may find them: findable, and not blocked either way. Every other
 * case is the same 404, so a lookup does not reveal whether an ID exists.
 */
export async function findableUser(
  db: Kysely<Database>,
  handle: string,
  viewerId: string,
): Promise<UserRow & { handle: string }> {
  const user = await db
    .selectFrom("users")
    .select(userColumns)
    .where("handle", "=", handle)
    .where("discoverable", "=", 1)
    .executeTakeFirst();
  const blocked =
    user &&
    (await db
      .selectFrom("connections")
      .select("id")
      .where("pair_key", "=", pairKey(user.id, viewerId))
      .where("state", "=", "blocked")
      .executeTakeFirst());
  if (!user || user.handle === null || blocked) {
    throw new ProblemError(404, "user_not_found", "No user with this ID can be found");
  }
  return { ...user, handle: user.handle };
}

export function userRoutes(deps: AppDeps) {
  return new Hono<AppEnv>()
    .use(...requireMember(deps))
    .get("/:handle", async (c) =>
      c.json(toUserSummary(await findableUser(deps.db, c.req.param("handle"), c.var.user.id))),
    );
}
