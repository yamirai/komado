// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { afterAll, beforeAll, expect, it } from "vitest";
import { migrateToLatest } from "../src/adapters/migrate";
import { createApp } from "../src/core/app";
import { requireUser } from "../src/core/env";
import type { Schemas } from "../src/core/contract";
import type { Database } from "../src/core/schema";

const issuer = "https://issuer.example.com";

type Tokens = Schemas["TokenResponse"];
const json = <T>(response: Response) => response.json() as Promise<T>;

// Sign-in and token handling, run against every database the server supports (D-006, D-058).
export function authContract(openDb: () => Kysely<Database>): void {
  let db: Kysely<Database>;
  let now = new Date("2026-11-21T00:00:00.000Z");
  let app: ReturnType<typeof createApp>;

  beforeAll(async () => {
    db = openDb();
    await migrateToLatest(db);
    app = createApp({
      db,
      clock: () => now,
      verifyIdToken: async (token) => {
        if (!token.startsWith("valid:")) throw new Error("bad signature");
        return { issuer, subject: token.slice("valid:".length) };
      },
    });
    app.get("/whoami", requireUser, (c) => c.json({ userId: c.var.userId }));
  });

  afterAll(() => db.destroy());

  const token = (body: unknown) =>
    app.request("/v1/auth/token", {
      method: "POST",
      body: typeof body === "string" ? body : JSON.stringify(body),
      headers: { "content-type": "application/json" },
    });
  const whoami = (accessToken: string) =>
    app.request("/whoami", { headers: { authorization: `Bearer ${accessToken}` } });

  it("signs a user in with an ID token, creating the account once", async () => {
    const first = await token({ idToken: "valid:alice" });
    expect(first.status).toBe(200);
    const tokens = await json<Tokens>(first);
    expect(tokens).toMatchObject({ expiresIn: 3600 });
    expect(tokens.accessToken).toMatch(/^[\w-]{43}$/);

    const second = await json<Tokens>(await token({ idToken: "valid:alice" }));
    const a = await json<{ userId: string }>(await whoami(tokens.accessToken));
    const b = await json<{ userId: string }>(await whoami(second.accessToken));
    expect(a.userId).toMatch(/^usr_/);
    expect(b.userId).toBe(a.userId);

    const users = await db.selectFrom("users").select("oidc_subject").execute();
    expect(users.filter((u) => u.oidc_subject === "alice")).toHaveLength(1);
  });

  it("stores only hashes of the tokens", async () => {
    const { accessToken, refreshToken } = await json<Tokens>(
      await token({ idToken: "valid:hash" }),
    );
    const rows = await db.selectFrom("sessions").selectAll().execute();
    const stored = JSON.stringify(rows);
    expect(stored).not.toContain(accessToken);
    expect(stored).not.toContain(refreshToken);
  });

  it("rejects an ID token that does not verify", async () => {
    const response = await token({ idToken: "forged" });
    expect(response.status).toBe(401);
    expect(await response.json()).toMatchObject({ code: "invalid_grant" });
  });

  it("rejects bodies that do not match the contract", async () => {
    for (const body of [{}, { idToken: "valid:x", refreshToken: "r" }, { idToken: 1 }]) {
      const response = await token(body);
      expect(response.status).toBe(422);
      expect(await response.json()).toMatchObject({ code: "invalid_request" });
    }
    const malformed = await token("{not json");
    expect(malformed.status).toBe(400);
    expect(await malformed.json()).toMatchObject({ code: "invalid_json" });
  });

  it("rotates refresh tokens so that each works once", async () => {
    const issued = await json<Tokens>(await token({ idToken: "valid:bob" }));
    const refreshed = await token({ refreshToken: issued.refreshToken });
    expect(refreshed.status).toBe(200);
    const next = await json<Tokens>(refreshed);
    expect(next.refreshToken).not.toBe(issued.refreshToken);
    expect((await whoami(next.accessToken)).status).toBe(200);
    expect((await whoami(issued.accessToken)).status).toBe(401);

    const reused = await token({ refreshToken: issued.refreshToken });
    expect(reused.status).toBe(401);
  });

  it("expires access tokens after an hour and refresh tokens after 30 days", async () => {
    const issued = await json<Tokens>(await token({ idToken: "valid:carol" }));
    const start = now;
    now = new Date(start.getTime() + 3600 * 1000 + 1);
    const expired = await whoami(issued.accessToken);
    expect(expired.status).toBe(401);
    expect(await expired.json()).toMatchObject({ code: "unauthenticated" });

    now = new Date(start.getTime() + 30 * 24 * 3600 * 1000 + 1);
    expect((await token({ refreshToken: issued.refreshToken })).status).toBe(401);
    now = start;
  });

  it("rejects requests without a bearer token", async () => {
    expect((await app.request("/whoami")).status).toBe(401);
    expect((await whoami("unknown")).status).toBe(401);
  });
}
