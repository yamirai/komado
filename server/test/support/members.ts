// SPDX-License-Identifier: Apache-2.0
import type { Schemas } from "../../src/core/contract";
import { type Harness, json } from "./harness";

export interface Member {
  token: string;
  userId: string;
  handle: string;
}

/** Signs in and sets an ID derived from `name`. */
export async function member(h: Harness, name: string): Promise<Member> {
  const token = await h.signIn(name);
  const me = await json<Schemas["Me"]>(
    await h.call("PATCH", "/v1/me", { token, body: { handle: `@${name}` } }),
  );
  return { token, userId: me.userId, handle: `@${name}` };
}

/** Connects two members through a request and its acceptance; returns the connection ID. */
export async function connectMembers(h: Harness, a: Member, b: Member): Promise<string> {
  const request = await json<Schemas["Connection"]>(
    await h.call("POST", "/v1/connections", { token: a.token, body: { handle: b.handle } }),
  );
  await h.call("POST", `/v1/connections/${request.id}/accept`, { token: b.token });
  return request.id;
}
