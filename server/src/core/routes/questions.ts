// SPDX-License-Identifier: Apache-2.0
import { validateCreateQuestionRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { createQuestion, loadQuestion, loadQuestionDetail } from "../questions";
import { readBody } from "../validate";

export function questionRoutes(deps: AppDeps) {
  const { db, clock } = deps;
  return new Hono<AppEnv>()
    .use(...requireMember(deps))
    .post("/", async (c) => {
      const body = await readBody(c, validateCreateQuestionRequest);
      const id = await createQuestion(db, {
        askerId: c.var.user.id,
        card: body.card,
        ...(body.sessionId === undefined ? {} : { sessionId: body.sessionId }),
        now: clock().toISOString(),
      });
      return c.json(await loadQuestion(db, id, c.var.user.id), 201);
    })
    .get("/:id", async (c) =>
      c.json(await loadQuestionDetail(db, c.req.param("id"), c.var.user.id)),
    );
}
