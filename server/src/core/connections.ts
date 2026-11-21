// SPDX-License-Identifier: Apache-2.0
import type { Kysely, Selectable } from "kysely";
import type { Schemas } from "./contract";
import type { ConnectionTable, Database } from "./schema";
import { type UserSummary, requireSummary } from "./users";

export type Connection = Schemas["Connection"];

/** One row per pair of users, whichever side started it. */
export function pairKey(a: string, b: string): string {
  return [a, b].sort().join(":");
}

/** The connection as `viewerId` sees it: the other user, and whether a request is theirs or incoming. */
export async function toConnection(
  db: Kysely<Database>,
  row: Selectable<ConnectionTable>,
  viewerId: string,
): Promise<Connection> {
  const otherId = row.requester_id === viewerId ? row.addressee_id : row.requester_id;
  const user: UserSummary = await requireSummary(db, otherId);
  const state =
    row.state === "requested"
      ? row.requester_id === viewerId
        ? "requested"
        : "incoming"
      : row.state;
  return { id: row.id, user, state, createdAt: row.created_at };
}
