// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import { bodyLimit } from "hono/body-limit";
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
import { decisionRoutes } from "./routes/decisions";

/** API versions this server serves, newest first; the previous one stays usable (D-020, D-054). */
export const API_VERSIONS = ["v1"];
/** Features added to v1 after v1.0 that this server supports (D-132). */
export const FEATURES: string[] = [];

/** The largest JSON request body (D-099); a question card is far smaller. File contents have their own limits. */
export const MAX_JSON_BODY_BYTES = 1024 * 1024;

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

  // Bodies are refused before they are read, also on the token route that runs before sign-in.
  const limitJsonBody = bodyLimit({
    maxSize: MAX_JSON_BODY_BYTES,
    onError: () => {
      throw new ProblemError(413, "too_large", "The request body is too large");
    },
  });
  app.use("/v1/*", (c, next) =>
    /^\/v1\/assets\/[^/]+\/content$/.test(c.req.path) ? next() : limitJsonBody(c, next),
  );

  // Unversioned, so an app of any version can learn which versions and sign-in this server uses.
  app.get("/.well-known/komado", (c) =>
    c.json({ apiVersions: API_VERSIONS, features: FEATURES, oidc: deps.oidc }),
  );

  app.route("/v1/auth", authRoutes(deps));
  app.route("/v1/me", meRoutes(deps));
  app.route("/v1/invites", inviteRoutes(deps));
  app.route("/v1/connections", connectionRoutes(deps));
  app.route("/v1/questions", questionRoutes(deps));
  app.route("/v1/decisions", decisionRoutes(deps));
  app.route("/v1/sync", syncRoutes(deps));
  app.route("/v1/assets", assetRoutes(deps));

  return app;
}
