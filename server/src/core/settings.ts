// SPDX-License-Identifier: Apache-2.0
import { DEFAULT_LIMITS, type Limits } from "./limits";

export interface Settings {
  /** Undefined keeps posts and events without limit (D-088). */
  retentionDays: number | undefined;
  limits: Limits;
  /** Email domains allowed to sign in, lowercased; empty allows every account (D-080). */
  signInDomains: string[];
}

/** questionsPerSessionPer10Minutes becomes LIMIT_QUESTIONS_PER_SESSION_PER_10_MINUTES. */
export function limitVariable(key: string): string {
  const words = key.replace(/([a-z0-9])([A-Z])/g, "$1_$2").replace(/([a-z])([0-9])/g, "$1_$2");
  return `LIMIT_${words.toUpperCase()}`;
}

/**
 * Server settings from the environment, the same on Workers and Node.js: RETENTION_DAYS (spec 6.6)
 * and LIMIT_<NAME> for each send-rate limit, such as LIMIT_QUESTIONS_PER_HOUR (D-036).
 */
export function settingsFromEnv(env: object): Settings {
  const number = <T>(name: string, fallback: T) => {
    const value = (env as Record<string, unknown>)[name];
    if (value === undefined || value === "") return fallback;
    const parsed = Number(value);
    if (!Number.isFinite(parsed) || parsed <= 0)
      throw new Error(`${name} must be a positive number`);
    return parsed;
  };
  const limits = Object.fromEntries(
    Object.entries(DEFAULT_LIMITS).map(([key, fallback]) => [
      key,
      number(limitVariable(key), fallback),
    ]),
  ) as Limits;
  // A misspelt limit would otherwise be ignored silently.
  const known = new Set(Object.keys(DEFAULT_LIMITS).map(limitVariable));
  const unknown = Object.keys(env).filter((name) => name.startsWith("LIMIT_") && !known.has(name));
  if (unknown.length > 0) throw new Error(`Unknown setting: ${unknown.join(", ")}`);
  const domains = (env as Record<string, unknown>).SIGN_IN_DOMAINS;
  const signInDomains = (typeof domains === "string" ? domains : "")
    .split(",")
    .map((domain) => domain.trim().replace(/^@/, "").toLowerCase())
    .filter((domain) => domain !== "");
  return { retentionDays: number("RETENTION_DAYS", undefined), limits, signInDomains };
}
