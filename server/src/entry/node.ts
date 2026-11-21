// SPDX-License-Identifier: Apache-2.0
import { type ServerType, serve } from "@hono/node-server";
import type { Kysely } from "kysely";
import { fileStorage } from "../adapters/fs-storage";
import { migrateToLatest } from "../adapters/migrate";
import { createPostgresDb } from "../adapters/postgres";
import { createSqliteDb } from "../adapters/sqlite";
import { createApp } from "../core/app";
import { createOidcVerifier } from "../core/auth/oidc";
import type { AppDeps } from "../core/env";
import type { Database } from "../core/schema";

export type NodeServerOptions = Omit<AppDeps, "clock"> & { port: number };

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

if (import.meta.main) {
  const env = process.env;
  await startNodeServer({
    db: dbFromEnv(env),
    // OIDC_ISSUER defaults to Google.
    verifyIdToken: createOidcVerifier({
      issuer: env.OIDC_ISSUER ?? "https://accounts.google.com",
      clientId: required(env, "OIDC_CLIENT_ID"),
    }),
    storage: fileStorage(env.ASSET_DIR ?? "assets"),
    assetSigningKey: required(env, "ASSET_SIGNING_KEY"),
    port: Number(env.PORT ?? 8787),
    ...(env.PUBLIC_ORIGIN ? { publicOrigin: env.PUBLIC_ORIGIN } : {}),
  });
}
