// SPDX-License-Identifier: Apache-2.0
import { env } from "cloudflare:workers";
import { describe } from "vitest";
import { createD1Db } from "../src/adapters/d1";
import { probeContract } from "./probe-contract";

describe("D1", () => {
  probeContract(() => createD1Db(env.DB));
});
