// SPDX-License-Identifier: Apache-2.0
import type { Hono } from "hono";
import { createD1Db } from "../adapters/d1";
import { createApp } from "../core/app";

// Migrations are applied at deploy time by komado-ops, not per isolate: D1 has no migration lock.
let app: Hono | undefined;

export default {
  fetch(request, env, ctx) {
    app ??= createApp({ db: createD1Db(env.DB) });
    return app.fetch(request, env, ctx);
  },
} satisfies ExportedHandler<Cloudflare.Env>;
