// SPDX-License-Identifier: Apache-2.0
import { validateCreateConnectionRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import { connect, listConnections, loadConnection, removeConnection } from "../connections";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { findUsableInvite, inviteNotFound } from "../invites";
import { readBody } from "../validate";

export function connectionRoutes(deps: AppDeps) {
  const { db, clock } = deps;
  return new Hono<AppEnv>()
    .use(...requireMember(deps))
    .get("/", async (c) => c.json({ connections: await listConnections(db, c.var.user.id) }))
    .post("/", async (c) => {
      const me = c.var.user.id;
      const body = await readBody(c, validateCreateConnectionRequest);
      const now = clock().toISOString();
      const invite = await findUsableInvite(db, body.inviteToken, me, now);
      // Deleting the invite is the claim: of two readers, only the one whose delete succeeds connects.
      const claimed = await db
        .deleteFrom("invites")
        .where("token_hash", "=", invite.token_hash)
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
