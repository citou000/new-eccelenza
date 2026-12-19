export type MovementType = "IN" | "OUT" | "ADJUSTMENT" | "ORDER" | "BACKORDER";
export type ManualMovementType = Exclude<MovementType, "ORDER" | "BACKORDER">;

export interface StockMovementLensInfo {
  id: string;
  type_of_lens: string;
  sphere: number;
  cylinder: number;
  side_of_eye: string;
  refraction_index: number;
}

export interface StockMovementItem {
  id: string;
  store_id: string;
  lens_product_id: string;
  created_by: string | null;
  movement_type: MovementType;
  quantity: number;
  quantity_change: number;
  reason: string;
  is_backorder: boolean;
  order_id: string | null;
  created_at: string;
  lens_product: StockMovementLensInfo | null;
  store: { name: string } | null;
  order: { customer_name: string | null; reference: string | null } | null;
  profiles: { full_name: string } | null;
}
