// SPDX-License-Identifier: Apache-2.0
import { type Kysely, sql } from "kysely";
import { ProblemError } from "./problem";
import type { Database } from "./schema";
import { isoBefore } from "./time";

/**
 * Default send-rate limits; a server can change them (D-036). Most are counted from stored rows
 * before writing, so a burst of concurrent requests can pass a limit by a few: they curb abuse, not
 * meter it exactly. Searches leave no row, so they are counted in a `request_counts` row that each
 * search increments in one statement, which is exact (D-123).
 */
export const DEFAULT_LIMITS = {
  questionsPerHour: 60,
  questionsPerDay: 600,
  questionsPerSessionPer10Minutes: 20,
  answersPerHour: 300,
  uploadsPerHour: 120,
  /** Invites one user may create in an hour (D-105). */
  invitesPerHour: 30,
  /** Decision searches one user may run in an hour (D-123). */
  searchesPerHour: 120,
  /** Uploads not yet attached to a question that one user may hold (D-100). */
  unattachedUploads: 50,
  /** Bytes one user may declare for uploads in 24 hours (D-100). */
  uploadBytesPerDay: 200 * 1024 * 1024,
  /** Identical questions within this many seconds are merged into the first. */
  duplicateWindowSeconds: 10 * 60,
};

export type Limits = typeof DEFAULT_LIMITS;

const HOUR = 60 * 60;

function rateLimited(seconds: number): ProblemError {
  return new ProblemError(429, "rate_limited", "Too many requests; try again later", undefined, {
    "retry-after": String(seconds),
  });
}

/** Counts the user's questions in the last hour, day and 10 minutes of the session, in one query. */
export async function checkQuestionRate(
  db: Kysely<Database>,
  limits: Limits,
  askerId: string,
  sessionId: string | undefined,
  now: Date,
): Promise<void> {
  const hourAgo = isoBefore(now, HOUR);
  const tenMinutesAgo = isoBefore(now, 10 * 60);
  const counts = await db
    .selectFrom("questions")
    .select([
      sql<number>`sum(case when created_at > ${hourAgo} then 1 else 0 end)`.as("hour"),
      sql<number>`count(*)`.as("day"),
      sql<number>`sum(case when session_id = ${sessionId ?? null} and created_at > ${tenMinutesAgo} then 1 else 0 end)`.as(
        "session",
      ),
    ])
    .where("asker_id", "=", askerId)
    .where("created_at", ">", isoBefore(now, 24 * HOUR))
    .executeTakeFirstOrThrow();
  if (Number(counts.session ?? 0) >= limits.questionsPerSessionPer10Minutes)
    throw rateLimited(10 * 60);
  if (Number(counts.hour ?? 0) >= limits.questionsPerHour) throw rateLimited(HOUR);
  if (Number(counts.day ?? 0) >= limits.questionsPerDay) throw rateLimited(24 * HOUR);
}

/**
 * Rejects the next answer, reply, upload or invite past the hourly limit; answers and replies
 * count together.
 */
export async function checkHourlyRate(
  db: Kysely<Database>,
  what: HourlyRate,
  limit: number,
  userId: string,
  now: Date,
): Promise<void> {
  const n = await countSince(db, what, userId, isoBefore(now, HOUR));
  if (Number(n) >= limit) throw rateLimited(HOUR);
}

type HourlyRate = "answers" | "uploads" | "invites";

async function countSince(
  db: Kysely<Database>,
  what: HourlyRate,
  userId: string,
  since: string,
): Promise<number | null> {
  switch (what) {
    case "answers": {
      const { n } = await db
        .selectNoFrom((eb) =>
          eb(
            eb
              .selectFrom("decisions")
              .select((s) => s.fn.countAll<number>().as("n"))
              .where("decided_by", "=", userId)
              .where("decided_at", ">", since),
            "+",
            eb
              .selectFrom("replies")
              .select((s) => s.fn.countAll<number>().as("n"))
              .where("author_id", "=", userId)
              .where("created_at", ">", since),
          ).as("n"),
        )
        .executeTakeFirstOrThrow();
      return n;
    }
    case "uploads": {
      const { n } = await db
        .selectFrom("assets")
        .select((eb) => eb.fn.countAll<number>().as("n"))
        .where("owner_id", "=", userId)
        .where("created_at", ">", since)
        .executeTakeFirstOrThrow();
      return n;
    }
    case "invites": {
      const { n } = await db
        .selectFrom("invites")
        .select((eb) => eb.fn.countAll<number>().as("n"))
        .where("user_id", "=", userId)
        .where("created_at", ">", since)
        .executeTakeFirstOrThrow();
      return n;
    }
  }
}

/**
 * Bounds what one user keeps in storage, which the hourly count alone does not (D-100): uploads
 * not attached to a question, and the bytes declared in the last 24 hours including this one.
 */
export async function checkUploadQuota(
  db: Kysely<Database>,
  limits: Limits,
  ownerId: string,
  size: number,
  now: Date,
): Promise<void> {
  const dayAgo = isoBefore(now, 24 * HOUR);
  const totals = await db
    .selectFrom("assets")
    .select([
      sql<number>`sum(case when question_id is null then 1 else 0 end)`.as("unattached"),
      sql<number>`sum(case when created_at > ${dayAgo} then size else 0 end)`.as("bytes"),
    ])
    .where("owner_id", "=", ownerId)
    .executeTakeFirstOrThrow();
  if (Number(totals.unattached ?? 0) >= limits.unattachedUploads) throw rateLimited(HOUR);
  if (Number(totals.bytes ?? 0) + size > limits.uploadBytesPerDay) throw rateLimited(24 * HOUR);
}

/**
 * Counts a decision search and rejects it past the hourly limit (D-123). A search leaves no row,
 * so each one adds to the user's count for the current hour, one upsert that holds across Workers
 * isolates; a rejected search counts too.
 */
export async function countSearch(
  db: Kysely<Database>,
  limit: number,
  userId: string,
  now: Date,
): Promise<void> {
  const windowStart = new Date(Math.floor(now.getTime() / (HOUR * 1000)) * HOUR * 1000);
  const { count } = await db
    .insertInto("request_counts")
    .values({ user_id: userId, kind: "search", window_start: windowStart.toISOString(), count: 1 })
    .onConflict((oc) =>
      oc
        .columns(["user_id", "kind", "window_start"])
        .doUpdateSet({ count: sql<number>`request_counts.count + 1` }),
    )
    .returning("count")
    .executeTakeFirstOrThrow();
  if (Number(count) > limit) {
    throw rateLimited(Math.ceil((windowStart.getTime() + HOUR * 1000 - now.getTime()) / 1000));
  }
}
