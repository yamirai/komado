// SPDX-License-Identifier: Apache-2.0
import type { AddressInfo } from "node:net";
import { afterAll, beforeAll, expect, it } from "vitest";
import { createSqliteDb } from "../src/adapters/sqlite";
import { startNodeServer } from "../src/entry/node";

const db = createSqliteDb(":memory:");
let server: Awaited<ReturnType<typeof startNodeServer>>;
let base: string;

beforeAll(async () => {
  server = await startNodeServer({ db, port: 0 });
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});

afterAll(async () => {
  await new Promise((resolve) => server.close(resolve));
  await db.destroy();
});

it("applies migrations at start and serves over HTTP", async () => {
  const created = await fetch(`${base}/probes`, {
    method: "POST",
    body: JSON.stringify({ id: "n1", label: "node" }),
    headers: { "content-type": "application/json" },
  });
  expect(created.status).toBe(201);

  const missing = await fetch(`${base}/unknown`);
  expect(missing.status).toBe(404);
  expect(missing.headers.get("content-type")).toBe("application/problem+json");
});
