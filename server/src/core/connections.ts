// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import type { Schemas } from "./contract";
import { isUniqueViolation } from "./db-errors";
import { newId } from "./ids";
import { ProblemError } from "./problem";
import type { Database } from "./schema";
import { toUserSummary } from "./users";

/** One row per pair of users, whichever side started it. */
export function pairKey(a: string, b: string): string {
  return [a, b].sort().join(":");
}

/** The connection as `viewerId` sees it, read with the other user in one query. */
export async function loadConnection(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Schemas["Connection"]> {
  const row = await db
    .selectFrom("connections as c")
    .innerJoin("users as u", (join) =>
      join.on((eb) =>
        eb.and([
          eb("u.id", "!=", viewerId),
          eb.or([
            eb("u.id", "=", eb.ref("c.requester_id")),
            eb("u.id", "=", eb.ref("c.addressee_id")),
          ]),
        ]),
      ),
    )
    .select([
      "c.id",
      "c.state",
      "c.requester_id",
      "c.created_at",
      "u.id as user_id",
      "u.handle",
      "u.display_name",
      "u.away",
      "u.discoverable",
    ])
    .where("c.id", "=", id)
    .executeTakeFirstOrThrow();
  // Both sides of a connection have an ID (D-061); a row without one is a bug, not a state.
  if (row.handle === null) throw new Error(`connection ${row.id} has a user without an ID`);
  const state =
    row.state === "requested"
      ? row.requester_id === viewerId
        ? "requested"
        : "incoming"
      : row.state;
  return {
    id: row.id,
    user: toUserSummary({ ...row, id: row.user_id, handle: row.handle }),
    state,
    createdAt: row.created_at,
  };
}

function findPair(db: Kysely<Database>, a: string, b: string) {
  return db
    .selectFrom("connections")
    .select(["id", "state"])
    .where("pair_key", "=", pairKey(a, b))
    .executeTakeFirst();
}

/** Throws 403 when either user blocked the other. */
export async function assertNotBlocked(db: Kysely<Database>, a: string, b: string): Promise<void> {
  if ((await findPair(db, a, b))?.state === "blocked") {
    throw new ProblemError(403, "blocked", "You cannot connect with this user");
  }
}

/** Connects two users; an open request between them becomes a connection. Returns the connection ID. */
export async function connect(
  db: Kysely<Database>,
  requesterId: string,
  addresseeId: string,
  now: string,
): Promise<string> {
  const existing = await findPair(db, requesterId, addresseeId);
  if (existing?.state === "blocked") {
    throw new ProblemError(403, "blocked", "You cannot connect with this user");
  }
  if (existing) {
    await db
      .updateTable("connections")
      .set({ state: "connected", updated_at: now })
      .where("id", "=", existing.id)
      .execute();
    return existing.id;
  }
  const id = newId("con");
  try {
    await db
      .insertInto("connections")
      .values({
        id,
        requester_id: requesterId,
        addressee_id: addresseeId,
        pair_key: pairKey(requesterId, addresseeId),
        state: "connected",
        blocked_by: null,
        created_at: now,
        updated_at: now,
      })
      .execute();
    return id;
  } catch (error) {
    // A concurrent request created the pair first; apply this one on top of it.
    if (!isUniqueViolation(error)) throw error;
    return connect(db, requesterId, addresseeId, now);
  }
}
