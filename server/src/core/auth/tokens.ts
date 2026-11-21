// SPDX-License-Identifier: Apache-2.0
import { base64url } from "jose";
import { sha256Hex } from "../hash";

/** 32 random bytes, base64url-encoded. */
export function newToken(): string {
  return base64url.encode(crypto.getRandomValues(new Uint8Array(32)));
}

/** Tokens are stored only in this form (D-058). */
export function hashToken(token: string): Promise<string> {
  return sha256Hex(token);
}
