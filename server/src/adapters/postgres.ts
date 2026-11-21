// SPDX-License-Identifier: Apache-2.0
import { Kysely, PostgresDialect } from "kysely";
import pg from "pg";
import type { Database } from "../core/schema";

export function createPostgresDb(connectionString: string): Kysely<Database> {
  return new Kysely<Database>({
    dialect: new PostgresDialect({ pool: new pg.Pool({ connectionString }) }),
  });
}
