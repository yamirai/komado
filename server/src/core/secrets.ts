// SPDX-License-Identifier: Apache-2.0
import { ProblemError } from "./problem";

/** Secrets in well-known formats that must never reach another person (spec 6.7, 9). */
const PATTERNS: [name: string, pattern: RegExp][] = [
  ["private key", /-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----/],
  ["AWS access key", /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/],
  ["GitHub token", /\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{60,})\b/],
  ["GitLab token", /\bglpat-[A-Za-z0-9_-]{20,}\b/],
  ["Slack token", /\bxox[abposr]-[A-Za-z0-9-]{10,}\b/],
  ["Stripe key", /\b(?:sk|rk)_live_[A-Za-z0-9]{20,}\b/],
  ["OpenAI or Anthropic key", /\bsk-(?:ant-|proj-)?[A-Za-z0-9_-]{20,}\b/],
  ["Google API key", /\bAIza[0-9A-Za-z_-]{35}\b/],
];

function strings(value: unknown, out: string[] = []): string[] {
  if (typeof value === "string") out.push(value);
  else if (Array.isArray(value)) for (const item of value) strings(item, out);
  else if (value && typeof value === "object")
    for (const item of Object.values(value)) strings(item, out);
  return out;
}

/** Rejects any text inside `value` that looks like a known secret; names the kind, never the value. */
export function rejectSecrets(value: unknown): void {
  for (const text of strings(value)) {
    for (const [name, pattern] of PATTERNS) {
      if (pattern.test(text)) {
        throw new ProblemError(
          422,
          "secret_detected",
          "The content looks like it contains a secret",
          `Remove the ${name} before sending`,
        );
      }
    }
  }
}
