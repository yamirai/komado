// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import type { AppDeps, AppEnv } from "./env";
import { DEFAULT_LIMITS } from "./limits";
import { ProblemError, problemResponse } from "./problem";
import { assetRoutes } from "./routes/assets";
import { authRoutes } from "./routes/auth";
import { connectionRoutes } from "./routes/connections";
import { inviteRoutes } from "./routes/invites";
import { meRoutes } from "./routes/me";
import { questionRoutes } from "./routes/questions";
import { syncRoutes } from "./routes/sync";
import { userRoutes } from "./routes/users";
import { decisionRoutes } from "./routes/decisions";

/** API versions this server serves, newest first; the previous one stays usable (D-020, D-054). */
export const API_VERSIONS = ["v1"];

export function createApp(
  options: Omit<AppDeps, "clock" | "limits"> & Partial<AppDeps>,
): Hono<AppEnv> {
  const deps: AppDeps = { clock: () => new Date(), limits: DEFAULT_LIMITS, ...options };
  const app = new Hono<AppEnv>();

  app.notFound((c) => problemResponse(c, new ProblemError(404, "not_found", "Not found")));

  app.onError((err, c) => {
    if (err instanceof ProblemError) return problemResponse(c, err);
    console.error(err);
    return problemResponse(c, new ProblemError(500, "internal", "Internal error"));
  });

  // Unversioned, so an app of any version can learn which versions and sign-in this server uses.
  app.get("/.well-known/komado", (c) => c.json({ apiVersions: API_VERSIONS, oidc: deps.oidc }));

  app.route("/v1/auth", authRoutes(deps));
  app.route("/v1/me", meRoutes(deps));
  app.route("/v1/invites", inviteRoutes(deps));
  app.route("/v1/connections", connectionRoutes(deps));
  app.route("/v1/users", userRoutes(deps));
  app.route("/v1/questions", questionRoutes(deps));
  app.route("/v1/decisions", decisionRoutes(deps));
  app.route("/v1/sync", syncRoutes(deps));
  app.route("/v1/assets", assetRoutes(deps));

  return app;
}
