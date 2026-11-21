// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { emitToParties } from "./events";
import { ProblemError, questionNotFound } from "./problem";
import type { Database, QuestionState } from "./schema";

/** Who may move a question from which states to which (spec 4). */
const TRANSITIONS = {
  answer: { from: ["open", "clarifying"], to: "decided", role: "recipient" },
  cancel: { from: ["open", "clarifying"], to: "cancelled", role: "asker" },
  deliver: { from: ["decided"], to: "delivered", role: "asker" },
  // A clarification request puts the question on hold until the asker supplements it (spec 4).
  clarify: { from: ["open"], to: "clarifying", role: "recipient" },
  supplement: { from: ["clarifying"], to: "open", role: "asker" },
  // The recipient hands the question to someone else, who answers it from the start (spec 6.3).
  forward: { from: ["open", "clarifying"], to: "open", role: "recipient" },
} as const satisfies Record<
  string,
  { from: readonly QuestionState[]; to: QuestionState; role: "asker" | "recipient" }
>;

export type Action = keyof typeof TRANSITIONS;

export interface Before {
  card: string;
  state: QuestionState;
  version: number;
  /** Null once the recipient deleted their account (D-060). */
  recipientId: string | null;
}

/** Whether `action` can start from `state`. */
export function allows(action: Action, state: QuestionState): boolean {
  return (TRANSITIONS[action].from as readonly QuestionState[]).includes(state);
}

/**
 * Moves a question for `userId` in one conditional update, so of two concurrent requests only one
 * wins (D-016, D-030). Non-parties get 404, a former recipient who forwarded it 409, other parties
 * in the wrong role 403, and a lost claim 409 with the reason. `version`, when given, must match.
 * Returns the question as it was before.
 */
export async function transition(
  db: Kysely<Database>,
  {
    questionId,
    userId,
    action,
    version,
    now,
    newRecipientId,
  }: {
    questionId: string;
    userId: string;
    action: Action;
    version?: number;
    now: string;
    /** For a forward: the recipient set in the same update that claims the question. */
    newRecipientId?: string;
  },
): Promise<Before> {
  const rule = TRANSITIONS[action];
  const roleColumn = rule.role === "asker" ? "asker_id" : "recipient_id";
  const row = await db
    .selectFrom("questions as q")
    .leftJoin("question_parties as p", (join) =>
      join.onRef("p.question_id", "=", "q.id").on("p.user_id", "=", userId),
    )
    .select(["q.card", "q.state", "q.version", "q.asker_id", "q.recipient_id", "p.role"])
    .where("q.id", "=", questionId)
    .executeTakeFirst();
  if (!row || row.role === null) throw questionNotFound();
  if (row[roleColumn] !== userId) {
    if (rule.role === "recipient" && row.role === "forwarder") {
      throw new ProblemError(409, "forwarded", "The question has been forwarded to someone else");
    }
    throw new ProblemError(403, `not_${rule.role}`, `Only the ${rule.role} can do this`);
  }

  // Without a version from the client, the version just read guards against a concurrent change.
  const expected = version ?? Number(row.version);
  const claimed = await db
    .updateTable("questions")
    .set((eb) => ({
      state: rule.to,
      version: eb("version", "+", 1),
      updated_at: now,
      ...(newRecipientId === undefined ? {} : { recipient_id: newRecipientId }),
    }))
    .where("id", "=", questionId)
    .where(roleColumn, "=", userId)
    .where("state", "in", [...rule.from])
    .where("version", "=", expected)
    .executeTakeFirst();
  if (Number(claimed.numUpdatedRows) === 0) throw await conflict(db, questionId, action);
  await emitToParties(db, questionId, "question", now);
  return { card: row.card, state: row.state, version: expected, recipientId: row.recipient_id };
}

/** Puts a question back as it was, when the write that followed a transition failed (D1 has no transactions). */
export async function undoTransition(
  db: Kysely<Database>,
  questionId: string,
  before: Before,
  now: string,
): Promise<void> {
  await db
    .updateTable("questions")
    .set({
      state: before.state,
      version: before.version,
      recipient_id: before.recipientId,
      updated_at: now,
    })
    .where("id", "=", questionId)
    .where("version", "=", before.version + 1)
    .execute();
  // Clients that already saw the claimed state learn that it was put back.
  await emitToParties(db, questionId, "question", now);
}

/** Why a claim failed: the state no longer allows the action, or only the version moved on. */
async function conflict(
  db: Kysely<Database>,
  questionId: string,
  action: Action,
): Promise<ProblemError> {
  const current = await db
    .selectFrom("questions as q")
    .leftJoin("decisions as d", "d.question_id", "q.id")
    .leftJoin("users as u", "u.id", "d.decided_by")
    .select(["q.state", "u.handle"])
    .where("q.id", "=", questionId)
    .executeTakeFirstOrThrow();
  if (allows(action, current.state)) {
    return new ProblemError(
      409,
      "version_conflict",
      "The question changed; reload it and try again",
    );
  }
  switch (current.state) {
    case "cancelled":
      return new ProblemError(409, "cancelled", "The asker has cancelled the question");
    case "delivered":
      if (action === "deliver") {
        return new ProblemError(
          409,
          "already_delivered",
          "The decision has already reached the session",
        );
      }
    // falls through: for everything but delivery, a delivered question is a decided one
    case "decided":
      return new ProblemError(
        409,
        "already_decided",
        "The question has already been decided",
        current.handle ? `${current.handle} has already decided` : "Already decided",
      );
    default:
      return new ProblemError(409, "not_decided", "The question has not been decided yet");
  }
}
