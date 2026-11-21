// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { assertMayExchange } from "./connections";
import type { Schemas } from "./contract";
import { emitToParties } from "./events";
import { newId } from "./ids";
import { checkHourlyRate, type Limits } from "./limits";
import { rejectSecrets } from "./secrets";
import { ProblemError } from "./problem";
import type { Database } from "./schema";
import { allows, transition, undoTransition } from "./transitions";

type AnswerRequest = Schemas["AnswerRequest"];
type QuestionCard = Schemas["QuestionCard"];

const invalidAnswer = (detail: string) =>
  new ProblemError(422, "invalid_answer", "The answer does not fit the question", detail);

/** What each kind of question needs in its answer (spec 5, 7.2). */
function checkAnswer(card: QuestionCard, answer: AnswerRequest): void {
  if (card.kind === "choice") {
    if (answer.done !== undefined)
      throw invalidAnswer("A choice question is answered with an option");
    if (!card.options?.some((o) => o.id === answer.optionId)) {
      throw invalidAnswer("Choose one of the question's options");
    }
  } else if (card.kind === "task") {
    if (answer.optionId !== undefined || answer.done !== true) {
      throw invalidAnswer("A task request is answered with done: true");
    }
  } else if (answer.optionId !== undefined || answer.done !== undefined || !answer.note) {
    throw invalidAnswer("An open question is answered with a note");
  }
}

/**
 * Records the recipient's answer as the decision: the transition claims the question (first answer
 * wins, D-016), then the decision log gets the card as of the decision (D-015).
 */
export async function answerQuestion(
  db: Kysely<Database>,
  {
    questionId,
    userId,
    answer,
    now: clock,
    limits,
  }: { questionId: string; userId: string; answer: AnswerRequest; now: Date; limits: Limits },
): Promise<void> {
  const now = clock.toISOString();
  const current = await db
    .selectFrom("questions")
    .select(["card", "state", "asker_id"])
    .where("id", "=", questionId)
    .where("recipient_id", "=", userId)
    .executeTakeFirst();
  // Checked only while the question can still be answered, so a stale answer reports the conflict
  // (spec 4) and an invalid one leaves the question as it was.
  if (current && allows("answer", current.state)) {
    if (current.asker_id) await assertMayExchange(db, questionId, current.asker_id, userId);
    checkAnswer(JSON.parse(current.card) as QuestionCard, answer);
    rejectSecrets(answer.note);
    await checkHourlyRate(db, "answers", limits.answersPerHour, userId, clock);
  }

  const before = await transition(db, {
    questionId,
    userId,
    action: "answer",
    version: answer.version,
    now,
  });
  try {
    await db
      .insertInto("decisions")
      .values({
        id: newId("dec"),
        question_id: questionId,
        card: before.card,
        option_id: answer.optionId ?? null,
        done: answer.done === undefined ? null : answer.done ? 1 : 0,
        note: answer.note ?? null,
        via: answer.via,
        decided_by: userId,
        decided_at: now,
      })
      .execute();
  } catch (error) {
    await undoTransition(db, questionId, before, now);
    throw error;
  }
  await emitToParties(db, questionId, "decision", now);
}
