// SPDX-License-Identifier: Apache-2.0
import type { Hono } from "hono";
import { createD1Db } from "../adapters/d1";
import { r2Storage } from "../adapters/r2";
import { createApp } from "../core/app";
import { createOidcVerifier } from "../core/auth/oidc";
import type { AppEnv } from "../core/env";
import { runRetention } from "../core/retention";
import { settingsFromEnv } from "../core/settings";

// Migrations are applied at deploy time by komado-ops, not per isolate: D1 has no migration lock.
let app: Hono<AppEnv> | undefined;

export default {
  fetch(request, env, ctx) {
    const settings = settingsFromEnv(env);
    const oidc = { issuer: env.OIDC_ISSUER, clientId: env.OIDC_CLIENT_ID };
    app ??= createApp({
      db: createD1Db(env.DB),
      verifyIdToken: createOidcVerifier({ ...oidc, allowedDomains: settings.signInDomains }),
      oidc,
      storage: r2Storage(env.ASSETS),
      assetSigningKey: env.ASSET_SIGNING_KEY,
      limits: settings.limits,
      retentionDays: settings.retentionDays,
      ...(env.PUBLIC_ORIGIN ? { publicOrigin: env.PUBLIC_ORIGIN } : {}),
    });
    return app.fetch(request, env, ctx);
  },

  /** The daily retention run (D-088), on the cron trigger in wrangler.jsonc. */
  scheduled(controller, env, ctx) {
    const run = async () => {
      const { retentionDays } = settingsFromEnv(env);
      await runRetention(
        { db: createD1Db(env.DB), storage: r2Storage(env.ASSETS), retentionDays },
        new Date(controller.scheduledTime),
      );
    };
    // waitUntil swallows errors, so they are logged where the operator sees them.
    ctx.waitUntil(run().catch((error: unknown) => console.error("retention failed", error)));
  },
} satisfies ExportedHandler<Cloudflare.Env>;
