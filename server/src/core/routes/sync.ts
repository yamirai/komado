// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import { findConnection } from "../connections";
import type { components } from "@komado/spec/api";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { ProblemError } from "../problem";
import { loadDecision, loadQuestion } from "../questions";

type SyncEvent =
  | components["schemas"]["V1.QuestionChanged"]
  | components["schemas"]["V1.DecisionRecorded"]
  | components["schemas"]["V1.ConnectionChanged"]
  | components["schemas"]["V1.QuestionDeleted"]
  | components["schemas"]["V1.ConnectionRemoved"];

const PAGE = 100;

/** Undefined when the entity is gone or no longer visible; a later event says so. */
async function orUndefined<T>(load: Promise<T>): Promise<T | undefined> {
  try {
    return await load;
  } catch (error) {
    if (error instanceof ProblemError && error.status === 404) return undefined;
    throw error;
  }
}

export function syncRoutes(deps: AppDeps) {
  const { db } = deps;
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
    const cursor = page.length > 0 ? String(page[page.length - 1]!.seq) : raw;

    // The current state is returned, so only the last event per entity in the page matters.
    const latest = new Map<string, (typeof page)[number]>();
    for (const row of page) {
      const key = `${row.type}:${row.entity_id}`;
      latest.delete(key);
      latest.set(key, row);
    }

    const events: SyncEvent[] = [];
    for (const { type, entity_id: id, created_at: at } of latest.values()) {
      switch (type) {
        case "question": {
          const question = await orUndefined(loadQuestion(db, id, me));
          if (question) events.push({ type, at, question });
          break;
        }
        case "decision": {
          // Seen only while still a party; loadQuestion answers 404 otherwise.
          const visible = await orUndefined(loadQuestion(db, id, me));
          const decision = visible && (await loadDecision(db, id));
          if (decision) events.push({ type, at, decision });
          break;
        }
        case "connection": {
          const connection = await findConnection(db, id, me);
          if (connection) events.push({ type, at, connection });
          break;
        }
        case "question_deleted":
          events.push({ type, at, questionId: id });
          break;
        case "connection_removed":
          events.push({ type, at, connectionId: id });
          break;
      }
    }
    return c.json({ events, cursor, hasMore: rows.length > PAGE });
  });
}
