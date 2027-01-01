import type { D1Migration } from "@cloudflare/vitest-plugin";

declare module "cloudflare:workers" {
  interface ProvidedEnv {
    DB: D1Database;
    MEDIA: R2Bucket;
    REALTIME: DurableObjectNamespace;
    AUTH_IP_LIMITER: { limit(input: { key: string; delta?: number }): Promise<{ success: boolean }> };
    AUTH_IDENTITY_LIMITER: { limit(input: { key: string; delta?: number }): Promise<{ success: boolean }> };
    TEST_MIGRATIONS: D1Migration[];
    JWT_SECRET: string;
  }
}
