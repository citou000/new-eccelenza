const relativeTimeFormatter = new Intl.RelativeTimeFormat("fr", { numeric: "auto" });
const exactTimeFormatter = new Intl.DateTimeFormat("fr-FR", {
  dateStyle: "medium",
  timeStyle: "short",
});

export function formatOrderTimeAgo(value: string | null, now = Date.now()): string {
  if (!value) return "Date indisponible";

  const timestamp = new Date(value).getTime();
  if (Number.isNaN(timestamp)) return "Date indisponible";

  const elapsed = timestamp - now;
  const elapsedMinutes = Math.round(elapsed / 60_000);
  if (Math.abs(elapsedMinutes) < 60) {
    return relativeTimeFormatter.format(elapsedMinutes, "minute");
  }

  const elapsedHours = Math.round(elapsed / 3_600_000);
  if (Math.abs(elapsedHours) < 24) {
    return relativeTimeFormatter.format(elapsedHours, "hour");
  }

  const elapsedDays = Math.round(elapsed / 86_400_000);
  return relativeTimeFormatter.format(elapsedDays, "day");
}

export function formatOrderExactTime(value: string | null): string {
  if (!value) return "Date indisponible";

  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? "Date indisponible" : exactTimeFormatter.format(date);
}
