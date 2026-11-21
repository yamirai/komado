// SPDX-License-Identifier: Apache-2.0
import { base64url } from "jose";

/** Lifetime of upload and download URLs (D-065). */
export const URL_SECONDS = 15 * 60;

async function hmac(key: string, message: string): Promise<string> {
  const cryptoKey = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(key),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", cryptoKey, new TextEncoder().encode(message));
  return base64url.encode(new Uint8Array(signature));
}

/** A URL to the asset's content, valid for one method until `expires` (seconds since the epoch). */
export async function signedContentUrl(
  key: string,
  origin: string,
  method: "GET" | "PUT",
  assetId: string,
  expires: number,
): Promise<string> {
  const url = new URL(`/v1/assets/${assetId}/content`, origin);
  url.searchParams.set("expires", String(expires));
  url.searchParams.set("sig", await hmac(key, `${method}\n${assetId}\n${expires}`));
  return url.toString();
}

/** Whether a signature is valid for this method and asset and has not expired. */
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
  const expected = await hmac(key, `${method}\n${assetId}\n${expires}`);
  // Compare in constant time.
  if (expected.length !== sig.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= expected.charCodeAt(i) ^ sig.charCodeAt(i);
  return diff === 0;
}
