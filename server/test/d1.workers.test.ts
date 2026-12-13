// SPDX-License-Identifier: Apache-2.0
import { env } from "cloudflare:workers";
import { expect, it } from "vitest";
import { createD1Db } from "../src/adapters/d1";
import { migrateToLatest } from "../src/adapters/migrate";

// A real D1 database always holds Cloudflare's internal table `_cf_KV` and refuses to read its
// columns with SQLITE_AUTH. Local D1 refuses the same read but cannot create such a table, so the
// catalog is rewritten to list one.
function withInternalTable(database: D1Database): D1Database {
  const catalog = `(select type, name, sql from sqlite_master union all select 'table', '_cf_KV', null) as "sqlite_master"`;
  return new Proxy(database, {
    get(target, key) {
      if (key === "prepare") {
        return (query: string) => target.prepare(query.replaceAll('"sqlite_master"', catalog));
      }
      const value: unknown = Reflect.get(target, key);
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
}

it("migrates a D1 database that holds Cloudflare's internal tables", async () => {
  const database = withInternalTable(env.DB);
  const internal = await database
    .prepare(`select name from "sqlite_master" where name = '_cf_KV'`)
    .first();
  expect(internal).toEqual({ name: "_cf_KV" });
  const db = createD1Db(database);
  await migrateToLatest(db);
  const tables = await db.introspection.getTables();
  const names = tables.map((table) => table.name);
  expect(names).not.toContain("_cf_KV");
  expect(names).not.toContain("kysely_migration");
  expect(tables.find((table) => table.name === "users")?.columns.map((c) => c.name)).toContain(
    "handle",
  );
  const withKysely = await db.introspection.getTables({ withInternalKyselyTables: true });
  expect(withKysely.map((table) => table.name)).toContain("kysely_migration");
});
