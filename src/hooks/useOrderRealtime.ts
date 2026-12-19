import { useEffect, useState } from "react";
import { supabase } from "@/utils/supabase";

export type OrderRealtimeEvent = "INSERT" | "UPDATE";
export type OrderRealtimeStatus = "connecting" | "connected" | "disconnected";

export function useOrderRealtime(
  organizationId: string | undefined,
  onEvent: (event: OrderRealtimeEvent, orderId: string) => void,
  onReconnect: () => void,
): OrderRealtimeStatus {
  const [status, setStatus] = useState<OrderRealtimeStatus>("connecting");

  useEffect(() => {
    if (!organizationId) {
      setStatus("disconnected");
      return;
    }

    let active = true;
    const channel = supabase.channel(`orders:${organizationId}`);
    setStatus("connecting");

    channel
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "orders" }, (payload) => {
        const orderId = payload.new.id;
        if (typeof orderId === "string") onEvent("INSERT", orderId);
      })
      .on("postgres_changes", { event: "UPDATE", schema: "public", table: "orders" }, (payload) => {
        const orderId = payload.new.id;
        if (typeof orderId === "string") onEvent("UPDATE", orderId);
      })
      .subscribe((channelStatus, error) => {
        if (!active) return;

        if (channelStatus === "SUBSCRIBED") {
          setStatus("connected");
          onReconnect();
          return;
        }

        if (
          channelStatus === "CHANNEL_ERROR" ||
          channelStatus === "TIMED_OUT" ||
          channelStatus === "CLOSED"
        ) {
          setStatus("disconnected");
          if (error) console.error("Order realtime subscription failed:", error);
        }
      });

    return () => {
      active = false;
      void supabase.removeChannel(channel);
    };
  }, [organizationId, onEvent, onReconnect]);

  return status;
}
