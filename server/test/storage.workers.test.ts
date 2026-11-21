// SPDX-License-Identifier: Apache-2.0
import { env } from "cloudflare:workers";
import { expect, it } from "vitest";
import { r2Storage } from "../src/adapters/r2";

it("stores, reads and deletes files in R2", async () => {
  const storage = r2Storage(env.ASSETS);
  await storage.put("assets/a", new Uint8Array([1, 2, 3]));
  expect(new Uint8Array((await storage.get("assets/a"))!)).toEqual(new Uint8Array([1, 2, 3]));
  await storage.delete("assets/a");
  expect(await storage.get("assets/a")).toBeUndefined();
});
