// SPDX-License-Identifier: Apache-2.0
import { env } from "cloudflare:workers";
import { Kysely } from "kysely";
import { D1Dialect } from "kysely-d1";
import { describe } from "vitest";
import type { Database } from "../src/db/schema";
import { probeContract } from "./probe-contract";

describe("D1", () => {
  probeContract(async () => new Kysely<Database>({ dialect: new D1Dialect({ database: env.DB }) }));
});
