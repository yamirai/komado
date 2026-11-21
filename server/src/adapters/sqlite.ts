// SPDX-License-Identifier: Apache-2.0
import SQLite from "better-sqlite3";
import { Kysely, SqliteDialect } from "kysely";
import type { Database } from "../core/schema";

export function createSqliteDb(path: string): Kysely<Database> {
  const database = new SQLite(path);
  // D1 and PostgreSQL enforce foreign keys; SQLite needs it turned on per connection.
  database.pragma("foreign_keys = ON");
  return new Kysely<Database>({ dialect: new SqliteDialect({ database }) });
}
