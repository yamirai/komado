// SPDX-License-Identifier: Apache-2.0
// Prints the spec 10 metrics for a period as JSON, from the database the Node server uses (D-076):
//   node server/src/entry/metrics.ts [since] [until]   (ISO dates; the last 30 days by default)
import { aggregateMetrics } from "../core/metrics";
import { dbFromEnv } from "./database";

if (import.meta.main) {
  const until = process.argv[3] ?? new Date().toISOString();
  const since =
    process.argv[2] ?? new Date(Date.parse(until) - 30 * 24 * 60 * 60 * 1000).toISOString();
  const db = dbFromEnv(process.env);
  console.log(JSON.stringify(await aggregateMetrics(db, since, until), null, 2));
  await db.destroy();
}
