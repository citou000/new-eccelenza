import type { Tables } from "./database.types";

export type OrderStatus = Tables<"orders">["status"];

export type OrderPrescription = Pick<
  Tables<"order_prescriptions">,
  "id" | "order_item_id" | "side_of_eye" | "sphere" | "cylinder" | "axis" | "addition"
>;

export type OrderItemData = Pick<
  Tables<"order_items">,
  | "id"
  | "lens_type"
  | "lens_design"
  | "refraction_index"
  | "mount_height"
  | "quantity"
  | "is_backorder"
> & {
  prescriptions: OrderPrescription[];
  treatments: string[];
};

export type OrderRowWithItems = Tables<"orders"> & {
  client_name: string;
  store_name: string;
  items: OrderItemData[];
};

export interface OrderData {
  id: string;
  reference: string | null;
  customerName: string;
  customerPhone: string;
  clientName: string;
  storeName: string;
  createdBy: string;
  status: Tables<"orders">["status"];
  createdAt: string;
  updatedAt: string;
  processingStartedAt: string | null;
  processingStartedBy: string | null;
  deliveredAt: string | null;
  items: OrderItemData[];
  lensType: string;
  lensDesign: string;
  refractionIndex: number;
  mountHeight: number;
  quantity: number;
  prescriptions: OrderPrescription[];
  treatments: string[];
  isBackorder: boolean;
}

export interface OrderFilters {
  status?: string;
  dateFrom?: string;
  dateTo?: string;
  search?: string;
}
