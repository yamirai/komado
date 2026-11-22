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
  /** Lowercased domains whose verified email addresses may sign in; empty or absent allows every account. */
  allowedDomains?: string[];
}

/** The account's verified email domain is not one the server allows (D-080). */
export class SignInDomainNotAllowed extends Error {}

/**
 * Verifies ID tokens against the issuer's JWKS, found through OIDC discovery (D-058).
 * The `hd` claim is not used and the email address is never stored (D-007); with allowed domains,
 * the verified address's domain is only checked (D-080).
 */
export function createOidcVerifier(
  { issuer, clientId, allowedDomains = [] }: OidcConfig,
  // Wrapped: Workers reject the global fetch called with another `this`, as jose does.
  fetchImpl: typeof fetch = (input, init) => fetch(input, init),
): IdTokenVerifier {
  let jwks: ReturnType<typeof createRemoteJWKSet> | undefined;

  return async (idToken) => {
    if (!jwks) {
      // jose bounds its JWKS requests to 5 seconds; discovery gets the same, so a stalled
      // provider fails sign-in instead of holding the request open.
      const discovery = await fetchImpl(
        `${issuer.replace(/\/$/, "")}/.well-known/openid-configuration`,
        { signal: AbortSignal.timeout(5000) },
      );
      if (!discovery.ok) throw new Error(`OIDC discovery failed: ${discovery.status}`);
      const { jwks_uri } = (await discovery.json()) as { jwks_uri: string };
      jwks = createRemoteJWKSet(new URL(jwks_uri), { [customFetch]: fetchImpl });
    }
    const { payload } = await jwtVerify(idToken, jwks, { issuer, audience: clientId });
    if (!payload.sub) throw new Error("ID token has no subject");
    if (allowedDomains.length > 0) {
      const email = typeof payload.email === "string" ? payload.email : "";
      const verified = payload.email_verified === true || payload.email_verified === "true";
      const domain = email.slice(email.lastIndexOf("@") + 1).toLowerCase();
      if (!verified || !email.includes("@") || !allowedDomains.includes(domain)) {
        throw new SignInDomainNotAllowed();
      }
    }
    return { issuer, subject: payload.sub };
  };
}
