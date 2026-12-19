import type { User } from "@supabase/supabase-js";

export function getUserDisplayName(user: User | null | undefined): string {
  const metadata = user?.user_metadata ?? {};
  const fullName = typeof metadata.full_name === "string" ? metadata.full_name.trim() : "";
  const name = typeof metadata.name === "string" ? metadata.name.trim() : "";
  return fullName || name || user?.email || "Mon compte";
}
