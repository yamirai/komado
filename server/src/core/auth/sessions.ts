// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import type { Schemas } from "../contract";
import { newId } from "../ids";
import type { Database } from "../schema";
import { isoAfter } from "../time";
import { type UserRow, userColumns } from "../users";
import { hashToken, newToken } from "./tokens";

const ACCESS_TOKEN_SECONDS = 60 * 60;
const REFRESH_TOKEN_SECONDS = 30 * 24 * 60 * 60;

type TokenResponse = Schemas["TokenResponse"];

async function newTokenPair(now: Date) {
  const accessToken = newToken();
  const refreshToken = newToken();
  return {
    tokens: { accessToken, refreshToken, expiresIn: ACCESS_TOKEN_SECONDS },
    columns: {
      access_hash: await hashToken(accessToken),
      access_expires_at: isoAfter(now, ACCESS_TOKEN_SECONDS),
      refresh_hash: await hashToken(refreshToken),
      refresh_expires_at: isoAfter(now, REFRESH_TOKEN_SECONDS),
    },
  };
}

export async function startSession(
  db: Kysely<Database>,
  userId: string,
  now: Date,
): Promise<TokenResponse> {
  const { tokens, columns } = await newTokenPair(now);
  await db
    .insertInto("sessions")
    .values({ id: newId("ses"), user_id: userId, created_at: now.toISOString(), ...columns })
    .execute();
  return tokens;
}

/** Replaces both tokens of the session holding `refreshToken`; undefined if it is unknown or expired. */
export async function refreshSession(
  db: Kysely<Database>,
  refreshToken: string,
  now: Date,
): Promise<TokenResponse | undefined> {
  const { tokens, columns } = await newTokenPair(now);
  // One conditional update both checks and rotates, so a refresh token works only once.
  const result = await db
    .updateTable("sessions")
    .set(columns)
    .where("refresh_hash", "=", await hashToken(refreshToken))
    .where("refresh_expires_at", ">", now.toISOString())
    .executeTakeFirst();
  return Number(result.numUpdatedRows) === 1 ? tokens : undefined;
}

/** Deletes the sign-in holding `refreshToken`, live or not; an unknown token changes nothing. */
export async function endSession(db: Kysely<Database>, refreshToken: string): Promise<void> {
  await db
    .deleteFrom("sessions")
    .where("refresh_hash", "=", await hashToken(refreshToken))
    .execute();
}

/** The user holding a live access token, read together with the session in one query. */
export async function userForAccessToken(
  db: Kysely<Database>,
  accessToken: string,
  now: Date,
): Promise<UserRow | undefined> {
  return db
    .selectFrom("sessions")
    .innerJoin("users", "users.id", "sessions.user_id")
    .select(userColumns.map((column) => `users.${column}` as const))
    .where("sessions.access_hash", "=", await hashToken(accessToken))
    .where("sessions.access_expires_at", ">", now.toISOString())
    .executeTakeFirst();
}
