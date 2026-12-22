import React, { useEffect, useMemo, useState } from "react";
import { X, ArrowDownLeft, ArrowUpRight, RefreshCw } from "lucide-react";

import type { LensData, LensCategory, SideOfEye } from "@/types/lens.types";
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

type SelectionState = {
  category: LensCategory | "";
  refractionIndex: string;
  sphere: string;
  cylinder: string;
  axis: string;
  addition: string;
  side: SideOfEye | "";
};

type SelectionField = keyof SelectionState;

const EMPTY_SELECTION: SelectionState = {
  category: "",
  refractionIndex: "",
  sphere: "",
  cylinder: "",
  axis: "",
  addition: "",
  side: "",
};

const CATEGORY_LABELS: Record<LensCategory, string> = {
  UNIFOCAUX: "Unifocaux",
  PROGRESSIF: "Progressifs",
  BIFOCAUX: "Bifocaux",
  EYEZEN: "Eyezen",
  MYOPIX: "Myopix",
};

const SIDE_LABELS: Record<SideOfEye, string> = {
  UNIVERSAL: "Universel",
  LEFT: "Œil gauche",
  RIGHT: "Œil droit",
};

const FIELD_ORDER: SelectionField[] = [
  "category",
  "refractionIndex",
  "sphere",
  "cylinder",
  "axis",
  "addition",
  "side",
];

const getUniqueNumbers = (values: (number | null)[]) =>
  [...new Set(values.filter((v): v is number => v !== null))].sort(
    (a, b) => a - b,
  );

const formatOpticalValue = (value: number) => {
  if (value === 0) return "0.00";
  return value > 0 ? `+${value.toFixed(2)}` : value.toFixed(2);
};

const formatIndex = (value: number) => value.toFixed(2);

interface SelectOption {
  value: string;
  label: string;
}

interface FieldSelectProps {
  label: string;
  value: string;
  options: SelectOption[];
  placeholder?: string;
  disabled?: boolean;
  onChange: (value: string) => void;
}

function FieldSelect({
  label,
  value,
  options,
  placeholder = "Sélectionner...",
  disabled = false,
  onChange,
}: FieldSelectProps) {
  return (
    <div className="space-y-1.5">
      <label className="block text-sm font-medium text-gray-700">{label}</label>

      <select
        value={value}
        disabled={disabled || options.length === 0}
        onChange={(e) => onChange(e.target.value)}
        className="w-full rounded-lg border border-gray-200 bg-white px-3 py-2.5 text-sm text-gray-800 outline-none transition focus:border-[#1a371b] focus:ring-2 focus:ring-[#1a371b]/10 disabled:cursor-not-allowed disabled:bg-gray-100 disabled:text-gray-400"
      >
        <option value="">{placeholder}</option>

        {options.map((option) => (
          <option key={option.value} value={option.value}>
            {option.label}
          </option>
        ))}
      </select>
    </div>
  );
}

export default function AddMovementModal({
  isOpen,
  onClose,
  onSubmit,
  products,
  defaultMovementType = "IN",
}: AddMovementModalProps) {
  const [selection, setSelection] = useState<SelectionState>(EMPTY_SELECTION);

  const [selectedProductId, setSelectedProductId] = useState("");
  const [movementType, setMovementType] =
    useState<ManualMovementType>(defaultMovementType);
  const [quantity, setQuantity] = useState("");
  const [reason, setReason] = useState("");
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    if (!isOpen) return;

    setSelection(EMPTY_SELECTION);
    setSelectedProductId("");
    setMovementType(defaultMovementType);
    setQuantity("");
    setReason("");
    setError("");
  }, [isOpen, defaultMovementType]);

  const updateSelection = (field: SelectionField, value: string) => {
    const fieldIndex = FIELD_ORDER.indexOf(field);

    setSelection((previous) => {
      const next = { ...previous };

      if (field === "category") {
        next.category = value as LensCategory | "";
      } else if (field === "side") {
        next.side = value as SideOfEye | "";
      } else {
        next[field] = value;
      }

      // Réinitialise tous les sélecteurs qui suivent
      // celui qui vient d'être modifié.
      FIELD_ORDER.slice(fieldIndex + 1).forEach((key) => {
        next[key] = "";
      });

      // L'axe n'a aucun sens lorsque le cylindre vaut zéro.
      if (field === "cylinder" && Number(value) === 0) {
        next.axis = "";
      }

      return next;
    });

    setSelectedProductId("");
    setError("");
  };

  // 1. Catégories réellement présentes dans les produits.
  const categoryOptions = useMemo<SelectOption[]>(() => {
    const categories = [
      ...new Set(products.map((product) => product.subCategory)),
    ];

    return categories.map((category) => ({
      value: category,
      label: CATEGORY_LABELS[category],
    }));
  }, [products]);

  // 2. Produits correspondant à la catégorie.
  const categoryProducts = useMemo(
    () =>
      products.filter(
        (product) =>
          !selection.category || product.subCategory === selection.category,
      ),
    [products, selection.category],
  );

  // 3. Indices disponibles pour la catégorie.
  const indexOptions = useMemo<SelectOption[]>(
    () =>
      getUniqueNumbers(
        categoryProducts.map((product) => product.refractionIndex),
      ).map((index) => ({
        value: String(index),
        label: formatIndex(index),
      })),
    [categoryProducts],
  );

  const indexProducts = useMemo(
    () =>
      categoryProducts.filter(
        (product) =>
          !selection.refractionIndex ||
          product.refractionIndex === Number(selection.refractionIndex),
      ),
    [categoryProducts, selection.refractionIndex],
  );

  // 4. Sphères disponibles.
  const sphereOptions = useMemo<SelectOption[]>(
    () =>
      getUniqueNumbers(indexProducts.map((product) => product.sphere)).map(
        (sphere) => ({
          value: String(sphere),
          label: formatOpticalValue(sphere),
        }),
      ),
    [indexProducts],
  );

  const sphereProducts = useMemo(
    () =>
      indexProducts.filter(
        (product) =>
          !selection.sphere || product.sphere === Number(selection.sphere),
      ),
    [indexProducts, selection.sphere],
  );

  // 5. Cylindres disponibles.
  const cylinderOptions = useMemo<SelectOption[]>(
    () =>
      getUniqueNumbers(sphereProducts.map((product) => product.cylinder)).map(
        (cylinder) => ({
          value: String(cylinder),
          label: formatOpticalValue(cylinder),
        }),
      ),
    [sphereProducts],
  );

  const cylinderProducts = useMemo(
    () =>
      sphereProducts.filter(
        (product) =>
          !selection.cylinder ||
          product.cylinder === Number(selection.cylinder),
      ),
    [sphereProducts, selection.cylinder],
  );

  // 6. Axes disponibles uniquement si le cylindre est différent de zéro.
  const showAxis =
    selection.cylinder !== "" && Number(selection.cylinder) !== 0;

  const axisOptions = useMemo<SelectOption[]>(
    () =>
      getUniqueNumbers(cylinderProducts.map((product) => product.axis)).map(
        (axis) => ({
          value: String(axis),
          label: `${axis}°`,
        }),
      ),
    [cylinderProducts],
  );

  const axisProducts = useMemo(
    () =>
      cylinderProducts.filter(
        (product) =>
          !showAxis ||
          (selection.axis !== "" && product.axis === Number(selection.axis)),
      ),
    [cylinderProducts, selection.axis, showAxis],
  );

  // 7. Additions disponibles pour les progressifs.
  const showAddition = selection.category === "PROGRESSIF";

  const additionOptions = useMemo<SelectOption[]>(
    () =>
      getUniqueNumbers(axisProducts.map((product) => product.addition)).map(
        (addition) => ({
          value: String(addition),
          label: formatOpticalValue(addition),
        }),
      ),
    [axisProducts],
  );

  const additionProducts = useMemo(
    () =>
      axisProducts.filter(
        (product) =>
          !showAddition ||
          (selection.addition !== "" &&
            product.addition === Number(selection.addition)),
      ),
    [axisProducts, selection.addition, showAddition],
  );

  // 8. Côtés disponibles.
  const sideOptions = useMemo<SelectOption[]>(
    () =>
      [...new Set(additionProducts.map((product) => product.side_of_eye))].map(
        (side) => ({
          value: side,
          label: SIDE_LABELS[side],
        }),
      ),
    [additionProducts],
  );

  // 9. Produits correspondant à tous les critères.
  const isSelectionComplete =
    Boolean(selection.category) &&
    Boolean(selection.refractionIndex) &&
    Boolean(selection.sphere) &&
    Boolean(selection.cylinder) &&
    (!showAxis || Boolean(selection.axis)) &&
    (!showAddition || Boolean(selection.addition)) &&
    Boolean(selection.side);

  const matchingProducts = useMemo(
    () =>
      isSelectionComplete
        ? additionProducts.filter(
            (product) => product.side_of_eye === selection.side,
          )
        : [],
    [additionProducts, isSelectionComplete, selection.side],
  );

  const selectedProduct = useMemo(() => {
    if (matchingProducts.length === 1) {
      return matchingProducts[0];
    }

    return (
      matchingProducts.find((product) => product.id === selectedProductId) ??
      null
    );
  }, [matchingProducts, selectedProductId]);

  const parsedQuantity = Number(quantity);

  const handleSubmit = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError("");

    if (!selectedProduct) {
      setError("Veuillez sélectionner une référence de verre.");
      return;
    }

    if (!Number.isInteger(parsedQuantity) || parsedQuantity === 0) {
      setError("La quantité doit être un nombre entier différent de zéro.");
      return;
    }

    if (movementType !== "ADJUSTMENT" && parsedQuantity < 0) {
      setError("La quantité doit être positive.");
      return;
    }

    if (movementType === "OUT" && parsedQuantity > selectedProduct.stock) {
      setError("Le stock disponible est insuffisant.");
      return;
    }

    if (
      movementType === "ADJUSTMENT" &&
      parsedQuantity < -selectedProduct.stock
    ) {
      setError("Cet ajustement entraînerait un stock négatif.");
      return;
    }

    if (!reason.trim()) {
      setError("Veuillez renseigner le motif du mouvement.");
      return;
    }

    setIsSubmitting(true);

    try {
      const result = await onSubmit({
        lensProductId: selectedProduct.id,
        movementType,
        quantity: parsedQuantity,
        reason: reason.trim(),
      });

      if (result !== false) {
        onClose();
      }
    } catch {
      setError("Une erreur est survenue lors de l'enregistrement.");
    } finally {
      setIsSubmitting(false);
    }
  };

  if (!isOpen) return null;

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4 backdrop-blur-sm">
      <div className="flex max-h-[90vh] w-full max-w-2xl flex-col overflow-hidden rounded-2xl bg-white shadow-2xl">
        {/* Header */}
        <div className="flex items-center justify-between border-b border-gray-100 px-6 py-4">
          <div>
            <h2 className="text-lg font-semibold text-gray-900">
              Nouveau mouvement
            </h2>
            <p className="mt-0.5 text-sm text-gray-500">
              Sélectionnez les caractéristiques du verre concerné.
            </p>
          </div>

          <button
            type="button"
            onClick={onClose}
            disabled={isSubmitting}
            className="rounded-lg p-2 text-gray-400 transition hover:bg-gray-100 hover:text-gray-700"
          >
            <X size={20} />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="flex min-h-0 flex-1 flex-col">
          <div className="space-y-6 overflow-y-auto px-6 py-5">
            {/* Caractéristiques du verre */}
            <section className="space-y-4">
              <h3 className="text-sm font-semibold text-gray-800">
                Caractéristiques du verre
              </h3>

              <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
                <FieldSelect
                  label="Catégorie"
                  value={selection.category}
                  options={categoryOptions}
                  onChange={(value) => updateSelection("category", value)}
                />

                <FieldSelect
                  label="Indice de réfraction"
                  value={selection.refractionIndex}
                  options={indexOptions}
                  disabled={!selection.category}
                  onChange={(value) =>
                    updateSelection("refractionIndex", value)
                  }
                />

                <FieldSelect
                  label="Sphère (SPH)"
                  value={selection.sphere}
                  options={sphereOptions}
                  disabled={!selection.refractionIndex}
                  onChange={(value) => updateSelection("sphere", value)}
                />

                <FieldSelect
                  label="Cylindre (CYL)"
                  value={selection.cylinder}
                  options={cylinderOptions}
                  disabled={!selection.sphere}
                  onChange={(value) => updateSelection("cylinder", value)}
                />

                {showAxis && (
                  <FieldSelect
                    label="Axe (AX)"
                    value={selection.axis}
                    options={axisOptions}
                    disabled={!selection.cylinder}
                    placeholder="Sélectionner un axe..."
                    onChange={(value) => updateSelection("axis", value)}
                  />
                )}

                {showAddition && (
                  <FieldSelect
                    label="Addition (ADD)"
                    value={selection.addition}
                    options={additionOptions}
                    disabled={
                      !selection.cylinder || (showAxis && !selection.axis)
                    }
                    onChange={(value) => updateSelection("addition", value)}
                  />
                )}

                <FieldSelect
                  label="Côté"
                  value={selection.side}
                  options={sideOptions}
                  disabled={
                    !selection.cylinder ||
                    (showAxis && !selection.axis) ||
                    (showAddition && !selection.addition)
                  }
                  onChange={(value) => updateSelection("side", value)}
                />
              </div>
            </section>

            {/* Référence du produit */}
            {isSelectionComplete && (
              <section className="space-y-3">
                <h3 className="text-sm font-semibold text-gray-800">
                  Référence correspondante
                </h3>

                {matchingProducts.length === 0 ? (
                  <div className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-800">
                    Aucun verre ne correspond à cette combinaison.
                  </div>
                ) : matchingProducts.length === 1 ? (
                  <div className="rounded-xl border border-green-200 bg-green-50 p-4">
                    <p className="text-sm font-medium text-green-900">
                      Une référence correspond à votre sélection.
                    </p>
                    <p className="mt-1 text-sm text-green-800">
                      Stock disponible :{" "}
                      <strong>{matchingProducts[0].stock}</strong>
                    </p>
                  </div>
                ) : (
                  <div className="space-y-2">
                    <p className="text-sm text-gray-500">
                      Plusieurs références correspondent. Choisissez celle qui
                      convient :
                    </p>

                    <select
                      value={selectedProductId}
                      onChange={(e) => setSelectedProductId(e.target.value)}
                      className="w-full rounded-lg border border-gray-200 bg-white px-3 py-2.5 text-sm outline-none focus:border-[#1a371b] focus:ring-2 focus:ring-[#1a371b]/10"
                    >
                      <option value="">Choisir une référence...</option>

                      {matchingProducts.map((product) => (
                        <option key={product.id} value={product.id}>
                          {product.lensDesign || "Sans design"} —{" "}
                          {product.treatments.join(", ") || "Sans traitement"} —
                          Stock : {product.stock}
                        </option>
                      ))}
                    </select>
                  </div>
                )}

                {selectedProduct && (
                  <div className="rounded-xl border border-gray-200 bg-gray-50 p-4">
                    <div className="flex items-center justify-between gap-3">
                      <span className="text-sm text-gray-500">
                        Stock actuel
                      </span>
                      <span className="text-lg font-semibold text-gray-900">
                        {selectedProduct.stock}
                      </span>
                    </div>

                    <p className="mt-2 text-xs text-gray-500">
                      {selectedProduct.lensDesign || "Sans design"}
                      {selectedProduct.treatments.length > 0 &&
                        ` · ${selectedProduct.treatments.join(", ")}`}
                    </p>
                  </div>
                )}
              </section>
            )}

            {/* Type de mouvement */}
            <section className="space-y-3">
              <h3 className="text-sm font-semibold text-gray-800">
                Type de mouvement
              </h3>

              <div className="grid grid-cols-3 gap-2">
                <button
                  type="button"
                  onClick={() => setMovementType("IN")}
                  className={`flex flex-col items-center gap-2 rounded-xl border p-3 text-sm transition ${
                    movementType === "IN"
                      ? "border-green-600 bg-green-50 text-green-800"
                      : "border-gray-200 text-gray-600 hover:bg-gray-50"
                  }`}
                >
                  <ArrowDownLeft size={20} />
                  Entrée
                </button>

                <button
                  type="button"
                  onClick={() => setMovementType("OUT")}
                  className={`flex flex-col items-center gap-2 rounded-xl border p-3 text-sm transition ${
                    movementType === "OUT"
                      ? "border-red-600 bg-red-50 text-red-800"
                      : "border-gray-200 text-gray-600 hover:bg-gray-50"
                  }`}
                >
                  <ArrowUpRight size={20} />
                  Sortie
                </button>

                <button
                  type="button"
                  onClick={() => setMovementType("ADJUSTMENT")}
                  className={`flex flex-col items-center gap-2 rounded-xl border p-3 text-sm transition ${
                    movementType === "ADJUSTMENT"
                      ? "border-blue-600 bg-blue-50 text-blue-800"
                      : "border-gray-200 text-gray-600 hover:bg-gray-50"
                  }`}
                >
                  <RefreshCw size={20} />
                  Ajustement
                </button>
              </div>

              {movementType === "ADJUSTMENT" && (
                <p className="text-xs text-gray-500">
                  Utilisez une valeur positive pour augmenter le stock et une
                  valeur négative pour le diminuer.
                </p>
              )}
            </section>

            {/* Quantité et motif */}
            <section className="grid grid-cols-1 gap-4 sm:grid-cols-2">
              <div className="space-y-1.5">
                <label className="block text-sm font-medium text-gray-700">
                  Quantité
                </label>

                <input
                  type="number"
                  step="1"
                  value={quantity}
                  onChange={(e) => setQuantity(e.target.value)}
                  placeholder={
                    movementType === "ADJUSTMENT"
                      ? "Ex. : -5 ou 10"
                      : "Ex. : 10"
                  }
                  className="w-full rounded-lg border border-gray-200 px-3 py-2.5 text-sm outline-none focus:border-[#1a371b] focus:ring-2 focus:ring-[#1a371b]/10"
                />
              </div>

              <div className="space-y-1.5">
                <label className="block text-sm font-medium text-gray-700">
                  Motif
                </label>

                <input
                  type="text"
                  value={reason}
                  onChange={(e) => setReason(e.target.value)}
                  placeholder="Ex. : Réapprovisionnement"
                  className="w-full rounded-lg border border-gray-200 px-3 py-2.5 text-sm outline-none focus:border-[#1a371b] focus:ring-2 focus:ring-[#1a371b]/10"
                />
              </div>
            </section>

            {error && (
              <div className="rounded-lg border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
                {error}
              </div>
            )}
          </div>

          {/* Footer */}
          <div className="flex justify-end gap-3 border-t border-gray-100 bg-white px-6 py-4">
            <button
              type="button"
              onClick={onClose}
              disabled={isSubmitting}
              className="rounded-lg px-4 py-2.5 text-sm font-medium text-gray-600 transition hover:bg-gray-100 disabled:opacity-50"
            >
              Annuler
            </button>

            <button
              type="submit"
              disabled={isSubmitting || !selectedProduct}
              className="rounded-lg bg-primary px-5 py-2.5 text-sm font-medium text-white transition hover:bg-primary-hover disabled:cursor-not-allowed disabled:opacity-50"
            >
              {isSubmitting ? "Enregistrement..." : "Enregistrer"}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
