// SPDX-License-Identifier: Apache-2.0

const ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

export type IdPrefix = "usr" | "qst" | "thr" | "rep" | "dec" | "con" | "ast" | "ses";

/** A type prefix and a ULID (D-053): 48-bit milliseconds, then 80 random bits, in Crockford base32. */
export function newId(prefix: IdPrefix, now: number = Date.now()): string {
  let time = "";
  for (let t = now, i = 0; i < 10; i++, t = Math.floor(t / 32)) {
    time = ALPHABET[t % 32] + time;
  }
  const random = crypto.getRandomValues(new Uint8Array(16));
  let rest = "";
  for (const byte of random) rest += ALPHABET[byte % 32];
  return `${prefix}_${time}${rest}`;
}
