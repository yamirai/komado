// SPDX-License-Identifier: Apache-2.0
import SQLite from "better-sqlite3";
import { Kysely, SqliteDialect } from "kysely";
import type { Database } from "../core/schema";

export function createSqliteDb(path: string): Kysely<Database> {
  return new Kysely<Database>({ dialect: new SqliteDialect({ database: new SQLite(path) }) });
}
