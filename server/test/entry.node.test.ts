// SPDX-License-Identifier: Apache-2.0
import type { AddressInfo } from "node:net";
import { afterAll, beforeAll, expect, it } from "vitest";
import { createSqliteDb } from "../src/adapters/sqlite";
import { memoryStorage } from "../src/core/assets/storage";
import { startNodeServer } from "../src/entry/node";

const db = createSqliteDb(":memory:");
let server: Awaited<ReturnType<typeof startNodeServer>>;
let base: string;

beforeAll(async () => {
  server = await startNodeServer({
    db,
    verifyIdToken: () => Promise.reject(new Error("unused")),
    oidc: { issuer: "https://issuer.example.com", clientId: "c" },
    storage: memoryStorage(),
    assetSigningKey: "k",
    port: 0,
  });
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});

afterAll(async () => {
  await new Promise((resolve) => server.close(resolve));
  await db.destroy();
});

it("applies migrations at start and serves over HTTP", async () => {
  const users = await db.selectFrom("users").select("id").execute();
  expect(users).toEqual([]);

  const missing = await fetch(`${base}/unknown`);
  expect(missing.status).toBe(404);
  expect(missing.headers.get("content-type")).toBe("application/problem+json");
});
