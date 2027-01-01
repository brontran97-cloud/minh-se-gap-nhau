export function isTokenVersionCurrent(tokenVersion: number | undefined, accountVersion: number): boolean {
  return Number.isInteger(accountVersion)
    && accountVersion >= 0
    && Number.isInteger(tokenVersion ?? 0)
    && (tokenVersion ?? 0) === accountVersion;
}
