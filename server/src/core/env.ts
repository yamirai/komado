// SPDX-License-Identifier: Apache-2.0
import { createMiddleware } from "hono/factory";
import type { Kysely } from "kysely";
import type { AssetStorage } from "./assets/storage";
import type { IdTokenVerifier } from "./auth/oidc";
import type { Limits } from "./limits";
import { userForAccessToken } from "./auth/sessions";
import { ProblemError } from "./problem";
import type { Database } from "./schema";
import type { UserRow } from "./users";

export interface AppDeps {
  db: Kysely<Database>;
  verifyIdToken: IdTokenVerifier;
  /** The OIDC provider the app signs in with, published at /.well-known/komado (spec 6.4). */
  oidc: { issuer: string; clientId: string };
  clock: () => Date;
  storage: AssetStorage;
  /** Signs asset upload and download URLs (D-065). */
  assetSigningKey: string;
  limits: Limits;
  /** Days events are kept, or undefined to keep them without limit (D-088); a /sync cursor older than this expires (D-131). */
  retentionDays?: number | undefined;
  /** The origin clients reach this server at, when it runs behind a proxy (PUBLIC_ORIGIN). */
  publicOrigin?: string;
}

export interface AppEnv {
  Variables: {
    /** The signed-in user, set by requireUser. */
    user: UserRow;
  };
}

/** Rejects requests without a live access token and sets the signed-in user. */
export function requireUser({ db, clock }: AppDeps) {
  return createMiddleware<AppEnv>(async (c, next) => {
    // The scheme name is case-insensitive (RFC 9110).
    const token = c.req.header("authorization")?.match(/^Bearer\s+(.+)$/i)?.[1];
    const user = token ? await userForAccessToken(db, token, clock()) : undefined;
    if (!user) {
      throw new ProblemError(
        401,
        "unauthenticated",
        "A valid access token is required",
        undefined,
        {
          "www-authenticate": "Bearer",
        },
      );
    }
    c.set("user", user);
    await next();
  });
}

/** Rejects users who have not set an ID yet; connections and questions show users by ID (D-061). */
const requireHandle = createMiddleware<AppEnv>(async (c, next) => {
  if (c.var.user.handle === null) {
    throw new ProblemError(409, "handle_required", "Set your ID before connecting with others");
  }
  await next();
});

/** A signed-in user with an ID, for routes that involve other users. */
export function requireMember(deps: AppDeps) {
  return [requireUser(deps), requireHandle] as const;
}
