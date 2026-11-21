// SPDX-License-Identifier: Apache-2.0
import { base64url } from "jose";

/** Lifetime of upload and download URLs (D-065). */
export const URL_SECONDS = 15 * 60;

const keys = new Map<string, Promise<CryptoKey>>();

/** The imported key, once per process; the signing key does not change while the server runs. */
function hmacKey(key: string): Promise<CryptoKey> {
  let imported = keys.get(key);
  if (!imported) {
    imported = crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode(key),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign", "verify"],
    );
    keys.set(key, imported);
  }
  return imported;
}

const message = (method: string, assetId: string, expires: number | string) =>
  new TextEncoder().encode(`${method}\n${assetId}\n${expires}`);

/** A URL to the asset's content for one method, valid for URL_SECONDS (D-065). */
export async function signedContentUrl(
  key: string,
  origin: string,
  method: "GET" | "PUT",
  assetId: string,
  now: Date,
): Promise<{ url: string; expiresAt: string }> {
  // Whole seconds, so the expiry in the URL and in the response agree.
  const expires = Math.floor(now.getTime() / 1000) + URL_SECONDS;
  const signature = await crypto.subtle.sign(
    "HMAC",
    await hmacKey(key),
    message(method, assetId, expires),
  );
  const url = new URL(`/v1/assets/${assetId}/content`, origin);
  url.searchParams.set("expires", String(expires));
  url.searchParams.set("sig", base64url.encode(new Uint8Array(signature)));
  return { url: url.toString(), expiresAt: new Date(expires * 1000).toISOString() };
}

/** Whether a signature is valid for this method and asset and has not expired; checked in constant time. */
export async function verifySignature(
  key: string,
  method: "GET" | "PUT",
  assetId: string,
  expires: string | undefined,
  sig: string | undefined,
  now: Date,
): Promise<boolean> {
  if (!expires || !sig || !/^\d+$/.test(expires)) return false;
  if (Number(expires) * 1000 < now.getTime()) return false;
  let signature: Uint8Array;
  try {
    signature = base64url.decode(sig);
  } catch {
    return false;
  }
  return crypto.subtle.verify(
    "HMAC",
    await hmacKey(key),
    signature,
    message(method, assetId, expires),
  );
}
