// SPDX-License-Identifier: Apache-2.0
import { validateCreateAssetRequest } from "@komado/spec/validators";
import { Hono } from "hono";
import type { Schemas } from "../contract";
import { matchesMediaType, readAtMost } from "../assets/content";
import { signedContentUrl, URL_SECONDS, verifySignature } from "../assets/signing";
import { type AppDeps, type AppEnv, requireMember } from "../env";
import { sha256Hex } from "../hash";
import { newId } from "../ids";
import { ProblemError } from "../problem";
import type { AssetTable } from "../schema";
import { assetsFor } from "../scope";
import { readBody } from "../validate";

type AssetRef = Schemas["AssetRef"];

const assetNotFound = () => new ProblemError(404, "asset_not_found", "No such asset");
const badSignature = () =>
  new ProblemError(403, "invalid_signature", "The URL is not valid or has expired");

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

const storageKey = (id: string) => `assets/${id}`;

export function assetRoutes(deps: AppDeps) {
  const { db, clock, storage, assetSigningKey } = deps;
  const origin = (requestUrl: string) => deps.publicOrigin ?? new URL(requestUrl).origin;
  const expiresAt = (now: Date) => Math.floor(now.getTime() / 1000) + URL_SECONDS;

  // The content routes are authorized by the URL's signature, not by an access token (D-065).
  const content = new Hono<AppEnv>()
    .put("/:id/content", async (c) => {
      const id = c.req.param("id");
      const now = clock();
      if (
        !(await verifySignature(
          assetSigningKey,
          "PUT",
          id,
          c.req.query("expires"),
          c.req.query("sig"),
          now,
        ))
      ) {
        throw badSignature();
      }
      const asset = await db
        .selectFrom("assets")
        .selectAll()
        .where("id", "=", id)
        .executeTakeFirst();
      if (!asset) throw assetNotFound();
      if (asset.uploaded === 1)
        throw new ProblemError(409, "already_uploaded", "The file is already uploaded");
      if (c.req.header("content-type") !== asset.media_type) {
        throw new ProblemError(
          422,
          "wrong_media_type",
          `The file must be sent as ${asset.media_type}`,
        );
      }
      // The declared size bounds what is read, so a large body cannot exhaust memory.
      const declared = Number(asset.size);
      const contentLength = c.req.header("content-length");
      if (contentLength !== undefined && Number(contentLength) !== declared) {
        throw new ProblemError(422, "wrong_size", "The file size does not match what was declared");
      }
      const data = await readAtMost(c.req.raw.body, declared);
      if (!data) {
        throw new ProblemError(413, "too_large", "The file is larger than what was declared");
      }
      if (data.byteLength !== declared) {
        throw new ProblemError(422, "wrong_size", "The file size does not match what was declared");
      }
      if ((await sha256Hex(data)) !== asset.sha256) {
        throw new ProblemError(422, "wrong_hash", "The file does not match the declared hash");
      }
      if (!matchesMediaType(data, asset.media_type)) {
        throw new ProblemError(422, "wrong_format", `The file is not ${asset.media_type}`);
      }
      await storage.put(storageKey(id), data);
      await db.updateTable("assets").set({ uploaded: 1 }).where("id", "=", id).execute();
      return c.body(null, 204);
    })
    .get("/:id/content", async (c) => {
      const id = c.req.param("id");
      if (
        !(await verifySignature(
          assetSigningKey,
          "GET",
          id,
          c.req.query("expires"),
          c.req.query("sig"),
          clock(),
        ))
      ) {
        throw badSignature();
      }
      const asset = await db
        .selectFrom("assets")
        .select(["media_type"])
        .where("id", "=", id)
        .where("uploaded", "=", 1)
        .executeTakeFirst();
      const data = asset && (await storage.get(storageKey(id)));
      if (!asset || !data) throw assetNotFound();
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
      const now = clock();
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
          created_at: now.toISOString(),
        })
        .execute();
      const expires = expiresAt(now);
      return c.json(
        {
          asset: toAssetRef({
            id,
            kind: body.kind,
            media_type: body.mediaType,
            size: body.size,
            sha256: body.sha256,
          }),
          uploadUrl: await signedContentUrl(assetSigningKey, origin(c.req.url), "PUT", id, expires),
          expiresAt: new Date(expires * 1000).toISOString(),
        },
        201,
      );
    })
    .get("/:id", async (c) => {
      const me = c.var.user.id;
      // The owner, or a party to the question the file belongs to (spec 6.4, 6.5).
      const asset = await assetsFor(db, me)
        .select(["a.id", "a.kind", "a.media_type", "a.size", "a.sha256"])
        .where("a.id", "=", c.req.param("id"))
        .where("a.uploaded", "=", 1)
        .executeTakeFirst();
      if (!asset) throw assetNotFound();
      const expires = expiresAt(clock());
      return c.json({
        asset: toAssetRef(asset),
        downloadUrl: await signedContentUrl(
          assetSigningKey,
          origin(c.req.url),
          "GET",
          asset.id,
          expires,
        ),
        expiresAt: new Date(expires * 1000).toISOString(),
      });
    });

  return new Hono<AppEnv>().route("/", content).route("/", metadata);
}
