// SPDX-License-Identifier: Apache-2.0
import { beforeAll, expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { choiceCard } from "./questions-contract";
import { json, type OpenDb, useHarness } from "./support/harness";
import { answer, ask, connectMembers, type Member, member } from "./support/members";

type Question = Schemas["Question"];

/** Forwarding a question to someone the recipient is connected to (spec 4, 6.3, D-064). */
export function forwardContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  let asker: Member;
  let recipient: Member;
  let colleague: Member;
  let stranger: Member;

  beforeAll(async () => {
    asker = await member(h, "asker_f");
    recipient = await member(h, "recipient_f");
    colleague = await member(h, "colleague_f");
    stranger = await member(h, "stranger_f");
    await connectMembers(h, asker, recipient);
    // The colleague knows the recipient but not the asker.
    await connectMembers(h, recipient, colleague);
  });

  const forward = (id: string, who: Member, body: Record<string, unknown>) =>
    h.call("POST", `/v1/questions/${id}/forward`, { token: who.token, body });

  it("hands the question to a connection of the recipient, who answers it", async () => {
    const question = await ask(h, asker, choiceCard(recipient.handle, { title: "f1 forward" }));
    const forwarded = await forward(question.id, recipient, { version: 1, to: colleague.handle });
    expect(forwarded.status).toBe(200);
    expect(await json<Question>(forwarded)).toMatchObject({
      state: "open",
      version: 2,
      recipient: { userId: colleague.userId },
      forwardedFrom: [{ userId: recipient.userId }],
    });
    // The former recipient still reads it but can no longer answer.
    expect(
      (await h.call("GET", `/v1/questions/${question.id}`, { token: recipient.token })).status,
    ).toBe(200);
    const stale = await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: recipient.token,
      body: { version: 2, optionId: "A", via: "app" },
    });
    expect(stale.status).toBe(409);
    expect(await stale.json()).toMatchObject({ code: "forwarded" });
    // The colleague and the asker talk about this question without being connected.
    const asked = await h.call("POST", `/v1/questions/${question.id}/replies`, {
      token: colleague.token,
      body: { version: 2, body: "Which release?" },
    });
    expect(asked.status).toBe(201);
    const supplemented = await h.call("POST", `/v1/questions/${question.id}/replies`, {
      token: asker.token,
      body: { version: 3, body: "The next one." },
    });
    expect(supplemented.status).toBe(201);
    const decided = await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: colleague.token,
      body: { version: 4, optionId: "B", via: "app" },
    });
    expect(decided.status).toBe(200);
  });

  it("forwards only from the recipient, to a connection other than the asker", async () => {
    const question = await ask(h, asker, choiceCard(recipient.handle, { title: "f2 forward" }));
    const unconnected = await forward(question.id, recipient, { version: 1, to: stranger.handle });
    expect(unconnected.status).toBe(422);
    expect(await unconnected.json()).toMatchObject({ code: "recipient_not_connected" });
    expect((await forward(question.id, recipient, { version: 1, to: asker.handle })).status).toBe(
      422,
    );
    expect((await forward(question.id, asker, { version: 1, to: recipient.handle })).status).toBe(
      403,
    );
    expect(
      (await forward(question.id, stranger, { version: 1, to: recipient.handle })).status,
    ).toBe(404);
    const old = await forward(question.id, recipient, { version: 7, to: colleague.handle });
    expect(old.status).toBe(409);
    expect(await old.json()).toMatchObject({ code: "version_conflict" });
  });

  it("takes a question back to someone who forwarded it, keeping the history in order", async () => {
    const question = await ask(h, asker, choiceCard(recipient.handle, { title: "f3 forward" }));
    expect(
      (await forward(question.id, recipient, { version: 1, to: colleague.handle })).status,
    ).toBe(200);
    const back = await forward(question.id, colleague, { version: 2, to: recipient.handle });
    expect(back.status).toBe(200);
    expect(await json<Question>(back)).toMatchObject({
      recipient: { userId: recipient.userId },
      forwardedFrom: [{ userId: colleague.userId }],
    });
    expect((await answer(h, recipient, question.id, 3)).status).toBe(200);
    expect((await answer(h, colleague, question.id, 3)).status).toBe(409);
  });
}
