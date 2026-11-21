// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { assertNotBlocked, connectedUserId } from "./connections";
import { emitToParties } from "./events";
import { ProblemError, questionNotFound } from "./problem";
import type { Database } from "./schema";
import { transition, undoTransition } from "./transitions";

/**
 * Hands a question from its recipient to someone the recipient is connected to (spec 4, 6.3). The
 * new recipient answers it from the start; the former one stays a party as a forwarder, and the
 * forwarding history is the parties' order (D-064).
 */
export async function forwardQuestion(
  db: Kysely<Database>,
  {
    questionId,
    userId,
    to,
    version,
    now,
  }: { questionId: string; userId: string; to: string; version: number; now: string },
): Promise<void> {
  // Nothing about the question, not even whether the target is a connection, is told to a non-party.
  const party = await db
    .selectFrom("question_parties")
    .select("role")
    .where("question_id", "=", questionId)
    .where("user_id", "=", userId)
    .executeTakeFirst();
  if (!party) throw questionNotFound();
  const targetId = await connectedUserId(db, userId, to);
  if (!targetId) {
    throw new ProblemError(
      422,
      "recipient_not_connected",
      "Questions can only be forwarded to a user you are connected with",
    );
  }
  const question = await db
    .selectFrom("questions")
    .select("asker_id")
    .where("id", "=", questionId)
    .executeTakeFirst();
  if (question && (targetId === question.asker_id || targetId === userId)) {
    throw new ProblemError(
      422,
      "invalid_forward",
      "Forward the question to someone other than its asker or yourself",
    );
  }
  // The asker and the new recipient talk about this question, so neither may have blocked the other.
  if (question) await assertNotBlocked(db, question.asker_id, targetId);

  const before = await transition(db, {
    questionId,
    userId,
    action: "forward",
    version,
    now,
    newRecipientId: targetId,
  });
  try {
    await db
      .updateTable("question_parties")
      .set({ role: "forwarder" })
      .where("question_id", "=", questionId)
      .where("user_id", "=", userId)
      .execute();
    const last = await db
      .selectFrom("question_parties")
      .select((eb) => eb.fn.max("position").as("position"))
      .where("question_id", "=", questionId)
      .executeTakeFirstOrThrow();
    // Someone it comes back to keeps their place in the history and becomes the recipient again.
    await db
      .deleteFrom("question_parties")
      .where("question_id", "=", questionId)
      .where("user_id", "=", targetId)
      .execute();
    await db
      .insertInto("question_parties")
      .values({
        question_id: questionId,
        user_id: targetId,
        role: "recipient",
        position: Number(last.position) + 1,
      })
      .execute();
  } catch (error) {
    await db
      .updateTable("question_parties")
      .set({ role: "recipient" })
      .where("question_id", "=", questionId)
      .where("user_id", "=", userId)
      .execute();
    await undoTransition(db, questionId, before, now);
    throw error;
  }
  // The new recipient is a party only now, so the change is announced again for them.
  await emitToParties(db, questionId, "question", now);
}
