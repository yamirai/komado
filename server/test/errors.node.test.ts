// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import { createSqliteDb } from "../src/adapters/sqlite";
import { createApp } from "../src/core/app";
import { memoryStorage } from "../src/core/assets/storage";

it("reports a database failure as a 500 problem without internal details", async () => {
  // No migrations: the users table does not exist.
  const db = createSqliteDb(":memory:");
  const app = createApp({
    db,
    verifyIdToken: async () => ({ issuer: "i", subject: "s" }),
    oidc: { issuer: "https://issuer.example.com", clientId: "c" },
    storage: memoryStorage(),
    assetSigningKey: "k",
  });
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
