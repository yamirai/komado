// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import { pairKey } from "../src/core/connections";
import type { Schemas } from "../src/core/contract";
import { newId } from "../src/core/ids";
import { type Harness, json, type OpenDb, useHarness } from "./support/harness";

type Invite = Schemas["Invite"];
type Connection = Schemas["Connection"];
type Me = Schemas["Me"];

/** Signs in and sets an ID; returns the token and the user ID. */
async function member(h: Harness, name: string) {
  const token = await h.signIn(name);
  const me = await json<Me>(
    await h.call("PATCH", "/v1/me", { token, body: { handle: `@${name}`, displayName: name } }),
  );
  return { token, userId: me.userId };
}

export function connectionsContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  const start = new Date("2026-11-21T00:00:00.000Z");

  it("needs an ID before inviting", async () => {
    const token = await h.signIn("no_handle_yet");
    const response = await h.call("POST", "/v1/invites", { token });
    expect(response.status).toBe(409);
    expect(await response.json()).toMatchObject({ code: "handle_required" });
  });

  it("issues a 7-day invite whose link carries the token and the server", async () => {
    h.setNow(start);
    const { token } = await member(h, "inviter_a");
    const response = await h.call("POST", "/v1/invites", { token });
    expect(response.status).toBe(201);
    const invite = await json<Invite>(response);
    const link = new URL(invite.url);
    expect(link.protocol).toBe("komado:");
    expect(link.searchParams.get("token")).toBe(invite.token);
    expect(link.searchParams.get("server")).toBe("http://localhost");
    expect(invite.expiresAt).toBe("2026-11-28T00:00:00.000Z");
  });

  it("connects on reading an invite, once", async () => {
    h.setNow(start);
    const inviter = await member(h, "inviter_b");
    const reader = await member(h, "reader_b");
    const invite = await json<Invite>(
      await h.call("POST", "/v1/invites", { token: inviter.token }),
    );

    const connected = await h.call("POST", "/v1/connections", {
      token: reader.token,
      body: { inviteToken: invite.token },
    });
    expect(connected.status).toBe(201);
    expect(await json<Connection>(connected)).toMatchObject({
      id: expect.stringMatching(/^con_/),
      state: "connected",
      user: { userId: inviter.userId, handle: "@inviter_b", displayName: "inviter_b", away: false },
    });

    const third = await member(h, "third_b");
    const reused = await h.call("POST", "/v1/connections", {
      token: third.token,
      body: { inviteToken: invite.token },
    });
    expect(reused.status).toBe(404);
    expect(await reused.json()).toMatchObject({ code: "invite_not_found" });
  });

  it("revokes every unused invite of the user and no one else's (D-107)", async () => {
    h.setNow(start);
    const inviter = await member(h, "inviter_r");
    const other = await member(h, "other_r");
    const reader = await member(h, "reader_r");
    const create = async (token: string) =>
      json<Invite>(await h.call("POST", "/v1/invites", { token }));
    const [first, second, others] = [
      await create(inviter.token),
      await create(inviter.token),
      await create(other.token),
    ];

    expect((await h.call("DELETE", "/v1/invites", { token: inviter.token })).status).toBe(204);
    const read = (inviteToken: string) =>
      h.call("POST", "/v1/connections", { token: reader.token, body: { inviteToken } });
    for (const invite of [first, second]) {
      const refused = await read(invite.token);
      expect(refused.status).toBe(404);
      expect(await refused.json()).toMatchObject({ code: "invite_not_found" });
    }
    expect((await read(others.token)).status).toBe(201);
  });

  it("rejects an expired invite and one's own invite", async () => {
    h.setNow(start);
    const inviter = await member(h, "inviter_c");
    await member(h, "reader_c");
    const own = await json<Invite>(await h.call("POST", "/v1/invites", { token: inviter.token }));
    const self = await h.call("POST", "/v1/connections", {
      token: inviter.token,
      body: { inviteToken: own.token },
    });
    expect(self.status).toBe(404);

    // Access tokens last an hour, so the reader signs in again after the clock moves.
    h.setNow(new Date(start.getTime() + 7 * 24 * 3600 * 1000 + 1));
    const expired = await h.call("POST", "/v1/connections", {
      token: await h.signIn("reader_c"),
      body: { inviteToken: own.token },
    });
    expect(expired.status).toBe(404);
    h.setNow(start);
  });

  it("does not connect a blocked pair", async () => {
    h.setNow(start);
    const inviter = await member(h, "inviter_d");
    const reader = await member(h, "reader_d");
    const now = start.toISOString();
    await h.db
      .insertInto("connections")
      .values({
        id: newId("con"),
        requester_id: reader.userId,
        addressee_id: inviter.userId,
        pair_key: pairKey(inviter.userId, reader.userId),
        state: "blocked",
        blocked_by: inviter.userId,
        created_at: now,
        updated_at: now,
      })
      .execute();
    const invite = await json<Invite>(
      await h.call("POST", "/v1/invites", { token: inviter.token }),
    );
    const response = await h.call("POST", "/v1/connections", {
      token: reader.token,
      body: { inviteToken: invite.token },
    });
    expect(response.status).toBe(403);
    expect(await response.json()).toMatchObject({ code: "blocked" });
  });

  it("leaves the invite for others when a blocked reader is refused", async () => {
    h.setNow(start);
    const inviter = await member(h, "inviter_f");
    const blocked = await member(h, "blocked_f");
    const later = await member(h, "later_f");
    const now = start.toISOString();
    await h.db
      .insertInto("connections")
      .values({
        id: newId("con"),
        requester_id: blocked.userId,
        addressee_id: inviter.userId,
        pair_key: pairKey(inviter.userId, blocked.userId),
        state: "blocked",
        blocked_by: inviter.userId,
        created_at: now,
        updated_at: now,
      })
      .execute();
    const invite = await json<Invite>(
      await h.call("POST", "/v1/invites", { token: inviter.token }),
    );
    const refused = await h.call("POST", "/v1/connections", {
      token: blocked.token,
      body: { inviteToken: invite.token },
    });
    expect(refused.status).toBe(403);
    const accepted = await h.call("POST", "/v1/connections", {
      token: later.token,
      body: { inviteToken: invite.token },
    });
    expect(accepted.status).toBe(201);
  });

  it("lists the connections the user can see, oldest first", async () => {
    const me = await member(h, "lister_l");
    const sent = await member(h, "sent_l");
    const received = await member(h, "received_l");
    const friend = await member(h, "friend_l");
    const blockedByMe = await member(h, "blocked_by_me_l");
    const blocksMe = await member(h, "blocks_me_l");
    const at = (minutes: number) => new Date(start.getTime() + minutes * 60_000);
    const request = async (from: { token: string }, to: string) =>
      json<Connection>(
        await h.call("POST", "/v1/connections", { token: from.token, body: { handle: to } }),
      );

    h.setNow(at(1));
    await request(me, "@sent_l");
    h.setNow(at(2));
    await request(received, "@lister_l");
    h.setNow(at(3));
    const friendship = await request(friend, "@lister_l");
    await h.call("POST", `/v1/connections/${friendship.id}/accept`, { token: me.token });
    h.setNow(at(4));
    const toBlock = await request(me, "@blocked_by_me_l");
    await h.call("DELETE", `/v1/connections/${toBlock.id}?block=true`, { token: me.token });
    h.setNow(at(5));
    const blocking = await request(blocksMe, "@lister_l");
    await h.call("DELETE", `/v1/connections/${blocking.id}?block=true`, {
      token: blocksMe.token,
    });

    const response = await h.call("GET", "/v1/connections", { token: me.token });
    expect(response.status).toBe(200);
    const { connections } = await json<{ connections: Connection[] }>(response);
    expect(connections.map((c) => [c.user.userId, c.state])).toEqual([
      [sent.userId, "requested"],
      [received.userId, "incoming"],
      [friend.userId, "connected"],
      [blockedByMe.userId, "blocked"],
    ]);
    expect(connections.some((c) => c.user.userId === blocksMe.userId)).toBe(false);
  });

  it("rejects a body with both an invite token and an ID", async () => {
    const reader = await member(h, "reader_e");
    const response = await h.call("POST", "/v1/connections", {
      token: reader.token,
      body: { inviteToken: "t", handle: "@someone" },
    });
    expect(response.status).toBe(422);
  });
}

/** The invite link names the public origin when the server runs behind a proxy (D-061). */
export function publicOriginContract(openDb: OpenDb): void {
  const h = useHarness(openDb, { publicOrigin: "https://komado.example.com" });

  it("puts the configured public origin in the invite link", async () => {
    const { token } = await member(h, "origin_a");
    const invite = await json<Invite>(await h.call("POST", "/v1/invites", { token }));
    expect(new URL(invite.url).searchParams.get("server")).toBe("https://komado.example.com");
  });
}
