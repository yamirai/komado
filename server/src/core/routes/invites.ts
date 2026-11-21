// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import { hashToken, newToken } from "../auth/tokens";
import { type AppEnv, requireUser } from "../env";
import { requireSummary } from "../users";

export const INVITE_SECONDS = 7 * 24 * 60 * 60;

export const inviteRoutes = new Hono<AppEnv>().use(requireUser).post("/", async (c) => {
  const { db, clock } = c.var.deps;
  await requireSummary(db, c.var.userId);
  const now = clock();
  const token = newToken();
  const expiresAt = new Date(now.getTime() + INVITE_SECONDS * 1000).toISOString();
  await db
    .insertInto("invites")
    .values({
      token_hash: await hashToken(token),
      user_id: c.var.userId,
      expires_at: expiresAt,
      created_at: now.toISOString(),
    })
    .execute();
  // The link carries the server so that an invite from a self-hosted server works too (D-061).
  const link = new URL("komado://invite");
  link.searchParams.set("token", token);
  link.searchParams.set("server", new URL(c.req.url).origin);
  return c.json({ token, url: link.toString(), expiresAt }, 201);
});
