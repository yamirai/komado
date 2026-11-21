// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import type { AppDeps, AppEnv } from "./env";
import { ProblemError, problemResponse } from "./problem";
import { authRoutes } from "./routes/auth";
import { connectionRoutes } from "./routes/connections";
import { inviteRoutes } from "./routes/invites";
import { meRoutes } from "./routes/me";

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
  app.route("/v1/me", meRoutes);
  app.route("/v1/invites", inviteRoutes);
  app.route("/v1/connections", connectionRoutes);

  return app;
}
