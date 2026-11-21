// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { assertMayExchange } from "./connections";
import type { Schemas } from "./contract";
import { emitToParties } from "./events";
import { newId } from "./ids";
import { checkHourlyRate, type Limits } from "./limits";
import { rejectSecrets } from "./secrets";
import type { Database } from "./schema";
import { repliesFor } from "./scope";
import { allows, transition, undoTransition } from "./transitions";
import { loadSummaries } from "./users";

type Reply = Schemas["Reply"];

/**
 * A clarification request from the recipient (open → clarifying) or a supplement from the asker
 * (clarifying → open), spec 4. The transition claims the question first, so a request crossing an
 * answer or a cancel is refused like any other late action; the reply is written after it.
 */
export async function replyToQuestion(
  db: Kysely<Database>,
  {
    questionId,
    userId,
    request,
    now: clock,
    limits,
  }: {
    questionId: string;
    userId: string;
    request: Schemas["ReplyRequest"];
    now: Date;
    limits: Limits;
  },
): Promise<string> {
  const now = clock.toISOString();
  const current = await db
    .selectFrom("questions")
    .select(["asker_id", "recipient_id", "state"])
    .where("id", "=", questionId)
    .executeTakeFirst();
  const action = current?.asker_id === userId ? "supplement" : "clarify";
  // Only the asker or the recipient gets these answers; anyone else learns nothing from the
  // transition but its 404 or 403.
  const inRole = current?.asker_id === userId || current?.recipient_id === userId;
  if (current && inRole && allows(action, current.state)) {
    const other = action === "supplement" ? current.recipient_id : current.asker_id;
    if (other) await assertMayExchange(db, questionId, userId, other);
    rejectSecrets(request.body);
    await checkHourlyRate(db, "answers", limits.answersPerHour, userId, clock);
  }
  const before = await transition(db, {
    questionId,
    userId,
    action,
    version: request.version,
    now,
  });
  const id = newId("rep");
  try {
    await db
      .insertInto("replies")
      .values({
        id,
        question_id: questionId,
        kind: action === "supplement" ? "supplement" : "clarification",
        author_id: userId,
        body: request.body,
        created_at: now,
      })
      .execute();
  } catch (error) {
    await undoTransition(db, questionId, before, now);
    throw error;
  }
  await emitToParties(db, questionId, "reply", now, id);
  return id;
}

/** Replies the viewer may see, oldest first: all of one question's, or one by ID. */
export async function loadReplies(
  db: Kysely<Database>,
  viewerId: string,
  where: { questionId: string } | { id: string },
): Promise<Reply[]> {
  let query = repliesFor(db, viewerId).selectAll();
  query =
    "id" in where
      ? query.where("r.id", "=", where.id)
      : query.where("r.question_id", "=", where.questionId);
  const rows = await query.orderBy("r.created_at").orderBy("r.id").execute();
  const authors = await loadSummaries(db, [...new Set(rows.map((r) => r.author_id))]);
  return rows.flatMap((row) => {
    const author = authors.get(row.author_id);
    return author
      ? [
          {
            id: row.id,
            questionId: row.question_id,
            kind: row.kind,
            author,
            body: row.body,
            createdAt: row.created_at,
          },
        ]
      : [];
  });
}
