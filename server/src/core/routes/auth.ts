// SPDX-License-Identifier: Apache-2.0
import { validateTokenRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import type { AppEnv } from "../app";
import { refreshSession, startSession } from "../auth/sessions";
import { newId } from "../ids";
import { ProblemError } from "../problem";
import { readBody } from "../validate";

export const authRoutes = new Hono<AppEnv>().post("/token", async (c) => {
  const { db, clock, verifyIdToken } = c.var.deps;
  const body = await readBody(c, validateTokenRequest);
  const now = clock();

  if ("refreshToken" in body) {
    const tokens = await refreshSession(db, body.refreshToken, now);
    if (!tokens)
      throw new ProblemError(401, "invalid_grant", "The refresh token is invalid or expired");
    return c.json(tokens);
  }

  let identity;
  try {
    identity = await verifyIdToken(body.idToken);
  } catch {
    throw new ProblemError(401, "invalid_grant", "The ID token could not be verified");
  }

  const existing = await db
    .selectFrom("users")
    .select("id")
    .where("oidc_issuer", "=", identity.issuer)
    .where("oidc_subject", "=", identity.subject)
    .executeTakeFirst();
  let userId = existing?.id;
  if (!userId) {
    userId = newId("usr");
    await db
      .insertInto("users")
      .values({
        id: userId,
        oidc_issuer: identity.issuer,
        oidc_subject: identity.subject,
        handle: null,
        display_name: null,
        created_at: now.toISOString(),
        updated_at: now.toISOString(),
      })
      .execute();
  }
  return c.json(await startSession(db, userId, now));
});
