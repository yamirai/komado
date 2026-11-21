// SPDX-License-Identifier: Apache-2.0
import { type ExpressionBuilder, type Kysely, sql } from "kysely";
import type { Schemas } from "./contract";
import { isUniqueViolation } from "./db-errors";
import { newId } from "./ids";
import { emit, emitRows } from "./events";
import { ProblemError } from "./problem";
import type { Database } from "./schema";
import { toUserSummary, type UserRow, userColumns } from "./users";

/** One row per pair of users, whichever side started it. */
export function pairKey(a: string, b: string): string {
  return [a, b].sort().join(":");
}

/** Limits a query on `connections` to the rows `userId` is one side of. */
export function ofUser(userId: string) {
  return (eb: ExpressionBuilder<Database, "connections">) =>
    eb.or([eb("requester_id", "=", userId), eb("addressee_id", "=", userId)]);
}

/** The other side of a connection row. */
export function otherParty(
  row: { requester_id: string; addressee_id: string },
  userId: string,
): string {
  return row.requester_id === userId ? row.addressee_id : row.requester_id;
}

/** Tells everyone `userId` is connected with (or has a request with) that their summary changed. */
export async function emitToConnections(
  db: Kysely<Database>,
  userId: string,
  now: string,
): Promise<void> {
  await db
    .insertInto("events")
    .columns(["user_id", "type", "entity_id", "created_at"])
    .expression(
      db
        .selectFrom("connections")
        .select([
          sql<string>`case when requester_id = ${userId} then addressee_id else requester_id end`.as(
            "user_id",
          ),
          sql<string>`${"connection"}`.as("type"),
          "id as entity_id",
          sql<string>`${now}`.as("created_at"),
        ])
        .where(ofUser(userId))
        .where("state", "!=", "blocked"),
    )
    .execute();
}

const blocked = () => new ProblemError(403, "blocked", "You cannot connect with this user");

function findPair(db: Kysely<Database>, a: string, b: string) {
  return db
    .selectFrom("connections")
    .select(["id", "state", "requester_id"])
    .where("pair_key", "=", pairKey(a, b))
    .executeTakeFirst();
}

/** Throws 403 when either user blocked the other. */
export async function assertNotBlocked(db: Kysely<Database>, a: string, b: string): Promise<void> {
  if ((await findPair(db, a, b))?.state === "blocked") throw blocked();
}

/**
 * Throws 403 when either side of a question blocked the other, and 422 when they are not connected
 * and the question was never forwarded: someone a question was forwarded to exchanges with its
 * asker about it without being connected (spec 6.3, D-011).
 */
export async function assertMayExchange(
  db: Kysely<Database>,
  questionId: string,
  a: string,
  b: string,
): Promise<void> {
  const state = (await findPair(db, a, b))?.state;
  if (state === "blocked")
    throw new ProblemError(403, "blocked", "One of you has blocked the other");
  if (state === "connected") return;
  const forwarded = await db
    .selectFrom("question_parties")
    .select("user_id")
    .where("question_id", "=", questionId)
    .where("role", "=", "forwarder")
    .executeTakeFirst();
  if (!forwarded) {
    throw new ProblemError(422, "not_connected", "You are no longer connected with this user");
  }
}

/** True when a row links `users.id` with `viewerId` in this state. */
function linkedWith(viewerId: string, state: "connected" | "blocked") {
  return ({ exists, selectFrom }: ExpressionBuilder<Database, "users">) =>
    exists(
      selectFrom("connections")
        .select("connections.id")
        .where("connections.state", "=", state)
        .where((eb) =>
          eb.or([
            eb.and([
              eb("connections.requester_id", "=", viewerId),
              eb("connections.addressee_id", "=", eb.ref("users.id")),
            ]),
            eb.and([
              eb("connections.addressee_id", "=", viewerId),
              eb("connections.requester_id", "=", eb.ref("users.id")),
            ]),
          ]),
        ),
    );
}

/**
 * The user with this ID if others may find them: findable, and not blocked either way. Every other
 * case is the same 404, so a lookup does not reveal whether an ID exists.
 */
export async function findableUser(
  db: Kysely<Database>,
  handle: string,
  viewerId: string,
): Promise<UserRow & { handle: string }> {
  const user = await db
    .selectFrom("users")
    .select(userColumns)
    .where("handle", "=", handle)
    .where("discoverable", "=", 1)
    .where((eb) => eb.not(linkedWith(viewerId, "blocked")(eb)))
    .executeTakeFirst();
  if (!user) throw new ProblemError(404, "user_not_found", "No user with this ID can be found");
  return { ...user, handle };
}

/** The ID of the user with this handle who is connected with `viewerId`, if any. */
export async function connectedUserId(
  db: Kysely<Database>,
  viewerId: string,
  handle: string,
): Promise<string | undefined> {
  const user = await db
    .selectFrom("users")
    .select("id")
    .where("handle", "=", handle)
    .where(linkedWith(viewerId, "connected"))
    .executeTakeFirst();
  return user?.id;
}

/**
 * Connections as `viewerId` sees them, each read with the other user in one query: those the
 * viewer is one of the two in, unless the other side has blocked them.
 */
function visibleConnections(db: Kysely<Database>, viewerId: string) {
  return db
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
    ])
    .where((eb) =>
      eb.or([eb("c.requester_id", "=", viewerId), eb("c.addressee_id", "=", viewerId)]),
    )
    .where((eb) => eb.or([eb("c.state", "!=", "blocked"), eb("c.blocked_by", "=", viewerId)]));
}

type VisibleRow = Awaited<
  ReturnType<ReturnType<typeof visibleConnections>["executeTakeFirstOrThrow"]>
>;

function toConnection(row: VisibleRow, viewerId: string): Schemas["Connection"] {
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

/** The connection as `viewerId` sees it; undefined when they cannot see it. */
export async function findConnection(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Schemas["Connection"] | undefined> {
  const row = await visibleConnections(db, viewerId).where("c.id", "=", id).executeTakeFirst();
  return row && toConnection(row, viewerId);
}

/** Every connection `viewerId` can see, oldest first (D-087). */
export async function listConnections(
  db: Kysely<Database>,
  viewerId: string,
): Promise<Schemas["Connection"][]> {
  const rows = await visibleConnections(db, viewerId)
    .orderBy("c.created_at")
    .orderBy("c.id")
    .execute();
  return rows.map((row) => toConnection(row, viewerId));
}

/** Like findConnection, but 404 when the viewer cannot see it. */
export async function loadConnection(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Schemas["Connection"]> {
  const connection = await findConnection(db, id, viewerId);
  if (!connection) throw new ProblemError(404, "connection_not_found", "No such connection");
  return connection;
}

async function insertPair(
  db: Kysely<Database>,
  requesterId: string,
  addresseeId: string,
  state: "requested" | "connected",
  now: string,
): Promise<string | undefined> {
  const id = newId("con");
  try {
    await db
      .insertInto("connections")
      .values({
        id,
        requester_id: requesterId,
        addressee_id: addresseeId,
        pair_key: pairKey(requesterId, addresseeId),
        state,
        blocked_by: null,
        created_at: now,
        updated_at: now,
      })
      .execute();
    return id;
  } catch (error) {
    // A concurrent request created the pair first; the caller re-reads it.
    if (!isUniqueViolation(error)) throw error;
    return undefined;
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
  if (existing?.state === "blocked") throw blocked();
  let id: string | undefined;
  if (existing) {
    // The condition is in the write, so a block placed since the read is never overwritten.
    const result = await db
      .updateTable("connections")
      .set({ state: "connected", updated_at: now })
      .where("id", "=", existing.id)
      .where("state", "!=", "blocked")
      .executeTakeFirst();
    if (Number(result.numUpdatedRows) === 1) id = existing.id;
  } else {
    id = await insertPair(db, requesterId, addresseeId, "connected", now);
  }
  if (!id) return connect(db, requesterId, addresseeId, now);
  await emit(db, [requesterId, addresseeId], "connection", id, now);
  return id;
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
  const existing = await findPair(db, fromId, toId);
  if (existing?.state === "blocked") throw blocked();
  if (existing?.state === "requested" && existing.requester_id === toId) {
    return connect(db, toId, fromId, now);
  }
  if (existing) return existing.id;
  const id = await insertPair(db, fromId, toId, "requested", now);
  if (!id) return requestConnection(db, fromId, toId, now);
  await emit(db, [fromId, toId], "connection", id, now);
  return id;
}

/** Accepts a request addressed to `userId`; 404 unless it is theirs, 409 unless it is pending. */
export async function acceptConnection(
  db: Kysely<Database>,
  id: string,
  userId: string,
  now: string,
): Promise<void> {
  const accepted = await db
    .updateTable("connections")
    .set({ state: "connected", updated_at: now })
    .where("id", "=", id)
    .where("addressee_id", "=", userId)
    .where("state", "=", "requested")
    .returning("requester_id")
    .executeTakeFirst();
  if (accepted) {
    await emit(db, [accepted.requester_id, userId], "connection", id, now);
    return;
  }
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
  const mayChange = (eb: ExpressionBuilder<Database, "connections">) =>
    eb.and([
      eb("id", "=", id),
      ofUser(userId)(eb),
      eb.or([eb("state", "!=", "blocked"), eb("blocked_by", "=", userId)]),
    ]);
  const pair = ["requester_id", "addressee_id"] as const;
  const row = block
    ? await db
        .updateTable("connections")
        .set({ state: "blocked", blocked_by: userId, updated_at: now })
        .where(mayChange)
        .returning(pair)
        .executeTakeFirst()
    : await db.deleteFrom("connections").where(mayChange).returning(pair).executeTakeFirst();
  if (!row) throw new ProblemError(404, "connection_not_found", "No such connection");
  const other = otherParty(row, userId);
  // The blocked side sees the connection disappear; the blocker sees it as blocked.
  await emitRows(
    db,
    [
      { userId, type: block ? "connection" : "connection_removed", entityId: id },
      { userId: other, type: "connection_removed", entityId: id },
    ],
    now,
  );
}
