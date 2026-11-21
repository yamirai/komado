// SPDX-License-Identifier: Apache-2.0
import { type ServerType, serve } from "@hono/node-server";
import type { Kysely } from "kysely";
import { fileStorage } from "../adapters/fs-storage";
import { migrateToLatest } from "../adapters/migrate";
import { createPostgresDb } from "../adapters/postgres";
import { createSqliteDb } from "../adapters/sqlite";
import { createApp } from "../core/app";
import { createOidcVerifier } from "../core/auth/oidc";
import { type RetentionDeps, runRetention } from "../core/retention";
import { settingsFromEnv } from "../core/settings";
import type { Database } from "../core/schema";

export type NodeServerOptions = Parameters<typeof createApp>[0] & { port: number };

/** Applies migrations, then serves the API (spec section 6.1: migrations run at container start). */
export async function startNodeServer({ port, ...deps }: NodeServerOptions): Promise<ServerType> {
  await migrateToLatest(deps.db);
  return serve({ fetch: createApp(deps).fetch, port });
}

function required(env: NodeJS.ProcessEnv, name: string): string {
  const value = env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}

/** DATABASE_URL selects PostgreSQL; otherwise SQLITE_PATH (default ./komado.db) selects SQLite. */
function dbFromEnv(env: NodeJS.ProcessEnv): Kysely<Database> {
  return env.DATABASE_URL
    ? createPostgresDb(env.DATABASE_URL)
    : createSqliteDb(env.SQLITE_PATH ?? "komado.db");
}

/** Runs retention now and then every 24 hours (D-066); failures are logged and retried next time. */
function scheduleRetention(deps: RetentionDeps): void {
  let running = false;
  const run = async () => {
    // A run still going (a large backlog) is not joined by a second one.
    if (running) return;
    running = true;
    try {
      await runRetention(deps, new Date());
    } catch (error) {
      console.error("retention failed", error);
    } finally {
      running = false;
    }
  };
  void run();
  setInterval(run, 24 * 60 * 60 * 1000);
}

if (import.meta.main) {
  const env = process.env;
  const db = dbFromEnv(env);
  const storage = fileStorage(env.ASSET_DIR ?? "assets");
  const settings = settingsFromEnv(env);
  await startNodeServer({
    db,
    // OIDC_ISSUER defaults to Google.
    verifyIdToken: createOidcVerifier({
      issuer: env.OIDC_ISSUER ?? "https://accounts.google.com",
      clientId: required(env, "OIDC_CLIENT_ID"),
    }),
    storage,
    assetSigningKey: required(env, "ASSET_SIGNING_KEY"),
    limits: settings.limits,
    port: Number(env.PORT ?? 8787),
    ...(env.PUBLIC_ORIGIN ? { publicOrigin: env.PUBLIC_ORIGIN } : {}),
  });
  scheduleRetention({ db, storage, retentionDays: settings.retentionDays });
}
