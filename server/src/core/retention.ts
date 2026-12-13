// SPDX-License-Identifier: Apache-2.0
import { type Kysely, sql } from "kysely";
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

/** The time before which posts and events are deleted, also the age at which a /sync cursor expires (D-133). */
export function retentionCutoff(now: Date, retentionDays: number): string {
  return isoBefore(now, retentionDays * DAY);
}

/**
 * Events a sync without a cursor still needs: the latest one, for each user, of every question,
 * decision and reply that still exists (D-136). The key is what the entity ID of the event names.
 */
const ENTITY_EVENTS = [
  { type: "question", table: "questions", key: "id" },
  { type: "decision", table: "decisions", key: "question_id" },
  { type: "reply", table: "replies", key: "id" },
] as const;

/**
 * Deletes events older than the cutoff that no sync needs any more. Connections come from
 * GET /v1/connections and deletions are news only within the period, so those go by age alone.
 */
async function deleteOldEvents(db: Kysely<Database>, cutoff: string): Promise<void> {
  await db
    .deleteFrom("events")
    .where("created_at", "<", cutoff)
    .where(
      "type",
      "not in",
      ENTITY_EVENTS.map((e) => e.type),
    )
    .execute();
  for (const { type, table, key } of ENTITY_EVENTS) {
    await db
      .deleteFrom("events")
      .where("created_at", "<", cutoff)
      .where("type", "=", type)
      .where(({ or, not, exists, selectFrom }) =>
        or([
          not(
            exists(
              selectFrom(table)
                .select(sql.lit(1).as("found"))
                .where(sql.ref(`${table}.${key}`), "=", sql.ref("events.entity_id")),
            ),
          ),
          exists(
            selectFrom("events as newer")
              .select("newer.seq")
              .whereRef("newer.user_id", "=", "events.user_id")
              .whereRef("newer.type", "=", "events.type")
              .whereRef("newer.entity_id", "=", "events.entity_id")
              .whereRef("newer.seq", ">", "events.seq"),
          ),
        ]),
      )
      .execute();
  }
}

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
  let questions = 0;
  let assets = 0;

  // Bounded deletes first, so they run even when a large backlog of posts stops the run early.
  await db.deleteFrom("sessions").where("refresh_expires_at", "<", iso).execute();
  await db.deleteFrom("invites").where("expires_at", "<", iso).execute();
  await db.deleteFrom("request_counts").where("window_start", "<", isoBefore(now, DAY)).execute();
  if (retentionDays !== undefined) {
    const cutoff = retentionCutoff(now, retentionDays);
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

    questions = await drain(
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
    // After the questions, so the events of those just deleted go too.
    await deleteOldEvents(db, cutoff);
  }

  // Uploads never attached to a question within a day are abandoned.
  assets += await drain(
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

  return { questions, assets };
}
