// SPDX-License-Identifier: Apache-2.0
import { type ServerType, serve } from "@hono/node-server";
import type { Kysely } from "kysely";
import { createPostgresDb } from "../adapters/postgres";
import { createSqliteDb } from "../adapters/sqlite";
import { migrateToLatest } from "../adapters/migrate";
import { createApp } from "../core/app";
import type { Database } from "../core/schema";

export interface NodeServerOptions {
  db: Kysely<Database>;
  port: number;
}

/** Applies migrations, then serves the API (spec section 6.1: migrations run at container start). */
export async function startNodeServer({ db, port }: NodeServerOptions): Promise<ServerType> {
  await migrateToLatest(db);
  return serve({ fetch: createApp({ db }).fetch, port });
}

/** DATABASE_URL selects PostgreSQL; otherwise SQLITE_PATH (default ./komado.db) selects SQLite. */
export function dbFromEnv(env: NodeJS.ProcessEnv): Kysely<Database> {
  return env.DATABASE_URL
    ? createPostgresDb(env.DATABASE_URL)
    : createSqliteDb(env.SQLITE_PATH ?? "komado.db");
}

if (import.meta.main) {
  await startNodeServer({ db: dbFromEnv(process.env), port: Number(process.env.PORT ?? 8787) });
}
