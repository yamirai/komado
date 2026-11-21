// SPDX-License-Identifier: Apache-2.0
import { beforeAll, expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { sha256Hex } from "../src/core/hash";
import { assetsFor, decisionsFor, questionsFor } from "../src/core/scope";
import { choiceCard } from "./questions-contract";
import { json, type OpenDb, useHarness } from "./support/harness";
import { ask, connectMembers, type Member, member } from "./support/members";

/** Nobody but the parties reads a question, its decision or its files (spec 6.5, D-014). */
export function scopeContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  let asker: Member;
  let answerer: Member;
  let outsider: Member;
  let question: Schemas["Question"];
  let assetId: string;

  beforeAll(async () => {
    asker = await member(h, "asker_v");
    answerer = await member(h, "answerer_v");
    // Connected with the asker, so the only thing keeping them out is not being a party.
    outsider = await member(h, "outsider_v");
    await connectMembers(h, asker, answerer);
    await connectMembers(h, asker, outsider);

    const bytes = new TextEncoder().encode("<p>explainer</p>");
    const created = await json<{ asset: Schemas["AssetRef"]; uploadUrl: string }>(
      await h.call("POST", "/v1/assets", {
        token: asker.token,
        body: {
          kind: "html",
          mediaType: "text/html",
          size: bytes.byteLength,
          sha256: await sha256Hex(bytes),
        },
      }),
    );
    const upload = new URL(created.uploadUrl);
    await h.request("PUT", upload.pathname + upload.search, { "content-type": "text/html" }, bytes);
    assetId = created.asset.id;
    question = await ask(h, asker, { ...choiceCard(answerer.handle), explainer: created.asset });
    await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", note: "private note", via: "app" },
    });
  });

  it("answers every read by an outsider like a missing resource", async () => {
    for (const path of [`/v1/questions/${question.id}`, `/v1/assets/${assetId}`]) {
      expect((await h.call("GET", path, { token: outsider.token })).status).toBe(404);
      expect((await h.call("GET", path, { token: answerer.token })).status).toBe(200);
    }
    const sync = await json<{ events: { type: string }[] }>(
      await h.call("GET", "/v1/sync", { token: outsider.token }),
    );
    expect(sync.events.map((e) => e.type)).toEqual(["connection"]);
    expect(JSON.stringify(sync)).not.toContain(question.id);
    expect(JSON.stringify(sync)).not.toContain("private note");
  });

  it("returns nothing from the query layer for a non-party", async () => {
    const [questions, decisions, assets] = await Promise.all([
      questionsFor(h.db, outsider.userId).select("q.id").execute(),
      decisionsFor(h.db, outsider.userId).select("d.id").execute(),
      assetsFor(h.db, outsider.userId).select("a.id").execute(),
    ]);
    expect([questions, decisions, assets]).toEqual([[], [], []]);

    const [mine, decided, files] = await Promise.all([
      questionsFor(h.db, answerer.userId).select("q.id").execute(),
      decisionsFor(h.db, answerer.userId).select("d.question_id").execute(),
      assetsFor(h.db, answerer.userId).select("a.id").execute(),
    ]);
    expect(mine.map((q) => q.id)).toEqual([question.id]);
    expect(decided.map((d) => d.question_id)).toEqual([question.id]);
    expect(files.map((a) => a.id)).toEqual([assetId]);
  });
}
