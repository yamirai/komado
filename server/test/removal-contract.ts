// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import { type Harness, type OpenDb, useHarness } from "./support/harness";
import { connectMembers as connected, member } from "./support/members";

const row = (h: Harness, id: string) =>
  h.db.selectFrom("connections").select("id").where("id", "=", id).executeTakeFirst();

/** Removing connections (spec 6.3). */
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
    expect(await row(h, id)).toBeUndefined();
  });
}
