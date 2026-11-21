// SPDX-License-Identifier: Apache-2.0
import { base64url } from "jose";

/** 32 random bytes, base64url-encoded. */
export function newToken(): string {
  return base64url.encode(crypto.getRandomValues(new Uint8Array(32)));
}

/** Hex SHA-256; tokens are stored only in this form (D-058). */
export async function hashToken(token: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}
