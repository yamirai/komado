// SPDX-License-Identifier: Apache-2.0
import { PGlite } from "@electric-sql/pglite";
import { Kysely } from "kysely";
import { PGliteDialect } from "kysely-pglite-dialect";
import { describe } from "vitest";
import { createSqliteDb } from "../src/adapters/sqlite";
import type { Database } from "../src/core/schema";
import { meContract } from "./me-contract";

describe("PostgreSQL (PGlite)", () => {
  meContract(() => new Kysely<Database>({ dialect: new PGliteDialect(new PGlite()) }));
});

describe("SQLite (better-sqlite3)", () => {
  meContract(() => createSqliteDb(":memory:"));
});
