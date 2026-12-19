const AUTH_PATHS = new Set(["/login", "/signup", "/forgot-password"]);
export const EXPLICIT_LOGOUT_FLAG = "eccelenza_explicit_logout";

export function getSafeReturnPath(from: unknown): string | null {
  let candidate: string | null = null;

  if (typeof from === "string") {
    candidate = from;
  } else if (from && typeof from === "object") {
    const record = from as { pathname?: unknown; search?: unknown; hash?: unknown };
    if (typeof record.pathname === "string") {
      const search = typeof record.search === "string" ? record.search : "";
      const hash = typeof record.hash === "string" ? record.hash : "";
      candidate = `${record.pathname}${search}${hash}`;
    }
  }

  if (!candidate || !candidate.startsWith("/") || candidate.startsWith("//")) return null;
  const pathname = candidate.split(/[?#]/)[0];
  if (AUTH_PATHS.has(pathname)) return null;
  return candidate;
}
