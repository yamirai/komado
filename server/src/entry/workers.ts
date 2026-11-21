// SPDX-License-Identifier: Apache-2.0
import type { Hono } from "hono";
import { createD1Db } from "../adapters/d1";
import { r2Storage } from "../adapters/r2";
import { createApp } from "../core/app";
import { createOidcVerifier } from "../core/auth/oidc";
import type { AppEnv } from "../core/env";
import { runRetention } from "../core/retention";

// Migrations are applied at deploy time by komado-ops, not per isolate: D1 has no migration lock.
let app: Hono<AppEnv> | undefined;

export default {
  fetch(request, env, ctx) {
    app ??= createApp({
      db: createD1Db(env.DB),
      verifyIdToken: createOidcVerifier({ issuer: env.OIDC_ISSUER, clientId: env.OIDC_CLIENT_ID }),
      storage: r2Storage(env.ASSETS),
      assetSigningKey: env.ASSET_SIGNING_KEY,
      ...(env.PUBLIC_ORIGIN ? { publicOrigin: env.PUBLIC_ORIGIN } : {}),
    });
    return app.fetch(request, env, ctx);
  },

  /** The daily retention run (D-066), on the cron trigger in wrangler.jsonc. */
  scheduled(controller, env, ctx) {
    ctx.waitUntil(
      runRetention(
        {
          db: createD1Db(env.DB),
          storage: r2Storage(env.ASSETS),
          retentionDays: Number(env.RETENTION_DAYS ?? 90),
        },
        new Date(controller.scheduledTime),
      ),
    );
  },
} satisfies ExportedHandler<Cloudflare.Env>;
