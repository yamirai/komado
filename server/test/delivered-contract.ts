// SPDX-License-Identifier: Apache-2.0
import { beforeAll, expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { choiceCard } from "./questions-contract";
import { json, type OpenDb, useHarness } from "./support/harness";
import { ask, connectMembers, type Member, member } from "./support/members";

/** Recording that the decision reached the asking session (spec 4, 6.4). */
export function deliveredContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  let asker: Member;
  let answerer: Member;

  beforeAll(async () => {
    asker = await member(h, "asker_d");
    answerer = await member(h, "answerer_d");
    await connectMembers(h, asker, answerer);
  });

  const delivered = (id: string, token: string) =>
    h.call("POST", `/v1/questions/${id}/delivered`, { token });

  it("moves a decided question to delivered, once", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle));
    const early = await delivered(question.id, asker.token);
    expect(early.status).toBe(409);
    expect(await early.json()).toMatchObject({ code: "not_decided" });

    await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "B", via: "app" },
    });
    expect((await delivered(question.id, answerer.token)).status).toBe(403);

    const response = await delivered(question.id, asker.token);
    expect(response.status).toBe(200);
    expect(await json<Schemas["Question"]>(response)).toMatchObject({
      state: "delivered",
      version: 3,
    });

    const twice = await delivered(question.id, asker.token);
    expect(twice.status).toBe(409);
    expect(await twice.json()).toMatchObject({ code: "already_delivered" });
  });

  it("keeps the decision readable after delivery", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle));
    await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", via: "app" },
    });
    await delivered(question.id, asker.token);
    const detail = await json<Schemas["QuestionDetail"]>(
      await h.call("GET", `/v1/questions/${question.id}`, { token: answerer.token }),
    );
    expect(detail.decision).toMatchObject({ optionId: "A" });
  });
}
