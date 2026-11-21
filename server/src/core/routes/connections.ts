// SPDX-License-Identifier: Apache-2.0
import { validateCreateConnectionRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import { hashToken } from "../auth/tokens";
import { assertNotBlocked, connect, loadConnection } from "../connections";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { ProblemError } from "../problem";
import { readBody } from "../validate";

const inviteNotFound = () =>
  new ProblemError(404, "invite_not_found", "The invite is invalid, expired or already used");

export function connectionRoutes(deps: AppDeps) {
  const { db, clock } = deps;
  return new Hono<AppEnv>().use(...requireMember(deps)).post("/", async (c) => {
    const me = c.var.user.id;
    const body = await readBody(c, validateCreateConnectionRequest);
    const now = clock().toISOString();

    if (!("inviteToken" in body)) {
      throw new ProblemError(400, "unsupported", "Connection requests by ID are not available yet");
    }

    const tokenHash = await hashToken(body.inviteToken);
    const invite = await db
      .selectFrom("invites")
      .select("user_id")
      .where("token_hash", "=", tokenHash)
      .where("expires_at", ">", now)
      .where("user_id", "!=", me)
      .executeTakeFirst();
    if (!invite) throw inviteNotFound();
    // Checked before the claim, so a refused reader does not use up the invite.
    await assertNotBlocked(db, invite.user_id, me);
    // Deleting the invite is the claim: of two readers, only the one whose delete succeeds connects.
    const claimed = await db
      .deleteFrom("invites")
      .where("token_hash", "=", tokenHash)
      .executeTakeFirst();
    if (Number(claimed.numDeletedRows) === 0) throw inviteNotFound();

    const id = await connect(db, invite.user_id, me, now);
    return c.json(await loadConnection(db, id, me), 201);
  });
}
