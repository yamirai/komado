// SPDX-License-Identifier: Apache-2.0
import { beforeAll, expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { choiceCard } from "./questions-contract";
import { json, type OpenDb, useHarness } from "./support/harness";
import { ask, connectMembers, type Member, member } from "./support/members";

/** Cancelling a question (spec 4). */
export function cancelContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  let asker: Member;
  let answerer: Member;

  beforeAll(async () => {
    asker = await member(h, "asker_c");
    answerer = await member(h, "answerer_c");
    await connectMembers(h, asker, answerer);
  });

  const cancel = (id: string, token: string, version: number) =>
    h.call("POST", `/v1/questions/${id}/cancel`, { token, body: { version } });

  it("lets the asker cancel an open question, after which answers are refused", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle));
    const response = await cancel(question.id, asker.token, 1);
    expect(response.status).toBe(200);
    expect(await json<Schemas["Question"]>(response)).toMatchObject({
      state: "cancelled",
      version: 2,
    });

    const answer = await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 2, optionId: "A", via: "app" },
    });
    expect(answer.status).toBe(409);
    expect(await answer.json()).toMatchObject({ code: "cancelled" });
  });

  it("lets only the asker cancel, and not after the decision or with an old version", async () => {
    const question = await ask(h, asker, choiceCard(answerer.handle));
    expect((await cancel(question.id, answerer.token, 1)).status).toBe(403);

    await h.db.updateTable("questions").set({ version: 2 }).where("id", "=", question.id).execute();
    const stale = await cancel(question.id, asker.token, 1);
    expect(stale.status).toBe(409);
    expect(await stale.json()).toMatchObject({ code: "version_conflict" });

    await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 2, optionId: "A", via: "app" },
    });
    const late = await cancel(question.id, asker.token, 3);
    expect(late.status).toBe(409);
    expect(await late.json()).toMatchObject({ code: "already_decided" });
  });
}
