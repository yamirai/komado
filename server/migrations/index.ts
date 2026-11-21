// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import type { Migration } from "kysely/migration";

// Bundled as code because Workers cannot read migration files from disk.
export const migrations: Record<string, Migration> = {
  "0001_probes": {
    async up(db: Kysely<any>) {
      await db.schema
        .createTable("probes")
        .addColumn("id", "text", (c) => c.primaryKey())
        .addColumn("label", "text", (c) => c.notNull())
        .addColumn("created_at", "text", (c) => c.notNull())
        .execute();
    },
  },
};
