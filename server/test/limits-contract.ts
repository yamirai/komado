// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import type { Schemas } from "../src/core/contract";
import { sha256Hex } from "../src/core/hash";
import { choiceCard } from "./questions-contract";
import { json, type OpenDb, useHarness } from "./support/harness";
import { ask, connectMembers, member } from "./support/members";

const start = new Date("2026-11-21T00:00:00.000Z");
const later = (seconds: number) => new Date(start.getTime() + seconds * 1000);

/** Send-rate limits and merging identical questions (spec 6.7, D-036). */
export function limitsContract(openDb: OpenDb): void {
  const h = useHarness(openDb, {
    limits: {
      questionsPerHour: 3,
      questionsPerSessionPer10Minutes: 2,
      answersPerHour: 1,
      uploadsPerHour: 1,
    },
  });

  it("limits questions per hour and per session, and lets them through again later", async () => {
    h.setNow(start);
    const asker = await member(h, "asker_l1");
    const answerer = await member(h, "answerer_l1");
    await connectMembers(h, asker, answerer);
    const send = (title: string, sessionId: string) =>
      h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card: choiceCard(answerer.handle, { title }), sessionId },
      });

    expect((await send("one", "s1")).status).toBe(201);
    expect((await send("two", "s1")).status).toBe(201);
    const perSession = await send("three", "s1");
    expect(perSession.status).toBe(429);
    expect(perSession.headers.get("retry-after")).toBe("600");
    expect((await send("three", "s2")).status).toBe(201);
    const perHour = await send("four", "s3");
    expect(perHour.status).toBe(429);
    expect(await perHour.json()).toMatchObject({ code: "rate_limited" });

    h.setNow(later(3601));
    const token = await h.signIn("asker_l1");
    const again = await h.call("POST", "/v1/questions", {
      token,
      body: { card: choiceCard(answerer.handle, { title: "four" }), sessionId: "s4" },
    });
    expect(again.status).toBe(201);
    h.setNow(start);
  });

  it("merges an identical question sent again within 10 minutes", async () => {
    h.setNow(start);
    const asker = await member(h, "asker_l2");
    const answerer = await member(h, "answerer_l2");
    await connectMembers(h, asker, answerer);
    const card = choiceCard(answerer.handle, { title: "same" });
    const first = await json<Schemas["Question"]>(
      await h.call("POST", "/v1/questions", { token: asker.token, body: { card } }),
    );
    const second = await json<Schemas["Question"]>(
      await h.call("POST", "/v1/questions", { token: asker.token, body: { card } }),
    );
    expect(second.id).toBe(first.id);

    h.setNow(later(601));
    const token = await h.signIn("asker_l2");
    const third = await json<Schemas["Question"]>(
      await h.call("POST", "/v1/questions", { token, body: { card } }),
    );
    expect(third.id).not.toBe(first.id);
    h.setNow(start);
  });

  it("limits answers and uploads per hour", async () => {
    h.setNow(start);
    const asker = await member(h, "asker_l3");
    const answerer = await member(h, "answerer_l3");
    await connectMembers(h, asker, answerer);
    const [q1, q2] = [
      await ask(h, asker, choiceCard(answerer.handle, { title: "a" })),
      await ask(h, asker, choiceCard(answerer.handle, { title: "b" })),
    ];
    const answer = (id: string) =>
      h.call("POST", `/v1/questions/${id}/answer`, {
        token: answerer.token,
        body: { version: 1, optionId: "A", via: "app" },
      });
    expect((await answer(q1.id)).status).toBe(200);
    expect((await answer(q2.id)).status).toBe(429);

    const bytes = new TextEncoder().encode("<p>x</p>");
    const declare = () =>
      h.call("POST", "/v1/assets", {
        token: asker.token,
        body: {
          kind: "html",
          mediaType: "text/html",
          size: bytes.byteLength,
          sha256: "0".repeat(64),
        },
      });
    expect((await declare()).status).toBe(201);
    expect((await declare()).status).toBe(429);
  });
}

/** Invites per hour (D-105). */
export function connectionRateContract(openDb: OpenDb): void {
  const h = useHarness(openDb, { limits: { invitesPerHour: 1 } });

  it("limits invites per hour", async () => {
    h.setNow(start);
    const sender = await member(h, "sender_c1");
    const invite = () => h.call("POST", "/v1/invites", { token: sender.token });
    expect((await invite()).status).toBe(201);
    const tooMany = await invite();
    expect(tooMany.status).toBe(429);
    expect(await tooMany.json()).toMatchObject({ code: "rate_limited" });

    h.setNow(later(60 * 60 + 1));
    const token = await h.signIn("sender_c1");
    expect((await h.call("POST", "/v1/invites", { token })).status).toBe(201);
  });
}

/** Decision searches per hour, counted in request_counts (D-123). */
export function searchRateContract(openDb: OpenDb): void {
  const h = useHarness(openDb, { limits: { searchesPerHour: 2 } });

  it("limits decision searches per hour and lets them through in the next hour", async () => {
    h.setNow(later(10 * 60));
    const searcher = await member(h, "searcher_s1");
    const other = await member(h, "searcher_s2");
    const search = (token: string) => h.call("GET", "/v1/decisions?q=x", { token });
    expect((await search(searcher.token)).status).toBe(200);
    expect((await search(searcher.token)).status).toBe(200);
    const tooMany = await search(searcher.token);
    expect(tooMany.status).toBe(429);
    expect(await tooMany.json()).toMatchObject({ code: "rate_limited" });
    expect(tooMany.headers.get("retry-after")).toBe("3000");
    // Counted per user.
    expect((await search(other.token)).status).toBe(200);

    h.setNow(later(60 * 60));
    const token = await h.signIn("searcher_s1");
    expect((await search(token)).status).toBe(200);
    h.setNow(start);
  });
}

/** What one user keeps in storage: unattached uploads and bytes per day (D-100). */
export function uploadQuotaContract(openDb: OpenDb): void {
  const h = useHarness(openDb, { limits: { unattachedUploads: 2, uploadBytesPerDay: 100 } });
  const declare = (token: string, size: number) =>
    h.call("POST", "/v1/assets", {
      token,
      body: { kind: "html", mediaType: "text/html", size, sha256: "0".repeat(64) },
    });

  it("limits unattached uploads and the bytes declared in a day", async () => {
    h.setNow(start);
    const owner = await member(h, "owner_q1");
    expect((await declare(owner.token, 10)).status).toBe(201);
    expect((await declare(owner.token, 10)).status).toBe(201);
    const unattached = await declare(owner.token, 10);
    expect(unattached.status).toBe(429);
    expect(await unattached.json()).toMatchObject({ code: "rate_limited" });

    const other = await member(h, "owner_q2");
    expect((await declare(other.token, 60)).status).toBe(201);
    const overDay = await declare(other.token, 41);
    expect(overDay.status).toBe(429);
    expect(overDay.headers.get("retry-after")).toBe(String(24 * 60 * 60));
    // A day later the bytes count again, while the unattached upload still counts.
    h.setNow(later(24 * 60 * 60 + 1));
    const signedInAgain = await h.signIn("owner_q2");
    expect((await declare(signedInAgain, 41)).status).toBe(201);
  });
}

/** Secrets in known formats are refused wherever people send text (spec 6.7, 9). */
export function secretsContract(openDb: OpenDb): void {
  const h = useHarness(openDb);
  const token = `ghp_${"a".repeat(36)}`;

  it("refuses secrets in cards, answers and HTML, without echoing them", async () => {
    const asker = await member(h, "asker_k");
    const answerer = await member(h, "answerer_k");
    await connectMembers(h, asker, answerer);

    const card = await h.call("POST", "/v1/questions", {
      token: asker.token,
      body: { card: choiceCard(answerer.handle, { summary: `Use ${token} to call the API` }) },
    });
    expect(card.status).toBe(422);
    const problem = await card.json();
    expect(problem).toMatchObject({
      code: "secret_detected",
      detail: "Remove the GitHub token before sending",
    });
    expect(JSON.stringify(problem)).not.toContain(token);

    const question = await json<Schemas["Question"]>(
      await h.call("POST", "/v1/questions", {
        token: asker.token,
        body: { card: choiceCard(answerer.handle) },
      }),
    );
    const note = await h.call("POST", `/v1/questions/${question.id}/answer`, {
      token: answerer.token,
      body: { version: 1, optionId: "A", note: "-----BEGIN PRIVATE KEY-----", via: "app" },
    });
    expect(note.status).toBe(422);
    expect(await note.json()).toMatchObject({ code: "secret_detected" });

    // Built at run time so that secret scanners do not flag this fake key in the source.
    const fakeAwsKey = ["AKIA", "ABCDEFGHIJKLMNOP"].join("");
    const bytes = new TextEncoder().encode(`<p>key: ${fakeAwsKey}</p>`);
    const created = await json<{ uploadUrl: string }>(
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
    const url = new URL(created.uploadUrl);
    const upload = await h.request(
      "PUT",
      url.pathname + url.search,
      { "content-type": "text/html" },
      bytes,
    );
    expect(upload.status).toBe(422);
    expect(await upload.json()).toMatchObject({ code: "secret_detected" });
  });
}
