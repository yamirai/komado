// SPDX-License-Identifier: Apache-2.0
import type { Kysely, Selectable } from "kysely";
import type { Schemas } from "./contract";
import { isUniqueViolation } from "./db-errors";
import { emit } from "./events";
import { newId } from "./ids";
import type { Database, UserTable } from "./schema";

/** The user columns that requests and responses need. */
export const userColumns = ["id", "handle", "display_name", "away", "discoverable"] as const;
export type UserRow = Pick<Selectable<UserTable>, (typeof userColumns)[number]>;

type SummaryRow = Pick<Selectable<UserTable>, "id" | "handle" | "display_name" | "away">;
export type UserSummary = Schemas["UserSummary"];

/** A user as others see them; only users with an ID appear to others. */
export function toUserSummary(row: SummaryRow & { handle: string }): UserSummary {
  return {
    userId: row.id,
    handle: row.handle,
    displayName: row.display_name ?? row.handle,
    away: row.away === 1,
  };
}

/** Summaries of these users, read in one query; users without an ID are left out. */
export async function loadSummaries(
  db: Kysely<Database>,
  ids: string[],
): Promise<Map<string, UserSummary>> {
  if (ids.length === 0) return new Map();
  const rows = await db
    .selectFrom("users")
    .select(["id", "handle", "display_name", "away"])
    .where("id", "in", [...new Set(ids)])
    .execute();
  return new Map(
    rows.flatMap((row) =>
      row.handle === null ? [] : [[row.id, toUserSummary({ ...row, handle: row.handle })] as const],
    ),
  );
}

export function toMe(row: UserRow): Schemas["Me"] {
  return {
    userId: row.id,
    ...(row.handle === null ? {} : { handle: row.handle }),
    ...(row.display_name === null ? {} : { displayName: row.display_name }),
    away: row.away === 1,
    discoverable: row.discoverable === 1,
  };
}

/** The user signed in with this OIDC identity, created on first sign-in without an email address (D-007). */
export async function findOrCreateUser(
  db: Kysely<Database>,
  issuer: string,
  subject: string,
  now: string,
): Promise<string> {
  const existing = await db
    .selectFrom("users")
    .select("id")
    .where("oidc_issuer", "=", issuer)
    .where("oidc_subject", "=", subject)
    .executeTakeFirst();
  if (existing) return existing.id;
  const id = newId("usr");
  try {
    await db
      .insertInto("users")
      .values({
        id,
        oidc_issuer: issuer,
        oidc_subject: subject,
        handle: null,
        display_name: null,
        created_at: now,
        updated_at: now,
      })
      .execute();
    return id;
  } catch (error) {
    // A concurrent first sign-in for the same identity created the user first.
    if (!isUniqueViolation(error)) throw error;
    return findOrCreateUser(db, issuer, subject, now);
  }
}

/**
 * Deletes the account. The ID is retired first, so at every moment either the user row or the
 * retired entry holds it (D-062); the foreign keys then remove what the user sent and clear the
 * recipient and decider elsewhere, after the user's notes on decisions are cleared (D-060).
 * Everyone affected gets an event: connections removed, questions deleted or left without a recipient.
 */
export async function deleteAccount(
  db: Kysely<Database>,
  user: UserRow,
  now: string,
): Promise<void> {
  const [connections, sent, received] = await Promise.all([
    db
      .selectFrom("connections")
      .select(["id", "requester_id", "addressee_id"])
      .where((eb) => eb.or([eb("requester_id", "=", user.id), eb("addressee_id", "=", user.id)]))
      .execute(),
    db
      .selectFrom("question_parties as mine")
      .innerJoin("question_parties as other", "other.question_id", "mine.question_id")
      .select(["mine.question_id", "other.user_id"])
      .where("mine.user_id", "=", user.id)
      .where("mine.role", "=", "asker")
      .where("other.user_id", "!=", user.id)
      .execute(),
    db
      .selectFrom("question_parties as mine")
      .innerJoin("question_parties as other", "other.question_id", "mine.question_id")
      .select(["mine.question_id", "other.user_id"])
      .where("mine.user_id", "=", user.id)
      .where("mine.role", "!=", "asker")
      .where("other.user_id", "!=", user.id)
      .execute(),
  ]);

  if (user.handle !== null) {
    // Already retired when a previous attempt failed part-way; the deletion resumes from here.
    await db
      .insertInto("retired_handles")
      .values({ handle: user.handle, retired_at: now })
      .onConflict((oc) => oc.column("handle").doNothing())
      .execute();
  }
  await db.updateTable("decisions").set({ note: null }).where("decided_by", "=", user.id).execute();
  await db.deleteFrom("users").where("id", "=", user.id).execute();

  for (const c of connections) {
    const other = c.requester_id === user.id ? c.addressee_id : c.requester_id;
    await emit(db, [other], "connection_removed", c.id, now);
  }
  for (const q of sent) await emit(db, [q.user_id], "question_deleted", q.question_id, now);
  for (const q of received) await emit(db, [q.user_id], "question", q.question_id, now);
}
