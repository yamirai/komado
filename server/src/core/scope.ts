// SPDX-License-Identifier: Apache-2.0
// Every read of questions, decisions and attached files starts here, limited to what the viewer may
// see: questions and decisions of which they are a party, files they own or that belong to such a
// question (spec 6.5, D-014, D-064). Routes do not query these tables for reading any other way.
import type { ExpressionBuilder, Kysely } from "kysely";
import type { Database, QuestionTable } from "./schema";

/** True when `userId` is a party to the question in `questionIdColumn`. */
function partyExists<DB extends Database, TB extends keyof DB>(
  userId: string,
  questionIdColumn: string,
) {
  return ({ exists, selectFrom }: ExpressionBuilder<DB, TB>) =>
    exists(
      (selectFrom as unknown as ExpressionBuilder<Database, never>["selectFrom"])(
        "question_parties as party",
      )
        .select("party.user_id")
        .whereRef("party.question_id", "=", questionIdColumn as never)
        .where("party.user_id", "=", userId),
    );
}

/** Limits a query on `questions as q` to the viewer's questions. */
export function isPartyOf(userId: string) {
  return partyExists<Database & { q: QuestionTable }, "q">(userId, "q.id");
}

export function questionsFor(db: Kysely<Database>, viewerId: string) {
  return db.selectFrom("questions as q").where(isPartyOf(viewerId));
}

export function decisionsFor(db: Kysely<Database>, viewerId: string) {
  return db
    .selectFrom("decisions as d")
    .where(partyExists<Database & { d: Database["decisions"] }, "d">(viewerId, "d.question_id"));
}

export function assetsFor(db: Kysely<Database>, viewerId: string) {
  return db
    .selectFrom("assets as a")
    .where((eb) =>
      eb.or([
        eb("a.owner_id", "=", viewerId),
        partyExists<Database & { a: Database["assets"] }, "a">(viewerId, "a.question_id")(eb),
      ]),
    );
}
