// SPDX-License-Identifier: Apache-2.0
import { PGlite } from "@electric-sql/pglite";
import { Kysely } from "kysely";
import { PGliteDialect } from "kysely-pglite-dialect";
import { describe, expect, it } from "vitest";
import { createSqliteDb } from "../src/adapters/sqlite";
import { createApp } from "../src/core/app";
import type { Database } from "../src/core/schema";
import { authContract } from "./auth-contract";

describe("PostgreSQL (PGlite)", () => {
  authContract(() => new Kysely<Database>({ dialect: new PGliteDialect(new PGlite()) }));
});

describe("SQLite (better-sqlite3)", () => {
  authContract(() => createSqliteDb(":memory:"));
});

it("reports a database failure as a 500 problem without internal details", async () => {
  // No migrations: the users table does not exist.
  const db = createSqliteDb(":memory:");
  const app = createApp({ db, verifyIdToken: async () => ({ issuer: "i", subject: "s" }) });
  const response = await app.request("/v1/auth/token", {
    method: "POST",
    body: JSON.stringify({ idToken: "t" }),
    headers: { "content-type": "application/json" },
  });
  expect(response.status).toBe(500);
  expect(response.headers.get("content-type")).toBe("application/problem+json");
  expect(await response.json()).toEqual({
    type: "about:blank",
    title: "Internal error",
    status: 500,
    code: "internal",
  });
  await db.destroy();
});
