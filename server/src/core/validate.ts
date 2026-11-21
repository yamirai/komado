// SPDX-License-Identifier: Apache-2.0
import type { Validator } from "@komado/spec/validators";
import type { Context } from "hono";
import { ProblemError } from "./problem";

/** Parses the JSON body and checks it against the contract's schema (D-039, D-059). */
export async function readBody<T>(c: Context, validate: Validator<T>): Promise<T> {
  let body: unknown;
  try {
    body = await c.req.json();
  } catch {
    throw new ProblemError(400, "invalid_json", "The request body is not valid JSON");
  }
  if (!validate(body)) {
    const detail = (validate.errors ?? [])
      .map((e) => `${e.instancePath || "/"} ${e.message ?? "is invalid"}`)
      .join("; ");
    throw new ProblemError(422, "invalid_request", "The request does not match the schema", detail);
  }
  return body;
}
