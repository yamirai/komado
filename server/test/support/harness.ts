// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { afterAll, beforeAll } from "vitest";
import { migrateToLatest } from "../../src/adapters/migrate";
import { type AssetStorage, memoryStorage } from "../../src/core/assets/storage";
import { createApp } from "../../src/core/app";
import type { IdTokenVerifier } from "../../src/core/auth/oidc";
import { DEFAULT_LIMITS, type Limits } from "../../src/core/limits";
import type { Schemas } from "../../src/core/contract";
import type { Database } from "../../src/core/schema";

export type OpenDb = () => Kysely<Database> | Promise<Kysely<Database>>;

export interface Harness {
  readonly db: Kysely<Database>;
  readonly storage: AssetStorage;
  /** Signs in as a new or existing user and returns an access token. */
  signIn(subject: string): Promise<string>;
  /** Sends a JSON request; `token` adds the bearer header, a string `body` is sent as is. */
  call(
    method: string,
    path: string,
    options?: { token?: string; body?: unknown },
  ): Promise<Response>;
  /** Sends a request with exactly these headers and an optional raw body. */
  request(
    method: string,
    path: string,
    headers: Record<string, string>,
    body?: Uint8Array,
  ): Promise<Response>;
  setNow(date: Date): void;
  /** Moves the clock on, for example past the time /sync lets events settle (D-081). */
  advance(ms: number): void;
}

/** Accepts any ID token, using it as the subject. */
const acceptAll: IdTokenVerifier = async (token) => ({
  issuer: "https://issuer.example.com",
  subject: token,
});

/** A migrated database and an app, set up once per describe block. */
export function useHarness(
  openDb: OpenDb,
  options: {
    verifyIdToken?: IdTokenVerifier;
    publicOrigin?: string;
    limits?: Partial<Limits>;
    retentionDays?: number;
  } = {},
): Harness {
  const { verifyIdToken = acceptAll, publicOrigin, limits, retentionDays } = options;
  let now = new Date("2026-11-21T00:00:00.000Z");
  let db: Kysely<Database>;
  let app: ReturnType<typeof createApp>;
  const storage = memoryStorage();

  beforeAll(async () => {
    db = await openDb();
    await migrateToLatest(db);
    app = createApp({
      db,
      clock: () => now,
      verifyIdToken,
      oidc: { issuer: "https://issuer.example.com", clientId: "komado-test" },
      storage,
      assetSigningKey: "test-signing-key",
      limits: { ...DEFAULT_LIMITS, ...limits },
      retentionDays,
      ...(publicOrigin ? { publicOrigin } : {}),
    });
  });

  afterAll(() => db.destroy());

  const request: Harness["request"] = async (method, path, headers, body) =>
    app.request(path, { method, headers, ...(body ? { body } : {}) });

  const call: Harness["call"] = async (method, path, { token, body } = {}) =>
    app.request(path, {
      method,
      ...(body === undefined
        ? {}
        : { body: typeof body === "string" ? body : JSON.stringify(body) }),
      headers: {
        "content-type": "application/json",
        ...(token ? { authorization: `Bearer ${token}` } : {}),
      },
    });

  return {
    get db() {
      return db;
    },
    storage,
    call,
    request,
    async signIn(subject) {
      const response = await call("POST", "/v1/auth/token", { body: { idToken: subject } });
      return ((await response.json()) as Schemas["TokenResponse"]).accessToken;
    },
    setNow(date) {
      now = date;
    },
    advance(ms) {
      now = new Date(now.getTime() + ms);
    },
  };
}

export const json = <T>(response: Response) => response.json() as Promise<T>;
