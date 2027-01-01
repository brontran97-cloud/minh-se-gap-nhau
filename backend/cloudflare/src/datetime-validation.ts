export function isValidIanaTimeZone(value: string): boolean {
  if (!value || value.length > 80) return false;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: value }).format(0);
    return true;
  } catch {
    return false;
  }
}

export function localDateTimeMatchesInstant(localDateTime: string, instant: string, timeZone: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$/.test(localDateTime)) return false;
  const parsedInstant = new Date(instant);
  if (!Number.isFinite(parsedInstant.getTime()) || !isValidIanaTimeZone(timeZone)) return false;
  try {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone,
      calendar: "gregory",
      numberingSystem: "latn",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      hourCycle: "h23"
    }).formatToParts(parsedInstant);
    const values = Object.fromEntries(parts.map((part) => [part.type, part.value]));
    const expected = values.year + "-" + values.month + "-" + values.day + "T"
      + values.hour + ":" + values.minute + ":" + values.second;
    return expected === localDateTime;
  } catch {
    return false;
  }
}
