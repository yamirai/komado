// SPDX-License-Identifier: Apache-2.0
import type { Schemas } from "../../src/core/contract";
import { sha256Hex } from "../../src/core/hash";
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

/** Connects two members: `a` creates an invite and `b` reads it. Returns the connection ID. */
export async function connectMembers(h: Harness, a: Member, b: Member): Promise<string> {
  const invite = await json<Schemas["Invite"]>(
    await h.call("POST", "/v1/invites", { token: a.token }),
  );
  const connection = await json<Schemas["Connection"]>(
    await h.call("POST", "/v1/connections", {
      token: b.token,
      body: { inviteToken: invite.token },
    }),
  );
  return connection.id;
}

/** Sends a question from `asker`. */
export async function ask(
  h: Harness,
  asker: Member,
  card: Schemas["QuestionCard"],
): Promise<Schemas["Question"]> {
  return json(await h.call("POST", "/v1/questions", { token: asker.token, body: { card } }));
}

/** Declares and uploads an HTML file as `owner`; returns its reference. */
export async function uploadHtml(
  h: Harness,
  owner: Member,
  text: string,
): Promise<Schemas["AssetRef"]> {
  const bytes = new TextEncoder().encode(text);
  const created = await json<{ asset: Schemas["AssetRef"]; uploadUrl: string }>(
    await h.call("POST", "/v1/assets", {
      token: owner.token,
      body: {
        kind: "html",
        mediaType: "text/html",
        size: bytes.byteLength,
        sha256: await sha256Hex(bytes),
      },
    }),
  );
  const url = new URL(created.uploadUrl);
  await h.request("PUT", url.pathname + url.search, { "content-type": "text/html" }, bytes);
  return created.asset;
}

/** The recipient picks an option at the given version. */
export function answer(
  h: Harness,
  who: Member,
  questionId: string,
  version: number,
  optionId = "A",
) {
  return h.call("POST", `/v1/questions/${questionId}/answer`, {
    token: who.token,
    body: { version, optionId, via: "app" },
  });
}
