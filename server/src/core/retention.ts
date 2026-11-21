// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { deleteStoredFiles } from "./assets/lifecycle";
import type { AssetStorage } from "./assets/storage";
import { IN_LIST_SIZE } from "./db-limits";
import { deleteQuestions } from "./questions";
import type { Database } from "./schema";
import { isoBefore } from "./time";

export interface RetentionDeps {
  db: Kysely<Database>;
  storage: AssetStorage;
  /**
   * Posts and events are deleted this many days after their last update (spec 6.6: 90 on
   * komado.dev); undefined keeps them without limit (D-088).
   */
  retentionDays: number | undefined;
}

export interface RetentionResult {
  questions: number;
  assets: number;
}

const DAY = 24 * 60 * 60;

/** Batches per drain in one run; a larger backlog continues the next day within platform limits. */
const MAX_BATCHES = 20;

/** Handles IDs in batches until the query finds no more or MAX_BATCHES is reached; returns how many were handled. */
async function drain(select: () => Promise<string[]>, handle: (ids: string[]) => Promise<void>) {
  let total = 0;
  for (
    let batch = 0, ids = await select();
    ids.length > 0 && batch < MAX_BATCHES;
    batch++, ids = await select()
  ) {
    await handle(ids);
    total += ids.length;
  }
  return total;
}

/** Deletes questions not updated since `cutoff` with their files, and older threads and events. */
async function deletePosts(
  db: Kysely<Database>,
  storage: AssetStorage,
  cutoff: string,
  iso: string,
): Promise<RetentionResult> {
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
  await db.deleteFrom("events").where("created_at", "<", cutoff).execute();

  let assets = 0;
  const questions = await drain(
    async () =>
      (
        await db
          .selectFrom("questions")
          .select("id")
          .where("updated_at", "<", cutoff)
          .limit(IN_LIST_SIZE)
          .execute()
      ).map((q) => q.id),
    async (ids) => {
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
      assets += files.length;
    },
  );
  return { questions, assets };
}

/**
 * The daily run (D-088): deletes posts past the retention period, if one is set, with their files,
 * telling the parties so their apps drop them at the next sync (spec 6.6), then everything else
 * that only grows.
 */
export async function runRetention(
  { db, storage, retentionDays }: RetentionDeps,
  now: Date,
): Promise<RetentionResult> {
  const iso = now.toISOString();

  // Bounded deletes first, so they run even when a large backlog of posts stops the run early.
  await db.deleteFrom("sessions").where("refresh_expires_at", "<", iso).execute();
  await db.deleteFrom("invites").where("expires_at", "<", iso).execute();
  const posts =
    retentionDays === undefined
      ? { questions: 0, assets: 0 }
      : await deletePosts(db, storage, isoBefore(now, retentionDays * DAY), iso);

  // Uploads never attached to a question within a day are abandoned.
  const abandoned = await drain(
    async () =>
      (
        await db
          .selectFrom("assets")
          .select("id")
          .where("question_id", "is", null)
          .where("created_at", "<", isoBefore(now, DAY))
          .limit(IN_LIST_SIZE)
          .execute()
      ).map((a) => a.id),
    async (ids) => {
      await deleteStoredFiles(storage, ids);
      await db.deleteFrom("assets").where("id", "in", ids).execute();
    },
  );

  return { questions: posts.questions, assets: posts.assets + abandoned };
}
