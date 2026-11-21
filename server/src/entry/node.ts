// SPDX-License-Identifier: Apache-2.0
import { type ServerType, serve } from "@hono/node-server";
import type { Kysely } from "kysely";
import { createPostgresDb } from "../adapters/postgres";
import { createSqliteDb } from "../adapters/sqlite";
import { migrateToLatest } from "../adapters/migrate";
import { createApp } from "../core/app";
import { createOidcVerifier, type IdTokenVerifier } from "../core/auth/oidc";
import type { Database } from "../core/schema";

export interface NodeServerOptions {
  db: Kysely<Database>;
  verifyIdToken: IdTokenVerifier;
  port: number;
  publicOrigin?: string;
}

/** Applies migrations, then serves the API (spec section 6.1: migrations run at container start). */
export async function startNodeServer({
  db,
  verifyIdToken,
  port,
  publicOrigin,
}: NodeServerOptions): Promise<ServerType> {
  await migrateToLatest(db);
  return serve({
    fetch: createApp({ db, verifyIdToken, ...(publicOrigin ? { publicOrigin } : {}) }).fetch,
    port,
  });
}

/** DATABASE_URL selects PostgreSQL; otherwise SQLITE_PATH (default ./komado.db) selects SQLite. */
function dbFromEnv(env: NodeJS.ProcessEnv): Kysely<Database> {
  return env.DATABASE_URL
    ? createPostgresDb(env.DATABASE_URL)
    : createSqliteDb(env.SQLITE_PATH ?? "komado.db");
}

/** OIDC_ISSUER defaults to Google; OIDC_CLIENT_ID is required. */
function verifierFromEnv(env: NodeJS.ProcessEnv): IdTokenVerifier {
  if (!env.OIDC_CLIENT_ID) throw new Error("OIDC_CLIENT_ID is not set");
  return createOidcVerifier({
    issuer: env.OIDC_ISSUER ?? "https://accounts.google.com",
    clientId: env.OIDC_CLIENT_ID,
  });
}

if (import.meta.main) {
  await startNodeServer({
    db: dbFromEnv(process.env),
    verifyIdToken: verifierFromEnv(process.env),
    port: Number(process.env.PORT ?? 8787),
    ...(process.env.PUBLIC_ORIGIN ? { publicOrigin: process.env.PUBLIC_ORIGIN } : {}),
  });
}
