// SPDX-License-Identifier: Apache-2.0
import { Hono } from "hono";
import { findableUser } from "../connections";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { toUserSummary } from "../users";

export function userRoutes(deps: AppDeps) {
  return new Hono<AppEnv>()
    .use(...requireMember(deps))
    .get("/:handle", async (c) =>
      c.json(toUserSummary(await findableUser(deps.db, c.req.param("handle"), c.var.user.id))),
    );
}
