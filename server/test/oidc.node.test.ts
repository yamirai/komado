// SPDX-License-Identifier: Apache-2.0
import { exportJWK, generateKeyPair, SignJWT } from "jose";
import { beforeAll, expect, it } from "vitest";
import { createOidcVerifier } from "../src/core/auth/oidc";

const issuer = "https://issuer.example.com";
const clientId = "komado-client";
let sign: (claims: { iss?: string; aud?: string; sub?: string }) => Promise<string>;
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
  sign = ({ iss = issuer, aud = clientId, sub = "user-1" }) =>
    new SignJWT({ sub })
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
