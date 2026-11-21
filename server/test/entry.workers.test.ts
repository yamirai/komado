// SPDX-License-Identifier: Apache-2.0
import { exports } from "cloudflare:workers";
import { expect, it } from "vitest";

it("serves the API from the Workers entry with problem responses", async () => {
  const response = await exports.default.fetch("https://komado.test/unknown");
  expect(response.status).toBe(404);
  expect(response.headers.get("content-type")).toBe("application/problem+json");
  expect(await response.json()).toMatchObject({ code: "not_found" });
});
