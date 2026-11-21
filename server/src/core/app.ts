// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import { createMiddleware } from "hono/factory";
import type { Kysely } from "kysely";
import type { IdTokenVerifier } from "./auth/oidc";
import { userForAccessToken } from "./auth/sessions";
import { ProblemError, problemResponse } from "./problem";
import { authRoutes } from "./routes/auth";
import type { Database } from "./schema";

export interface AppDeps {
  db: Kysely<Database>;
  verifyIdToken: IdTokenVerifier;
  clock?: () => Date;
}

export interface AppEnv {
  Variables: {
    deps: Required<AppDeps>;
    userId: string;
  };
}

/** Rejects requests without a valid access token; sets `userId` for the handlers after it. */
export const requireUser = createMiddleware<AppEnv>(async (c, next) => {
  const token = c.req.header("authorization")?.match(/^Bearer (.+)$/)?.[1];
  const { db, clock } = c.var.deps;
  const userId = token ? await userForAccessToken(db, token, clock()) : undefined;
  if (!userId) throw new ProblemError(401, "unauthenticated", "A valid access token is required");
  c.set("userId", userId);
  await next();
});

export function createApp(deps: AppDeps): Hono<AppEnv> {
  const resolved: Required<AppDeps> = { clock: () => new Date(), ...deps };
  const app = new Hono<AppEnv>();

  app.use(async (c, next) => {
    c.set("deps", resolved);
    await next();
  });

  app.notFound((c) => problemResponse(c, new ProblemError(404, "not_found", "Not found")));

  app.onError((err, c) => {
    if (err instanceof ProblemError) return problemResponse(c, err);
    console.error(err);
    return problemResponse(c, new ProblemError(500, "internal", "Internal error"));
  });

  app.route("/v1/auth", authRoutes);

  return app;
}
