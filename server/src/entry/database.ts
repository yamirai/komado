// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { createPostgresDb } from "../adapters/postgres";
import { createSqliteDb } from "../adapters/sqlite";
import type { Database } from "../core/schema";

/** DATABASE_URL selects PostgreSQL; otherwise SQLITE_PATH (default ./komado.db) selects SQLite. */
export function dbFromEnv(env: NodeJS.ProcessEnv): Kysely<Database> {
  return env.DATABASE_URL
    ? createPostgresDb(env.DATABASE_URL)
    : createSqliteDb(env.SQLITE_PATH ?? "komado.db");
}
