// SPDX-License-Identifier: Apache-2.0
import { beforeAll, expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { choiceCard } from "./questions-contract";
import { json, type OpenDb, useHarness } from "./support/harness";
import { ask, connectMembers, type Member, member } from "./support/members";

type Found = { decisions: Schemas["Decision"][] };

/** Searching the decision log: only the user's own, by title or thread name (spec 6.4, 6.5). */
export function decisionsContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  let asker: Member;
  let answerer: Member;
  let outsider: Member;

  const decide = async (title: string, thread: string) => {
    const question = await ask(
      h,
      asker,
      choiceCard(answerer.handle, { title, thread: { title: thread } }),
    );
    await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", via: "app" },
    });
  };
  const search = async (who: Member, query: string) =>
    json<Found>(await h.call("GET", `/v1/decisions${query}`, { token: who.token }));

  beforeAll(async () => {
    asker = await member(h, "asker_d");
    answerer = await member(h, "answerer_d");
    outsider = await member(h, "outsider_d");
    await connectMembers(h, asker, answerer);
    await decide("Where the Save button goes", "Book form");
    await decide("Cache size", "Storage tuning");
    await decide("保存ボタンの位置", "本の登録画面");
    await decide("100% width_header", "Layout");
    await decide('The "Done" label', "Wording");
  });

  it("finds decisions by title or thread name, newest first", async () => {
    expect((await search(asker, "?q=save")).decisions.map((d) => d.card.title)).toEqual([
      "Where the Save button goes",
    ]);
    expect((await search(answerer, "?q=STORAGE")).decisions.map((d) => d.card.title)).toEqual([
      "Cache size",
    ]);
    expect(
      (await search(asker, `?q=${encodeURIComponent("登録画面")}`)).decisions.map(
        (d) => d.card.title,
      ),
    ).toEqual(["保存ボタンの位置"]);
    const all = (await search(asker, "")).decisions.map((d) => d.card.title);
    expect(all).toEqual([
      'The "Done" label',
      "100% width_header",
      "保存ボタンの位置",
      "Cache size",
      "Where the Save button goes",
    ]);
    expect((await search(asker, "?limit=2")).decisions).toHaveLength(2);
  });

  it("matches % and _ as themselves, and shows nobody else's decisions", async () => {
    expect(
      (await search(asker, `?q=${encodeURIComponent("0% w")}`)).decisions.map((d) => d.card.title),
    ).toEqual(["100% width_header"]);
    // As a LIKE wildcard "_" would match the "t" of "width".
    expect((await search(asker, "?q=wid_h")).decisions).toEqual([]);
    expect((await search(asker, `?q=${encodeURIComponent("%")}`)).decisions).toHaveLength(1);
    expect((await search(outsider, "")).decisions).toEqual([]);
    expect(
      (await search(asker, `?q=${encodeURIComponent('"done"')}`)).decisions.map(
        (d) => d.card.title,
      ),
    ).toEqual(['The "Done" label']);
    expect((await h.call("GET", "/v1/decisions?limit=0", { token: asker.token })).status).toBe(400);
  });
}
