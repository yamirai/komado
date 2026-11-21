// SPDX-License-Identifier: Apache-2.0
import { PGlite } from "@electric-sql/pglite";
import { Kysely } from "kysely";
import { PGliteDialect } from "kysely-pglite-dialect";
import { describe } from "vitest";
import type { Database } from "../src/db/schema";
import { probeContract } from "./probe-contract";

describe("PostgreSQL (PGlite)", () => {
  probeContract(async () => new Kysely<Database>({ dialect: new PGliteDialect(new PGlite()) }));
});
