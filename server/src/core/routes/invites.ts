// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import { hashToken, newToken } from "../auth/tokens";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { checkHourlyRate } from "../limits";
import { isoAfter } from "../time";

const INVITE_SECONDS = 7 * 24 * 60 * 60;

export function inviteRoutes(deps: AppDeps) {
  const { db, clock } = deps;
  return new Hono<AppEnv>()
    .use(...requireMember(deps))
    .delete("/", async (c) => {
      await db.deleteFrom("invites").where("user_id", "=", c.var.user.id).execute();
      return c.body(null, 204);
    })
    .post("/", async (c) => {
      const now = clock();
      await checkHourlyRate(db, "invites", deps.limits.invitesPerHour, c.var.user.id, now);
      const token = newToken();
      const expiresAt = isoAfter(now, INVITE_SECONDS);
      await db
        .insertInto("invites")
        .values({
          token_hash: await hashToken(token),
          user_id: c.var.user.id,
          expires_at: expiresAt,
          created_at: now.toISOString(),
        })
        .execute();
      // The link carries the server so that an invite from a self-hosted server works too (D-061).
      const link = new URL("komado://invite");
      link.searchParams.set("token", token);
      link.searchParams.set("server", deps.publicOrigin ?? new URL(c.req.url).origin);
      return c.json({ token, url: link.toString(), expiresAt }, 201);
    });
}
