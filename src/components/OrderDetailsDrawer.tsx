import { useState } from "react";
import { X, CheckCircle2, Clock, PackageCheck, User, Eye } from "lucide-react";
import type { OrderData } from "@/types/order.types";
import { getLensDesignLabel } from "@/utils/lensDesign";
import { formatOrderExactTime } from "@/utils/orderDates";
import type { Treatment } from "@/types/lens.types";
import {
  formatOrderQuantity,
  formatRefractionIndex,
  getOrderComposition,
  getOrderCompositionLabel,
  getLensTypeLabel,
  getOrderTreatmentLabel,
} from "@/utils/orderData";

interface OrderDetailsDrawerProps {
  order: OrderData | null;
  onClose: () => void;
  onUpdateStatus: (orderId: string) => Promise<void>;
  onStartProcessing: (orderId: string) => Promise<void>;
  isStartingProcessing: boolean;
  processingAvailable: boolean;
  canManageOrders: boolean;
  treatmentCatalog: readonly Treatment[];
}

export default function OrderDetailsDrawer({
  order,
  onClose,
  onUpdateStatus,
  onStartProcessing,
  isStartingProcessing,
  processingAvailable,
  canManageOrders,
  treatmentCatalog,
}: OrderDetailsDrawerProps) {
  const [isUpdating, setIsUpdating] = useState(false);

  if (!order) return null;

  const handleMarkAsDelivered = async () => {
    setIsUpdating(true);
    await onUpdateStatus(order.id);
    setIsUpdating(false);
  };

  const formatDiopter = (val: number | null) => {
    if (val === null) return "—";
    return val > 0 ? `+${val.toFixed(2)}` : val.toFixed(2);
  };

  const getEyeSideLabel = (side: string | null) => {
    switch (side) {
      case "RIGHT":
        return "Œil droit (OD)";
      case "LEFT":
        return "Œil gauche (OG)";
      case "UNIVERSAL":
        return "Universel";
      case null:
      default:
        return "Côté non renseigné";
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex justify-end bg-black/30 backdrop-blur-xs transition-opacity">
      <div className="w-full max-w-md bg-white h-full flex flex-col justify-between border-l border-gray-200 p-6 overflow-y-auto">
        {/* En-tête */}
        <div>
          <div className="flex items-center justify-between border-b border-gray-100 pb-4">
            <div className="flex items-center gap-2">
              <span className="text-sm font-semibold text-gray-900">Détails de la commande</span>
            </div>
            <button
              onClick={onClose}
              className="p-1 rounded text-gray-400 hover:text-gray-700 hover:bg-gray-100 transition-colors cursor-pointer"
            >
              <X className="size-5" />
            </button>
          </div>

          <div className="mt-6 space-y-4">
            <section>
              <h3 className="text-xs font-semibold text-gray-400 uppercase tracking-wider mb-2">
                Nom
              </h3>
              <div className="flex items-center gap-3 rounded-lg border border-gray-200 bg-white p-3">
                <div className="flex size-9 shrink-0 items-center justify-center rounded-full bg-gray-100">
                  <User className="size-4 text-gray-600" />
                </div>
                <div className="min-w-0">
                  <p className="truncate text-sm font-semibold text-gray-900">
                    {order.customerName}
                  </p>
                  {order.reference?.trim() && (
                    <p className="mt-1 truncate text-[11px] text-gray-500">
                      Référence : {order.reference}
                    </p>
                  )}
                </div>
              </div>
            </section>
          </div>

          {order.items.map((item, index) => {
            const composition = getOrderComposition(item.prescriptions);
            const compositionLabel = getOrderCompositionLabel(composition);
            return (
              <section key={item.id} className="mt-6">
                <div className="mb-3 flex items-center justify-between gap-2">
                  <h3 className="text-xs font-semibold uppercase tracking-wider text-gray-500">
                    Verre {index + 1} · {formatOrderQuantity(item.quantity, composition)}
                  </h3>
                  {item.is_backorder && (
                    <span className="rounded-full bg-amber-50 px-2 py-0.5 text-[10px] font-semibold text-amber-800">
                      À commander
                    </span>
                  )}
                </div>
                <div className="rounded-lg border border-gray-200 bg-white p-4 text-xs">
                  <div className="flex justify-between border-b border-gray-100 pb-2">
                    <span className="flex items-center gap-1 text-gray-500">
                      <Eye className="size-3.5" /> Type
                    </span>
                    <span className="flex items-center gap-1.5 font-medium text-gray-900">
                      {getLensTypeLabel(item.lens_type)}
                      {compositionLabel && (
                        <span className="rounded-full bg-primary/10 px-2 py-0.5 text-[10px] text-primary">
                          {compositionLabel}
                        </span>
                      )}
                    </span>
                  </div>
                  <div className="border-b border-gray-100 py-2">
                    <span className="text-gray-500">Traitements appliqués</span>
                    {item.treatments.length ? (
                      <div className="mt-1 flex flex-wrap gap-1">
                        {item.treatments.map((treatment) => (
                          <span
                            key={treatment}
                            className="rounded bg-gray-100 px-2 py-1 text-[11px] text-gray-700"
                          >
                            {getOrderTreatmentLabel(treatment, treatmentCatalog)}
                          </span>
                        ))}
                      </div>
                    ) : (
                      <p className="mt-1 text-[11px] text-gray-400">Aucun traitement renseigné</p>
                    )}
                  </div>
                  {item.lens_design && (
                    <div className="flex justify-between border-b border-gray-100 py-2">
                      <span className="text-gray-500">Design</span>
                      <span>{getLensDesignLabel(item.lens_design)}</span>
                    </div>
                  )}
                  <div className="flex justify-between border-b border-gray-100 py-2">
                    <span className="text-gray-500">Indice</span>
                    <span className="font-mono">
                      {formatRefractionIndex(item.refraction_index)}
                    </span>
                  </div>
                  {item.mount_height !== null && (
                    <div className="flex justify-between pt-2">
                      <span className="text-gray-500">Hauteur de montage</span>
                      <span className="font-mono">{item.mount_height.toFixed(2)} mm</span>
                    </div>
                  )}
                </div>
                <div className="mt-3">
                  <p className="mb-2 text-[11px] font-semibold uppercase tracking-wider text-gray-400">
                    {composition.kind === "pair" ? "Prescriptions · OD / OG" : "Prescription"}
                  </p>
                  {item.prescriptions.length ? (
                    <div
                      className={`grid gap-2 ${composition.kind === "pair" ? "sm:grid-cols-2" : "grid-cols-1"}`}
                    >
                      {item.prescriptions.map((prescription) => (
                        <div
                          key={prescription.id}
                          className="rounded-lg border border-gray-200 bg-white p-3"
                        >
                          <div className="mb-1.5 text-xs font-semibold text-gray-800">
                            {getEyeSideLabel(prescription.side_of_eye)}
                          </div>
                          <div className="font-mono text-[11px] leading-relaxed text-gray-600">
                            SPH {formatDiopter(prescription.sphere)} · CYL{" "}
                            {formatDiopter(prescription.cylinder)} · AXE{" "}
                            {prescription.axis?.toFixed(0) ?? "—"}° · ADD{" "}
                            {formatDiopter(prescription.addition)}
                          </div>
                        </div>
                      ))}
                    </div>
                  ) : (
                    <p className="rounded-lg border border-dashed border-gray-200 px-3 py-4 text-center text-xs text-gray-400">
                      Aucune prescription renseignée
                    </p>
                  )}
                </div>
              </section>
            );
          })}

          <div className="mt-6 space-y-2">
            <div className="flex items-center justify-between rounded-lg border border-gray-200 bg-gray-50 p-3">
              <span className="text-xs font-medium text-gray-500">Statut de la commande</span>
              {order.status === "delivered" ? (
                <span className="inline-flex items-center gap-1.5 rounded-md border border-emerald-200 bg-emerald-50 px-2.5 py-1 text-xs font-medium text-emerald-700">
                  <CheckCircle2 className="size-3.5" /> Livré
                </span>
              ) : order.status === "processing" ? (
                <span className="inline-flex items-center gap-1.5 rounded-md border border-blue-200 bg-blue-50 px-2.5 py-1 text-xs font-medium text-blue-700">
                  <Clock className="size-3.5" /> En traitement
                </span>
              ) : order.status === "pending" ? (
                <span className="inline-flex items-center gap-1.5 rounded-md border border-amber-200 bg-amber-50 px-2.5 py-1 text-xs font-medium text-amber-700">
                  <Clock className="size-3.5" /> En attente
                </span>
              ) : order.status === "cancelled" ? (
                <span className="inline-flex items-center gap-1.5 rounded-md border border-gray-200 bg-gray-100 px-2.5 py-1 text-xs font-medium text-gray-600">
                  Annulé
                </span>
              ) : (
                <span className="inline-flex items-center gap-1.5 rounded-md border border-gray-200 bg-gray-100 px-2.5 py-1 text-xs font-medium text-gray-600">
                  {order.status ?? "—"}
                </span>
              )}
            </div>
            <div className="space-y-1 px-1 text-[11px] text-gray-500">
              <p>Reçue le {formatOrderExactTime(order.createdAt)}</p>
              {order.processingStartedAt && (
                <p>Traitement commencé le {formatOrderExactTime(order.processingStartedAt)}</p>
              )}
              <p>
                {order.items.length} ligne(s) de commande · magasin historique : {order.storeName}
              </p>
            </div>
          </div>
        </div>

        {/* Action Bottom */}
        <div className="pt-4 border-t border-gray-100">
          {!canManageOrders ? (
            <p className="text-center text-xs text-gray-500">Consultation de la commande</p>
          ) : order.status === "pending" ? (
            <>
              <button
                type="button"
                onClick={() => void onStartProcessing(order.id)}
                disabled={isStartingProcessing || !processingAvailable}
                className="w-full bg-primary hover:bg-primary/90 disabled:opacity-60 text-white font-medium py-2.5 px-4 rounded-lg flex items-center justify-center gap-2 text-xs transition-colors cursor-pointer disabled:cursor-wait disabled:cursor-not-allowed"
              >
                <Clock className="size-4" />
                <span>
                  {!processingAvailable
                    ? "Traitement indisponible"
                    : isStartingProcessing
                      ? "Démarrage du traitement..."
                      : "Commencer le traitement"}
                </span>
              </button>
              {!processingAvailable && (
                <p role="status" className="mt-2 text-center text-[11px] text-amber-700">
                  La migration nécessaire au traitement des commandes n'est pas déployée.
                </p>
              )}
            </>
          ) : order.status === "processing" ? (
            <button
              onClick={handleMarkAsDelivered}
              disabled={isUpdating}
              className="w-full bg-gray-900 hover:bg-black disabled:bg-gray-400 text-white font-medium py-2.5 px-4 rounded-lg flex items-center justify-center gap-2 text-xs transition-colors cursor-pointer"
            >
              <PackageCheck className="size-4" />
              <span>{isUpdating ? "Mise à jour..." : "Marquer comme Livré"}</span>
            </button>
          ) : order.status === "delivered" ? (
            <div className="text-center text-xs text-emerald-700 bg-emerald-50 py-2.5 px-4 rounded-lg border border-emerald-200 font-medium">
              Commande livrée
            </div>
          ) : (
            <div className="text-center text-xs text-gray-600 bg-gray-50 py-2.5 px-4 rounded-lg border border-gray-200 font-medium">
              Commande annulée
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
