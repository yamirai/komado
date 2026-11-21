// SPDX-License-Identifier: Apache-2.0
import { beforeAll, expect, it } from "vitest";
import { aggregateMetrics } from "../src/core/metrics";
import { choiceCard } from "./questions-contract";
import { type OpenDb, useHarness } from "./support/harness";
import { ask, connectMembers, type Member, member } from "./support/members";

const start = new Date("2026-03-02T09:00:00.000Z");
const at = (minutes: number) => new Date(start.getTime() + minutes * 60_000);

/** The spec 10 metrics: from stored data, as counts, shares and durations only (D-077). */
export function metricsContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  let asker: Member;
  let answerer: Member;

  beforeAll(async () => {
    h.setNow(start);
    asker = await member(h, "asker_m");
    answerer = await member(h, "answerer_m");
    await connectMembers(h, asker, answerer);

    const urgent = await ask(
      h,
      asker,
      choiceCard(answerer.handle, { title: "m1", urgency: "blocking" }),
    );
    const soon = await ask(h, asker, choiceCard(answerer.handle, { title: "m2", urgency: "soon" }));
    const unclear = await ask(
      h,
      asker,
      choiceCard(answerer.handle, { title: "m3", thread: { title: "Retry" } }),
    );

    h.setNow(at(5));
    await h.call("POST", `/v1/questions/${urgent.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", via: "app" },
    });
    await h.call("POST", `/v1/questions/${urgent.id}/delivered`, { token: asker.token });
    await h.call("POST", `/v1/questions/${unclear.id}/replies`, {
      token: answerer.token,
      body: { version: 1, body: "Which one?" },
    });

    h.setNow(at(10));
    await h.call("POST", `/v1/questions/${soon.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "B", via: "app" },
    });
    await h.call("POST", `/v1/questions/${unclear.id}/cancel`, {
      token: asker.token,
      body: { version: 2 },
    });
    // Asked again in the same thread while the first was never decided.
    await ask(
      h,
      asker,
      choiceCard(answerer.handle, {
        title: "m4",
        thread: { id: unclear.threadId, title: "Retry" },
      }),
    );
  });

  it("reports times, shares and nothing that identifies anyone", async () => {
    const metrics = await aggregateMetrics(h.db, at(-1).toISOString(), at(120).toISOString());
    expect(metrics).toMatchObject({
      questions: 4,
      timeToDecision: {
        blocking: { decided: 1, medianMinutes: 5, p90Minutes: 5 },
        soon: { decided: 1, medianMinutes: 10 },
        whenever: { decided: 0, medianMinutes: null },
      },
      clarificationShare: 0.25,
      deliveredShare: 0.5,
      cancelledShare: 0.25,
      resentShare: 0.25,
    });
    const text = JSON.stringify(metrics);
    for (const id of [asker.userId, answerer.userId, asker.handle]) expect(text).not.toContain(id);
    expect(
      (await aggregateMetrics(h.db, at(500).toISOString(), at(600).toISOString()))
        .clarificationShare,
    ).toBeNull();
  });
}
