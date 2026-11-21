// SPDX-License-Identifier: Apache-2.0
import { exports } from "cloudflare:workers";
import { expect, it } from "vitest";

it("serves the API from the Workers entry with problem responses", async () => {
  const response = await exports.default.fetch("https://komado.test/unknown");
  expect(response.status).toBe(404);
  expect(response.headers.get("content-type")).toBe("application/problem+json");
  expect(await response.json()).toMatchObject({ code: "not_found" });
});

it("runs the retention job from the cron trigger", async () => {
  const { createExecutionContext, createScheduledController, waitOnExecutionContext } =
    await import("cloudflare:test");
  const { env } = await import("cloudflare:workers");
  const { createD1Db } = await import("../src/adapters/d1");
  const { migrateToLatest } = await import("../src/adapters/migrate");
  // Called directly: the controller cannot cross the worker boundary through `exports`.
  const { default: worker } = await import("../src/entry/workers");
  const db = createD1Db(env.DB);
  await migrateToLatest(db);
  const created = "2026-01-01T00:00:00.000Z";
  await db
    .insertInto("users")
    .values({
      id: "usr_cron",
      oidc_issuer: "i",
      oidc_subject: "cron",
      handle: null,
      display_name: null,
      created_at: created,
      updated_at: created,
    })
    .execute();
  await db
    .insertInto("sessions")
    .values({
      id: "ses_cron",
      user_id: "usr_cron",
      access_hash: "a-cron",
      access_expires_at: created,
      refresh_hash: "r-cron",
      refresh_expires_at: "2026-02-01T00:00:00.000Z",
      created_at: created,
    })
    .execute();

  const ctx = createExecutionContext();
  worker.scheduled(
    createScheduledController({ scheduledTime: new Date("2026-11-21T03:17:00Z") }),
    env,
    ctx,
  );
  await waitOnExecutionContext(ctx);

  const left = await db.selectFrom("sessions").select("id").where("id", "=", "ses_cron").execute();
  expect(left).toEqual([]);
});
