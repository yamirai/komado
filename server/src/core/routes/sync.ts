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
const DAY_MS = 24 * 60 * 60 * 1000;

/**
 * A cursor is the last sequence number it passed and a time (milliseconds) from which no event
 * after it can be missing, so a cursor from before the retention period is known to be expired
 * (D-131).
 */
const CURSOR = /^(\d+)\.(\d+)$/;

export function syncRoutes(deps: AppDeps) {
  const { db, clock, retentionDays } = deps;
  return new Hono<AppEnv>().use(...requireMember(deps)).get("/", async (c) => {
    const me = c.var.user.id;
    const raw = c.req.query("cursor");
    const parsed = raw === undefined ? undefined : CURSOR.exec(raw);
    if (parsed === null) throw new ProblemError(422, "invalid_cursor", "The cursor is not valid");
    const after = parsed ? Number(parsed[1]) : 0;
    const since = parsed ? Number(parsed[2]) : undefined;
    const now = clock().getTime();
    if (
      since !== undefined &&
      retentionDays !== undefined &&
      since < now - retentionDays * DAY_MS
    ) {
      throw new ProblemError(
        410,
        "cursor_expired",
        "Events after this cursor may have been deleted; sync again without a cursor",
      );
    }

    const rows = await db
      .selectFrom("events")
      .select(["seq", "type", "entity_id", "created_at"])
      .where("user_id", "=", me)
      .where("seq", ">", after)
      .orderBy("seq")
      .limit(PAGE + 1)
      .execute();
    const page = rows.slice(0, PAGE);
    // On PostgreSQL a lower sequence number can become visible after a higher one, so the cursor
    // stays behind recent events; they come again next time with any that appeared late.
    const settledAt = now - SETTLE_MS;
    const settled = new Date(settledAt).toISOString();
    const firstRecent = page.findIndex((row) => row.created_at > settled);
    const passed = firstRecent === -1 ? page : page.slice(0, firstRecent);
    const last = passed.at(-1);
    // Once every event after the cursor is read, only recent ones can still show up, so nothing
    // older than the settling time can be missing; otherwise the last event passed bounds it.
    const complete = rows.length <= PAGE;
    const from = complete ? settledAt : last ? Date.parse(last.created_at) : (since ?? settledAt);
    const cursor = `${last ? last.seq : after}.${from}`;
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
