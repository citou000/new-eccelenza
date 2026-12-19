import { useState } from "react";
import { X } from "lucide-react";
import { toast } from "sonner";
import type { Treatment } from "@/types/lens.types";
import type { ClientOrderItemInput } from "@/services/order.service";
import LoadingSpinner from "@/components/LoadingSpinner";

type Props = {
  treatments: Treatment[];
  submitting: boolean;
  onClose: () => void;
  onSubmit: (data: {
    reference: string;
    customerName: string;
    customerPhone: string;
    item: ClientOrderItemInput;
  }) => Promise<void>;
};

type EyeValues = {
  sphere: string;
  cylinder: string;
  axis: string;
  addition: string;
};

const EMPTY_EYE: EyeValues = { sphere: "0", cylinder: "0", axis: "", addition: "" };

export default function ClientOrderForm({ treatments, submitting, onClose, onSubmit }: Props) {
  const [reference, setReference] = useState("");
  const [customerName, setCustomerName] = useState("");
  const [customerPhone, setCustomerPhone] = useState("");
  const [lensType, setLensType] = useState("UNIFOCAL");
  const [lensDesign, setLensDesign] = useState("");
  const [refractionIndex, setRefractionIndex] = useState("1.56");
  const [mountHeight, setMountHeight] = useState("");
  const [quantity, setQuantity] = useState("1");
  const [selectedEyes, setSelectedEyes] = useState<("RIGHT" | "LEFT")[]>(["RIGHT", "LEFT"]);
  const [eyes, setEyes] = useState<Record<"RIGHT" | "LEFT", EyeValues>>({
    RIGHT: { ...EMPTY_EYE },
    LEFT: { ...EMPTY_EYE },
  });
  const [treatmentIds, setTreatmentIds] = useState<number[]>([]);
  const [allowBackorder, setAllowBackorder] = useState(false);

  const updateEye = (side: "RIGHT" | "LEFT", field: keyof EyeValues, value: string) => {
    setEyes((current) => ({ ...current, [side]: { ...current[side], [field]: value } }));
  };

  const toggleEye = (side: "RIGHT" | "LEFT") => {
    setSelectedEyes((current) => {
      if (current.includes(side)) return current.filter((value) => value !== side);
      return [...current, side];
    });
  };

  const toggleTreatment = (id: number) => {
    setTreatmentIds((current) =>
      current.includes(id) ? current.filter((value) => value !== id) : [...current, id],
    );
  };

  const parseOptionalNumber = (value: string): number | null => {
    if (!value.trim()) return null;
    const parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error("Une valeur de prescription est invalide.");
    return parsed;
  };

  const handleSubmit = async (event: React.SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (selectedEyes.length === 0) {
      toast.error("Choisissez au moins un œil pour la prescription.");
      return;
    }

    try {
      const quantityValue = Number(quantity);
      const indexValue = Number(refractionIndex);
      const mountHeightValue = parseOptionalNumber(mountHeight);
      if (!Number.isInteger(quantityValue) || quantityValue < 1)
        throw new Error("La quantité doit être un entier positif.");
      if (!Number.isFinite(indexValue) || indexValue <= 0)
        throw new Error("L'indice de réfraction doit être positif.");
      if (lensType === "PROGRESSIF" && (!mountHeightValue || mountHeightValue <= 0)) {
        throw new Error("La hauteur de montage est requise pour un verre progressif.");
      }

      const prescriptions = selectedEyes.map((side) => {
        const values = eyes[side];
        const sphere = parseOptionalNumber(values.sphere);
        const cylinder = parseOptionalNumber(values.cylinder);
        const axis = parseOptionalNumber(values.axis);
        const addition = parseOptionalNumber(values.addition);
        if (sphere === null || cylinder === null)
          throw new Error("Saisissez les valeurs SPH et CYL.");
        if (axis !== null && (!Number.isInteger(axis) || axis < 0 || axis > 180)) {
          throw new Error("L'axe doit être compris entre 0 et 180 degrés.");
        }
        if (lensType === "PROGRESSIF" && (addition === null || addition <= 0)) {
          throw new Error("Chaque œil progressif nécessite une addition positive.");
        }
        return {
          side_of_eye: side,
          sphere,
          cylinder,
          axis,
          addition,
          stock_lens_product_id: null,
        };
      });

      await onSubmit({
        reference: reference.trim(),
        customerName: customerName.trim(),
        customerPhone: customerPhone.trim(),
        item: {
          lens_type: lensType,
          lens_design: lensDesign.trim() || null,
          refraction_index: indexValue,
          mount_height: mountHeightValue,
          quantity: quantityValue,
          allow_backorder: allowBackorder,
          treatment_ids: treatmentIds,
          prescriptions,
        },
      });
    } catch (error: unknown) {
      toast.error(
        error instanceof Error ? error.message : "Les données de la commande sont invalides.",
      );
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm">
      <section
        role="dialog"
        aria-modal="true"
        aria-labelledby="new-order-heading"
        className="max-h-[92vh] w-full max-w-3xl overflow-y-auto rounded-xl bg-white p-5 shadow-xl sm:p-6"
      >
        <header className="flex items-center justify-between border-b border-gray-100 pb-4">
          <div>
            <h2 id="new-order-heading" className="text-lg font-semibold">
              Nouvelle commande
            </h2>
            <p className="mt-1 text-xs text-gray-500">
              Le magasin responsable et le stock sont résolus côté serveur.
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            disabled={submitting}
            aria-label="Fermer"
            className="rounded p-2 text-gray-500 hover:bg-gray-100"
          >
            <X className="size-5" />
          </button>
        </header>

        <form onSubmit={(event) => void handleSubmit(event)} className="mt-4 space-y-5">
          <div className="grid gap-3 sm:grid-cols-3">
            <label className="text-xs font-medium text-gray-700">
              Référence
              <input
                maxLength={120}
                value={reference}
                onChange={(event) => setReference(event.target.value)}
                className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
              />
            </label>
            <label className="text-xs font-medium text-gray-700">
              Nom du porteur
              <input
                value={customerName}
                onChange={(event) => setCustomerName(event.target.value)}
                className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
              />
            </label>
            <label className="text-xs font-medium text-gray-700">
              Téléphone
              <input
                value={customerPhone}
                onChange={(event) => setCustomerPhone(event.target.value)}
                className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
              />
            </label>
          </div>

          <section className="space-y-3 rounded-lg border border-gray-200 p-4">
            <h3 className="text-sm font-semibold">Spécifications du verre</h3>
            <div className="grid gap-3 sm:grid-cols-3">
              <label className="text-xs font-medium text-gray-700">
                Type
                <select
                  value={lensType}
                  onChange={(event) => setLensType(event.target.value)}
                  className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
                >
                  <option value="UNIFOCAL">Unifocal</option>
                  <option value="PROGRESSIF">Progressif</option>
                  <option value="BIFOCAUX">Bifocal</option>
                  <option value="EYEZEN">Eyezen</option>
                  <option value="MYOPIX">Myopix</option>
                </select>
              </label>
              <label className="text-xs font-medium text-gray-700">
                Indice
                <input
                  required
                  type="number"
                  min="1"
                  step="0.01"
                  value={refractionIndex}
                  onChange={(event) => setRefractionIndex(event.target.value)}
                  className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
                />
              </label>
              <label className="text-xs font-medium text-gray-700">
                Quantité
                <input
                  required
                  type="number"
                  min="1"
                  step="1"
                  value={quantity}
                  onChange={(event) => setQuantity(event.target.value)}
                  className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
                />
              </label>
              <label className="text-xs font-medium text-gray-700">
                Design
                <input
                  value={lensDesign}
                  onChange={(event) => setLensDesign(event.target.value)}
                  className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
                />
              </label>
              <label className="text-xs font-medium text-gray-700">
                Hauteur de montage (mm)
                <input
                  type="number"
                  min="0.01"
                  step="0.01"
                  value={mountHeight}
                  onChange={(event) => setMountHeight(event.target.value)}
                  className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
                />
              </label>
            </div>
            <fieldset>
              <legend className="text-xs font-medium text-gray-700">Prescription</legend>
              <div className="mt-2 flex gap-4 text-sm">
                {(["RIGHT", "LEFT"] as const).map((side) => (
                  <label key={side} className="inline-flex items-center gap-2">
                    <input
                      type="checkbox"
                      checked={selectedEyes.includes(side)}
                      onChange={() => toggleEye(side)}
                    />
                    {side === "RIGHT" ? "Œil droit (OD)" : "Œil gauche (OG)"}
                  </label>
                ))}
              </div>
              <div className="mt-3 grid gap-3 md:grid-cols-2">
                {selectedEyes.map((side) => (
                  <div key={side} className="rounded-lg bg-gray-50 p-3">
                    <h4 className="mb-2 text-xs font-semibold">{side === "RIGHT" ? "OD" : "OG"}</h4>
                    <div className="grid grid-cols-2 gap-2">
                      {(["sphere", "cylinder", "axis", "addition"] as const).map((field) => (
                        <label key={field} className="text-[11px] text-gray-600">
                          {field.toUpperCase()}
                          <input
                            type="number"
                            step={field === "axis" ? "1" : "0.25"}
                            value={eyes[side][field]}
                            onChange={(event) => updateEye(side, field, event.target.value)}
                            className="mt-1 w-full rounded border border-gray-300 px-2 py-1.5 text-sm"
                          />
                        </label>
                      ))}
                    </div>
                  </div>
                ))}
              </div>
            </fieldset>
          </section>

          <section>
            <h3 className="text-xs font-semibold text-gray-700">Traitements</h3>
            <div className="mt-2 flex flex-wrap gap-2">
              {treatments.map((treatment) => (
                <label
                  key={treatment.treatment_id}
                  className="inline-flex items-center gap-2 rounded-full border border-gray-200 px-3 py-1.5 text-xs"
                >
                  <input
                    type="checkbox"
                    checked={treatmentIds.includes(treatment.treatment_id)}
                    onChange={() => toggleTreatment(treatment.treatment_id)}
                  />
                  {treatment.label}
                </label>
              ))}
              {!treatments.length && (
                <p className="text-xs text-gray-500">
                  Aucun traitement disponible dans le catalogue local.
                </p>
              )}
            </div>
          </section>

          <label className="flex items-start gap-2 rounded-lg bg-amber-50 p-3 text-xs text-amber-900">
            <input
              type="checkbox"
              checked={allowBackorder}
              onChange={(event) => setAllowBackorder(event.target.checked)}
              className="mt-0.5"
            />
            <span>
              Autoriser une commande en reliquat si le stock exact du magasin responsable est
              indisponible.
            </span>
          </label>

          <div className="flex justify-end gap-3 border-t border-gray-100 pt-4">
            <button
              type="button"
              onClick={onClose}
              disabled={submitting}
              className="rounded-lg border border-gray-300 px-4 py-2 text-sm"
            >
              Annuler
            </button>
            <button
              type="submit"
              disabled={submitting || selectedEyes.length === 0}
              className="flex min-w-40 justify-center rounded-lg bg-primary px-4 py-2 text-sm font-medium text-white disabled:opacity-60"
            >
              {submitting ? <LoadingSpinner /> : "Envoyer la commande"}
            </button>
          </div>
        </form>
      </section>
    </div>
  );
}
