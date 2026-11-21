// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import type { Schemas } from "./contract";
import { newId } from "./ids";
import { ProblemError } from "./problem";
import { isParty } from "./questions";
import type { Database } from "./schema";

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
 * Records the recipient's answer as the decision. Only the first answer for the current version
 * wins (D-016, D-030): one conditional update claims the question, then the decision log gets the
 * card as of the decision (D-015). Returns the decision ID.
 */
export async function answerQuestion(
  db: Kysely<Database>,
  questionId: string,
  userId: string,
  answer: AnswerRequest,
  now: string,
): Promise<string> {
  const question = await db
    .selectFrom("questions")
    .select(["card", "state", "version", "asker_id", "recipient_id", "forwarded_from"])
    .where("id", "=", questionId)
    .executeTakeFirst();
  if (!question || !isParty(question, userId)) {
    throw new ProblemError(404, "question_not_found", "No such question");
  }
  if (question.recipient_id !== userId) {
    throw new ProblemError(403, "not_recipient", "Only the recipient can answer this question");
  }
  const card = JSON.parse(question.card) as QuestionCard;
  checkAnswer(card, answer);

  const claimed = await db
    .updateTable("questions")
    .set({ state: "decided", version: answer.version + 1, updated_at: now })
    .where("id", "=", questionId)
    .where("recipient_id", "=", userId)
    .where("version", "=", answer.version)
    .where("state", "in", ["open", "clarifying"])
    .executeTakeFirst();
  if (Number(claimed.numUpdatedRows) === 0) {
    throw await conflict(db, questionId);
  }

  const id = newId("dec");
  try {
    await db
      .insertInto("decisions")
      .values({
        id,
        question_id: questionId,
        card: question.card,
        option_id: answer.optionId ?? null,
        done: answer.done === undefined ? null : answer.done ? 1 : 0,
        note: answer.note ?? null,
        via: answer.via,
        decided_by: userId,
        decided_at: now,
      })
      .execute();
  } catch (error) {
    // D1 has no transactions: undo the claim so the question can be answered again.
    await db
      .updateTable("questions")
      .set({ state: question.state, version: answer.version, updated_at: now })
      .where("id", "=", questionId)
      .where("version", "=", answer.version + 1)
      .execute();
    throw error;
  }
  return id;
}

/** Why a claim failed: already decided (and by whom), cancelled, or answered against an old version. */
async function conflict(db: Kysely<Database>, questionId: string): Promise<ProblemError> {
  const current = await db
    .selectFrom("questions as q")
    .leftJoin("decisions as d", "d.question_id", "q.id")
    .leftJoin("users as u", "u.id", "d.decided_by")
    .select(["q.state", "u.handle"])
    .where("q.id", "=", questionId)
    .executeTakeFirstOrThrow();
  if (current.state === "decided" || current.state === "delivered") {
    const who = current.handle ? `${current.handle} has already decided` : "Already decided";
    return new ProblemError(409, "already_decided", "The question has already been decided", who);
  }
  if (current.state === "cancelled") {
    return new ProblemError(409, "cancelled", "The asker has cancelled the question");
  }
  return new ProblemError(
    409,
    "version_conflict",
    "The question changed; reload it and answer again",
  );
}
