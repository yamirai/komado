// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import { DEFAULT_LIMITS } from "../src/core/limits";
import { limitVariable, settingsFromEnv } from "../src/core/settings";

it("uses the defaults without settings", () => {
  expect(settingsFromEnv({})).toEqual({
    retentionDays: undefined,
    limits: DEFAULT_LIMITS,
    signInDomains: [],
  });
});

it("reads the retention period and each limit from the environment", () => {
  const settings = settingsFromEnv({ RETENTION_DAYS: "30", LIMIT_QUESTIONS_PER_HOUR: "10" });
  expect(settings.retentionDays).toBe(30);
  expect(settings.limits).toEqual({ ...DEFAULT_LIMITS, questionsPerHour: 10 });
});

it("refuses a value that is not a positive number", () => {
  expect(() => settingsFromEnv({ RETENTION_DAYS: "soon" })).toThrow("RETENTION_DAYS");
  expect(() => settingsFromEnv({ LIMIT_UPLOADS_PER_HOUR: "0" })).toThrow("LIMIT_UPLOADS_PER_HOUR");
});

it("names each limit's variable with underscores between words and numbers", () => {
  expect(limitVariable("questionsPerSessionPer10Minutes")).toBe(
    "LIMIT_QUESTIONS_PER_SESSION_PER_10_MINUTES",
  );
  expect(
    settingsFromEnv({ LIMIT_QUESTIONS_PER_SESSION_PER_10_MINUTES: "5" }).limits
      .questionsPerSessionPer10Minutes,
  ).toBe(5);
});

it("refuses a limit it does not know, such as a misspelt one", () => {
  expect(() => settingsFromEnv({ LIMIT_QUESTIONS_PER_HOURS: "5" })).toThrow(
    "LIMIT_QUESTIONS_PER_HOURS",
  );
});

it("reads the sign-in domains, lowercased and without a leading @", () => {
  expect(
    settingsFromEnv({ SIGN_IN_DOMAINS: " Example.com, @corp.example ,," }).signInDomains,
  ).toEqual(["example.com", "corp.example"]);
  expect(settingsFromEnv({}).signInDomains).toEqual([]);
});
