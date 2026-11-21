// SPDX-License-Identifier: Apache-2.0

const ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

type IdPrefix = "usr" | "qst" | "thr" | "rep" | "dec" | "con" | "ast" | "ses";

let lastTime = -1;
let lastRandom: number[] = [];

/**
 * A type prefix and a ULID (D-063): 48-bit milliseconds, then 80 random bits, in Crockford base32.
 * Within one millisecond the random part counts up from the last one, so IDs made one after another
 * in this process sort in the order they were made, as with replies to the same question.
 */
export function newId(prefix: IdPrefix): string {
  // A clock stepped back keeps the last time, so IDs still sort in the order they were made.
  const now = Math.max(Date.now(), lastTime);
  if (now === lastTime) {
    lastRandom = increment(lastRandom);
  } else {
    lastTime = now;
    lastRandom = [...crypto.getRandomValues(new Uint8Array(16))].map((byte) => byte % 32);
  }
  let time = "";
  for (let t = now, i = 0; i < 10; i++, t = Math.floor(t / 32)) {
    time = ALPHABET[t % 32] + time;
  }
  return `${prefix}_${time}${lastRandom.map((digit) => ALPHABET[digit]).join("")}`;
}

/** The random part plus one, in base 32; it wraps only after 2^80 IDs in one millisecond. */
function increment(digits: number[]): number[] {
  const next = [...digits];
  for (let i = next.length - 1; i >= 0; i--) {
    if (next[i]! < 31) {
      next[i]! += 1;
      return next;
    }
    next[i] = 0;
  }
  return next;
}
