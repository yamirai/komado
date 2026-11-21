// SPDX-License-Identifier: Apache-2.0
import { expect, it } from "vitest";
import { s3Storage, signV4 } from "../src/adapters/s3-storage";

it("signs a request as in the GET Object example of the AWS Signature Version 4 documentation", async () => {
  const headers = await signV4({
    method: "GET",
    url: new URL("https://examplebucket.s3.amazonaws.com/test.txt"),
    headers: { range: "bytes=0-9" },
    payloadHash: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
    region: "us-east-1",
    accessKeyId: "AKIAIOSFODNN7EXAMPLE",
    secretAccessKey: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
    now: new Date("2013-05-24T00:00:00Z"),
  });
  expect(headers.authorization).toBe(
    "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, " +
      "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, " +
      "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41",
  );
  expect(headers["x-amz-date"]).toBe("20130524T000000Z");
  expect(headers).not.toHaveProperty("host");
});

/** An in-memory bucket that answers like S3 and records each request. */
function fakeS3() {
  const objects = new Map<string, Uint8Array>();
  const requests: { method: string; url: string; headers: Record<string, string> }[] = [];
  const send = (async (input: URL | RequestInfo, init?: RequestInit) => {
    const url = String(input);
    const method = init?.method ?? "GET";
    const headers = init?.headers as Record<string, string>;
    requests.push({ method, url, headers });
    const path = new URL(url).pathname;
    if (path === "/broken/a") return new Response("boom", { status: 500 });
    if (method === "PUT") {
      objects.set(path, new Uint8Array(init?.body as Uint8Array));
      return new Response(null, { status: 200 });
    }
    if (method === "DELETE") {
      objects.delete(path);
      return new Response(null, { status: 204 });
    }
    const object = objects.get(path);
    return object
      ? new Response(object, { status: 200 })
      : new Response("<Error><Code>NoSuchKey</Code></Error>", { status: 404 });
  }) as typeof fetch;
  return { send, requests };
}

const config = {
  endpoint: "https://s3.example.com/",
  region: "eu-west-1",
  bucket: "komado-assets",
  accessKeyId: "AKIDEXAMPLE",
  secretAccessKey: "secret",
};

it("stores, reads and deletes files in the bucket with signed path-style requests", async () => {
  const s3 = fakeS3();
  const storage = s3Storage(config, s3.send, () => new Date("2026-11-22T00:00:00Z"));

  await storage.put("assets/a", new Uint8Array([1, 2, 3]));
  expect(new Uint8Array((await storage.get("assets/a"))!)).toEqual(new Uint8Array([1, 2, 3]));
  await storage.delete("assets/a");
  expect(await storage.get("assets/a")).toBeUndefined();

  expect(s3.requests.map((r) => `${r.method} ${r.url}`)).toEqual([
    "PUT https://s3.example.com/komado-assets/assets/a",
    "GET https://s3.example.com/komado-assets/assets/a",
    "DELETE https://s3.example.com/komado-assets/assets/a",
    "GET https://s3.example.com/komado-assets/assets/a",
  ]);
  for (const { headers } of s3.requests) {
    expect(headers.authorization).toMatch(
      /^AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE\/20261122\/eu-west-1\/s3\/aws4_request, /,
    );
  }
  // The body's hash is signed, so S3 rejects a body changed on the way.
  expect(s3.requests[0]!.headers["x-amz-content-sha256"]).toBe(
    "039058c6f2c0cb492c533b0a4d14ef77cc0f78abccced5287d84a1a2011cfb81",
  );
});

it("fails on an error from the service", async () => {
  const s3 = fakeS3();
  const storage = s3Storage({ ...config, bucket: "broken" }, s3.send);
  await expect(storage.put("a", new Uint8Array([1]))).rejects.toThrow("S3 PUT a failed with 500");
  await expect(storage.get("a")).rejects.toThrow("S3 GET a failed with 500");
});
