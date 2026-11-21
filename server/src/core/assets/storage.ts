// SPDX-License-Identifier: Apache-2.0

/** Where uploaded images and HTML are kept: R2 on Workers, S3-compatible storage or the filesystem on Node.js (D-090). */
export interface AssetStorage {
  put(key: string, data: Uint8Array): Promise<void>;
  get(key: string): Promise<ArrayBuffer | undefined>;
  delete(key: string): Promise<void>;
}

/** Keeps files in memory; for tests. */
export function memoryStorage(): AssetStorage {
  const files = new Map<string, ArrayBuffer>();
  return {
    async put(key, data) {
      files.set(key, data.slice().buffer);
    },
    async get(key) {
      return files.get(key);
    },
    async delete(key) {
      files.delete(key);
    },
  };
}
