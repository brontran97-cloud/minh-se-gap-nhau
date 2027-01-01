export const CLEANUP_LEASE_DURATION_MS = 2 * 60 * 1000;
export const CLEANUP_RETRY_BASE_MS = 1000;
export const CLEANUP_RETRY_MAX_MS = 60 * 60 * 1000;
export const CLEANUP_RETRY_MAX_EXPONENT = 10;

export function cleanupLeaseUntil(now = Date.now()): string {
  return new Date(now + CLEANUP_LEASE_DURATION_MS).toISOString();
}

export function cleanupRetryAt(attempts: number, now = Date.now()): string {
  const safeAttempts = Number.isFinite(attempts)
    ? Math.max(1, Math.floor(attempts))
    : 1;
  const exponent = Math.min(CLEANUP_RETRY_MAX_EXPONENT, safeAttempts);
  const delay = Math.min(CLEANUP_RETRY_MAX_MS, CLEANUP_RETRY_BASE_MS * 2 ** exponent);
  return new Date(now + delay).toISOString();
}
