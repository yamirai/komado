// SPDX-License-Identifier: Apache-2.0
import { exportJWK, generateKeyPair, SignJWT } from "jose";
import { beforeAll, expect, it } from "vitest";
import { createOidcVerifier, SignInDomainNotAllowed } from "../src/core/auth/oidc";

const issuer = "https://issuer.example.com";
const clientId = "komado-client";
let sign: (claims: {
  iss?: string;
  aud?: string;
  sub?: string;
  email?: string;
  email_verified?: boolean;
}) => Promise<string>;
let fakeFetch: typeof fetch;

beforeAll(async () => {
  const { publicKey, privateKey } = await generateKeyPair("RS256");
  const jwk = { ...(await exportJWK(publicKey)), kid: "k1", alg: "RS256", use: "sig" };
  fakeFetch = (async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url === `${issuer}/.well-known/openid-configuration`) {
      return Response.json({ issuer, jwks_uri: `${issuer}/jwks` });
    }
    if (url === `${issuer}/jwks`) return Response.json({ keys: [jwk] });
    return new Response("not found", { status: 404 });
  }) as typeof fetch;
  sign = ({ iss = issuer, aud = clientId, sub = "user-1", ...extra }) =>
    new SignJWT({ sub, ...extra })
      .setProtectedHeader({ alg: "RS256", kid: "k1" })
      .setIssuer(iss)
      .setAudience(aud)
      .setIssuedAt()
      .setExpirationTime("5m")
      .sign(privateKey);
});

it("accepts a token signed by the issuer for this client", async () => {
  const verify = createOidcVerifier({ issuer, clientId }, fakeFetch);
  await expect(verify(await sign({}))).resolves.toEqual({ issuer, subject: "user-1" });
});

it("rejects a token for another client or from another issuer", async () => {
  const verify = createOidcVerifier({ issuer, clientId }, fakeFetch);
  await expect(verify(await sign({ aud: "someone-else" }))).rejects.toThrow();
  await expect(verify(await sign({ iss: "https://evil.example.com" }))).rejects.toThrow();
});

it("rejects a token signed with another key", async () => {
  const verify = createOidcVerifier({ issuer, clientId }, fakeFetch);
  const { privateKey } = await generateKeyPair("RS256");
  const forged = await new SignJWT({ sub: "user-1" })
    .setProtectedHeader({ alg: "RS256", kid: "k1" })
    .setIssuer(issuer)
    .setAudience(clientId)
    .setExpirationTime("5m")
    .sign(privateKey);
  await expect(verify(forged)).rejects.toThrow();
});

it("lets only verified addresses in the allowed domains sign in when domains are set", async () => {
  const verify = createOidcVerifier(
    { issuer, clientId, allowedDomains: ["example.com"] },
    fakeFetch,
  );
  await expect(
    verify(await sign({ email: "ann@EXAMPLE.com", email_verified: true })),
  ).resolves.toEqual({
    issuer,
    subject: "user-1",
  });
  for (const claims of [
    { email: "ann@example.com", email_verified: false },
    { email: "ann@example.com.evil.test", email_verified: true },
    { email_verified: true },
  ]) {
    await expect(verify(await sign(claims))).rejects.toBeInstanceOf(SignInDomainNotAllowed);
  }
  // Without domains every account signs in, and the address is never returned.
  const open = createOidcVerifier({ issuer, clientId }, fakeFetch);
  await expect(open(await sign({ email: "bo@other.test" }))).resolves.toEqual({
    issuer,
    subject: "user-1",
  });
});

it("gives up on a discovery request that never answers", async () => {
  let signal: AbortSignal | undefined;
  const stalled = ((_input: RequestInfo | URL, init?: RequestInit) => {
    signal = init?.signal ?? undefined;
    return new Promise<Response>((_resolve, reject) =>
      signal?.addEventListener("abort", () => reject(signal?.reason)),
    );
  }) as typeof fetch;
  const verify = createOidcVerifier({ issuer, clientId }, stalled);
  const result = verify(await sign({}));
  expect(signal).toBeInstanceOf(AbortSignal);
  await expect(result).rejects.toThrow();
}, 10_000);
