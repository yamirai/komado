// SPDX-License-Identifier: Apache-2.0
import type { AssetStorage } from "../core/assets/storage";
import { sha256Hex, toHex } from "../core/hash";

export interface S3Config {
  /** The service's base URL, such as `https://s3.eu-west-1.amazonaws.com` or a MinIO address. */
  endpoint: string;
  region: string;
  bucket: string;
  accessKeyId: string;
  secretAccessKey: string;
}

export interface SignInput {
  method: string;
  url: URL;
  /** Headers to sign besides host, x-amz-date and x-amz-content-sha256, with lowercase names. */
  headers?: Record<string, string>;
  payloadHash: string;
  region: string;
  accessKeyId: string;
  secretAccessKey: string;
  now: Date;
}

const encoder = new TextEncoder();

async function hmac(key: Uint8Array, data: string): Promise<Uint8Array> {
  const imported = await crypto.subtle.importKey(
    "raw",
    key,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return new Uint8Array(await crypto.subtle.sign("HMAC", imported, encoder.encode(data)));
}

/** RFC 3986 encoding, which S3 expects in each path segment. */
const encodeSegment = (segment: string) =>
  encodeURIComponent(segment).replace(
    /[!'()*]/g,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );

/**
 * The headers for an S3 request signed with AWS Signature Version 4 in the Authorization header.
 * The URL's path must already be encoded and carry no query.
 */
export async function signV4(input: SignInput): Promise<Record<string, string>> {
  const amzDate = input.now
    .toISOString()
    .replace(/[-:]/g, "")
    .replace(/\.\d{3}/, "");
  const day = amzDate.slice(0, 8);
  const scope = `${day}/${input.region}/s3/aws4_request`;
  const sent: Record<string, string> = {
    ...input.headers,
    "x-amz-content-sha256": input.payloadHash,
    "x-amz-date": amzDate,
  };
  // fetch sets Host from the URL, so it is signed but not sent.
  const signed = Object.entries({ host: input.url.host, ...sent }).sort(([a], [b]) =>
    a < b ? -1 : 1,
  );
  const signedHeaders = signed.map(([name]) => name).join(";");
  const canonical = [
    input.method,
    input.url.pathname,
    "",
    ...signed.map(([name, value]) => `${name}:${value.trim()}`),
    "",
    signedHeaders,
    input.payloadHash,
  ].join("\n");
  const toSign = ["AWS4-HMAC-SHA256", amzDate, scope, await sha256Hex(canonical)].join("\n");

  let key = encoder.encode(`AWS4${input.secretAccessKey}`);
  for (const part of [day, input.region, "s3", "aws4_request"]) key = await hmac(key, part);
  const signature = toHex(await hmac(key, toSign));

  return {
    ...sent,
    authorization: `AWS4-HMAC-SHA256 Credential=${input.accessKeyId}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
  };
}

/** Files in an S3-compatible bucket, addressed path-style, for a self-hosted server (D-090). */
export function s3Storage(
  config: S3Config,
  send: typeof fetch = fetch,
  now: () => Date = () => new Date(),
): AssetStorage {
  const base = config.endpoint.replace(/\/+$/, "");
  const call = async (method: "PUT" | "GET" | "DELETE", key: string, body?: Uint8Array) => {
    const path = [config.bucket, ...key.split("/")].map(encodeSegment).join("/");
    const url = new URL(`${base}/${path}`);
    const headers = await signV4({
      method,
      url,
      payloadHash: await sha256Hex(body ?? new Uint8Array()),
      region: config.region,
      accessKeyId: config.accessKeyId,
      secretAccessKey: config.secretAccessKey,
      now: now(),
    });
    const response = await send(url, { method, headers, ...(body ? { body } : {}) });
    // A missing key is not an error for a read or a delete.
    if (response.ok || (response.status === 404 && method !== "PUT")) return response;
    await response.body?.cancel();
    throw new Error(`S3 ${method} ${key} failed with ${response.status}`);
  };
  return {
    async put(key, data) {
      await (await call("PUT", key, data)).body?.cancel();
    },
    async get(key) {
      const response = await call("GET", key);
      if (response.status === 404) {
        await response.body?.cancel();
        return undefined;
      }
      return response.arrayBuffer();
    },
    async delete(key) {
      await (await call("DELETE", key)).body?.cancel();
    },
  };
}
