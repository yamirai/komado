// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import type { Kysely } from "kysely";
import { ProblemError, problemResponse } from "./problem";
import type { Database } from "./schema";

export interface AppDeps {
  db: Kysely<Database>;
}

export function createApp({ db: _db }: AppDeps): Hono {
  const app = new Hono();

  app.notFound((c) => problemResponse(c, new ProblemError(404, "not_found", "Not found")));

  app.onError((err, c) => {
    if (err instanceof ProblemError) return problemResponse(c, err);
    console.error(err);
    return problemResponse(c, new ProblemError(500, "internal", "Internal error"));
  });

  return app;
}
