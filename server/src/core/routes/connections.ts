// SPDX-License-Identifier: Apache-2.0
import { validateCreateConnectionRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import { hashToken } from "../auth/tokens";
import { pairKey, toConnection } from "../connections";
import { type AppEnv, requireUser } from "../env";
import { newId } from "../ids";
import { ProblemError } from "../problem";
import { requireSummary } from "../users";
import { readBody } from "../validate";

export const connectionRoutes = new Hono<AppEnv>().use(requireUser).post("/", async (c) => {
  const { db, clock } = c.var.deps;
  const me = c.var.userId;
  const body = await readBody(c, validateCreateConnectionRequest);
  const now = clock().toISOString();
  await requireSummary(db, me);

  if (!("inviteToken" in body)) {
    throw new ProblemError(400, "unsupported", "Connection requests by ID are not available yet");
  }

  // Deleting the invite is the claim: of two readers, only the one whose delete succeeds connects.
  const invite = await db
    .deleteFrom("invites")
    .where("token_hash", "=", await hashToken(body.inviteToken))
    .where("expires_at", ">", now)
    .where("user_id", "!=", me)
    .returning("user_id")
    .executeTakeFirst();
  if (!invite) {
    throw new ProblemError(
      404,
      "invite_not_found",
      "The invite is invalid, expired or already used",
    );
  }
  const inviter = invite.user_id;

  const key = pairKey(inviter, me);
  const existing = await db
    .selectFrom("connections")
    .selectAll()
    .where("pair_key", "=", key)
    .executeTakeFirst();
  if (existing?.state === "blocked") {
    throw new ProblemError(403, "blocked", "You cannot connect with this user");
  }
  if (existing) {
    const row = { ...existing, state: "connected" as const, updated_at: now };
    await db
      .updateTable("connections")
      .set({ state: "connected", updated_at: now })
      .where("id", "=", existing.id)
      .execute();
    return c.json(await toConnection(db, row, me), 201);
  }

  const row = {
    id: newId("con"),
    requester_id: inviter,
    addressee_id: me,
    pair_key: key,
    state: "connected" as const,
    blocked_by: null,
    created_at: now,
    updated_at: now,
  };
  await db.insertInto("connections").values(row).execute();
  return c.json(await toConnection(db, row, me), 201);
});
