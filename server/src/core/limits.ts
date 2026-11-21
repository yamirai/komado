// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { ProblemError } from "./problem";
import type { Database } from "./schema";

/** Default send-rate limits; a server can change them (D-036). */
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

const since = (now: Date, seconds: number) =>
  new Date(now.getTime() - seconds * 1000).toISOString();

function rateLimited(seconds: number): ProblemError {
  return new ProblemError(429, "rate_limited", "Too many requests; try again later", undefined, {
    "retry-after": String(seconds),
  });
}

/** Counts what the user (and session) created recently and rejects the next one past a limit. */
export async function checkQuestionRate(
  db: Kysely<Database>,
  limits: Limits,
  askerId: string,
  sessionId: string | undefined,
  now: Date,
): Promise<void> {
  const count = (query: ReturnType<typeof db.selectFrom<"questions">>) =>
    query
      .select((eb) => eb.fn.countAll<number>().as("n"))
      .executeTakeFirstOrThrow()
      .then((row) => Number(row.n));
  const mine = db.selectFrom("questions").where("asker_id", "=", askerId);
  const [hour, day, session] = await Promise.all([
    count(mine.where("created_at", ">", since(now, HOUR))),
    count(mine.where("created_at", ">", since(now, 24 * HOUR))),
    sessionId === undefined
      ? 0
      : count(
          mine.where("session_id", "=", sessionId).where("created_at", ">", since(now, 10 * 60)),
        ),
  ]);
  if (session >= limits.questionsPerSessionPer10Minutes) throw rateLimited(10 * 60);
  if (hour >= limits.questionsPerHour) throw rateLimited(HOUR);
  if (day >= limits.questionsPerDay) throw rateLimited(24 * HOUR);
}

export async function checkAnswerRate(
  db: Kysely<Database>,
  limits: Limits,
  userId: string,
  now: Date,
): Promise<void> {
  const { n } = await db
    .selectFrom("decisions")
    .select((eb) => eb.fn.countAll<number>().as("n"))
    .where("decided_by", "=", userId)
    .where("decided_at", ">", since(now, HOUR))
    .executeTakeFirstOrThrow();
  if (Number(n) >= limits.answersPerHour) throw rateLimited(HOUR);
}

export async function checkUploadRate(
  db: Kysely<Database>,
  limits: Limits,
  ownerId: string,
  now: Date,
): Promise<void> {
  const { n } = await db
    .selectFrom("assets")
    .select((eb) => eb.fn.countAll<number>().as("n"))
    .where("owner_id", "=", ownerId)
    .where("created_at", ">", since(now, HOUR))
    .executeTakeFirstOrThrow();
  if (Number(n) >= limits.uploadsPerHour) throw rateLimited(HOUR);
}
