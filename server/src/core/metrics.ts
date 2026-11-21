// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import type { Schemas } from "./contract";
import { inListChunks } from "./db-limits";
import type { Database } from "./schema";

type Urgency = Schemas["Urgency"];
const URGENCIES: Urgency[] = ["blocking", "soon", "whenever"];

export interface Metrics {
  since: string;
  until: string;
  questions: number;
  /** Minutes from asking to the decision, per urgency, over the decided questions. */
  timeToDecision: Record<
    Urgency,
    { decided: number; medianMinutes: number | null; p90Minutes: number | null }
  >;
  /** Shares of the questions asked in the period; null when there were none to divide by. */
  clarificationShare: number | null;
  /** Of the decided questions, those whose decision reached the asking session. */
  deliveredShare: number | null;
  cancelledShare: number | null;
  resentShare: number | null;
}

/**
 * What spec 10 asks to measure, for questions asked in [since, until), from the data the server
 * already keeps (D-076). Only counts, shares and durations come out, never IDs or users.
 */
export async function aggregateMetrics(
  db: Kysely<Database>,
  since: string,
  until: string,
): Promise<Metrics> {
  const asked = await db
    .selectFrom("questions")
    .select(["id", "thread_id", "asker_id", "card", "state", "created_at"])
    .where("created_at", ">=", since)
    .where("created_at", "<", until)
    .execute();
  const ids = asked.map((q) => q.id);
  const threads = [...new Set(asked.map((q) => q.thread_id))];
  // Independent reads run together; later questions in the same threads, wherever they fall in
  // time, show which ones were resent.
  const [decisions, clarifications, sameThread] = await Promise.all([
    Promise.all(
      inListChunks(ids).map((chunk) =>
        db
          .selectFrom("decisions")
          .select(["question_id", "decided_at"])
          .where("question_id", "in", chunk)
          .execute(),
      ),
    ),
    Promise.all(
      inListChunks(ids).map((chunk) =>
        db
          .selectFrom("replies")
          .select("question_id")
          .where("question_id", "in", chunk)
          .where("kind", "=", "clarification")
          .execute(),
      ),
    ),
    Promise.all(
      inListChunks(threads).map((chunk) =>
        db
          .selectFrom("questions")
          .select(["thread_id", "asker_id", "created_at"])
          .where("thread_id", "in", chunk)
          .execute(),
      ),
    ),
  ]);
  const decidedAt = new Map(decisions.flat().map((d) => [d.question_id, d.decided_at]));
  const clarified = new Set(clarifications.flat().map((r) => r.question_id));
  const byThread = new Map<string, { asker_id: string | null; created_at: string }[]>();
  for (const other of sameThread.flat()) {
    byThread.set(other.thread_id, [...(byThread.get(other.thread_id) ?? []), other]);
  }

  const minutes: Record<Urgency, number[]> = { blocking: [], soon: [], whenever: [] };
  let delivered = 0;
  let cancelled = 0;
  let resent = 0;
  for (const question of asked) {
    const decided = decidedAt.get(question.id);
    if (decided) {
      const urgency = (JSON.parse(question.card) as Schemas["QuestionCard"]).urgency;
      minutes[urgency].push((Date.parse(decided) - Date.parse(question.created_at)) / 60_000);
      if (question.state === "delivered") delivered += 1;
    }
    if (question.state === "cancelled") cancelled += 1;
    const followedUndecided = (byThread.get(question.thread_id) ?? []).some(
      (other) =>
        other.asker_id === question.asker_id &&
        other.created_at > question.created_at &&
        (decided === undefined || decided > other.created_at),
    );
    if (followedUndecided) resent += 1;
  }

  const decidedCount = decidedAt.size;
  return {
    since,
    until,
    questions: asked.length,
    timeToDecision: Object.fromEntries(
      URGENCIES.map((u) => [
        u,
        {
          decided: minutes[u].length,
          medianMinutes: percentile(minutes[u], 0.5),
          p90Minutes: percentile(minutes[u], 0.9),
        },
      ]),
    ) as Metrics["timeToDecision"],
    clarificationShare: share(clarified.size, asked.length),
    deliveredShare: share(delivered, decidedCount),
    cancelledShare: share(cancelled, asked.length),
    resentShare: share(resent, asked.length),
  };
}

function share(part: number, whole: number): number | null {
  return whole === 0 ? null : Math.round((part / whole) * 1000) / 1000;
}

/** Nearest-rank percentile, rounded to a tenth of a minute. */
function percentile(values: number[], p: number): number | null {
  if (values.length === 0) return null;
  const sorted = [...values].sort((a, b) => a - b);
  const value = sorted[Math.min(sorted.length - 1, Math.ceil(p * sorted.length) - 1)]!;
  return Math.round(value * 10) / 10;
}
