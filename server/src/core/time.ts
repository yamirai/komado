// SPDX-License-Identifier: Apache-2.0

/** The ISO 8601 time `seconds` after `now`. */
export function isoAfter(now: Date, seconds: number): string {
  return new Date(now.getTime() + seconds * 1000).toISOString();
}

/** The ISO 8601 time `seconds` before `now`. */
export function isoBefore(now: Date, seconds: number): string {
  return isoAfter(now, -seconds);
}
