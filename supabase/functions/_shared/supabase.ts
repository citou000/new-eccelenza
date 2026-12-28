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

const TEMP_PASSWORD_ALPHABET =
  "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%^&*_-+=";

function randomUniformIndex(max: number): number {
  const limit = Math.floor(0x100000000 / max) * max;
  const buf = new Uint32Array(1);
  let value = 0;
  do {
    crypto.getRandomValues(buf);
    value = buf[0];
  } while (value >= limit);
  return value % max;
}

export async function generateTemporaryPassword(length = 10): Promise<string> {
  const targetLength = Math.max(8, Math.min(length, 64));
  const required = [
    "ABCDEFGHJKLMNPQRSTUVWXYZ"[randomUniformIndex(24)],
    "abcdefghijkmnopqrstuvwxyz"[randomUniformIndex(24)],
    "23456789"[randomUniformIndex(8)],
    "!@#$%^&*_-+="[randomUniformIndex(12)],
  ];

  const chars = [...required];
  while (chars.length < targetLength) {
    chars.push(TEMP_PASSWORD_ALPHABET[randomUniformIndex(TEMP_PASSWORD_ALPHABET.length)]);
  }

  for (let i = chars.length - 1; i > 0; i--) {
    const j = randomUniformIndex(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }

  // return `Ecc#${chars.join("")}`; // ~14 caractères, ou retire le préfixe pour 10 exacts
  return chars.join("");
}
