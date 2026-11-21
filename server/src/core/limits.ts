// SPDX-License-Identifier: Apache-2.0
import { type Kysely, sql } from "kysely";
import { ProblemError } from "./problem";
import type { Database } from "./schema";
import { isoBefore } from "./time";

/**
 * Default send-rate limits; a server can change them (D-036). They are counted from stored rows
 * before writing, so a burst of concurrent requests can pass a limit by a few: they curb abuse, not
 * meter it exactly.
 */
export const DEFAULT_LIMITS = {
  questionsPerHour: 60,
  questionsPerDay: 600,
  questionsPerSessionPer10Minutes: 20,
  answersPerHour: 300,
  uploadsPerHour: 120,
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

/** Rejects the next answer, reply or upload past the hourly limit; answers and replies count together. */
export async function checkHourlyRate(
  db: Kysely<Database>,
  what: "answers" | "uploads",
  limit: number,
  userId: string,
  now: Date,
): Promise<void> {
  const since = isoBefore(now, HOUR);
  const { n } =
    what === "answers"
      ? await db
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
          .executeTakeFirstOrThrow()
      : await db
          .selectFrom("assets")
          .select((eb) => eb.fn.countAll<number>().as("n"))
          .where("owner_id", "=", userId)
          .where("created_at", ">", since)
          .executeTakeFirstOrThrow();
  if (Number(n) >= limit) throw rateLimited(HOUR);
}
