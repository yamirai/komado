// SPDX-License-Identifier: Apache-2.0
import { createRemoteJWKSet, customFetch, jwtVerify } from "jose";

export interface VerifiedIdentity {
  issuer: string;
  subject: string;
}

/** Checks an ID token from the sign-in flow and returns who it identifies. */
export type IdTokenVerifier = (idToken: string) => Promise<VerifiedIdentity>;

interface OidcConfig {
  issuer: string;
  clientId: string;
}

/**
 * Verifies ID tokens against the issuer's JWKS, found through OIDC discovery (D-058).
 * The `hd` claim and the email address are not used (D-007).
 */
export function createOidcVerifier(
  { issuer, clientId }: OidcConfig,
  // Wrapped: Workers reject the global fetch called with another `this`, as jose does.
  fetchImpl: typeof fetch = (input, init) => fetch(input, init),
): IdTokenVerifier {
  let jwks: ReturnType<typeof createRemoteJWKSet> | undefined;

  return async (idToken) => {
    if (!jwks) {
      const discovery = await fetchImpl(
        `${issuer.replace(/\/$/, "")}/.well-known/openid-configuration`,
      );
      if (!discovery.ok) throw new Error(`OIDC discovery failed: ${discovery.status}`);
      const { jwks_uri } = (await discovery.json()) as { jwks_uri: string };
      jwks = createRemoteJWKSet(new URL(jwks_uri), { [customFetch]: fetchImpl });
    }
    const { payload } = await jwtVerify(idToken, jwks, { issuer, audience: clientId });
    if (!payload.sub) throw new Error("ID token has no subject");
    return { issuer, subject: payload.sub };
  };
}
