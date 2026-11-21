// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import { findConnection } from "../connections";
import type { components } from "@komado/spec/api";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { ProblemError } from "../problem";
import { findQuestion, loadDecision } from "../questions";
import { loadReplies } from "../replies";

type SyncEvent = components["schemas"]["V1.SyncEvent"];

const PAGE = 100;
/** Events younger than this are returned but not yet passed by the cursor (D-081). */
export const SETTLE_MS = 30_000;

export function syncRoutes(deps: AppDeps) {
  const { db, clock } = deps;
  return new Hono<AppEnv>().use(...requireMember(deps)).get("/", async (c) => {
    const me = c.var.user.id;
    const raw = c.req.query("cursor") ?? "0";
    if (!/^\d+$/.test(raw))
      throw new ProblemError(422, "invalid_cursor", "The cursor is not valid");

    const rows = await db
      .selectFrom("events")
      .select(["seq", "type", "entity_id", "created_at"])
      .where("user_id", "=", me)
      .where("seq", ">", Number(raw))
      .orderBy("seq")
      .limit(PAGE + 1)
      .execute();
    const page = rows.slice(0, PAGE);
    // On PostgreSQL a lower sequence number can become visible after a higher one, so the cursor
    // stays behind recent events; they come again next time with any that appeared late.
    const settled = new Date(clock().getTime() - SETTLE_MS).toISOString();
    const firstRecent = page.findIndex((row) => row.created_at > settled);
    const passed = firstRecent === -1 ? page : page.slice(0, firstRecent);
    const cursor = passed.length > 0 ? String(passed[passed.length - 1]!.seq) : raw;
    // A page held back is not followed at once: its events are settled by the next poll.
    const hasMore = rows.length > PAGE && firstRecent === -1;

    // The current state is returned, so only the last event per entity in the page matters.
    const latest = new Map<string, (typeof page)[number]>();
    for (const row of page) {
      const key = `${row.type}:${row.entity_id}`;
      latest.delete(key);
      latest.set(key, row);
    }

    // Independent reads of the page's entities run together.
    const resolved = await Promise.all(
      [...latest.values()].map(
        async ({ type, entity_id: id, created_at: at }): Promise<SyncEvent | undefined> => {
          switch (type) {
            case "question": {
              const question = await findQuestion(db, id, me);
              return question && { type, at, question };
            }
            case "decision": {
              const decision = await loadDecision(db, id, me);
              return decision && { type, at, decision };
            }
            case "reply": {
              const [reply] = await loadReplies(db, me, { id });
              return reply && { type, at, reply };
            }
            case "connection": {
              const connection = await findConnection(db, id, me);
              return connection && { type, at, connection };
            }
            case "question_deleted":
              return { type, at, questionId: id };
            case "connection_removed":
              return { type, at, connectionId: id };
            default:
              return undefined;
          }
        },
      ),
    );
    // Entities the user can no longer see are skipped; a later event says why.
    const events = resolved.filter((event): event is SyncEvent => event !== undefined);
    return c.json({ events, cursor, hasMore });
  });
}
