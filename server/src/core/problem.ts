// SPDX-License-Identifier: Apache-2.0
import type { Context } from "hono";
import type { ContentfulStatusCode } from "hono/utils/http-status";
import type { Schemas } from "./contract";

type Problem = Schemas["Problem"];
/** Every code the server sends is listed in the contract (D-130). */
type ProblemCode = Schemas["ProblemCode"];

/** An error that the API reports as RFC 9457 Problem Details (D-035). */
export class ProblemError extends Error {
  constructor(
    readonly status: ContentfulStatusCode,
    readonly code: ProblemCode,
    readonly title: string,
    readonly detail?: string,
    readonly headers: Record<string, string> = {},
  ) {
    super(`${code}: ${title}`);
  }
}

export function problemResponse(c: Context, error: ProblemError): Response {
  const body: Problem = {
    type: "about:blank",
    title: error.title,
    status: error.status,
    code: error.code,
    ...(error.detail === undefined ? {} : { detail: error.detail }),
  };
  return c.json(body, error.status, {
    ...error.headers,
    "content-type": "application/problem+json",
  });
}

export const questionNotFound = () =>
  new ProblemError(404, "question_not_found", "No such question");
