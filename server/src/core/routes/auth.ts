// SPDX-License-Identifier: Apache-2.0
import { validateRevokeRequest, validateTokenRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import { SignInDomainNotAllowed } from "../auth/oidc";
import { endSession, refreshSession, startSession } from "../auth/sessions";
import type { AppDeps, AppEnv } from "../env";
import { ProblemError } from "../problem";
import { findOrCreateUser } from "../users";
import { readBody } from "../validate";

export function authRoutes({ db, clock, verifyIdToken }: AppDeps) {
  return new Hono<AppEnv>()
    .post("/revoke", async (c) => {
      const body = await readBody(c, validateRevokeRequest);
      await endSession(db, body.refreshToken);
      return c.body(null, 204);
    })
    .post("/token", async (c) => {
      const body = await readBody(c, validateTokenRequest);
      const now = clock();

      if ("refreshToken" in body) {
        const tokens = await refreshSession(db, body.refreshToken, now);
        if (!tokens)
          throw new ProblemError(401, "invalid_grant", "The refresh token is invalid or expired");
        return c.json(tokens);
      }

      const identity = await verifyIdToken(body.idToken).catch((error: unknown) => {
        if (error instanceof SignInDomainNotAllowed) {
          throw new ProblemError(
            403,
            "domain_not_allowed",
            "This account cannot sign in to this server",
          );
        }
        throw new ProblemError(401, "invalid_grant", "The ID token could not be verified");
      });
      const userId = await findOrCreateUser(
        db,
        identity.issuer,
        identity.subject,
        now.toISOString(),
      );
      return c.json(await startSession(db, userId, now));
    });
}
