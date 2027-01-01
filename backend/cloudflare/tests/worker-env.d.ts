import type { D1Migration } from "@cloudflare/vitest-plugin";

declare module "cloudflare:workers" {
  interface ProvidedEnv {
    DB: D1Database;
    MEDIA: R2Bucket;
    REALTIME: DurableObjectNamespace;
    TEST_MIGRATIONS: D1Migration[];
  }
}
