// SPDX-License-Identifier: Apache-2.0
import { validateCreateAssetRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import { createMiddleware } from "hono/factory";
import type { Selectable } from "kysely";
import { readStored, storeUpload } from "../assets/lifecycle";
import { signedContentUrl, verifySignature } from "../assets/signing";
import type { Schemas } from "../contract";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { newId } from "../ids";
import { checkUploadRate } from "../limits";
import { ProblemError } from "../problem";
import type { AssetTable } from "../schema";
import { assetsFor } from "../scope";
import { readBody } from "../validate";

type AssetRef = Schemas["AssetRef"];
type SignedEnv = { Variables: { asset: Selectable<AssetTable> } };

const assetNotFound = () => new ProblemError(404, "asset_not_found", "No such asset");

function toAssetRef(
  row: Pick<AssetTable, "id" | "kind" | "media_type" | "size" | "sha256">,
): AssetRef {
  return {
    id: row.id,
    kind: row.kind,
    mediaType: row.media_type,
    size: Number(row.size),
    sha256: row.sha256,
  } as AssetRef;
}

export function assetRoutes(deps: AppDeps) {
  const { db, clock, storage, assetSigningKey } = deps;
  const sign = (requestUrl: string, method: "GET" | "PUT", id: string) =>
    signedContentUrl(
      assetSigningKey,
      deps.publicOrigin ?? new URL(requestUrl).origin,
      method,
      id,
      clock(),
    );

  /** Content routes are authorized by the URL's signature, not by an access token (D-065). */
  const requireSignature = (method: "GET" | "PUT") =>
    createMiddleware<SignedEnv>(async (c, next) => {
      const id = c.req.param("id") ?? "";
      const valid = await verifySignature(
        assetSigningKey,
        method,
        id,
        c.req.query("expires"),
        c.req.query("sig"),
        clock(),
      );
      if (!valid)
        throw new ProblemError(403, "invalid_signature", "The URL is not valid or has expired");
      const asset = await db
        .selectFrom("assets")
        .selectAll()
        .where("id", "=", id)
        .executeTakeFirst();
      if (!asset) throw assetNotFound();
      c.set("asset", asset);
      await next();
    });

  const content = new Hono<SignedEnv>()
    .put("/:id/content", requireSignature("PUT"), async (c) => {
      await storeUpload(db, storage, c.var.asset, {
        contentType: c.req.header("content-type"),
        contentLength: c.req.header("content-length"),
        body: c.req.raw.body,
      });
      return c.body(null, 204);
    })
    .get("/:id/content", requireSignature("GET"), async (c) => {
      const asset = c.var.asset;
      const data = asset.uploaded === 1 ? await readStored(storage, asset.id) : undefined;
      if (!data) throw assetNotFound();
      return c.body(data, 200, {
        "content-type": asset.media_type,
        "x-content-type-options": "nosniff",
        // Opened directly in a browser, HTML is downloaded, not run; the app shows it in its own sandbox (spec 7.4).
        "content-security-policy": "sandbox",
        ...(asset.media_type === "text/html" ? { "content-disposition": "attachment" } : {}),
      });
    });

  const metadata = new Hono<AppEnv>()
    .use(...requireMember(deps))
    .post("/", async (c) => {
      const body = await readBody(c, validateCreateAssetRequest);
      await checkUploadRate(db, deps.limits, c.var.user.id, clock());
      const id = newId("ast");
      await db
        .insertInto("assets")
        .values({
          id,
          owner_id: c.var.user.id,
          question_id: null,
          kind: body.kind,
          media_type: body.mediaType,
          size: body.size,
          sha256: body.sha256,
          created_at: clock().toISOString(),
        })
        .execute();
      const { url, expiresAt } = await sign(c.req.url, "PUT", id);
      const asset = toAssetRef({
        id,
        kind: body.kind,
        media_type: body.mediaType,
        size: body.size,
        sha256: body.sha256,
      });
      return c.json({ asset, uploadUrl: url, expiresAt }, 201);
    })
    .get("/:id", async (c) => {
      // The owner, or a party to the question the file belongs to (spec 6.4, 6.5).
      const asset = await assetsFor(db, c.var.user.id)
        .select(["a.id", "a.kind", "a.media_type", "a.size", "a.sha256"])
        .where("a.id", "=", c.req.param("id"))
        .where("a.uploaded", "=", 1)
        .executeTakeFirst();
      if (!asset) throw assetNotFound();
      const { url, expiresAt } = await sign(c.req.url, "GET", asset.id);
      return c.json({ asset: toAssetRef(asset), downloadUrl: url, expiresAt });
    });

  return new Hono<AppEnv>().route("/", content).route("/", metadata);
}
