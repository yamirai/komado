// SPDX-License-Identifier: Apache-2.0
import { PGlite } from "@electric-sql/pglite";
import { Kysely } from "kysely";
import { PGliteDialect } from "kysely-pglite-dialect";
import { afterAll } from "vitest";
import { createSqliteDb } from "../src/adapters/sqlite";
import type { Database } from "../src/core/schema";
import { runContracts } from "./support/contracts";
import { closePostgres, openPostgres } from "./support/postgres";

runContracts(
  "PostgreSQL (PGlite)",
  () => new Kysely<Database>({ dialect: new PGliteDialect(new PGlite()) }),
);
runContracts("SQLite (better-sqlite3)", () => createSqliteDb(":memory:"));
// The pg driver that self-hosted servers use (spec 6.1, D-067).
runContracts(
  process.env.TEST_DATABASE_URL ? "PostgreSQL (pg, server)" : "PostgreSQL (pg, PGlite socket)",
  openPostgres,
);

afterAll(closePostgres);
