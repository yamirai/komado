// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { deleteStoredFiles } from "./assets/lifecycle";
import type { AssetStorage } from "./assets/storage";
import { ofUser, otherParty } from "./connections";
import { emitRows } from "./events";
import { deleteQuestions } from "./questions";
import type { Database } from "./schema";
import type { UserRow } from "./users";

/**
 * Deletes the account (spec 6.3). The ID is retired first, so at every moment either the user row
 * or the retired entry holds it (D-062). The questions the user sent are deleted with their files;
 * questions sent to them stay with the recipient cleared, and decisions they recorded stay with the
 * decider and the note cleared (D-060). Everyone affected gets an event.
 */
export async function deleteAccount(
  db: Kysely<Database>,
  storage: AssetStorage,
  user: UserRow,
  now: string,
): Promise<void> {
  const [connections, questions, files] = await Promise.all([
    db
      .selectFrom("connections")
      .select(["id", "requester_id", "addressee_id"])
      .where(ofUser(user.id))
      .execute(),
    db
      .selectFrom("questions")
      .select(["id", "asker_id", "recipient_id"])
      .where((eb) => eb.or([eb("asker_id", "=", user.id), eb("recipient_id", "=", user.id)]))
      .execute(),
    db.selectFrom("assets").select("id").where("owner_id", "=", user.id).execute(),
  ]);
  const sent = questions.filter((q) => q.asker_id === user.id).map((q) => q.id);

  // Files first: their rows go with the questions and the user, and a retry must still find them.
  await deleteStoredFiles(
    storage,
    files.map((f) => f.id),
  );
  if (user.handle !== null) {
    // Already retired when a previous attempt failed part-way; the deletion resumes from here.
    await db
      .insertInto("retired_handles")
      .values({ handle: user.handle, retired_at: now })
      .onConflict((oc) => oc.column("handle").doNothing())
      .execute();
  }
  // Written before the user row goes, so a failure here can still be retried by the user.
  await emitRows(
    db,
    connections.map((c) => ({
      userId: otherParty(c, user.id),
      type: "connection_removed" as const,
      entityId: c.id,
    })),
    now,
  );
  await deleteQuestions(db, sent, user.id, now);
  await db.updateTable("decisions").set({ note: null }).where("decided_by", "=", user.id).execute();
  await db.deleteFrom("users").where("id", "=", user.id).execute();
  // Only after the deletion do these questions show the recipient as gone (D-060).
  await emitRows(
    db,
    questions
      .filter((q) => q.asker_id !== user.id)
      .map((q) => ({ userId: q.asker_id, type: "question" as const, entityId: q.id })),
    now,
  );
}
