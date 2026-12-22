import { supabase } from "@/utils/supabase";
import type { ManualMovementType, StockMovementItem, MovementType } from "@/types/movement.types";
import type { Tables } from "@/types/database.types";

type MovementRow = Tables<"stock_movements">;

export async function fetchStockMovements(storeId: string): Promise<StockMovementItem[]> {
  const { data: rows, error } = await supabase
    .from("stock_movements")
    .select("*")
    .eq("store_id", storeId)
    .order("created_at", { ascending: false });
  if (error) throw error;
  if (!rows?.length) return [];

  const lensProductIds = [...new Set(rows.map(({ lens_product_id }) => lens_product_id))];
  const userIds = [...new Set(rows.flatMap(({ created_by }) => (created_by ? [created_by] : [])))];
  const orderIds = [...new Set(rows.flatMap(({ order_id }) => (order_id ? [order_id] : [])))];
  const [productsResult, storeResult, profilesResult, ordersResult] = await Promise.all([
    supabase
      .from("lens_products")
      .select("id, lens_type, sphere, cylinder, side_of_eye, refraction_index")
      .in("id", lensProductIds),
    supabase.from("stores").select("id, name").eq("id", storeId).maybeSingle(),
    userIds.length
      ? supabase.from("profiles").select("id, full_name").in("id", userIds)
      : Promise.resolve({ data: [], error: null }),
    orderIds.length
      ? supabase.from("orders").select("id, customer_name, reference").in("id", orderIds)
      : Promise.resolve({ data: [], error: null }),
  ]);
  if (productsResult.error) throw productsResult.error;
  if (storeResult.error) throw storeResult.error;
  if (profilesResult.error) throw profilesResult.error;
  if (ordersResult.error) throw ordersResult.error;

  const productsById = new Map((productsResult.data ?? []).map((product) => [product.id, product]));
  const profilesById = new Map((profilesResult.data ?? []).map((profile) => [profile.id, profile]));
  const ordersById = new Map((ordersResult.data ?? []).map((order) => [order.id, order]));

  return (rows as MovementRow[]).map((row) => {
    const lens = productsById.get(row.lens_product_id);
    const order = row.order_id ? ordersById.get(row.order_id) : undefined;
    return {
      id: row.id,
      store_id: row.store_id,
      lens_product_id: row.lens_product_id,
      created_by: row.created_by,
      movement_type: row.movement_type as MovementType,
      quantity:
        row.movement_type === "BACKORDER" ? row.requested_quantity : Math.abs(row.quantity_change),
      quantity_change: row.quantity_change,
      reason: row.reason,
      is_backorder: row.movement_type === "BACKORDER",
      order_id: row.order_id,
      created_at: row.created_at,
      lens_product: lens
        ? {
            id: lens.id,
            type_of_lens: lens.lens_type,
            sphere: lens.sphere,
            cylinder: lens.cylinder,
            side_of_eye: lens.side_of_eye,
            refraction_index: lens.refraction_index,
          }
        : null,
      store: storeResult.data ? { name: storeResult.data.name } : null,
      order: order ? { customer_name: order.customer_name, reference: order.reference } : null,
      profiles: row.created_by
        ? { full_name: profilesById.get(row.created_by)?.full_name ?? "—" }
        : null,
    };
  });
}

export async function recordStockMovement(params: {
  storeId: string;
  lensProductId: string;
  movementType: ManualMovementType;
  quantity: number;
  reason: string;
}): Promise<number> {
  const { storeId, lensProductId, movementType, quantity, reason } = params;
  if (
    !Number.isInteger(quantity) ||
    quantity === 0 ||
    (movementType !== "ADJUSTMENT" && quantity < 1)
  ) {
    throw new Error("La quantité du mouvement est invalide.");
  }
  if (!reason.trim()) throw new Error("Le motif du mouvement est obligatoire.");

  const { data, error } = await supabase.rpc("adjust_store_stock", {
    p_store_id: storeId,
    p_lens_product_id: lensProductId,
    p_movement_type: movementType,
    p_quantity: quantity,
    p_reason: reason.trim(),
  });
  if (error) throw error;
  return data;
}

export async function createMovementAndUpdateStock(params: {
  storeId: string;
  lensProductId: string;
  movementType: ManualMovementType;
  quantity: number;
  reason: string;
}): Promise<number> {
  return recordStockMovement(params);
}
