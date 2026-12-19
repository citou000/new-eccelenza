import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

type Clients = {
  userClient: ReturnType<typeof createClient>;
  anonymousClient: ReturnType<typeof createClient>;
  serviceClient: ReturnType<typeof createClient>;
  accessToken: string;
};

export function createRequestClients(request: Request): Clients | null {
  const authorization = request.headers.get("Authorization");
  const accessToken = authorization?.replace(/^Bearer\s+/i, "");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!accessToken || !supabaseUrl || !anonKey || !serviceRoleKey) return null;

  const options = { auth: { autoRefreshToken: false, persistSession: false } };
  return {
    userClient: createClient(supabaseUrl, anonKey, {
      ...options,
      global: { headers: { Authorization: `Bearer ${accessToken}` } },
    }),
    anonymousClient: createClient(supabaseUrl, anonKey, options),
    serviceClient: createClient(supabaseUrl, serviceRoleKey, options),
    accessToken,
  };
}

export function createAdminClient() {
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) return null;

  return createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
}

export async function generateTemporaryPassword(): Promise<string> {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  const randomHex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
  return `Ecc!${randomHex}aA1`;
}
