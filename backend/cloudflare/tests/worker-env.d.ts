declare module "cloudflare:workers" {
  interface ProvidedEnv {
    DB: D1Database;
    MEDIA: R2Bucket;
    REALTIME: DurableObjectNamespace;
  }
}
