// SPDX-License-Identifier: Apache-2.0
// Prints the spec 10 metrics for a period as JSON, from the database the Node server uses (D-077):
//   pnpm --dir server metrics [since] [until]   (dates or times; the last 30 days by default)
import { aggregateMetrics } from "../core/metrics";
import { dbFromEnv } from "./database";

/** An argument as the ISO time stored rows are compared with, or the default. */
function time(argument: string | undefined, fallback: Date): string {
  if (argument === undefined) return fallback.toISOString();
  const parsed = new Date(argument);
  if (Number.isNaN(parsed.getTime())) {
    console.error(`Not a date or time: ${argument}`);
    process.exit(2);
  }
  return parsed.toISOString();
}

if (import.meta.main) {
  const until = time(process.argv[3], new Date());
  const since = time(process.argv[2], new Date(Date.parse(until) - 30 * 24 * 60 * 60 * 1000));
  const db = dbFromEnv(process.env);
  console.log(JSON.stringify(await aggregateMetrics(db, since, until), null, 2));
  await db.destroy();
}
