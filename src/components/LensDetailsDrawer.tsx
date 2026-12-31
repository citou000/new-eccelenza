import { useState } from "react";
import { X, Eye, Save, Plus, Minus, CheckCircle2, AlertTriangle, XCircle } from "lucide-react";
import type { LensData } from "@/components/DataTable";
import { orderTreatments } from "@/utils/stock";
import { getLensDesignLabel } from "@/utils/lensDesign";

interface LensDetailsDrawerProps {
  lens: LensData | null;
  onClose: () => void;
  onUpdateQuantity: (id: string, newStock: number) => Promise<void> | void;
}

export default function LensDetailsDrawer({
  lens,
  onClose,
  onUpdateQuantity,
}: LensDetailsDrawerProps) {
  // Gestion de l'état local du stock sans déclencher de setState dans useEffect
  const [prevLensId, setPrevLensId] = useState<string | null>(null);
  const [stock, setStock] = useState<number>(0);
  const [isSaving, setIsSaving] = useState(false);

  if (lens && lens.id !== prevLensId) {
    setPrevLensId(lens.id);
    setStock(lens.stock);
  }

  if (!lens) return null;

  const formatDiopter = (val: number | null | undefined) =>
    val == null ? "—" : val > 0 ? `+${val.toFixed(2)}` : val.toFixed(2);

  // Calcul dynamique du statut en fonction de la valeur de stock en cours de modification
  const currentStatus = stock === 0 ? "out" : stock <= 5 ? "low" : "ok";

  const handleSave = async () => {
    setIsSaving(true);
    try {
      await onUpdateQuantity(lens.id, stock);
      onClose();
    } finally {
      setIsSaving(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex justify-end">
      {/* Overlay flouté */}
      <div
        className="fixed inset-0 bg-black/40 backdrop-blur-sm transition-opacity animate-in fade-in duration-200"
        onClick={onClose}
      />

      {/* Drawer Mobile & Sidebar Desktop */}
      <div className="fixed bottom-0 inset-x-0 z-10 w-full max-h-[85vh] rounded-t-2xl bg-white shadow-2xl transition-transform duration-300 ease-in-out sm:relative sm:inset-y-0 sm:max-h-full sm:w-112.5 sm:rounded-none sm:rounded-tl-2xl flex flex-col overflow-hidden animate-in slide-in-from-bottom-5 sm:slide-in-from-right-5">
        {/* Header */}
        <div className="flex items-center justify-between p-4 sm:p-6 border-b border-gray-100">
          <button
            onClick={onClose}
            className="p-2 rounded-lg hover:bg-gray-100 text-gray-400 hover:text-gray-600 transition-colors"
          >
            <X className="size-5 cursor-pointer" />
          </button>
          <div className="flex items-center gap-2">
            <Eye className="size-5 text-primary" />
            <h2 className="text-lg font-bold text-gray-900">Détails du verre</h2>
          </div>
        </div>

        <div className="flex-1 overflow-y-auto p-4 sm:p-6 space-y-6">
          {/* Badge de Type & Côté */}
          <div className="flex items-center justify-between gap-2">
            <div className="flex gap-2">
              <span className="px-3 py-1 rounded-md text-xs font-semibold bg-primary/10 text-primary">
                {lens.subCategory}
              </span>
              <span className="px-3 py-1 rounded-md text-xs font-semibold bg-gray-100 text-gray-700 font-mono">
                Œil : {lens.side_of_eye}
              </span>
            </div>

            {/* Statut du stock (Mis à jour dynamiquement) */}
            <div>
              {currentStatus === "ok" && (
                <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-md text-xs font-medium bg-emerald-50 text-emerald-700 border border-emerald-200">
                  <CheckCircle2 className="size-3.5" /> En stock
                </span>
              )}
              {currentStatus === "low" && (
                <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-md text-xs font-medium bg-amber-50 text-amber-700 border border-amber-200">
                  <AlertTriangle className="size-3.5" /> Faible
                </span>
              )}
              {currentStatus === "out" && (
                <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-md text-xs font-medium bg-rose-50 text-rose-700 border border-rose-200">
                  <XCircle className="size-3.5" /> Rupture
                </span>
              )}
            </div>
          </div>

          {lens.lensDesign && (
            <div>
              <p className="text-sm font-semibold text-gray-700 mb-2">Design du verre</p>
              <p className="text-sm text-gray-900">{getLensDesignLabel(lens.lensDesign)}</p>
            </div>
          )}

          {/* Section Corrections */}
          <div className="grid grid-cols-2 gap-4 bg-gray-50 p-4 rounded-xl border border-gray-100">
            <div>
              <p className="text-xs text-gray-500 font-medium uppercase">Sphère (SPH)</p>
              <p className="text-xl font-bold font-mono text-gray-900 mt-1">
                {formatDiopter(lens.sphere)}
              </p>
            </div>
            <div>
              <p className="text-xs text-gray-500 font-medium uppercase">Cylindre (CYL)</p>
              <p className="text-xl font-bold font-mono text-gray-900 mt-1">
                {formatDiopter(lens.cylinder)}
              </p>
            </div>
          </div>

          {/* Traitements */}
          <div>
            <p className="text-sm font-semibold text-gray-700 mb-2">Traitements associés</p>
            {lens.treatments.length > 0 ? (
              <div className="flex flex-wrap gap-2">
                {orderTreatments(lens.treatments).map((treatment, idx) => (
                  <span
                    key={idx}
                    className="px-2.5 py-1 rounded-md text-xs font-medium bg-emerald-50 text-emerald-700 border border-emerald-100"
                  >
                    {treatment}
                  </span>
                ))}
              </div>
            ) : (
              <p className="text-xs text-gray-400 italic">Aucun traitement spécifié</p>
            )}
          </div>

          {/* Modification du Stock */}
          <div className="border-t border-gray-100 pt-6">
            <label className="block text-sm font-semibold text-gray-800 mb-3">
              Gérer la quantité en stock
            </label>
            <div className="flex items-center gap-3">
              <button
                type="button"
                onClick={() => setStock((prev) => Math.max(0, prev - 1))}
                className="p-3 border border-gray-200 rounded-lg hover:bg-gray-50 active:scale-95 transition-transform"
              >
                <Minus className="size-4 text-gray-600" />
              </button>

              <input
                type="number"
                min="0"
                value={stock}
                onChange={(e) => setStock(Math.max(0, parseInt(e.target.value) || 0))}
                className="w-full text-center py-2.5 px-3 border border-gray-200 rounded-lg font-bold text-lg text-gray-900 focus:outline-none focus:ring-2 focus:ring-primary/50"
              />

              <button
                type="button"
                onClick={() => setStock((prev) => prev + 1)}
                className="p-3 border border-gray-200 rounded-lg hover:bg-gray-50 active:scale-95 transition-transform"
              >
                <Plus className="size-4 text-gray-600" />
              </button>
            </div>
          </div>
        </div>

        {/* Footer Actions */}
        <div className="p-4 sm:p-6 border-t border-gray-100 bg-gray-50 flex gap-3">
          <button
            onClick={onClose}
            className="w-1/2 py-2.5 px-4 rounded-lg border border-gray-300 text-gray-700 font-medium text-sm hover:bg-gray-100 transition-colors"
          >
            Annuler
          </button>
          <button
            onClick={handleSave}
            disabled={isSaving}
            className="w-1/2 py-2.5 px-4 rounded-lg bg-primary text-white font-medium text-sm hover:bg-primary/90 transition-colors flex items-center justify-center gap-2"
          >
            <Save className="size-4" />
            <span>{isSaving ? "Enregistrement..." : "Enregistrer"}</span>
          </button>
        </div>
      </div>
    </div>
  );
}
