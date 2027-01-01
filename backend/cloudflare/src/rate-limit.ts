export interface RateLimitBinding {
  limit(input: { key: string; delta?: number }): Promise<{ success: boolean }>;
}

export async function enforceRequestRateLimit(
  binding: RateLimitBinding,
  pathname: string,
  clientAddress: string
): Promise<boolean> {
  const result = await binding.limit({
    key: "request:" + pathname + ":" + clientAddress
  });
  return result.success;
}

export async function enforceIdentityRateLimit(
  binding: RateLimitBinding,
  scope: string,
  identity: string
): Promise<boolean> {
  const digest = new Uint8Array(await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(identity.trim().toLowerCase())
  ));
  const key = Array.from(digest, (value) => value.toString(16).padStart(2, "0")).join("");
  const result = await binding.limit({ key: scope + ":" + key });
  return result.success;
}
