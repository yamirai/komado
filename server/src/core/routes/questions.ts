// SPDX-License-Identifier: Apache-2.0
import {
  validateAnswerRequest,
  validateCancelRequest,
  validateCreateQuestionRequest,
  validateForwardRequest,
  validateReplyRequest,
} from "@komado/spec/validators";
import { Hono } from "hono";
import { answerQuestion } from "../answers";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { transition } from "../transitions";
import { createQuestion, loadDecision, loadQuestion, loadQuestionDetail } from "../questions";
import { forwardQuestion } from "../forward";
import { loadReplies, replyToQuestion } from "../replies";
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
        now: clock(),
        limits: deps.limits,
      });
      return c.json(await loadQuestion(db, id, c.var.user.id), 201);
    })
    .get("/:id", async (c) =>
      c.json(await loadQuestionDetail(db, c.req.param("id"), c.var.user.id)),
    )
    .post("/:id/answer", async (c) => {
      const body = await readBody(c, validateAnswerRequest);
      const id = c.req.param("id");
      await answerQuestion(db, {
        questionId: id,
        userId: c.var.user.id,
        answer: body,
        now: clock(),
        limits: deps.limits,
      });
      return c.json(await loadDecision(db, id, c.var.user.id));
    })
    .post("/:id/cancel", async (c) => {
      const { version } = await readBody(c, validateCancelRequest);
      const id = c.req.param("id");
      await transition(db, {
        questionId: id,
        userId: c.var.user.id,
        action: "cancel",
        version,
        now: clock().toISOString(),
      });
      return c.json(await loadQuestion(db, id, c.var.user.id));
    })
    .post("/:id/replies", async (c) => {
      const body = await readBody(c, validateReplyRequest);
      const id = c.req.param("id");
      const replyId = await replyToQuestion(db, {
        questionId: id,
        userId: c.var.user.id,
        request: body,
        now: clock(),
        limits: deps.limits,
      });
      const [reply] = await loadReplies(db, c.var.user.id, { id: replyId });
      return c.json(reply, 201);
    })
    .post("/:id/forward", async (c) => {
      const { version, to } = await readBody(c, validateForwardRequest);
      const id = c.req.param("id");
      await forwardQuestion(db, {
        questionId: id,
        userId: c.var.user.id,
        to,
        version,
        now: clock().toISOString(),
      });
      return c.json(await loadQuestion(db, id, c.var.user.id));
    })
    .post("/:id/delivered", async (c) => {
      // Recorded by the asker's app once the decision reached the asking session (spec 6.4, 8.4).
      const id = c.req.param("id");
      await transition(db, {
        questionId: id,
        userId: c.var.user.id,
        action: "deliver",
        now: clock().toISOString(),
      });
      return c.json(await loadQuestion(db, id, c.var.user.id));
    });
}
