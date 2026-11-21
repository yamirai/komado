// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { afterAll, beforeAll } from "vitest";
import { migrateToLatest } from "../../src/adapters/migrate";
import { createApp } from "../../src/core/app";
import type { Schemas } from "../../src/core/contract";
import type { Database } from "../../src/core/schema";

export interface Harness {
  readonly db: Kysely<Database>;
  readonly app: ReturnType<typeof createApp>;
  /** Signs in as a new or existing user and returns an access token. */
  signIn(subject: string): Promise<string>;
  /** Sends a JSON request; `token` adds the bearer header. */
  call(
    method: string,
    path: string,
    options?: { token?: string; body?: unknown },
  ): Promise<Response>;
  setNow(date: Date): void;
}

/** A migrated database and an app with a fake ID token verifier, set up once per test file. */
export function useHarness(openDb: () => Kysely<Database>): Harness {
  let now = new Date("2026-11-21T00:00:00.000Z");
  let db: Kysely<Database>;
  let app: ReturnType<typeof createApp>;

  beforeAll(async () => {
    db = openDb();
    await migrateToLatest(db);
    app = createApp({
      db,
      clock: () => now,
      verifyIdToken: async (token) => ({ issuer: "https://issuer.example.com", subject: token }),
    });
  });

  afterAll(() => db.destroy());

  const call: Harness["call"] = async (method, path, { token, body } = {}) =>
    app.request(path, {
      method,
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      headers: {
        "content-type": "application/json",
        ...(token ? { authorization: `Bearer ${token}` } : {}),
      },
    });

  return {
    get db() {
      return db;
    },
    get app() {
      return app;
    },
    call,
    async signIn(subject) {
      const response = await call("POST", "/v1/auth/token", { body: { idToken: subject } });
      return ((await response.json()) as Schemas["TokenResponse"]).accessToken;
    },
    setNow(date) {
      now = date;
    },
  };
}

export const json = <T>(response: Response) => response.json() as Promise<T>;
