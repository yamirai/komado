// SPDX-License-Identifier: Apache-2.0
// Every read of questions, decisions, replies and attached files starts here, limited to what the viewer may
// see: questions and decisions of which they are a party, files they own or that belong to such a
// question (spec 6.5, D-014, D-114). Routes do not query these tables for reading any other way.
import type { Kysely } from "kysely";
import type { Database } from "./schema";

/**
 * IDs of the questions `viewerId` asked or was sent, as a union of two single-column lookups so each
 * uses its own index (`questions_asker`, `questions_recipient_state`).
 */
function partyQuestionIds(db: Kysely<Database>, viewerId: string) {
  return db
    .selectFrom("questions")
    .select("id")
    .where("asker_id", "=", viewerId)
    .union(db.selectFrom("questions").select("id").where("recipient_id", "=", viewerId));
}

export function questionsFor(db: Kysely<Database>, viewerId: string) {
  return db
    .selectFrom("questions as q")
    .where((eb) => eb.or([eb("q.asker_id", "=", viewerId), eb("q.recipient_id", "=", viewerId)]));
}

export function decisionsFor(db: Kysely<Database>, viewerId: string) {
  return db
    .selectFrom("decisions as d")
    .where("d.question_id", "in", partyQuestionIds(db, viewerId));
}

export function repliesFor(db: Kysely<Database>, viewerId: string) {
  return db.selectFrom("replies as r").where("r.question_id", "in", partyQuestionIds(db, viewerId));
}

export function assetsFor(db: Kysely<Database>, viewerId: string) {
  return db.selectFrom("assets as a").where("a.id", "in", (eb) =>
    eb
      .selectFrom("assets")
      .select("id")
      .where("owner_id", "=", viewerId)
      .union(
        eb
          .selectFrom("assets")
          .select("id")
          .where("question_id", "in", partyQuestionIds(db, viewerId)),
      ),
  );
}
