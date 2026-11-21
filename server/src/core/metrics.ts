// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import type { Schemas } from "./contract";
import { IN_LIST_SIZE } from "./db-limits";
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
  const decidedAt = new Map<string, string>();
  const clarified = new Set<string>();
  for (const chunk of chunks(ids)) {
    for (const d of await db
      .selectFrom("decisions")
      .select(["question_id", "decided_at"])
      .where("question_id", "in", chunk)
      .execute()) {
      decidedAt.set(d.question_id, d.decided_at);
    }
    for (const r of await db
      .selectFrom("replies")
      .select("question_id")
      .where("question_id", "in", chunk)
      .where("kind", "=", "clarification")
      .execute()) {
      clarified.add(r.question_id);
    }
  }
  // Later questions in the same threads, wherever they fall, show which ones were resent.
  const threads = [...new Set(asked.map((q) => q.thread_id))];
  const sameThread: { thread_id: string; asker_id: string | null; created_at: string }[] = [];
  for (const chunk of chunks(threads)) {
    sameThread.push(
      ...(await db
        .selectFrom("questions")
        .select(["thread_id", "asker_id", "created_at"])
        .where("thread_id", "in", chunk)
        .execute()),
    );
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
    const followedUndecided = sameThread.some(
      (other) =>
        other.thread_id === question.thread_id &&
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

function chunks<T>(items: T[]): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < items.length; i += IN_LIST_SIZE) out.push(items.slice(i, i + IN_LIST_SIZE));
  return out;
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
