// SPDX-License-Identifier: Apache-2.0
import { type ExpressionBuilder, type Kysely, sql } from "kysely";
import type { Schemas } from "./contract";
import { isUniqueViolation } from "./db-errors";
import { newId } from "./ids";
import { emit } from "./events";
import { ProblemError } from "./problem";
import type { Database } from "./schema";
import { toUserSummary } from "./users";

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

/** Tells everyone `userId` is connected with that their summary changed. */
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
        .where(ofUser(userId)),
    )
    .execute();
}

function findPair(db: Kysely<Database>, a: string, b: string) {
  return db
    .selectFrom("connections")
    .select("id")
    .where("pair_key", "=", pairKey(a, b))
    .executeTakeFirst();
}

/**
 * Throws 422 when the two are not connected and the question was never forwarded: someone a
 * question was forwarded to exchanges with its asker about it without being connected (spec 6.3,
 * D-011).
 */
export async function assertMayExchange(
  db: Kysely<Database>,
  questionId: string,
  a: string,
  b: string,
): Promise<void> {
  if (await findPair(db, a, b)) return;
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
    .where(({ exists, selectFrom }) =>
      exists(
        selectFrom("connections")
          .select("connections.id")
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
      ),
    )
    .executeTakeFirst();
  return user?.id;
}

/**
 * Connections of `viewerId`, oldest first, each read with the other user in one query. With `id`,
 * only that one.
 */
async function readConnections(
  db: Kysely<Database>,
  viewerId: string,
  id?: string,
): Promise<Schemas["Connection"][]> {
  const rows = await db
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
    .select(["c.id", "c.created_at", "u.id as user_id", "u.handle", "u.display_name"])
    .$if(id !== undefined, (q) => q.where("c.id", "=", id!))
    .where((eb) =>
      eb.or([eb("c.requester_id", "=", viewerId), eb("c.addressee_id", "=", viewerId)]),
    )
    .orderBy("c.created_at")
    .orderBy("c.id")
    .execute();
  return rows.map((row) => {
    // Both sides of a connection have an ID (D-061); a row without one is a bug, not a state.
    if (row.handle === null) throw new Error(`connection ${row.id} has a user without an ID`);
    return {
      id: row.id,
      user: toUserSummary({ ...row, id: row.user_id, handle: row.handle }),
      createdAt: row.created_at,
    };
  });
}

/** The connection as `viewerId` sees it; undefined when they are not one of the two. */
export async function findConnection(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Schemas["Connection"] | undefined> {
  return (await readConnections(db, viewerId, id))[0];
}

/** Every connection of `viewerId`, oldest first (D-087). */
export function listConnections(
  db: Kysely<Database>,
  viewerId: string,
): Promise<Schemas["Connection"][]> {
  return readConnections(db, viewerId);
}

/** Like findConnection, but 404 when the viewer is not one of the two. */
export async function loadConnection(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Schemas["Connection"]> {
  const connection = await findConnection(db, id, viewerId);
  if (!connection) throw new ProblemError(404, "connection_not_found", "No such connection");
  return connection;
}

/** Connects the invite's creator with its reader; an existing connection is kept. Returns its ID. */
export async function connect(
  db: Kysely<Database>,
  inviterId: string,
  readerId: string,
  now: string,
): Promise<string> {
  const existing = await findPair(db, inviterId, readerId);
  if (existing) return existing.id;
  const id = newId("con");
  try {
    await db
      .insertInto("connections")
      .values({
        id,
        requester_id: inviterId,
        addressee_id: readerId,
        pair_key: pairKey(inviterId, readerId),
        created_at: now,
      })
      .execute();
  } catch (error) {
    // A concurrent invite connected the pair first; that connection is the one.
    if (!isUniqueViolation(error)) throw error;
    return connect(db, inviterId, readerId, now);
  }
  await emit(db, [inviterId, readerId], "connection", id, now);
  return id;
}

/** Removes a connection; either side may. 404 when `userId` is not one of the two. */
export async function removeConnection(
  db: Kysely<Database>,
  id: string,
  userId: string,
  now: string,
): Promise<void> {
  const row = await db
    .deleteFrom("connections")
    .where((eb) => eb.and([eb("id", "=", id), ofUser(userId)(eb)]))
    .returning(["requester_id", "addressee_id"])
    .executeTakeFirst();
  if (!row) throw new ProblemError(404, "connection_not_found", "No such connection");
  await emit(db, [userId, otherParty(row, userId)], "connection_removed", id, now);
}
