// SPDX-License-Identifier: Apache-2.0
import { type ServerType, serve } from "@hono/node-server";
import { fileStorage } from "../adapters/fs-storage";
import { s3Storage } from "../adapters/s3-storage";
import { migrateToLatest } from "../adapters/migrate";
import { createApp } from "../core/app";
import { createOidcVerifier } from "../core/auth/oidc";
import { type RetentionDeps, runRetention } from "../core/retention";
import { settingsFromEnv } from "../core/settings";
import { dbFromEnv } from "./database";

export type NodeServerOptions = Parameters<typeof createApp>[0] & { port: number };

/** Applies migrations, then serves the API (spec section 6.1: migrations run at container start). */
export async function startNodeServer({ port, ...deps }: NodeServerOptions): Promise<ServerType> {
  await migrateToLatest(deps.db);
  return serve({ fetch: createApp(deps).fetch, port });
}

function required(env: NodeJS.ProcessEnv, name: string): string {
  const value = env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}

/** Runs retention now and then every 24 hours (D-088); failures are logged and retried next time. */
function scheduleRetention(deps: RetentionDeps): void {
  let running = false;
  const run = async () => {
    // A run still going (a large backlog) is not joined by a second one.
    if (running) return;
    running = true;
    try {
      await runRetention(deps, new Date());
    } catch (error) {
      console.error("retention failed", error);
    } finally {
      running = false;
    }
  };
  void run();
  setInterval(run, 24 * 60 * 60 * 1000);
}

if (import.meta.main) {
  const env = process.env;
  const db = dbFromEnv(env);
  // S3-compatible storage when a bucket is set, so several containers share the files (D-090).
  const storage = env.S3_BUCKET
    ? s3Storage({
        endpoint: required(env, "S3_ENDPOINT"),
        region: required(env, "S3_REGION"),
        bucket: env.S3_BUCKET,
        accessKeyId: required(env, "S3_ACCESS_KEY_ID"),
        secretAccessKey: required(env, "S3_SECRET_ACCESS_KEY"),
      })
    : fileStorage(env.ASSET_DIR ?? "assets");
  const settings = settingsFromEnv(env);
  // OIDC_ISSUER defaults to Google.
  const oidc = {
    issuer: env.OIDC_ISSUER ?? "https://accounts.google.com",
    clientId: required(env, "OIDC_CLIENT_ID"),
  };
  await startNodeServer({
    db,
    verifyIdToken: createOidcVerifier({
      ...oidc,
      allowedDomains: settings.signInDomains,
    }),
    oidc,
    storage,
    assetSigningKey: required(env, "ASSET_SIGNING_KEY"),
    limits: settings.limits,
    port: Number(env.PORT ?? 8787),
    // Required (D-104): without it, invite links and signed URLs would be built from the request's
    // Host, which a client chooses and which behind a proxy is the internal address.
    publicOrigin: required(env, "PUBLIC_ORIGIN"),
  });
  scheduleRetention({ db, storage, retentionDays: settings.retentionDays });
}
