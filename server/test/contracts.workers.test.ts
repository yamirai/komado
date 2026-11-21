// SPDX-License-Identifier: Apache-2.0
import { env } from "cloudflare:workers";
import { createD1Db } from "../src/adapters/d1";
import { runContracts } from "./support/contracts";

runContracts("D1", () => createD1Db(env.DB));
