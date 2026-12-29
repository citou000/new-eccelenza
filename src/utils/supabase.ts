import { createClient } from "@supabase/supabase-js";
import type { Database } from "@/types/database.types";

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL;
const supabaseKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;

if (!supabaseUrl || !supabaseKey) {
  throw new Error(
    "Set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY in the local environment.",
  );
}

// if (import.meta.env.DEV) {
//   const hostname = new URL(supabaseUrl).hostname;
//   if (!["localhost", "127.0.0.1", "::1"].includes(hostname)) {
//     throw new Error("Development builds may connect only to local Supabase.");
//   }
// }

export const supabase = createClient<Database>(supabaseUrl, supabaseKey, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
  },
});
