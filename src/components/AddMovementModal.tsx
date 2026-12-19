import React, { useEffect, useState } from "react";
import { X, ArrowDownLeft, ArrowUpRight, RefreshCw } from "lucide-react";
import type { LensData } from "@/types/lens.types";
import type { ManualMovementType } from "@/types/movement.types";

export interface MovementSubmissionData {
  lensProductId: string;
  movementType: ManualMovementType;
  quantity: number;
  reason: string;
}

interface AddMovementModalProps {
  isOpen: boolean;
  onClose: () => void;
  onSubmit: (data: MovementSubmissionData) => Promise<boolean | void> | void;
  products: LensData[];
  defaultMovementType?: ManualMovementType;
}

export const AddMovementModal: React.FC<AddMovementModalProps> = ({
  isOpen,
  onClose,
  onSubmit,
  products = [],
  defaultMovementType = "IN",
}) => {
  const [lensProductId, setLensProductId] = useState<string>(products[0]?.id || "");
  const [movementType, setMovementType] = useState<ManualMovementType>(defaultMovementType);
  const [quantity, setQuantity] = useState<number>(1);
  const [reason, setReason] = useState("");
  const [isSubmitting, setIsSubmitting] = useState<boolean>(false);

  useEffect(() => {
    if (isOpen) setMovementType(defaultMovementType);
  }, [defaultMovementType, isOpen]);

  if (!isOpen) return null;

  const selectedProduct = products.find((p) => p.id === (lensProductId || products[0]?.id));
  const formatDiopter = (val: number) => (val > 0 ? `+${val.toFixed(2)}` : val.toFixed(2));

  const handleSubmit = async (e: React.SubmitEvent<HTMLFormElement>) => {
    e.preventDefault();
    const finalProductId = lensProductId || products[0]?.id;
    if (!finalProductId) return;

    setIsSubmitting(true);
    try {
      await onSubmit({
        lensProductId: finalProductId,
        movementType,
        quantity,
        reason: reason.trim(),
      });
      setReason("");
      onClose();
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm animate-in fade-in duration-200">
      <div className="bg-white rounded-xl border border-gray-200 shadow-2xl w-full max-w-lg overflow-hidden my-auto flex flex-col max-h-[90vh]">
        {/* Titre de la modale */}
        <div className="flex justify-between items-center px-6 py-4 border-b border-gray-100 bg-gray-50/80">
          <div>
            <h2 className="text-base sm:text-lg font-bold text-gray-900">
              Enregistrer un mouvement de stock
            </h2>
            <p className="text-xs text-gray-500 mt-0.5">
              Traçabilité immédiate dans la base de données.
            </p>
          </div>
          <button
            onClick={onClose}
            className="text-gray-400 hover:text-gray-600 transition-colors p-1 rounded-md hover:bg-gray-100"
          >
            <X className="size-5" />
          </button>
        </div>

        {/* Formulaire */}
        <form onSubmit={handleSubmit} className="p-6 space-y-5 overflow-y-auto">
          {/* Sélection du Verre / Article */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 uppercase mb-1.5">
              Verre concerné
            </label>
            {products.length === 0 ? (
              <p className="text-xs text-gray-500">Aucun verre disponible dans l'inventaire.</p>
            ) : (
              <select
                value={lensProductId || products[0]?.id}
                onChange={(e) => setLensProductId(e.target.value)}
                required
                className="w-full px-3 py-2 text-xs sm:text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary"
              >
                {products.map((item) => (
                  <option key={item.id} value={item.id}>
                    {item.subCategory} | SPH: {formatDiopter(item.sphere)} / CYL:{" "}
                    {formatDiopter(item.cylinder)} (Œil: {item.side_of_eye}) — {item.stock} en stock
                  </option>
                ))}
              </select>
            )}

            {selectedProduct && (
              <div className="mt-2 p-2.5 bg-gray-50 rounded-lg border border-gray-100 flex items-center justify-between text-xs text-gray-600">
                <span>Stock actuel disponible :</span>
                <span className="font-bold font-mono text-gray-900">
                  {selectedProduct.stock} pcs
                </span>
              </div>
            )}
          </div>

          {/* Type de Mouvement */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 uppercase mb-1.5">
              Type de Mouvement
            </label>
            <div className="grid grid-cols-3 gap-2">
              <button
                type="button"
                onClick={() => setMovementType("IN")}
                className={`flex flex-col items-center justify-center p-3 rounded-lg border text-xs font-medium transition-all cursor-pointer ${
                  movementType === "IN"
                    ? "bg-emerald-50 border-emerald-500 text-emerald-800 ring-1 ring-emerald-500"
                    : "bg-white border-gray-200 text-gray-700 hover:bg-gray-50"
                }`}
              >
                <ArrowDownLeft className="size-4 mb-1 text-emerald-600" />
                <span>Entrée (IN)</span>
              </button>

              <button
                type="button"
                onClick={() => setMovementType("OUT")}
                className={`flex flex-col items-center justify-center p-3 rounded-lg border text-xs font-medium transition-all cursor-pointer ${
                  movementType === "OUT"
                    ? "bg-rose-50 border-rose-500 text-rose-800 ring-1 ring-rose-500"
                    : "bg-white border-gray-200 text-gray-700 hover:bg-gray-50"
                }`}
              >
                <ArrowUpRight className="size-4 mb-1 text-rose-600" />
                <span>Sortie (OUT)</span>
              </button>

              <button
                type="button"
                onClick={() => setMovementType("ADJUSTMENT")}
                className={`flex flex-col items-center justify-center p-3 rounded-lg border text-xs font-medium transition-all cursor-pointer ${
                  movementType === "ADJUSTMENT"
                    ? "bg-blue-50 border-blue-500 text-blue-800 ring-1 ring-blue-500"
                    : "bg-white border-gray-200 text-gray-700 hover:bg-gray-50"
                }`}
              >
                <RefreshCw className="size-4 mb-1 text-blue-600" />
                <span>Ajustement</span>
              </button>
            </div>
            <p className="text-[11px] text-gray-500 mt-1.5">
              {movementType === "IN" && "Ajoute la quantité au stock existant (approvisionnement)."}
              {movementType === "OUT" &&
                "Retranche la quantité du stock existant (vente / atelier)."}
              {movementType === "ADJUSTMENT" &&
                "Saisissez l'écart de comptage : positif pour ajouter, négatif pour retirer."}
            </p>
          </div>

          {/* Quantité */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 uppercase mb-1.5">
              {movementType === "ADJUSTMENT"
                ? "Écart d'inventaire (+/- pcs)"
                : "Quantité concernée (pcs)"}
            </label>
            <input
              type="number"
              min={movementType === "ADJUSTMENT" ? undefined : "1"}
              value={quantity}
              onChange={(e) => setQuantity(Number.parseInt(e.target.value, 10) || 0)}
              required
              className="w-full px-3 py-2 text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary font-mono font-bold"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-gray-700 uppercase mb-1.5">
              Motif obligatoire
            </label>
            <textarea
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              required
              maxLength={500}
              rows={2}
              placeholder="Ex. Réception fournisseur, casse, correction d'inventaire…"
              className="w-full px-3 py-2 text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary"
            />
          </div>

          {/* Actions */}
          <div className="flex justify-end gap-3 pt-4 border-t border-gray-100 mt-6">
            <button
              type="button"
              onClick={onClose}
              disabled={isSubmitting}
              className="px-4 py-2 text-xs font-medium text-gray-700 bg-white border border-gray-200 rounded-lg hover:bg-gray-50 transition-colors"
            >
              Annuler
            </button>
            <button
              type="submit"
              disabled={isSubmitting || products.length === 0 || !reason.trim() || quantity === 0}
              className="px-4 py-2 text-xs font-medium text-white bg-primary rounded-lg hover:bg-primary/90 transition-colors shadow-sm disabled:opacity-50"
            >
              {isSubmitting ? "Enregistrement..." : "Valider le mouvement"}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default AddMovementModal;
