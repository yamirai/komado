// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import { pairKey } from "../src/core/connections";
import type { Schemas } from "../src/core/contract";
import { newId } from "../src/core/ids";
import { type Harness, json, type OpenDb, useHarness } from "./support/harness";

type Connection = Schemas["Connection"];
type Me = Schemas["Me"];

async function member(h: Harness, name: string, discoverable = true) {
  const token = await h.signIn(name);
  const me = await json<Me>(
    await h.call("PATCH", "/v1/me", { token, body: { handle: `@${name}`, discoverable } }),
  );
  return { token, userId: me.userId, handle: `@${name}` };
}

/** Finding users by ID, requests by ID and accepting them (spec 6.3). */
export function requestsContract(openDb: OpenDb): void {
  const h = useHarness(openDb);

  it("finds a findable user and hides the others behind the same 404", async () => {
    const viewer = await member(h, "viewer_a");
    const visible = await member(h, "visible_a");
    const hidden = await member(h, "hidden_a", false);
    const blocker = await member(h, "blocker_a");
    const now = "2026-11-21T00:00:00.000Z";
    await h.db
      .insertInto("connections")
      .values({
        id: newId("con"),
        requester_id: viewer.userId,
        addressee_id: blocker.userId,
        pair_key: pairKey(viewer.userId, blocker.userId),
        state: "blocked",
        blocked_by: blocker.userId,
        created_at: now,
        updated_at: now,
      })
      .execute();

    const found = await h.call("GET", `/v1/users/${visible.handle}`, { token: viewer.token });
    expect(found.status).toBe(200);
    expect(await found.json()).toEqual({
      userId: visible.userId,
      handle: "@visible_a",
      displayName: "@visible_a",
      away: false,
    });

    const bodies = [];
    for (const handle of [hidden.handle, blocker.handle, "@nobody_here"]) {
      const response = await h.call("GET", `/v1/users/${handle}`, { token: viewer.token });
      expect(response.status).toBe(404);
      bodies.push(await response.json());
    }
    expect(new Set(bodies.map((b) => JSON.stringify(b))).size).toBe(1);
  });

  it("sends a request that the other side sees as incoming and accepts", async () => {
    const from = await member(h, "from_b");
    const to = await member(h, "to_b");

    const sent = await h.call("POST", "/v1/connections", {
      token: from.token,
      body: { handle: to.handle },
    });
    expect(sent.status).toBe(201);
    const request = await json<Connection>(sent);
    expect(request).toMatchObject({ state: "requested", user: { userId: to.userId } });

    const again = await json<Connection>(
      await h.call("POST", "/v1/connections", { token: from.token, body: { handle: to.handle } }),
    );
    expect(again.id).toBe(request.id);

    const stranger = await member(h, "stranger_b");
    const foreign = await h.call("POST", `/v1/connections/${request.id}/accept`, {
      token: stranger.token,
    });
    expect(foreign.status).toBe(404);
    const own = await h.call("POST", `/v1/connections/${request.id}/accept`, { token: from.token });
    expect(own.status).toBe(404);

    const accepted = await h.call("POST", `/v1/connections/${request.id}/accept`, {
      token: to.token,
    });
    expect(accepted.status).toBe(200);
    expect(await json<Connection>(accepted)).toMatchObject({
      id: request.id,
      state: "connected",
      user: { userId: from.userId },
    });

    const twice = await h.call("POST", `/v1/connections/${request.id}/accept`, { token: to.token });
    expect(twice.status).toBe(409);
    expect(await twice.json()).toMatchObject({ code: "not_pending" });
  });

  it("connects at once when the other side already asked", async () => {
    const a = await member(h, "mutual_a");
    const b = await member(h, "mutual_b");
    await h.call("POST", "/v1/connections", { token: a.token, body: { handle: b.handle } });
    const back = await h.call("POST", "/v1/connections", {
      token: b.token,
      body: { handle: a.handle },
    });
    expect(back.status).toBe(201);
    expect(await json<Connection>(back)).toMatchObject({
      state: "connected",
      user: { userId: a.userId },
    });
  });

  it("does not send requests to hidden users or to oneself", async () => {
    const from = await member(h, "from_c");
    const hidden = await member(h, "hidden_c", false);
    const toHidden = await h.call("POST", "/v1/connections", {
      token: from.token,
      body: { handle: hidden.handle },
    });
    expect(toHidden.status).toBe(404);
    const toSelf = await h.call("POST", "/v1/connections", {
      token: from.token,
      body: { handle: from.handle },
    });
    expect(toSelf.status).toBe(422);
    expect(await toSelf.json()).toMatchObject({ code: "self_connection" });
  });
}
