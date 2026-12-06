// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { D1_MAX_BOUND_VALUES } from "./db-limits";
import type { Database } from "./schema";

/** What changed; /sync reads the current state of the entity when it returns the event. */
export type EventType =
  | "question"
  | "decision"
  | "reply"
  | "connection"
  | "question_deleted"
  | "connection_removed";

export interface EventRow {
  userId: string;
  type: EventType;
  entityId: string;
}

/** An event row binds four values. */
const ROWS_PER_INSERT = Math.floor(D1_MAX_BOUND_VALUES / 4);

/** Records changes, each for the one user who may see it (spec 6.5). */
export async function emitRows(db: Kysely<Database>, rows: EventRow[], now: string): Promise<void> {
  const values = rows.map((r) => ({
    user_id: r.userId,
    type: r.type,
    entity_id: r.entityId,
    created_at: now,
  }));
  for (let i = 0; i < values.length; i += ROWS_PER_INSERT) {
    await db
      .insertInto("events")
      .values(values.slice(i, i + ROWS_PER_INSERT))
      .execute();
  }
}

/** Records one change for each of these users. */
export function emit(
  db: Kysely<Database>,
  userIds: string[],
  type: EventType,
  entityId: string,
  now: string,
): Promise<void> {
  return emitRows(
    db,
    [...new Set(userIds)].map((userId) => ({ userId, type, entityId })),
    now,
  );
}

/** Records a change of a question (or its decision or a reply) for its asker and recipient. */
export async function emitToParties(
  db: Kysely<Database>,
  questionId: string,
  type: "question" | "decision" | "reply",
  now: string,
  entityId: string = questionId,
): Promise<void> {
  const parties = await db
    .selectFrom("questions")
    .select(["asker_id", "recipient_id"])
    .where("id", "=", questionId)
    .executeTakeFirst();
  if (!parties) return;
  const userIds = [parties.asker_id, parties.recipient_id].filter(
    (id): id is string => id !== null,
  );
  await emit(db, userIds, type, entityId, now);
}
