// SPDX-License-Identifier: Apache-2.0
import { type Kysely, sql } from "kysely";
import type { Database } from "./schema";

/** What changed; /sync reads the current state of the entity when it returns the event. */
export type EventType =
  | "question"
  | "decision"
  | "connection"
  | "question_deleted"
  | "connection_removed";

/** D1 binds at most 100 values per statement; an event row binds four. */
const ROWS_PER_INSERT = 20;

/** Records a change for each user who may see it (spec 6.5). */
export async function emit(
  db: Kysely<Database>,
  userIds: string[],
  type: EventType,
  entityId: string,
  now: string,
): Promise<void> {
  const rows = [...new Set(userIds)].map((user_id) => ({
    user_id,
    type,
    entity_id: entityId,
    created_at: now,
  }));
  for (let i = 0; i < rows.length; i += ROWS_PER_INSERT) {
    await db
      .insertInto("events")
      .values(rows.slice(i, i + ROWS_PER_INSERT))
      .execute();
  }
}

/** Records a change of a question (or its decision) for every party, in one statement. */
export async function emitToParties(
  db: Kysely<Database>,
  questionId: string,
  type: "question" | "decision",
  now: string,
): Promise<void> {
  await db
    .insertInto("events")
    .columns(["user_id", "type", "entity_id", "created_at"])
    .expression(
      db
        .selectFrom("question_parties")
        .select([
          "user_id",
          sql<string>`${type}`.as("type"),
          sql<string>`${questionId}`.as("entity_id"),
          sql<string>`${now}`.as("created_at"),
        ])
        .where("question_id", "=", questionId),
    )
    .execute();
}
