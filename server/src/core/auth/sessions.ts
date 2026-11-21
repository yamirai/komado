// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { newId } from "../ids";
import type { Database } from "../schema";
import { hashToken, newToken } from "./tokens";

export const ACCESS_TOKEN_SECONDS = 60 * 60;
export const REFRESH_TOKEN_SECONDS = 30 * 24 * 60 * 60;

export interface IssuedTokens {
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
}

async function newTokenPair(now: Date) {
  const accessToken = newToken();
  const refreshToken = newToken();
  return {
    tokens: { accessToken, refreshToken, expiresIn: ACCESS_TOKEN_SECONDS },
    columns: {
      access_hash: await hashToken(accessToken),
      access_expires_at: new Date(now.getTime() + ACCESS_TOKEN_SECONDS * 1000).toISOString(),
      refresh_hash: await hashToken(refreshToken),
      refresh_expires_at: new Date(now.getTime() + REFRESH_TOKEN_SECONDS * 1000).toISOString(),
    },
  };
}

export async function startSession(
  db: Kysely<Database>,
  userId: string,
  now: Date,
): Promise<IssuedTokens> {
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
): Promise<IssuedTokens | undefined> {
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

export async function userForAccessToken(
  db: Kysely<Database>,
  accessToken: string,
  now: Date,
): Promise<string | undefined> {
  const row = await db
    .selectFrom("sessions")
    .select("user_id")
    .where("access_hash", "=", await hashToken(accessToken))
    .where("access_expires_at", ">", now.toISOString())
    .executeTakeFirst();
  return row?.user_id;
}
