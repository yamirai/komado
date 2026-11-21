// SPDX-License-Identifier: Apache-2.0
import { Kysely, PostgresDialect } from "kysely";
import pg from "pg";
import type { Database } from "../core/schema";

/** `maxConnections` caps the pool (pg's default is 10). */
export function createPostgresDb(
  connectionString: string,
  maxConnections?: number,
): Kysely<Database> {
  return new Kysely<Database>({
    dialect: new PostgresDialect({
      pool: new pg.Pool({ connectionString, ...(maxConnections ? { max: maxConnections } : {}) }),
    }),
  });
}
