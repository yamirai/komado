// SPDX-License-Identifier: Apache-2.0
import { env } from "cloudflare:workers";
import { describe } from "vitest";
import { createD1Db } from "../src/adapters/d1";
import { authContract } from "./auth-contract";

describe("D1", () => {
  authContract(() => createD1Db(env.DB));
});
