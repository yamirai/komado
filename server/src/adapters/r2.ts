// SPDX-License-Identifier: Apache-2.0
import type { AssetStorage } from "../core/assets/storage";

export function r2Storage(bucket: R2Bucket): AssetStorage {
  return {
    async put(key, data) {
      await bucket.put(key, data);
    },
    async get(key) {
      const object = await bucket.get(key);
      return object ? object.arrayBuffer() : undefined;
    },
    async delete(key) {
      await bucket.delete(key);
    },
  };
}
