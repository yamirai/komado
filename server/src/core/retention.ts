// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { deleteStoredFiles } from "./assets/lifecycle";
import type { AssetStorage } from "./assets/storage";
import { deleteQuestions } from "./questions";
import type { Database } from "./schema";

export interface RetentionDeps {
  db: Kysely<Database>;
  storage: AssetStorage;
  /** Posts are deleted this many days after their last update (spec 6.6: at most 90 on komado.dev). */
  retentionDays: number;
}

export interface RetentionResult {
  questions: number;
  assets: number;
}

/** D1 binds at most 100 values per statement. */
const CHUNK = 50;
const DAY = 24 * 60 * 60 * 1000;

/**
 * The daily run (D-066): deletes posts past the retention period with their files, telling the
 * parties so their apps drop them at the next sync (spec 6.6), then everything else that only grows.
 */
export async function runRetention(
  { db, storage, retentionDays }: RetentionDeps,
  now: Date,
): Promise<RetentionResult> {
  const cutoff = new Date(now.getTime() - retentionDays * DAY).toISOString();
  const iso = now.toISOString();
  let questions = 0;
  let assets = 0;

  for (;;) {
    const ids = (
      await db
        .selectFrom("questions")
        .select("id")
        .where("updated_at", "<", cutoff)
        .limit(CHUNK)
        .execute()
    ).map((q) => q.id);
    if (ids.length === 0) break;
    const files = await db
      .selectFrom("assets")
      .select("id")
      .where("question_id", "in", ids)
      .execute();
    // Files first: their rows go with the questions, and the next run must still find them.
    await deleteStoredFiles(
      storage,
      files.map((f) => f.id),
    );
    await deleteQuestions(db, ids, null, iso);
    questions += ids.length;
    assets += files.length;
  }

  // Uploads never attached to a question within a day are abandoned.
  for (;;) {
    const ids = (
      await db
        .selectFrom("assets")
        .select("id")
        .where("question_id", "is", null)
        .where("created_at", "<", new Date(now.getTime() - DAY).toISOString())
        .limit(CHUNK)
        .execute()
    ).map((a) => a.id);
    if (ids.length === 0) break;
    await deleteStoredFiles(storage, ids);
    await db.deleteFrom("assets").where("id", "in", ids).execute();
    assets += ids.length;
  }

  await db
    .deleteFrom("threads")
    .where("updated_at", "<", cutoff)
    .where(({ not, exists, selectFrom }) =>
      not(
        exists(
          selectFrom("questions")
            .select("questions.id")
            .whereRef("questions.thread_id", "=", "threads.id"),
        ),
      ),
    )
    .execute();
  await db.deleteFrom("sessions").where("refresh_expires_at", "<", iso).execute();
  await db.deleteFrom("invites").where("expires_at", "<", iso).execute();
  await db.deleteFrom("events").where("created_at", "<", cutoff).execute();
  return { questions, assets };
}
