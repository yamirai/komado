// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { ProblemError } from "../problem";
import { searchDecisions } from "../questions";

export function decisionRoutes(deps: AppDeps) {
  return new Hono<AppEnv>().use(...requireMember(deps)).get("/", async (c) => {
    const limit = Number(c.req.query("limit") ?? "50");
    if (!Number.isInteger(limit) || limit < 1 || limit > 100) {
      throw new ProblemError(400, "invalid_limit", "limit is a whole number from 1 to 100");
    }
    const query = c.req.query("q") ?? "";
    if (query.length > 200)
      throw new ProblemError(400, "invalid_query", "q is at most 200 characters");
    return c.json({ decisions: await searchDecisions(deps.db, c.var.user.id, query, limit) });
  });
}
