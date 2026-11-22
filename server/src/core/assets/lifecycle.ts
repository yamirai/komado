// SPDX-License-Identifier: Apache-2.0
// The life of an uploaded file: stored once after its bytes are checked, attached to a question,
// and removed from storage when its row goes (account deletion, retention). Keys live here only.
import type { Kysely, Selectable } from "kysely";
import { sha256Hex } from "../hash";
import { newId } from "../ids";
import { checkHourlyRate, checkUploadQuota, type Limits } from "../limits";
import { ProblemError } from "../problem";
import { rejectSecrets } from "../secrets";
import type { AssetTable, Database } from "../schema";
import { matchesMediaType, readAtMost } from "./content";
import type { AssetStorage } from "./storage";

const storageKey = (id: string) => `assets/${id}`;

/** Records a file the user is about to upload; the upload itself comes through a signed URL. */
export async function createAsset(
  db: Kysely<Database>,
  limits: Limits,
  ownerId: string,
  file: Pick<AssetTable, "kind" | "media_type" | "size" | "sha256">,
  now: Date,
): Promise<string> {
  await checkHourlyRate(db, "uploads", limits.uploadsPerHour, ownerId, now);
  await checkUploadQuota(db, limits, ownerId, file.size, now);
  const id = newId("ast");
  await db
    .insertInto("assets")
    .values({ id, owner_id: ownerId, question_id: null, ...file, created_at: now.toISOString() })
    .execute();
  return id;
}

/**
 * Checks an upload against what was declared (size, hash, format) and stores it once (spec 6.7).
 * The declared size bounds what is read, so a large body cannot exhaust memory.
 */
export async function storeUpload(
  db: Kysely<Database>,
  storage: AssetStorage,
  asset: Selectable<AssetTable>,
  request: {
    contentType: string | undefined;
    contentLength: string | undefined;
    body: ReadableStream<Uint8Array> | null;
  },
): Promise<void> {
  if (asset.uploaded === 1)
    throw new ProblemError(409, "already_uploaded", "The file is already uploaded");
  // Parameters such as "; charset=utf-8" do not change the media type.
  const mediaType = request.contentType?.split(";")[0]?.trim().toLowerCase();
  if (mediaType !== asset.media_type) {
    throw new ProblemError(422, "wrong_media_type", `The file must be sent as ${asset.media_type}`);
  }
  const declared = Number(asset.size);
  const wrongSize = () =>
    new ProblemError(422, "wrong_size", "The file size does not match what was declared");
  // Refused before reading when the client already says the size is different.
  if (request.contentLength !== undefined && Number(request.contentLength) !== declared)
    throw wrongSize();
  const data = await readAtMost(request.body, declared);
  if (!data) throw new ProblemError(413, "too_large", "The file is larger than what was declared");
  if (data.byteLength !== declared) throw wrongSize();
  if ((await sha256Hex(data)) !== asset.sha256) {
    throw new ProblemError(422, "wrong_hash", "The file does not match the declared hash");
  }
  if (!matchesMediaType(data, asset.media_type)) {
    throw new ProblemError(422, "wrong_format", `The file is not ${asset.media_type}`);
  }
  // HTML is text the recipient reads; the same secret check as for cards applies (spec 6.7).
  if (asset.media_type === "text/html") rejectSecrets(new TextDecoder().decode(data));
  await storage.put(storageKey(asset.id), data);
  await db.updateTable("assets").set({ uploaded: 1 }).where("id", "=", asset.id).execute();
}

export function readStored(storage: AssetStorage, id: string): Promise<ArrayBuffer | undefined> {
  return storage.get(storageKey(id));
}

export async function attachToQuestion(
  db: Kysely<Database>,
  assetIds: string[],
  questionId: string,
): Promise<void> {
  if (assetIds.length === 0) return;
  await db
    .updateTable("assets")
    .set({ question_id: questionId })
    .where("id", "in", assetIds)
    .execute();
}

/** Removes the files of these assets from storage; their rows go with the owner or question. */
export async function deleteStoredFiles(storage: AssetStorage, assetIds: string[]): Promise<void> {
  for (let i = 0; i < assetIds.length; i += 10) {
    await Promise.all(assetIds.slice(i, i + 10).map((id) => storage.delete(storageKey(id))));
  }
}
