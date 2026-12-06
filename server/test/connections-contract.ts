// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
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
      user: { userId: inviter.userId, handle: "@inviter_b", displayName: "inviter_b" },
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

  it("names the inviter of an invite without using it (D-125)", async () => {
    h.setNow(start);
    const inviter = await member(h, "inviter_p");
    const reader = await member(h, "reader_p");
    const invite = await json<Invite>(
      await h.call("POST", "/v1/invites", { token: inviter.token }),
    );
    const peek = (token: string, inviteToken: string) =>
      h.call("GET", `/v1/invites/${encodeURIComponent(inviteToken)}`, { token });

    const named = await peek(reader.token, invite.token);
    expect(named.status).toBe(200);
    expect(await named.json()).toEqual({
      inviter: { userId: inviter.userId, handle: "@inviter_p", displayName: "inviter_p" },
    });
    // Looking does not use the invite.
    expect(
      (
        await h.call("POST", "/v1/connections", {
          token: reader.token,
          body: { inviteToken: invite.token },
        })
      ).status,
    ).toBe(201);

    const refusals = [
      await peek(reader.token, invite.token), // used
      await peek(reader.token, "no-such-invite"),
      await peek(reader.token, "x".repeat(257)),
    ];
    const own = await json<Invite>(await h.call("POST", "/v1/invites", { token: inviter.token }));
    refusals.push(await peek(inviter.token, own.token));
    h.setNow(new Date(start.getTime() + 7 * 24 * 3600 * 1000 + 1));
    refusals.push(await peek(await h.signIn("reader_p"), own.token)); // expired
    h.setNow(start);
    for (const refused of refusals) {
      expect(refused.status).toBe(404);
      expect(await refused.json()).toMatchObject({ code: "invite_not_found" });
    }
  });

  it("lists the user's connections, oldest first", async () => {
    const me = await member(h, "lister_l");
    const first = await member(h, "first_l");
    const second = await member(h, "second_l");
    const at = (minutes: number) => new Date(start.getTime() + minutes * 60_000);
    const connect = async (inviter: { token: string }, reader: { token: string }) => {
      const invite = await json<Invite>(
        await h.call("POST", "/v1/invites", { token: inviter.token }),
      );
      await h.call("POST", "/v1/connections", {
        token: reader.token,
        body: { inviteToken: invite.token },
      });
    };

    h.setNow(at(1));
    await connect(me, first);
    h.setNow(at(2));
    await connect(second, me);

    const response = await h.call("GET", "/v1/connections", { token: me.token });
    expect(response.status).toBe(200);
    const { connections } = await json<{ connections: Connection[] }>(response);
    expect(connections.map((c) => c.user.userId)).toEqual([first.userId, second.userId]);
  });

  it("keeps one connection when a connected pair reads another invite", async () => {
    h.setNow(start);
    const inviter = await member(h, "inviter_k");
    const reader = await member(h, "reader_k");
    const read = async () => {
      const invite = await json<Invite>(
        await h.call("POST", "/v1/invites", { token: inviter.token }),
      );
      return json<Connection>(
        await h.call("POST", "/v1/connections", {
          token: reader.token,
          body: { inviteToken: invite.token },
        }),
      );
    };
    expect((await read()).id).toBe((await read()).id);
  });

  it("rejects a body without an invite token", async () => {
    const reader = await member(h, "reader_e");
    const response = await h.call("POST", "/v1/connections", {
      token: reader.token,
      body: { handle: "@someone" },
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
