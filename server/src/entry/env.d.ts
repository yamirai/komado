// SPDX-License-Identifier: Apache-2.0
// Bindings and variables declared in wrangler.jsonc, and the main module, for the types of `cloudflare:workers`.
declare namespace Cloudflare {
  interface Env {
    DB: D1Database;
    OIDC_ISSUER: string;
    OIDC_CLIENT_ID: string;
    PUBLIC_ORIGIN?: string;
  }

  interface GlobalProps {
    mainModule: typeof import("./workers");
  }
}
