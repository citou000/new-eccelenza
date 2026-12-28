import { supabase } from "@/utils/supabase";
import type { Database, Tables } from "@/types/database.types";
import type { StoreWorkspaceAccess, WorkspaceItem } from "@/types/workspace";

export type WorkspaceAccessResult =
  | {
      status: "ok";
      access:
        | StoreWorkspaceAccess
        | { kind: "client"; client: { id: string; name: string }; isClientOwner: true };
    }
  | { status: "unavailable" }
  | { status: "forbidden" };

export async function loadUserWorkspaces(userId: string): Promise<WorkspaceItem[]> {
  const [membershipsResult, clientsResult] = await Promise.all([
    supabase
      .from("store_memberships")
      .select("store_id, role")
      .eq("user_id", userId)
      .eq("status", "active"),
    supabase.from("clients").select("id, name").eq("owner_user_id", userId),
  ]);
  if (membershipsResult.error) throw membershipsResult.error;
  if (clientsResult.error) throw clientsResult.error;

  const memberships = membershipsResult.data ?? [];
  const storeIds = [...new Set(memberships.map(({ store_id }) => store_id))];
  let stores: Pick<Tables<"stores">, "id" | "name" | "is_active">[] = [];
  if (storeIds.length) {
    const { data, error } = await supabase
      .from("stores")
      .select("id, name, is_active")
      .in("id", storeIds)
      .eq("is_active", true);
    if (error) throw error;
    stores = data ?? [];
  }
  const storesById = new Map(stores.map((store) => [store.id, store]));
  const storeItems: WorkspaceItem[] = memberships.flatMap((membership) => {
    const store = storesById.get(membership.store_id);
    if (!store) return [];
    return [
      {
        kind: "store" as const,
        store: { ...store, role: membership.role },
      },
    ];
  });
  const clientItems: WorkspaceItem[] = (clientsResult.data ?? []).map((client) => ({
    kind: "client" as const,
    client,
  }));
  return [...storeItems, ...clientItems];
}

export async function getStoreById(storeId: string) {
  const { data, error } = await supabase
    .from("stores")
    .select("id, name, is_active")
    .eq("id", storeId)
    .maybeSingle();
  if (error) throw error;
  return data;
}

export async function resolveWorkspaceAccess(
  userId: string,
  workspaceId: string,
): Promise<WorkspaceAccessResult> {
  const store = await getStoreById(workspaceId);
  if (store) {
    if (!store.is_active) return { status: "unavailable" };
    const { data: membership, error } = await supabase
      .from("store_memberships")
      .select("role")
      .eq("user_id", userId)
      .eq("store_id", workspaceId)
      .eq("status", "active")
      .maybeSingle();
    if (error) throw error;
    if (!membership) return { status: "forbidden" };
    return {
      status: "ok",
      access: {
        kind: "store",
        store: { id: store.id, name: store.name, is_active: store.is_active },
        localRole: membership.role,
        isStoreOwner: membership.role === "store_owner",
        isStoreAdmin: membership.role === "store_owner" || membership.role === "store_admin",
      },
    };
  }

  const { data: client, error } = await supabase
    .from("clients")
    .select("id, name")
    .eq("id", workspaceId)
    .eq("owner_user_id", userId)
    .maybeSingle();
  if (error) throw error;
  if (!client) return { status: "unavailable" };
  return {
    status: "ok",
    access: { kind: "client", client, isClientOwner: true },
  };
}

export type StoreDetails = Pick<
  Tables<"stores">,
  | "address"
  | "locality"
  | "postal_code"
  | "country_code"
  | "contact_email"
  | "contact_phone"
  | "currency_code"
  | "timezone"
>;

type GeneratedUpdateStoreDetailsArgs =
  Database["public"]["Functions"]["update_store_details"]["Args"];

type StoreDetailsArgs = {
  [K in keyof StoreDetails as `p_${K}`]: StoreDetails[K];
};

type UpdateStoreDetailsArgs = Omit<GeneratedUpdateStoreDetailsArgs, keyof StoreDetailsArgs> &
  StoreDetailsArgs;

export async function updateStore(
  storeId: string,
  name: string,
  details: StoreDetails,
): Promise<void> {
  const args: UpdateStoreDetailsArgs = {
    p_store_id: storeId,
    p_name: name.trim(),
    p_address: details.address,
    p_locality: details.locality,
    p_postal_code: details.postal_code,
    p_country_code: details.country_code,
    p_contact_email: details.contact_email,
    p_contact_phone: details.contact_phone,
    p_currency_code: details.currency_code,
    p_timezone: details.timezone,
  };
  const { error } = await supabase.rpc(
    "update_store_details",
    args as GeneratedUpdateStoreDetailsArgs,
  );
  if (error) throw error;
}
