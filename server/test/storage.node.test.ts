// SPDX-License-Identifier: Apache-2.0
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterAll, expect, it } from "vitest";
import { fileStorage } from "../src/adapters/fs-storage";

const dirs: string[] = [];
afterAll(async () => {
  for (const dir of dirs) await rm(dir, { recursive: true, force: true });
});

it("stores, reads and deletes files on disk", async () => {
  const dir = await mkdtemp(join(tmpdir(), "komado-assets-"));
  dirs.push(dir);
  const storage = fileStorage(dir);
  await storage.put("assets/a", new Uint8Array([1, 2, 3]));
  expect(new Uint8Array((await storage.get("assets/a"))!)).toEqual(new Uint8Array([1, 2, 3]));
  await storage.delete("assets/a");
  expect(await storage.get("assets/a")).toBeUndefined();
});
