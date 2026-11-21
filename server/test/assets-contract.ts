// SPDX-License-Identifier: Apache-2.0
import { beforeAll, expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { sha256Hex } from "../src/core/hash";
import { choiceCard } from "./questions-contract";
import { json, type OpenDb, useHarness } from "./support/harness";
import { ask, connectMembers, type Member, member } from "./support/members";

type Created = { asset: Schemas["AssetRef"]; uploadUrl: string; expiresAt: string };
type Download = { asset: Schemas["AssetRef"]; downloadUrl: string; expiresAt: string };

const html = new TextEncoder().encode("<!doctype html><p>Compare the two layouts</p>");
const pathOf = (url: string) => {
  const parsed = new URL(url);
  return parsed.pathname + parsed.search;
};

/** Uploading and downloading images and HTML through signed URLs (spec 5, 6.4, 7.4, D-065). */
export function assetsContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  let owner: Member;
  let answerer: Member;
  let stranger: Member;

  beforeAll(async () => {
    owner = await member(h, "owner_x");
    answerer = await member(h, "answerer_x");
    stranger = await member(h, "stranger_x");
    await connectMembers(h, owner, answerer);
  });

  const declare = async (bytes: Uint8Array, mediaType = "text/html", kind = "html") => {
    const response = await h.call("POST", "/v1/assets", {
      token: owner.token,
      body: { kind, mediaType, size: bytes.byteLength, sha256: await sha256Hex(bytes) },
    });
    expect(response.status).toBe(201);
    return json<Created>(response);
  };
  const upload = (
    created: Created,
    bytes: Uint8Array,
    contentType: string = created.asset.mediaType,
  ) => h.request("PUT", pathOf(created.uploadUrl), { "content-type": contentType }, bytes);

  it("issues a 15-minute signed upload URL and accepts the declared file once", async () => {
    h.setNow(new Date("2026-11-21T00:00:00.000Z"));
    const created = await declare(html);
    expect(created.asset).toMatchObject({
      kind: "html",
      mediaType: "text/html",
      size: html.byteLength,
    });
    expect(created.expiresAt).toBe("2026-11-21T00:15:00.000Z");
    expect(new URL(created.uploadUrl).pathname).toBe(`/v1/assets/${created.asset.id}/content`);

    expect((await upload(created, html)).status).toBe(204);
    const again = await upload(created, html);
    expect(again.status).toBe(409);
  });

  it("rejects files that differ from what was declared", async () => {
    const created = await declare(html);
    const cases: [Uint8Array, string, string][] = [
      [html, "image/png", "wrong_media_type"],
      [html.slice(0, -1), "text/html", "wrong_size"],
      [
        new TextEncoder().encode("<!doctype html><p>Compare the two layoutS</p>"),
        "text/html",
        "wrong_hash",
      ],
    ];
    for (const [bytes, contentType, code] of cases) {
      const response = await upload(created, bytes, contentType);
      expect(response.status).toBe(422);
      expect(await response.json()).toMatchObject({ code });
    }
    const tooLarge = await upload(created, new Uint8Array(html.byteLength + 1000));
    expect(tooLarge.status).toBe(413);
    expect(await tooLarge.json()).toMatchObject({ code: "too_large" });
    const lying = await h.request(
      "PUT",
      pathOf(created.uploadUrl),
      { "content-type": "text/html", "content-length": String(html.byteLength + 1) },
      html,
    );
    expect(lying.status).toBe(422);

    const notPng = await declare(html, "image/png", "image");
    const fake = await upload(notPng, html);
    expect(fake.status).toBe(422);
    expect(await fake.json()).toMatchObject({ code: "wrong_format" });
  });

  it("refuses a tampered or expired signature", async () => {
    h.setNow(new Date("2026-11-21T00:00:00.000Z"));
    const created = await declare(html);
    const tampered = created.uploadUrl.replace(/sig=[^&]+/, "sig=AAAA");
    expect(
      (await h.request("PUT", pathOf(tampered), { "content-type": "text/html" }, html)).status,
    ).toBe(403);
    h.setNow(new Date("2026-11-21T00:15:01.000Z"));
    expect((await upload(created, html)).status).toBe(403);
    h.setNow(new Date("2026-11-21T00:00:00.000Z"));
  });

  it("lets the owner and the question's parties download, and nobody else", async () => {
    h.setNow(new Date("2026-11-21T00:00:00.000Z"));
    const created = await declare(html);
    await upload(created, html);

    expect(
      (await h.call("GET", `/v1/assets/${created.asset.id}`, { token: stranger.token })).status,
    ).toBe(404);
    expect(
      (await h.call("GET", `/v1/assets/${created.asset.id}`, { token: answerer.token })).status,
    ).toBe(404);
    await ask(h, owner, { ...choiceCard(answerer.handle), explainer: created.asset });
    const forAnswerer = await h.call("GET", `/v1/assets/${created.asset.id}`, {
      token: answerer.token,
    });
    expect(forAnswerer.status).toBe(200);
    const { downloadUrl } = await json<Download>(forAnswerer);

    const file = await h.request("GET", pathOf(downloadUrl), {});
    expect(file.status).toBe(200);
    expect(new Uint8Array(await file.arrayBuffer())).toEqual(html);
    expect(file.headers.get("content-type")).toBe("text/html");
    expect(file.headers.get("content-disposition")).toBe("attachment");
    expect(file.headers.get("content-security-policy")).toBe("sandbox");
    expect(file.headers.get("x-content-type-options")).toBe("nosniff");

    // A signature is bound to its method: the upload URL does not download.
    expect((await h.request("GET", pathOf(created.uploadUrl), {})).status).toBe(403);
  });
}

/** Content types with parameters (spec 6.7). */
export function assetMediaTypeContract(openDb: OpenDb): void {
  const h = useHarness(openDb);

  it("accepts a media type with parameters", async () => {
    const owner = await member(h, "owner_mt");
    const created = await json<Created>(
      await h.call("POST", "/v1/assets", {
        token: owner.token,
        body: {
          kind: "html",
          mediaType: "text/html",
          size: html.byteLength,
          sha256: await sha256Hex(html),
        },
      }),
    );
    const response = await h.request(
      "PUT",
      pathOf(created.uploadUrl),
      { "content-type": "text/html; charset=utf-8" },
      html,
    );
    expect(response.status).toBe(204);
  });
}
