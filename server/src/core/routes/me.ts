// SPDX-License-Identifier: Apache-2.0
import { validateUpdateMeRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import type { Updateable } from "kysely";
import { isUniqueViolation } from "../db-errors";
import { emitToConnections } from "../connections";
import { type AppDeps, type AppEnv, requireUser } from "../env";
import { ProblemError } from "../problem";
import type { UserTable } from "../schema";
import { deleteAccount } from "../account";
import { toMe, userColumns } from "../users";
import { readBody } from "../validate";

const handleTaken = () => new ProblemError(409, "handle_taken", "This ID is already in use");
const handleImmutable = () =>
  new ProblemError(409, "handle_immutable", "The ID cannot be changed once set");

export function meRoutes(deps: AppDeps) {
  const { db, clock } = deps;
  return new Hono<AppEnv>()
    .use(requireUser(deps))
    .get("/", (c) => c.json(toMe(c.var.user)))
    .patch("/", async (c) => {
      const user = c.var.user;
      const body = await readBody(c, validateUpdateMeRequest);

      // The ID is set once and never changes (D-013).
      const handle = body.handle !== user.handle ? body.handle : undefined;
      if (handle !== undefined && user.handle !== null) throw handleImmutable();

      const changes: Updateable<UserTable> = {};
      if (handle !== undefined) changes.handle = handle;
      if (body.displayName !== undefined) changes.display_name = body.displayName;
      if (body.away !== undefined) changes.away = body.away ? 1 : 0;
      if (body.discoverable !== undefined) changes.discoverable = body.discoverable ? 1 : 0;
      if (Object.keys(changes).length === 0) return c.json(toMe(user));

      let query = db
        .updateTable("users")
        .set({ ...changes, updated_at: clock().toISOString() })
        .where("id", "=", user.id);
      if (handle !== undefined) {
        // One statement checks "still unset" and "not retired" (D-062), so a concurrent claim or
        // account deletion cannot slip between a check and the write.
        query = query
          .where("handle", "is", null)
          .where(({ not, exists, selectFrom }) =>
            not(
              exists(selectFrom("retired_handles").select("handle").where("handle", "=", handle)),
            ),
          );
      }

      let updated;
      try {
        updated = await query.returning(userColumns).executeTakeFirst();
      } catch (error) {
        if (isUniqueViolation(error)) throw handleTaken();
        throw error;
      }
      if (updated) {
        if (body.displayName !== undefined || body.away !== undefined) {
          await emitToConnections(db, user.id, clock().toISOString());
        }
        return c.json(toMe(updated));
      }

      const current = await db
        .selectFrom("users")
        .select("handle")
        .where("id", "=", user.id)
        .executeTakeFirst();
      if (!current) throw new ProblemError(401, "unauthenticated", "The account no longer exists");
      // The ID was set by a concurrent request, or it is retired.
      throw current.handle !== null ? handleImmutable() : handleTaken();
    })
    .delete("/", async (c) => {
      await deleteAccount(db, deps.storage, c.var.user, clock().toISOString());
      return c.body(null, 204);
    });
}
