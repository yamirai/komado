// SPDX-License-Identifier: Apache-2.0
// Bindings declared in wrangler.jsonc, and the main module, for the types of `cloudflare:workers`.
declare namespace Cloudflare {
  interface Env {
    DB: D1Database;
  }

  interface GlobalProps {
    mainModule: typeof import("./workers");
  }
}
