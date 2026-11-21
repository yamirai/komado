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
    // The condition is in the write, so a block placed since the read is never overwritten.
    const result = await db
      .updateTable("connections")
      .set({ state: "connected", updated_at: now })
      .where("id", "=", existing.id)
      .where("state", "!=", "blocked")
      .executeTakeFirst();
    if (Number(result.numUpdatedRows) === 1) return existing.id;
    return connect(db, requesterId, addresseeId, now);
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

/**
 * Sends a connection request; a request already waiting from the other side is accepted instead.
 * Returns the connection ID.
 */
export async function requestConnection(
  db: Kysely<Database>,
  fromId: string,
  toId: string,
  now: string,
): Promise<string> {
  const existing = await db
    .selectFrom("connections")
    .select(["id", "state", "requester_id"])
    .where("pair_key", "=", pairKey(fromId, toId))
    .executeTakeFirst();
  if (existing?.state === "blocked") {
    throw new ProblemError(403, "blocked", "You cannot connect with this user");
  }
  if (existing?.state === "requested" && existing.requester_id === toId) {
    return connect(db, toId, fromId, now);
  }
  if (existing) return existing.id;
  const id = newId("con");
  try {
    await db
      .insertInto("connections")
      .values({
        id,
        requester_id: fromId,
        addressee_id: toId,
        pair_key: pairKey(fromId, toId),
        state: "requested",
        blocked_by: null,
        created_at: now,
        updated_at: now,
      })
      .execute();
    return id;
  } catch (error) {
    if (!isUniqueViolation(error)) throw error;
    return requestConnection(db, fromId, toId, now);
  }
}

/** Accepts a request addressed to `userId`; 404 unless it is theirs, 409 unless it is pending. */
export async function acceptConnection(
  db: Kysely<Database>,
  id: string,
  userId: string,
  now: string,
): Promise<void> {
  const result = await db
    .updateTable("connections")
    .set({ state: "connected", updated_at: now })
    .where("id", "=", id)
    .where("addressee_id", "=", userId)
    .where("state", "=", "requested")
    .executeTakeFirst();
  if (Number(result.numUpdatedRows) === 1) return;
  const row = await db
    .selectFrom("connections")
    .select("addressee_id")
    .where("id", "=", id)
    .executeTakeFirst();
  if (row?.addressee_id !== userId) {
    throw new ProblemError(404, "connection_not_found", "No such connection request");
  }
  throw new ProblemError(409, "not_pending", "The request is not waiting for an answer");
}

/**
 * Removes a connection or request, or with `block` blocks the other user. Only the blocker can
 * remove a block, and a block by the other side stays; to anyone else the row does not exist.
 * The permission is part of each write, so a block placed since any earlier read is never undone.
 */
export async function removeConnection(
  db: Kysely<Database>,
  id: string,
  userId: string,
  block: boolean,
  now: string,
): Promise<void> {
  const result = block
    ? await db
        .updateTable("connections")
        .set({ state: "blocked", blocked_by: userId, updated_at: now })
        .where("id", "=", id)
        .where((eb) => eb.or([eb("requester_id", "=", userId), eb("addressee_id", "=", userId)]))
        .where((eb) => eb.or([eb("state", "!=", "blocked"), eb("blocked_by", "=", userId)]))
        .executeTakeFirst()
    : await db
        .deleteFrom("connections")
        .where("id", "=", id)
        .where((eb) => eb.or([eb("requester_id", "=", userId), eb("addressee_id", "=", userId)]))
        .where((eb) => eb.or([eb("state", "!=", "blocked"), eb("blocked_by", "=", userId)]))
        .executeTakeFirst();
  const changed = "numUpdatedRows" in result ? result.numUpdatedRows : result.numDeletedRows;
  if (Number(changed) === 0) {
    throw new ProblemError(404, "connection_not_found", "No such connection");
  }
}
