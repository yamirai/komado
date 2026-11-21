// SPDX-License-Identifier: Apache-2.0
import { PGlite } from "@electric-sql/pglite";
import { Kysely } from "kysely";
import { PGliteDialect } from "kysely-pglite-dialect";
import { describe } from "vitest";
import { createSqliteDb } from "../src/adapters/sqlite";
import type { Database } from "../src/core/schema";
import { probeContract } from "./probe-contract";

describe("PostgreSQL (PGlite)", () => {
  probeContract(() => new Kysely<Database>({ dialect: new PGliteDialect(new PGlite()) }));
});

describe("SQLite (better-sqlite3)", () => {
  probeContract(() => createSqliteDb(":memory:"));
});
