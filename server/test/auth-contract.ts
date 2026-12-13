// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import { API_VERSIONS, MAX_JSON_BODY_BYTES } from "../src/core/app";
import { SignInDomainNotAllowed } from "../src/core/auth/oidc";
import type { Schemas } from "../src/core/contract";
import { json, type OpenDb, useHarness } from "./support/harness";

type Tokens = Schemas["TokenResponse"];

// Sign-in and token handling, run against every database the server supports (D-122, D-058).
export function authContract(openDb: OpenDb): void {
  const h = useHarness(openDb, {
    verifyIdToken: async (token) => {
      if (token.startsWith("outsider:")) throw new SignInDomainNotAllowed();
      if (!token.startsWith("valid:")) throw new Error("bad signature");
      return { issuer: "https://issuer.example.com", subject: token.slice("valid:".length) };
    },
  });
  const start = new Date("2026-11-21T00:00:00.000Z");

  const token = (body: unknown) => h.call("POST", "/v1/auth/token", { body });
  // GET /v1/me stands in for any route that needs a signed-in user.
  const whoami = (accessToken: string) => h.call("GET", "/v1/me", { token: accessToken });

  it("publishes its API versions, added features and sign-in provider without signing in", async () => {
    const response = await h.call("GET", "/.well-known/komado");
    expect(response.status).toBe(200);
    expect(await json(response)).toEqual({
      apiVersions: API_VERSIONS,
      // v1.0 has no features added after it (D-132).
      features: [],
      oidc: { issuer: "https://issuer.example.com", clientId: "komado-test" },
    });
  });

  it("refuses an account outside the allowed domains with its own code", async () => {
    const response = await token({ idToken: "outsider:carol" });
    expect(response.status).toBe(403);
    expect(await json(response)).toMatchObject({ code: "domain_not_allowed" });
  });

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

    const users = await h.db.selectFrom("users").select("oidc_subject").execute();
    expect(users.filter((u) => u.oidc_subject === "alice")).toHaveLength(1);
  });

  it("stores only hashes of the tokens", async () => {
    const { accessToken, refreshToken } = await json<Tokens>(
      await token({ idToken: "valid:hash" }),
    );
    const rows = await h.db.selectFrom("sessions").selectAll().execute();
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

  it("ends a sign-in by its refresh token, without an access token (D-106)", async () => {
    const revoke = (body: unknown) => h.call("POST", "/v1/auth/revoke", { body });
    const issued = await json<Tokens>(await token({ idToken: "valid:dave" }));
    const other = await json<Tokens>(await token({ idToken: "valid:dave" }));
    expect((await revoke({ refreshToken: issued.refreshToken })).status).toBe(204);
    expect((await whoami(issued.accessToken)).status).toBe(401);
    expect((await token({ refreshToken: issued.refreshToken })).status).toBe(401);
    // Another sign-in of the same user goes on; an unknown or ended token is not an error.
    expect((await whoami(other.accessToken)).status).toBe(200);
    expect((await revoke({ refreshToken: issued.refreshToken })).status).toBe(204);
    expect((await revoke({ refreshToken: "unknown" })).status).toBe(204);
    expect((await revoke({})).status).toBe(422);
  });

  it("expires access tokens after an hour and refresh tokens after 30 days", async () => {
    const issued = await json<Tokens>(await token({ idToken: "valid:carol" }));
    h.setNow(new Date(start.getTime() + 3600 * 1000 + 1));
    const expired = await whoami(issued.accessToken);
    expect(expired.status).toBe(401);
    expect(await expired.json()).toMatchObject({ code: "unauthenticated" });

    h.setNow(new Date(start.getTime() + 30 * 24 * 3600 * 1000 + 1));
    expect((await token({ refreshToken: issued.refreshToken })).status).toBe(401);
    h.setNow(start);
  });

  it("accepts the bearer scheme in any case and challenges without a token", async () => {
    const { accessToken } = await json<Tokens>(await token({ idToken: "valid:case" }));
    const lower = await h.call("GET", "/v1/me");
    expect(lower.status).toBe(401);
    expect(lower.headers.get("www-authenticate")).toBe("Bearer");
    const response = await h.request("GET", "/v1/me", { authorization: `bearer ${accessToken}` });
    expect(response.status).toBe(200);
  });

  it("rejects requests without a bearer token", async () => {
    expect((await h.call("GET", "/v1/me")).status).toBe(401);
    expect((await whoami("unknown")).status).toBe(401);
  });

  it("refuses a body over the JSON limit before reading it, even before sign-in (D-099)", async () => {
    const tooLarge = await h.call("POST", "/v1/auth/token", {
      body: { idToken: "a".repeat(MAX_JSON_BODY_BYTES) },
    });
    expect(tooLarge.status).toBe(413);
    expect(await tooLarge.json()).toMatchObject({ code: "too_large" });
    const tooLong = await h.call("POST", "/v1/auth/token", { body: { idToken: "a".repeat(8193) } });
    expect(tooLong.status).toBe(422);
    const refresh = await h.call("POST", "/v1/auth/token", {
      body: { refreshToken: "a".repeat(257) },
    });
    expect(refresh.status).toBe(422);
  });
}
