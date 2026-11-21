// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import type { Schemas } from "./contract";
import { ProblemError } from "./problem";
import type { Database } from "./schema";

export type UserSummary = Schemas["UserSummary"];

/** The user as other users see them; throws 409 when the user has not set an ID yet (D-061). */
export async function requireSummary(db: Kysely<Database>, userId: string): Promise<UserSummary> {
  const user = await db
    .selectFrom("users")
    .select(["id", "handle", "display_name", "away"])
    .where("id", "=", userId)
    .executeTakeFirstOrThrow();
  if (user.handle === null) {
    throw new ProblemError(409, "handle_required", "Set your ID before connecting with others");
  }
  return {
    userId: user.id,
    handle: user.handle,
    displayName: user.display_name ?? user.handle,
    away: user.away === 1,
  };
}
