// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { assertMayExchange, assertNotBlocked, connectedUserId } from "./connections";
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
  const question = await db
    .selectFrom("questions as q")
    .innerJoin("question_parties as p", (join) =>
      join.onRef("p.question_id", "=", "q.id").on("p.user_id", "=", userId),
    )
    .select(["q.asker_id", "q.recipient_id", "p.role"])
    .where("q.id", "=", questionId)
    .executeTakeFirst();
  // Nothing about the question, not even whether the target is a connection, is told to a non-party,
  // and the role is settled before the target is looked at.
  if (!question) throw questionNotFound();
  if (question.recipient_id !== userId) {
    if (question.role === "forwarder") {
      throw new ProblemError(409, "forwarded", "The question has been forwarded to someone else");
    }
    throw new ProblemError(403, "not_recipient", "Only the recipient can do this");
  }
  // A recipient the asker blocked or disconnected may no longer answer, so may not hand it on either.
  if (question.asker_id) await assertMayExchange(db, questionId, question.asker_id, userId);
  const targetId = await connectedUserId(db, userId, to);
  if (!targetId) {
    throw new ProblemError(
      422,
      "recipient_not_connected",
      "Questions can only be forwarded to a user you are connected with",
    );
  }
  if (targetId === question.asker_id || targetId === userId) {
    throw new ProblemError(
      422,
      "invalid_forward",
      "Forward the question to someone other than its asker or yourself",
    );
  }
  // The asker and the new recipient talk about this question, so neither may have blocked the other.
  if (question.asker_id) await assertNotBlocked(db, question.asker_id, targetId);

  // The target becomes a party before the question is claimed for them, so at no point is the
  // recipient someone who cannot see it; someone it comes back to moves to the end of the history.
  const [earlier, last] = await Promise.all([
    db
      .selectFrom("question_parties")
      .select(["role", "position"])
      .where("question_id", "=", questionId)
      .where("user_id", "=", targetId)
      .executeTakeFirst(),
    db
      .selectFrom("question_parties")
      .select((eb) => eb.fn.max("position").as("position"))
      .where("question_id", "=", questionId)
      .executeTakeFirstOrThrow(),
  ]);
  const position = Number(last.position) + 1;
  if (earlier) {
    await db
      .updateTable("question_parties")
      .set({ role: "recipient", position })
      .where("question_id", "=", questionId)
      .where("user_id", "=", targetId)
      .execute();
  } else {
    await db
      .insertInto("question_parties")
      .values({ question_id: questionId, user_id: targetId, role: "recipient", position })
      .execute();
  }
  const putTargetBack = () =>
    earlier
      ? db
          .updateTable("question_parties")
          .set(earlier)
          .where("question_id", "=", questionId)
          .where("user_id", "=", targetId)
          .execute()
      : db
          .deleteFrom("question_parties")
          .where("question_id", "=", questionId)
          .where("user_id", "=", targetId)
          .execute();

  let before;
  try {
    before = await transition(db, {
      questionId,
      userId,
      action: "forward",
      version,
      now,
      newRecipientId: targetId,
    });
  } catch (error) {
    await putTargetBack();
    throw error;
  }
  try {
    await db
      .updateTable("question_parties")
      .set({ role: "forwarder" })
      .where("question_id", "=", questionId)
      .where("user_id", "=", userId)
      .execute();
  } catch (error) {
    await undoTransition(db, questionId, before, now);
    await putTargetBack();
    throw error;
  }
}
