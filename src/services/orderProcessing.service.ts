import { supabase } from "@/utils/supabase";

async function runOrderTransition(
  rpc: "start_order_processing" | "complete_order_delivery",
  orderId: string,
): Promise<void> {
  const { data, error } = await supabase.rpc(rpc, { p_order_id: orderId });
  if (error) throw error;
  if (data !== orderId) {
    throw new Error("La base de données n'a pas confirmé la mise à jour de la commande.");
  }
}

export async function startOrderProcessing(orderId: string): Promise<void> {
  await runOrderTransition("start_order_processing", orderId);
}

export async function completeOrderDelivery(orderId: string): Promise<void> {
  await runOrderTransition("complete_order_delivery", orderId);
}
