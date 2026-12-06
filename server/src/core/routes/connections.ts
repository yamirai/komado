// SPDX-License-Identifier: Apache-2.0
import { validateCreateConnectionRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import { hashToken } from "../auth/tokens";
import { connect, listConnections, loadConnection, removeConnection } from "../connections";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { ProblemError } from "../problem";
import { readBody } from "../validate";

const inviteNotFound = () =>
  new ProblemError(404, "invite_not_found", "The invite is invalid, expired or already used");

export function connectionRoutes(deps: AppDeps) {
  const { db, clock } = deps;
  return new Hono<AppEnv>()
    .use(...requireMember(deps))
    .get("/", async (c) => c.json({ connections: await listConnections(db, c.var.user.id) }))
    .post("/", async (c) => {
      const me = c.var.user.id;
      const body = await readBody(c, validateCreateConnectionRequest);
      const now = clock().toISOString();
      const tokenHash = await hashToken(body.inviteToken);
      const invite = await db
        .selectFrom("invites")
        .selectAll()
        .where("token_hash", "=", tokenHash)
        .where("expires_at", ">", now)
        .where("user_id", "!=", me)
        .executeTakeFirst();
      if (!invite) throw inviteNotFound();
      // Deleting the invite is the claim: of two readers, only the one whose delete succeeds connects.
      const claimed = await db
        .deleteFrom("invites")
        .where("token_hash", "=", tokenHash)
        .executeTakeFirst();
      if (Number(claimed.numDeletedRows) === 0) throw inviteNotFound();

      let id: string;
      try {
        id = await connect(db, invite.user_id, me, now);
      } catch (error) {
        // Nothing was connected: give the invite back so it can still be used.
        await db
          .insertInto("invites")
          .values(invite)
          .onConflict((oc) => oc.column("token_hash").doNothing())
          .execute();
        throw error;
      }
      return c.json(await loadConnection(db, id, me), 201);
    })
    .delete("/:id", async (c) => {
      await removeConnection(db, c.req.param("id"), c.var.user.id, clock().toISOString());
      return c.body(null, 204);
    });
}
