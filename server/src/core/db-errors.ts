// SPDX-License-Identifier: Apache-2.0

/** True for a unique constraint violation from PostgreSQL (23505), SQLite or D1. */
export function isUniqueViolation(error: unknown): boolean {
  if (typeof error !== "object" || error === null) return false;
  if ((error as { code?: unknown }).code === "23505") return true;
  const message = String((error as { message?: unknown }).message ?? "");
  return /UNIQUE constraint failed|duplicate key value/i.test(message);
}
