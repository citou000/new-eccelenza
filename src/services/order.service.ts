import { supabase } from "@/utils/supabase";
import { mapOrderRow } from "@/utils/orderData";
import type { OrderData, OrderItemData } from "@/types/order.types";
import type { Database, Json, Tables } from "@/types/database.types";

type OrderRow = Tables<"orders">;
type OrderItemRow = Tables<"order_items">;
type OrderPrescriptionRow = Tables<"order_prescriptions">;
type ActiveOrderScope = { type: "store" | "client"; id: string };

export type ClientOrderItemInput = {
  lens_type: string;
  lens_design: string | null;
  refraction_index: number;
  mount_height: number | null;
  quantity: number;
  allow_backorder: boolean;
  treatment_ids: number[];
  prescriptions: {
    side_of_eye: "RIGHT" | "LEFT";
    sphere: number;
    cylinder: number;
    axis: number | null;
    addition: number | null;
    stock_lens_product_id: null;
  }[];
};

type GeneratedPlaceClientOrderArgs = Database["public"]["Functions"]["place_client_order"]["Args"];

type PlaceClientOrderArgs = Omit<
  GeneratedPlaceClientOrderArgs,
  "p_reference" | "p_customer_name" | "p_customer_phone"
> & {
  p_reference: string | null;
  p_customer_name: string | null;
  p_customer_phone: string | null;
};

export async function placeClientOrder(input: {
  clientId: string;
  reference: string | null;
  customerName: string | null;
  customerPhone: string | null;
  items: ClientOrderItemInput[];
}): Promise<string> {
  const args: PlaceClientOrderArgs = {
    p_client_id: input.clientId,
    p_reference: input.reference,
    p_customer_name: input.customerName,
    p_customer_phone: input.customerPhone,
    p_items: input.items as Json,
  };
  const { data, error } = await supabase.rpc(
    "place_client_order",
    args as GeneratedPlaceClientOrderArgs,
  );
  if (error) throw error;
  if (typeof data !== "string") throw new Error("La commande n'a pas été confirmée.");
  return data;
}

async function getOrderScope(workspaceId: string): Promise<ActiveOrderScope | null> {
  const { data: store, error: storeError } = await supabase
    .from("stores")
    .select("id")
    .eq("id", workspaceId)
    .maybeSingle();
  if (storeError) throw storeError;
  if (store) return { type: "store", id: store.id };

  const { data: client, error: clientError } = await supabase
    .from("clients")
    .select("id")
    .eq("id", workspaceId)
    .maybeSingle();
  if (clientError) throw clientError;
  if (client) return { type: "client", id: client.id };
  return null;
}

async function attachOrderDetails(rows: OrderRow[]): Promise<OrderData[]> {
  if (rows.length === 0) return [];

  const orderIds = rows.map(({ id }) => id);
  const storeIds = [...new Set(rows.map(({ store_id }) => store_id))];
  const clientIds = [...new Set(rows.map(({ client_id }) => client_id))];

  const [itemsResult, storesResult, clientsResult] = await Promise.all([
    supabase.from("order_items").select("*").in("order_id", orderIds),
    supabase.from("stores").select("id, name").in("id", storeIds),
    supabase.from("clients").select("id, name").in("id", clientIds),
  ]);
  if (itemsResult.error) throw itemsResult.error;
  if (storesResult.error) throw storesResult.error;
  if (clientsResult.error) throw clientsResult.error;

  const items = itemsResult.data ?? [];
  const itemIds = items.map(({ id }) => id);
  const [prescriptionsResult, itemTreatmentsResult, treatmentCatalogResult] =
    itemIds.length === 0
      ? [
          { data: [], error: null },
          { data: [], error: null },
          { data: [], error: null },
        ]
      : await Promise.all([
          supabase.from("order_prescriptions").select("*").in("order_item_id", itemIds),
          supabase.from("order_item_treatments").select("*").in("order_item_id", itemIds),
          supabase.from("treatments").select("id, label"),
        ]);
  if (prescriptionsResult.error) throw prescriptionsResult.error;
  if (itemTreatmentsResult.error) throw itemTreatmentsResult.error;
  if (treatmentCatalogResult.error) throw treatmentCatalogResult.error;

  const prescriptionsByItem = new Map<string, OrderPrescriptionRow[]>();
  for (const prescription of prescriptionsResult.data ?? []) {
    const bucket = prescriptionsByItem.get(prescription.order_item_id) ?? [];
    bucket.push(prescription);
    prescriptionsByItem.set(prescription.order_item_id, bucket);
  }
  const treatmentNames = new Map(
    (treatmentCatalogResult.data ?? []).map(({ id, label }) => [id, label]),
  );
  const treatmentIdsByItem = new Map<string, number[]>();
  for (const entry of itemTreatmentsResult.data ?? []) {
    const bucket = treatmentIdsByItem.get(entry.order_item_id) ?? [];
    bucket.push(entry.treatment_id);
    treatmentIdsByItem.set(entry.order_item_id, bucket);
  }
  const itemDataByOrder = new Map<string, OrderItemData[]>();
  for (const item of items as OrderItemRow[]) {
    const orderItems = itemDataByOrder.get(item.order_id) ?? [];
    orderItems.push({
      id: item.id,
      lens_type: item.lens_type,
      lens_design: item.lens_design,
      refraction_index: item.refraction_index,
      mount_height: item.mount_height,
      quantity: item.quantity,
      is_backorder: item.is_backorder,
      prescriptions: prescriptionsByItem.get(item.id) ?? [],
      treatments: (treatmentIdsByItem.get(item.id) ?? [])
        .map((treatmentId) => treatmentNames.get(treatmentId))
        .filter((name): name is string => Boolean(name)),
    });
    itemDataByOrder.set(item.order_id, orderItems);
  }

  const storeNames = new Map((storesResult.data ?? []).map(({ id, name }) => [id, name]));
  const clientNames = new Map((clientsResult.data ?? []).map(({ id, name }) => [id, name]));

  return rows.map((row) =>
    mapOrderRow({
      ...row,
      store_name: storeNames.get(row.store_id) ?? "—",
      client_name: clientNames.get(row.client_id) ?? "—",
      items: itemDataByOrder.get(row.id) ?? [],
    }),
  );
}

async function fetchScopedOrderRows(
  scope: ActiveOrderScope,
  options: { offset?: number; limit?: number; exactCount?: boolean; orderId?: string },
) {
  const baseQuery = supabase
    .from("orders")
    .select("*", options.exactCount ? { count: "exact" } : undefined);
  let query =
    scope.type === "store"
      ? baseQuery.eq("store_id", scope.id)
      : baseQuery.eq("client_id", scope.id);
  if (options.orderId) query = query.eq("id", options.orderId);
  if (options.offset !== undefined && options.limit !== undefined) {
    query = query
      .order("created_at", { ascending: false })
      .order("id", { ascending: true })
      .range(options.offset, options.offset + options.limit - 1);
  }

  const { data, error, count } = await query;
  if (error) throw error;
  return { rows: (data ?? []) as OrderRow[], count };
}

export async function fetchOrdersPage(
  workspaceId: string,
  options: { offset: number; limit: number; exactCount?: boolean },
): Promise<{ orders: OrderData[]; count: number | null; processingAvailable: boolean }> {
  const scope = await getOrderScope(workspaceId);
  if (!scope)
    return { orders: [], count: options.exactCount ? 0 : null, processingAvailable: true };

  const { rows, count } = await fetchScopedOrderRows(scope, options);
  return { orders: await attachOrderDetails(rows), count, processingAvailable: true };
}

export async function fetchOrderById(
  workspaceId: string,
  orderId: string,
): Promise<OrderData | null> {
  const scope = await getOrderScope(workspaceId);
  if (!scope) return null;
  const { rows } = await fetchScopedOrderRows(scope, { orderId });
  return (await attachOrderDetails(rows))[0] ?? null;
}

export async function fetchOrderCount(workspaceId: string): Promise<number> {
  const scope = await getOrderScope(workspaceId);
  if (!scope) return 0;
  const query = supabase.from("orders").select("id", { count: "exact", head: true });
  const { count, error } =
    scope.type === "store"
      ? await query.eq("store_id", scope.id)
      : await query.eq("client_id", scope.id);

  if (error) throw error;
  if (count === null) throw new Error("Impossible de déterminer le nombre de commandes.");
  return count;
}

export async function fetchDashboardOrders(workspaceId: string): Promise<{
  latestOrders: OrderData[];
  totalCount: number;
  pendingCount: number;
  processingCount: number;
}> {
  const scope = await getOrderScope(workspaceId);
  if (!scope) return { latestOrders: [], totalCount: 0, pendingCount: 0, processingCount: 0 };

  const countByStatus = async (status: OrderRow["status"]) => {
    const query = supabase
      .from("orders")
      .select("id", { count: "exact", head: true })
      .eq("status", status);
    const result =
      scope.type === "store"
        ? await query.eq("store_id", scope.id)
        : await query.eq("client_id", scope.id);
    if (result.error) throw result.error;
    if (result.count === null) throw new Error("Impossible de déterminer le nombre de commandes.");
    return result.count;
  };
  const [latestResult, pendingCount, processingCount] = await Promise.all([
    fetchOrdersPage(workspaceId, { offset: 0, limit: 5, exactCount: true }),
    countByStatus("pending"),
    countByStatus("processing"),
  ]);

  if (latestResult.count === null)
    throw new Error("Impossible de déterminer le nombre de commandes.");
  return {
    latestOrders: latestResult.orders,
    totalCount: latestResult.count,
    pendingCount,
    processingCount,
  };
}
