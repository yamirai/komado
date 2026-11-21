// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { type Harness, json, type OpenDb, useHarness } from "./support/harness";

type Connection = Schemas["Connection"];
type Me = Schemas["Me"];

async function member(h: Harness, name: string) {
  const token = await h.signIn(name);
  const me = await json<Me>(
    await h.call("PATCH", "/v1/me", { token, body: { handle: `@${name}` } }),
  );
  return { token, userId: me.userId, handle: `@${name}` };
}

async function connected(h: Harness, a: Awaited<ReturnType<typeof member>>, b: typeof a) {
  const request = await json<Connection>(
    await h.call("POST", "/v1/connections", { token: a.token, body: { handle: b.handle } }),
  );
  await h.call("POST", `/v1/connections/${request.id}/accept`, { token: b.token });
  return request.id;
}

const state = (h: Harness, id: string) =>
  h.db
    .selectFrom("connections")
    .select(["state", "blocked_by"])
    .where("id", "=", id)
    .executeTakeFirst();

/** Removing connections and blocking (spec 6.3). */
export function removalContract(openDb: OpenDb): void {
  const h = useHarness(openDb);

  it("lets either side remove a connection, and nobody else", async () => {
    const a = await member(h, "remove_a");
    const b = await member(h, "remove_b");
    const stranger = await member(h, "remove_x");
    const id = await connected(h, a, b);

    expect(
      (await h.call("DELETE", `/v1/connections/${id}`, { token: stranger.token })).status,
    ).toBe(404);
    expect((await h.call("DELETE", `/v1/connections/${id}`, { token: b.token })).status).toBe(204);
    expect(await state(h, id)).toBeUndefined();
  });

  it("withdraws or declines a request by removing it", async () => {
    const a = await member(h, "decline_a");
    const b = await member(h, "decline_b");
    const request = await json<Connection>(
      await h.call("POST", "/v1/connections", { token: a.token, body: { handle: b.handle } }),
    );
    expect(
      (await h.call("DELETE", `/v1/connections/${request.id}`, { token: b.token })).status,
    ).toBe(204);
    expect(await state(h, request.id)).toBeUndefined();
  });

  it("blocks, keeps the block from the other side, and lets only the blocker lift it", async () => {
    const a = await member(h, "block_a");
    const b = await member(h, "block_b");
    const id = await connected(h, a, b);

    const blocked = await h.call("DELETE", `/v1/connections/${id}?block=true`, { token: a.token });
    expect(blocked.status).toBe(204);
    expect(await state(h, id)).toEqual({ state: "blocked", blocked_by: a.userId });

    // The blocked side can neither lift nor take over the block, nor reconnect.
    expect((await h.call("DELETE", `/v1/connections/${id}`, { token: b.token })).status).toBe(404);
    expect(
      (await h.call("DELETE", `/v1/connections/${id}?block=true`, { token: b.token })).status,
    ).toBe(404);
    expect(await state(h, id)).toEqual({ state: "blocked", blocked_by: a.userId });
    const again = await h.call("POST", "/v1/connections", {
      token: b.token,
      body: { handle: a.handle },
    });
    expect(again.status).toBe(404);

    expect((await h.call("DELETE", `/v1/connections/${id}`, { token: a.token })).status).toBe(204);
    expect(await state(h, id)).toBeUndefined();
  });
}
