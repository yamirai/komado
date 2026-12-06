// SPDX-License-Identifier: Apache-2.0
import type { Kysely, Selectable } from "kysely";
import { hashToken } from "./auth/tokens";
import { ProblemError } from "./problem";
import type { Database, InviteTable } from "./schema";

export const inviteNotFound = () =>
  new ProblemError(404, "invite_not_found", "The invite is invalid, expired or already used");

/**
 * The unused, unexpired invite behind a token, made by someone other than `me`; a used invite is
 * already deleted, so it is not found either.
 */
export async function findUsableInvite(
  db: Kysely<Database>,
  token: string,
  me: string,
  now: string,
): Promise<Selectable<InviteTable>> {
  const invite = await db
    .selectFrom("invites")
    .selectAll()
    .where("token_hash", "=", await hashToken(token))
    .where("expires_at", ">", now)
    .where("user_id", "!=", me)
    .executeTakeFirst();
  if (!invite) throw inviteNotFound();
  return invite;
}
