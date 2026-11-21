// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import { readStored } from "../src/core/assets/lifecycle";
import type { Schemas } from "../src/core/contract";
import { newId } from "../src/core/ids";
import { json, type OpenDb, useHarness } from "./support/harness";
import { uploadHtml } from "./support/members";

type Me = Schemas["Me"];

export function meContract(openDb: OpenDb): void {
  const h = useHarness(openDb);

  it("starts without an ID and sets the ID and display name the first time", async () => {
    const token = await h.signIn("me-first");
    const before = await json<Me>(await h.call("GET", "/v1/me", { token }));
    expect(before).toEqual({
      userId: expect.stringMatching(/^usr_/),
      away: false,
      discoverable: true,
    });

    const updated = await h.call("PATCH", "/v1/me", {
      token,
      body: { handle: "@first_user", displayName: "First" },
    });
    expect(updated.status).toBe(200);
    expect(await json<Me>(updated)).toMatchObject({ handle: "@first_user", displayName: "First" });
  });

  it("never changes an ID once set, and rejects an ID in use", async () => {
    const owner = await h.signIn("me-owner");
    await h.call("PATCH", "/v1/me", { token: owner, body: { handle: "@taken_id" } });

    const same = await h.call("PATCH", "/v1/me", { token: owner, body: { handle: "@taken_id" } });
    expect(same.status).toBe(200);
    const changed = await h.call("PATCH", "/v1/me", {
      token: owner,
      body: { handle: "@other_id" },
    });
    expect(changed.status).toBe(409);
    expect(await changed.json()).toMatchObject({ code: "handle_immutable" });

    const other = await h.signIn("me-other");
    const taken = await h.call("PATCH", "/v1/me", { token: other, body: { handle: "@taken_id" } });
    expect(taken.status).toBe(409);
    expect(await taken.json()).toMatchObject({ code: "handle_taken" });
  });

  it("rejects an ID outside the allowed format", async () => {
    const token = await h.signIn("me-format");
    for (const handle of ["tanaka", "@Tanaka", "@ab", `@${"a".repeat(31)}`]) {
      const response = await h.call("PATCH", "/v1/me", { token, body: { handle } });
      expect(response.status).toBe(422);
    }
  });

  it("keeps display names between 1 and 50 characters", async () => {
    const token = await h.signIn("me-display");
    for (const displayName of ["", "x".repeat(51)]) {
      const response = await h.call("PATCH", "/v1/me", { token, body: { displayName } });
      expect(response.status).toBe(422);
    }
    const fifty = await h.call("PATCH", "/v1/me", { token, body: { displayName: "x".repeat(50) } });
    expect(fifty.status).toBe(200);
  });

  it("turns away and findability on and off", async () => {
    const token = await h.signIn("me-flags");
    const away = await h.call("PATCH", "/v1/me", {
      token,
      body: { away: true, discoverable: false },
    });
    expect(await json<Me>(away)).toMatchObject({ away: true, discoverable: false });
    const back = await h.call("PATCH", "/v1/me", { token, body: { away: false } });
    expect(await json<Me>(back)).toMatchObject({ away: false, discoverable: false });
  });

  it("deletes the account, keeping questions sent to it and decisions it recorded (D-060)", async () => {
    const leaver = await h.signIn("me-leaver");
    const leaverId = (await json<Me>(await h.call("GET", "/v1/me", { token: leaver }))).userId;
    const asker = await h.signIn("me-asker");
    const askerId = (await json<Me>(await h.call("GET", "/v1/me", { token: asker }))).userId;
    const now = "2026-11-21T00:00:00.000Z";

    const askerThread = newId("thr");
    const leaverThread = newId("thr");
    await h.db
      .insertInto("threads")
      .values([
        { id: askerThread, owner_id: askerId, title: "t", created_at: now, updated_at: now },
        { id: leaverThread, owner_id: leaverId, title: "t", created_at: now, updated_at: now },
      ])
      .execute();
    const toLeaver = newId("qst");
    const fromLeaver = newId("qst");
    const question = { card: "{}", card_hash: "h", created_at: now, updated_at: now };
    await h.db
      .insertInto("questions")
      .values([
        {
          id: toLeaver,
          thread_id: askerThread,
          asker_id: askerId,
          recipient_id: leaverId,
          state: "decided",
          ...question,
        },
        {
          id: fromLeaver,
          thread_id: leaverThread,
          asker_id: leaverId,
          recipient_id: askerId,
          state: "open",
          ...question,
        },
      ])
      .execute();
    await h.db
      .insertInto("decisions")
      .values({
        id: newId("dec"),
        question_id: toLeaver,
        card: "{}",
        option_id: "A",
        note: "my words",
        via: "app",
        decided_by: leaverId,
        decided_at: now,
      })
      .execute();

    const deleted = await h.call("DELETE", "/v1/me", { token: leaver });
    expect(deleted.status).toBe(204);
    expect((await h.call("GET", "/v1/me", { token: leaver })).status).toBe(401);

    const kept = await h.db
      .selectFrom("questions")
      .select(["id", "recipient_id"])
      .where("id", "in", [toLeaver, fromLeaver])
      .execute();
    expect(kept).toEqual([{ id: toLeaver, recipient_id: null }]);
    const decision = await h.db
      .selectFrom("decisions")
      .select(["option_id", "note", "decided_by"])
      .where("question_id", "=", toLeaver)
      .executeTakeFirstOrThrow();
    expect(decision).toEqual({ option_id: "A", note: null, decided_by: null });
  });

  it("removes the files the user uploaded when the account is deleted", async () => {
    const token = await h.signIn("me-files");
    const me = await json<Me>(
      await h.call("PATCH", "/v1/me", { token, body: { handle: "@me_files" } }),
    );
    const asset = await uploadHtml(
      h,
      { token, userId: me.userId, handle: "@me_files" },
      "<p>mine</p>",
    );
    expect(await readStored(h.storage, asset.id)).toBeDefined();
    await h.call("DELETE", "/v1/me", { token });
    expect(await readStored(h.storage, asset.id)).toBeUndefined();
  });

  it("never gives the ID of a deleted account to anyone else (D-062)", async () => {
    const leaver = await h.signIn("me-retired");
    await h.call("PATCH", "/v1/me", { token: leaver, body: { handle: "@retired_id" } });
    expect((await h.call("DELETE", "/v1/me", { token: leaver })).status).toBe(204);

    const newcomer = await h.signIn("me-newcomer");
    const claim = await h.call("PATCH", "/v1/me", {
      token: newcomer,
      body: { handle: "@retired_id" },
    });
    expect(claim.status).toBe(409);
    expect(await claim.json()).toMatchObject({ code: "handle_taken" });
  });

  it("requires a signed-in user", async () => {
    expect((await h.call("GET", "/v1/me")).status).toBe(401);
  });
}
