import React, { useEffect, useState } from "react";
import { Check, X } from "lucide-react";

import { fetchTreatments } from "@/services/products.services";
import type {
  EyeSide,
  LensCategory,
  SideOfEye,
  Treatment,
} from "@/types/lens.types";
import LoadingSpinner from "./LoadingSpinner";
import { REFRACTION_INDICES } from "@/types/custom.types";

export type GlassFormData = {
  categorie: LensCategory;
  indice_de_refraction: string;
  treatmentIds: number[];
  sphere: string;
  cylindre: string;
  axis: string | null;
  addition: string;
  cote_oeil: SideOfEye;
  quantite: number;
};

type AddLensModalProps = {
  isOpen: boolean;
  onClose: () => void;
  onSubmit: (data: GlassFormData) => Promise<boolean>;
};

const EMPTY_FORM: Omit<GlassFormData, "treatmentIds"> = {
  categorie: "UNIFOCAUX",
  indice_de_refraction: "1.56",
  sphere: "0",
  cylindre: "0",
  axis: null,
  addition: "",
  cote_oeil: "UNIVERSAL",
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

const CATEGORY_LABELS: Record<LensCategory, string> = {
  UNIFOCAUX: "Unifocaux",
  PROGRESSIF: "Progressifs",
  BIFOCAUX: "Bifocaux",
  EYEZEN: "Eyezen",
  MYOPIX: "Myopix",
};

export default function AddLensModal({
  isOpen,
  onClose,
  onSubmit,
}: AddLensModalProps) {
  const [formData, setFormData] = useState(EMPTY_FORM);

  const [availableTreatments, setAvailableTreatments] = useState<Treatment[]>(
    [],
  );
  const [selectedTreatments, setSelectedTreatments] = useState<number[]>([]);

  const [isLoadingTreatments, setIsLoadingTreatments] = useState(false);
  const [isSubmitting, setIsSubmitting] = useState(false);

  const [validationError, setValidationError] = useState("");
  const [treatmentLoadError, setTreatmentLoadError] = useState("");

  // L'axe est nécessaire uniquement si le cylindre est différent de zéro.
  const hasCylinder =
    formData.cylindre.trim() !== "" && Number(formData.cylindre) !== 0;

  // Charge les traitements disponibles depuis la base de données.
  useEffect(() => {
    if (!isOpen) return;

    let cancelled = false;

    async function loadTreatments() {
      setIsLoadingTreatments(true);
      setTreatmentLoadError("");

      try {
        const treatments = await fetchTreatments();

        if (!cancelled) {
          setAvailableTreatments(treatments);
        }
      } catch (error) {
        if (!cancelled) {
          console.error("Erreur de chargement des traitements :", error);
          setTreatmentLoadError(
            "Impossible de charger les traitements. Veuillez réessayer.",
          );
        }
      } finally {
        if (!cancelled) {
          setIsLoadingTreatments(false);
        }
      }
    }

    void loadTreatments();

    return () => {
      cancelled = true;
    };
  }, [isOpen]);

  // Réinitialise l'axe dès que le cylindre n'est plus défini.
  useEffect(() => {
    if (!hasCylinder && formData.axis !== null) {
      setFormData((previous) => ({
        ...previous,
        axis: null,
      }));
    }
  }, [hasCylinder, formData.axis]);

  if (!isOpen) return null;

  const resetForm = () => {
    setFormData(EMPTY_FORM);
    setSelectedTreatments([]);
    setValidationError("");
    setTreatmentLoadError("");
  };

  const handleClose = () => {
    if (isSubmitting) return;

    resetForm();
    onClose();
  };

  const toggleTreatment = (treatmentId: number) => {
    setSelectedTreatments((previous) =>
      previous.includes(treatmentId)
        ? previous.filter((id) => id !== treatmentId)
        : [...previous, treatmentId],
    );

    setValidationError("");
  };

  const handleTextChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const { name, value } = e.target;

    setFormData((previous) => ({
      ...previous,
      [name]: value,
    }));

    setValidationError("");
  };

  const handleCylinderChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const value = e.target.value;

    setFormData((previous) => ({
      ...previous,
      cylindre: value,
      axis: value.trim() !== "" && Number(value) !== 0 ? previous.axis : null,
    }));

    setValidationError("");
  };

  const handleCategoryChange = (e: React.ChangeEvent<HTMLSelectElement>) => {
    const category = e.target.value as LensCategory;

    setFormData((previous) => {
      const nextSide = eyeSide[category].includes(previous.cote_oeil)
        ? previous.cote_oeil
        : eyeSide[category][0];

      return {
        ...previous,
        categorie: category,
        cote_oeil: nextSide,
        addition: category === "PROGRESSIF" ? previous.addition : "",
      };
    });

    setValidationError("");
  };

  const handleSideChange = (e: React.ChangeEvent<HTMLSelectElement>) => {
    setFormData((previous) => ({
      ...previous,
      cote_oeil: e.target.value as SideOfEye,
    }));

    setValidationError("");
  };

  const handleQuantityChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const value = e.target.value;

    setFormData((previous) => ({
      ...previous,
      quantite: value === "" ? 0 : Number(value),
    }));

    setValidationError("");
  };

  const formatOpticalValue = (value: string) => {
    const normalizedValue = value.trim();
    const number = Number(normalizedValue);

    if (!normalizedValue || !Number.isFinite(number)) {
      return normalizedValue;
    }

    return number > 0 ? `+${number}` : String(number);
  };

  const validateForm = (): boolean => {
    const sphereValue = formData.sphere.trim();
    const cylinderValue = formData.cylindre.trim();
    const axisValue = formData.axis?.trim() ?? "";
    const additionValue = formData.addition.trim();

    const refractionIndex = Number.parseFloat(formData.indice_de_refraction);

    if (!Number.isFinite(refractionIndex) || refractionIndex <= 0) {
      setValidationError(
        "Veuillez sélectionner un indice de réfraction valide.",
      );
      return false;
    }

    if (!sphereValue) {
      setValidationError("La valeur de la sphère est obligatoire.");
      return false;
    }

    const sphere = Number(sphereValue);

    if (!Number.isFinite(sphere) || sphere < -40 || sphere > 40) {
      setValidationError("La sphère doit être comprise entre -40 et +40.");
      return false;
    }

    const cylinder = cylinderValue === "" ? 0 : Number(cylinderValue);

    if (!Number.isFinite(cylinder) || cylinder < -20 || cylinder > 20) {
      setValidationError("Le cylindre doit être compris entre -20 et +20.");
      return false;
    }

    // L'axe est obligatoire uniquement si le cylindre est différent de zéro.
    if (cylinder !== 0) {
      if (!axisValue) {
        setValidationError(
          "Veuillez renseigner l'axe lorsque le cylindre est différent de zéro.",
        );
        return false;
      }

      const axis = Number(axisValue);

      if (!Number.isInteger(axis) || axis < 0 || axis > 180) {
        setValidationError("L'axe doit être un nombre entier entre 0 et 180.");
        return false;
      }
    }

    if (formData.categorie === "PROGRESSIF") {
      const addition = Number(additionValue);

      if (!additionValue || !Number.isFinite(addition) || addition <= 0) {
        setValidationError(
          "Une addition positive est obligatoire pour un verre progressif.",
        );
        return false;
      }
    }

    if (!Number.isInteger(formData.quantite) || formData.quantite < 0) {
      setValidationError(
        "La quantité doit être un nombre entier positif ou nul.",
      );
      return false;
    }

    if (selectedTreatments.length < 1) {
      setValidationError("Veuillez sélectionner au moins un traitement.");
      return false;
    }

    if (isLoadingTreatments || treatmentLoadError) {
      setValidationError("Les traitements ne sont pas encore disponibles.");
      return false;
    }

    return true;
  };

  const handleSubmit = async (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();

    if (isSubmitting) return;

    setValidationError("");

    if (!validateForm()) return;

    setIsSubmitting(true);

    try {
      const cylinder =
        formData.cylindre.trim() === "" ? "0" : formData.cylindre;

      const data: GlassFormData = {
        categorie: formData.categorie,
        indice_de_refraction: formData.indice_de_refraction,
        sphere: formatOpticalValue(formData.sphere),
        cylindre: formatOpticalValue(cylinder),
        axis: hasCylinder ? formData.axis?.trim() || null : null,
        addition:
          formData.categorie === "PROGRESSIF"
            ? formatOpticalValue(formData.addition)
            : "",
        cote_oeil: formData.cote_oeil,
        quantite: formData.quantite,
        treatmentIds: selectedTreatments,
      };

      const saved = await onSubmit(data);

      if (saved) {
        resetForm();
        onClose();
      }
    } catch (error) {
      console.error("Erreur lors de l'enregistrement :", error);

      setValidationError(
        error instanceof Error
          ? error.message
          : "Une erreur est survenue lors de l'enregistrement.",
      );
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) handleClose();
      }}
    >
      <div className="max-h-[90vh] w-full max-w-2xl overflow-y-auto rounded-2xl bg-white shadow-2xl">
        <div className="sticky top-0 z-10 flex items-center justify-between border-b border-gray-100 bg-white px-6 py-5">
          <div>
            <h2 className="text-xl font-semibold text-gray-900">
              Ajouter un verre
            </h2>
            <p className="mt-1 text-sm text-gray-500">
              Renseignez les caractéristiques du verre à ajouter au stock.
            </p>
          </div>

          <button
            type="button"
            onClick={handleClose}
            disabled={isSubmitting}
            aria-label="Fermer"
            className="rounded-lg p-2 text-gray-500 transition hover:bg-gray-100 hover:text-gray-900 disabled:opacity-50"
          >
            <X size={20} />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="space-y-6 p-6">
          {/* Catégorie et côté */}
          <section className="grid grid-cols-1 gap-4 sm:grid-cols-2">
            <div>
              <label
                htmlFor="categorie"
                className="mb-2 block text-sm font-medium text-gray-700"
              >
                Catégorie
              </label>

              <select
                id="categorie"
                name="categorie"
                value={formData.categorie}
                onChange={handleCategoryChange}
                className="w-full rounded-lg border border-gray-300 bg-white px-3 py-2.5 text-sm outline-none transition focus:border-green-700 focus:ring-2 focus:ring-green-700/10"
              >
                {(Object.keys(CATEGORY_LABELS) as LensCategory[]).map(
                  (category) => (
                    <option key={category} value={category}>
                      {CATEGORY_LABELS[category]}
                    </option>
                  ),
                )}
              </select>
            </div>

            <div>
              <label
                htmlFor="cote_oeil"
                className="mb-2 block text-sm font-medium text-gray-700"
              >
                Côté de l'œil
              </label>

              <select
                id="cote_oeil"
                name="cote_oeil"
                value={formData.cote_oeil}
                onChange={handleSideChange}
                className="w-full rounded-lg border border-gray-300 bg-white px-3 py-2.5 text-sm outline-none transition focus:border-green-700 focus:ring-2 focus:ring-green-700/10"
              >
                {eyeSide[formData.categorie].map((side) => (
                  <option key={side} value={side}>
                    {SIDE_LABELS[side]}
                  </option>
                ))}
              </select>
            </div>
          </section>

          {/* Indice de réfraction */}
          <section>
            <label
              htmlFor="indice_de_refraction"
              className="mb-2 block text-sm font-medium text-gray-700"
            >
              Indice de réfraction
            </label>

            <select
              id="indice_de_refraction"
              name="indice_de_refraction"
              value={formData.indice_de_refraction}
              onChange={(e) => {
                setFormData((previous) => ({
                  ...previous,
                  indice_de_refraction: e.target.value,
                }));
                setValidationError("");
              }}
              className="w-full rounded-lg border border-gray-300 bg-white px-3 py-2.5 text-sm outline-none transition focus:border-green-700 focus:ring-2 focus:ring-green-700/10"
            >
              {REFRACTION_INDICES.map((index) => (
                <option key={index.value} value={index.value}>
                  {index.label}
                </option>
              ))}
            </select>
          </section>

          {/* Valeurs optiques */}
          <section>
            <h3 className="mb-3 text-sm font-semibold text-gray-900">
              Paramètres optiques
            </h3>

            <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
              <div>
                <label
                  htmlFor="sphere"
                  className="mb-2 block text-sm font-medium text-gray-700"
                >
                  Sphère (SPH)
                </label>

                <input
                  id="sphere"
                  name="sphere"
                  type="text"
                  inputMode="decimal"
                  value={formData.sphere}
                  onChange={handleTextChange}
                  placeholder="Ex. -2.50"
                  required
                  className="w-full rounded-lg border border-gray-300 px-3 py-2.5 text-sm outline-none transition focus:border-green-700 focus:ring-2 focus:ring-green-700/10"
                />
              </div>

              <div>
                <label
                  htmlFor="cylindre"
                  className="mb-2 block text-sm font-medium text-gray-700"
                >
                  Cylindre (CYL)
                </label>

                <input
                  id="cylindre"
                  name="cylindre"
                  type="text"
                  inputMode="decimal"
                  value={formData.cylindre}
                  onChange={handleCylinderChange}
                  placeholder="0"
                  className="w-full rounded-lg border border-gray-300 px-3 py-2.5 text-sm outline-none transition focus:border-green-700 focus:ring-2 focus:ring-green-700/10"
                />
              </div>

              {hasCylinder && (
                <div>
                  <label
                    htmlFor="axis"
                    className="mb-2 block text-sm font-medium text-gray-700"
                  >
                    Axe (AX)
                    <span className="ml-1 font-normal text-gray-400">
                      Obligatoire
                    </span>
                  </label>

                  <input
                    id="axis"
                    name="axis"
                    type="text"
                    inputMode="numeric"
                    value={formData.axis ?? ""}
                    onChange={handleTextChange}
                    placeholder="0 à 180"
                    className="w-full rounded-lg border border-gray-300 px-3 py-2.5 text-sm outline-none transition focus:border-green-700 focus:ring-2 focus:ring-green-700/10"
                  />
                </div>
              )}
            </div>
          </section>

          {/* Addition progressive */}
          {formData.categorie === "PROGRESSIF" && (
            <section>
              <label
                htmlFor="addition"
                className="mb-2 block text-sm font-medium text-gray-700"
              >
                Addition (ADD)
              </label>

              <input
                id="addition"
                name="addition"
                type="text"
                inputMode="decimal"
                value={formData.addition}
                onChange={handleTextChange}
                placeholder="Ex. 2.00"
                required
                className="w-full rounded-lg border border-gray-300 px-3 py-2.5 text-sm outline-none transition focus:border-green-700 focus:ring-2 focus:ring-green-700/10"
              />
            </section>
          )}

          {/* Traitements */}
          <section>
            <div className="mb-3 flex items-center justify-between gap-3">
              <div>
                <h3 className="text-sm font-semibold text-gray-900">
                  Traitements
                </h3>
                <p className="mt-1 text-xs text-gray-500">
                  Sélectionnez au moins un traitement.
                </p>
              </div>

              <span className="whitespace-nowrap rounded-full bg-gray-100 px-3 py-1 text-xs font-medium text-gray-600">
                {selectedTreatments.length} sélectionné(s)
              </span>
            </div>

            {isLoadingTreatments ? (
              <div className="rounded-lg border border-gray-200 p-5 text-center text-sm text-gray-500">
                <LoadingSpinner size={5} className="mx-auto mb-2" />
              </div>
            ) : treatmentLoadError ? (
              <div className="rounded-lg border border-red-200 bg-red-50 p-4 text-sm text-red-700">
                {treatmentLoadError}
              </div>
            ) : availableTreatments.length === 0 ? (
              <div className="rounded-lg border border-gray-200 p-4 text-sm text-gray-500">
                Aucun traitement sélectionnable n'est disponible.
              </div>
            ) : (
              <div className="flex flex-wrap gap-2">
                {availableTreatments.map((treatment) => {
                  const isSelected = selectedTreatments.includes(
                    treatment.treatment_id,
                  );

                  return (
                    <button
                      key={treatment.treatment_id}
                      type="button"
                      onClick={() => toggleTreatment(treatment.treatment_id)}
                      className={`inline-flex items-center gap-2 rounded-full border px-3 py-2 text-sm transition ${
                        isSelected
                          ? "border-green-800 bg-green-800 text-white"
                          : "border-gray-200 bg-white text-gray-700 hover:border-green-700 hover:bg-green-50"
                      }`}
                    >
                      {isSelected && <Check size={14} />}
                      {treatment.label}
                    </button>
                  );
                })}
              </div>
            )}
          </section>

          {/* Quantité */}
          <section>
            <label
              htmlFor="quantite"
              className="mb-2 block text-sm font-medium text-gray-700"
            >
              Quantité initiale en stock
            </label>

            <input
              id="quantite"
              name="quantite"
              type="number"
              min="0"
              step="1"
              value={formData.quantite}
              onChange={handleQuantityChange}
              required
              className="w-full rounded-lg border border-gray-300 px-3 py-2.5 text-sm outline-none transition focus:border-green-700 focus:ring-2 focus:ring-green-700/10"
            />
          </section>

          {/* Erreur de validation */}
          {validationError && (
            <div
              role="alert"
              className="rounded-lg border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700"
            >
              {validationError}
            </div>
          )}

          {/* Actions */}
          <div className="flex justify-end gap-3 border-t border-gray-100 pt-5">
            <button
              type="button"
              onClick={handleClose}
              disabled={isSubmitting}
              className="rounded-lg px-4 py-2.5 text-sm font-medium text-gray-600 transition hover:bg-gray-100 disabled:opacity-50"
            >
              Annuler
            </button>

            <button
              type="submit"
              disabled={
                isSubmitting ||
                isLoadingTreatments ||
                treatmentLoadError !== "" ||
                availableTreatments.length < 1
              }
              className="inline-flex items-center justify-center gap-2 rounded-lg bg-primary px-5 py-2.5 text-sm font-medium text-white transition hover:bg-primary-hover disabled:cursor-not-allowed disabled:opacity-50"
            >
              {isSubmitting ? <LoadingSpinner /> : "Ajouter au stock"}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
