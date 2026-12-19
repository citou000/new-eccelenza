import React, { useState } from "react";
import { X, Check } from "lucide-react";

import {
  type EyeSide,
  type LensCategory,
  type SideOfEye,
  type Treatment,
} from "@/types/lens.types";

export type GlassFormData = {
  categorie: LensCategory;
  indice_de_refraction: string;
  treatmentIds: number[];
  sphere: string;
  cylindre: string;
  addition: string;
  cote_oeil: SideOfEye;
  quantite: number;
};

interface AddLensModalProps {
  isOpen: boolean;
  onClose: () => void;
  /** Resolves to true when the lens was saved, false otherwise */
  onSubmit: (data: GlassFormData) => Promise<boolean>;
  /** Treatment options, loaded from the DB */
  treatments: Treatment[];
}

const EMPTY_FORM = {
  categorie: "UNIFOCAUX" as LensCategory,
  indice_de_refraction: "1.56",
  sphere: "0",
  cylindre: "0",
  addition: "",
  cote_oeil: "UNIVERSAL" as SideOfEye,
  quantite: 0,
};

const eyeSide: EyeSide = {
  PROGRESSIF: ["LEFT", "RIGHT"],
  UNIFOCAUX: ["UNIVERSAL"],
  BIFOCAUX: ["LEFT", "RIGHT"],
  EYEZEN: ["UNIVERSAL"],
  MYOPIX: ["UNIVERSAL"],
};

const SIDE_LABELS: Record<SideOfEye, string> = {
  LEFT: "Œil gauche",
  RIGHT: "Œil droit",
  UNIVERSAL: "Universel",
};

export default function AddLensModal({ isOpen, onClose, onSubmit, treatments }: AddLensModalProps) {
  const [formData, setFormData] = useState(EMPTY_FORM);
  const [selectedTreatmentIds, setSelectedTreatmentIds] = useState<number[]>([]);
  const [isSubmitting, setIsSubmitting] = useState(false);

  if (!isOpen) return null;

  const resetForm = () => {
    setFormData(EMPTY_FORM);
    setSelectedTreatmentIds([]);
  };

  const handleClose = () => {
    if (isSubmitting) return;
    resetForm();
    onClose();
  };

  const toggleTreatment = (id: number) => {
    setSelectedTreatmentIds((prev) =>
      prev.includes(id) ? prev.filter((t) => t !== id) : [...prev, id],
    );
  };

  const handleInputChange = (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => {
    const { name, value } = e.target;
    setFormData((prev) => {
      const next = { ...prev, [name]: name === "quantite" ? parseInt(value, 10) || 0 : value };
      if (name === "categorie" && !eyeSide[next.categorie].includes(next.cote_oeil)) {
        next.cote_oeil = eyeSide[next.categorie][0];
      }
      return next;
    });
  };

  const handleSubmit = async (e: React.SubmitEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (isSubmitting) return;

    setIsSubmitting(true);
    const saved = await onSubmit({ ...formData, treatmentIds: selectedTreatmentIds });
    setIsSubmitting(false);

    // Reset only on success so the user keeps their input if the save failed
    if (saved) resetForm();
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm">
      <div className="bg-white rounded-lg border border-gray-200 w-full max-w-lg overflow-hidden my-auto max-h-[90vh] flex flex-col shadow-xl">
        <div className="flex justify-between items-center px-6 py-4 border-b border-gray-200 bg-gray-50">
          <h2 className="text-lg font-bold text-gray-900">Ajouter un nouveau verre</h2>
          <button
            type="button"
            onClick={handleClose}
            aria-label="Fermer"
            className="text-gray-400 hover:text-gray-600 transition-colors"
          >
            <X className="size-5" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="p-6 space-y-4 overflow-y-auto">
          {/* Catégorie */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
              Catégorie
            </label>
            <select
              name="categorie"
              value={formData.categorie}
              onChange={handleInputChange}
              className="w-full px-3 py-2 text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary"
            >
              <option value="UNIFOCAUX">UNIFOCAUX</option>
              <option value="PROGRESSIF">PROGRESSIF</option>
            </select>
          </div>

          {/* Indice de réfraction */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
              Indice de réfraction
            </label>
            <input
              type="number"
              step="0.01"
              min="1"
              name="indice_de_refraction"
              value={formData.indice_de_refraction}
              onChange={handleInputChange}
              placeholder="ex: 1.56"
              required
              className="w-full px-3 py-2 text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary"
            />
          </div>

          {/* Section Traitements (Pills) */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 uppercase mb-2">
              Traitements
            </label>
            {treatments.length === 0 ? (
              <p className="text-xs text-gray-500">Aucun traitement disponible.</p>
            ) : (
              <div className="flex flex-wrap gap-2">
                {treatments.map((t) => {
                  const isSelected = selectedTreatmentIds.includes(t.treatment_id);
                  return (
                    <button
                      key={t.treatment_id}
                      type="button"
                      onClick={() => toggleTreatment(t.treatment_id)}
                      aria-pressed={isSelected}
                      className={`inline-flex items-center gap-1.5 px-3 py-1.5 rounded-md text-xs font-medium border transition-all cursor-pointer ${
                        isSelected
                          ? "bg-primary/10 border-primary text-primary shadow-xs"
                          : "bg-gray-50 border-gray-200 text-gray-600 hover:bg-gray-100"
                      }`}
                    >
                      {isSelected && <Check className="size-3.5" />}
                      <span>{t.label}</span>
                    </button>
                  );
                })}
              </div>
            )}
          </div>

          {/* SPH & CYL */}
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                Sphère (SPH)
              </label>
              <input
                type="number"
                step="0.25"
                name="sphere"
                value={formData.sphere}
                onChange={handleInputChange}
                required
                className="w-full px-3 py-2 text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                Cylindre (CYL)
              </label>
              <input
                type="number"
                step="0.25"
                name="cylindre"
                value={formData.cylindre}
                onChange={handleInputChange}
                required
                className="w-full px-3 py-2 text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary"
              />
            </div>
          </div>

          {formData.categorie === "PROGRESSIF" && (
            <div>
              <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                Addition (ADD)
              </label>
              <input
                type="number"
                step="0.25"
                min="0.25"
                name="addition"
                value={formData.addition}
                onChange={handleInputChange}
                required
                className="w-full px-3 py-2 text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary"
              />
            </div>
          )}

          {/* Côté Œil & Quantité */}
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <div>
              <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                Côté Œil
              </label>
              <select
                name="cote_oeil"
                value={formData.cote_oeil}
                onChange={handleInputChange}
                className="w-full px-3 py-2 text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary"
              >
                {eyeSide[formData.categorie].map((eye) => (
                  <option value={eye} key={eye}>
                    {SIDE_LABELS[eye]}
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                Quantité
              </label>
              <input
                type="number"
                min="0"
                name="quantite"
                value={formData.quantite}
                onChange={handleInputChange}
                required
                className="w-full px-3 py-2 text-sm bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-1 focus:ring-primary"
              />
            </div>
          </div>

          {/* Boutons */}
          <div className="flex justify-end gap-3 pt-4 border-t border-gray-200 mt-6">
            <button
              type="button"
              onClick={handleClose}
              disabled={isSubmitting}
              className="px-4 py-2 text-xs font-medium text-gray-700 bg-white border border-gray-200 rounded-lg hover:bg-gray-50 transition-colors disabled:opacity-50"
            >
              Annuler
            </button>
            <button
              type="submit"
              disabled={isSubmitting}
              className="px-4 py-2 text-xs font-medium text-white bg-primary rounded-lg hover:bg-primary/90 transition-colors disabled:opacity-50 disabled:cursor-not-allowed"
            >
              {isSubmitting ? "Enregistrement…" : "Enregistrer le verre"}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
