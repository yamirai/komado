// SPDX-License-Identifier: Apache-2.0
import { Kysely } from "kysely";
import { D1Dialect } from "kysely-d1";
import type { Database } from "../core/schema";

export function createD1Db(database: D1Database): Kysely<Database> {
  return new Kysely<Database>({ dialect: new D1Dialect({ database }) });
}
