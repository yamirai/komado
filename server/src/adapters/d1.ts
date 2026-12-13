// SPDX-License-Identifier: Apache-2.0
import {
  type DatabaseIntrospector,
  Kysely,
  type KyselyPlugin,
  OperationNodeTransformer,
  type QueryId,
  QueryNode,
  type SelectQueryNode,
  SqliteIntrospector,
  TableNode,
  sql,
} from "kysely";
import { D1Dialect } from "kysely-d1";
import type { Database } from "../core/schema";

export function createD1Db(database: D1Database): Kysely<Database> {
  return new Kysely<Database>({ dialect: new KomadoD1Dialect({ database }) });
}

// A real D1 database holds Cloudflare's internal tables (such as `_cf_KV`) and refuses to read
// their columns with SQLITE_AUTH. Kysely's SqliteIntrospector reads the columns of every table in
// `sqlite_master`, so the Migrator fails on its first check for its own table. D1 checks each
// pragma when it runs, so leaving those tables out of what the introspector reads is enough.
class KomadoD1Dialect extends D1Dialect {
  override createIntrospector(db: Kysely<unknown>): DatabaseIntrospector {
    return new SqliteIntrospector(db.withPlugin(skipInternalTables));
  }
}

class InternalTableFilter extends OperationNodeTransformer {
  protected override transformSelectQuery(
    node: SelectQueryNode,
    queryId?: QueryId,
  ): SelectQueryNode {
    const query = super.transformSelectQuery(node, queryId);
    const readsCatalog = query.from?.froms.some(
      (from) => TableNode.is(from) && from.table.identifier.name === "sqlite_master",
    );
    return readsCatalog
      ? QueryNode.cloneWithWhere(query, sql`substr(name, 1, 4) != '_cf_'`.toOperationNode())
      : query;
  }
}

const internalTableFilter = new InternalTableFilter();

const skipInternalTables: KyselyPlugin = {
  transformQuery: ({ node, queryId }) => internalTableFilter.transformNode(node, queryId),
  transformResult: async ({ result }) => result,
};
