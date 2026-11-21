// SPDX-License-Identifier: Apache-2.0
import { PGlite } from "@electric-sql/pglite";
import { Kysely } from "kysely";
import { PGliteDialect } from "kysely-pglite-dialect";
import { createSqliteDb } from "../src/adapters/sqlite";
import type { Database } from "../src/core/schema";
import { runContracts } from "./support/contracts";

runContracts(
  "PostgreSQL (PGlite)",
  () => new Kysely<Database>({ dialect: new PGliteDialect(new PGlite()) }),
);
runContracts("SQLite (better-sqlite3)", () => createSqliteDb(":memory:"));
