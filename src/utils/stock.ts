import type { StockStatus } from "@/types/lens.types";

export const getStockStatus = (stock: number): StockStatus =>
  stock === 0 ? "out" : stock <= 5 ? "low" : "ok";

export const getStockStatusSortValue = (status: StockStatus): number =>
  status === "out" ? 0 : status === "low" ? 1 : 2;

export type LensSearch = {
  sphere: number;
  cylinder: { kind: "any" } | { kind: "positive" | "negative" } | { kind: "exact"; value: number };
};

export function parseLensSearch(value: string): LensSearch | null {
  const numericValue = "[+-]?(?:\\d+(?:\\.\\d*)?|\\.\\d+)";
  const input = value.trim().toLowerCase();
  const match = input.match(new RegExp(`^(plan|${numericValue})(?:\\(([^()]*)\\)?)?$`));
  if (!match) return null;

  const cylinderInput = match[2];
  let cylinder: LensSearch["cylinder"] = { kind: "any" };
  if (cylinderInput) {
    if (cylinderInput === "+") {
      cylinder = { kind: "positive" };
    } else if (cylinderInput === "-") {
      cylinder = { kind: "negative" };
    } else if (input.endsWith(")")) {
      const exactCylinder = Number(cylinderInput);
      if (!Number.isFinite(exactCylinder)) return null;
      cylinder = { kind: "exact", value: exactCylinder };
    } else if (cylinderInput.startsWith("-")) {
      cylinder = { kind: "negative" };
    } else if (cylinderInput.startsWith("+")) {
      cylinder = { kind: "positive" };
    } else if (!/^\d*\.?\d*$/.test(cylinderInput)) {
      return null;
    }
  }

  return {
    sphere: match[1] === "plan" ? 0 : Number(match[1]),
    cylinder,
  };
}

/**
 * Returns a priority score for known treatments.
 * Lower number = appears earlier.
 *
 * Rules requested:
 * 1. "Si il y a photogray blue cut, j'aimerais que photogray soit la première chose." -> Photogray before Blue Cut
 * 2. "S'il y a blue cut blanc, j'aimerais que il y ait blanc blue cut." -> Blanc before Blue Cut
 * 3. "Si il y a blue cut HMC, j'aimerais qu'il y ait HMC blocante." -> HMC before Blue Cut / Bloquante
 * 4. Optical standard ("Photogray HMC") -> Photogray before HMC
 * 5. General rule: "Donc chaque ligne dans la colonne traitement, j'aimerais qu'on la renverse."
 */
function getTreatmentPriority(treatment: string): number {
  const lower = treatment.toLowerCase().trim();
  if (lower.includes("blanc") || lower.includes("white")) {
    return 1;
  }
  if (lower.includes("photogray") || lower.includes("photogris")) {
    return 2;
  }
  if (lower.includes("hmc")) {
    return 3;
  }
  if (
    lower.includes("blue cut") ||
    lower.includes("bluecut") ||
    lower.includes("blocante") ||
    lower.includes("bloquante")
  ) {
    return 4;
  }
  return 100;
}

/**
 * Invert or normalize the display/storage order of treatments.
 *
 * Examples:
 * - ["Blue cut", "Photogray"] -> ["Photogray", "Blue cut"]
 * - ["Blue cut", "Blanc"] -> ["Blanc", "Blue cut"]
 * - ["Blue cut", "HMC"] -> ["HMC", "Blue cut"]
 * - ["HMC", "Photogray"] -> ["Photogray", "HMC"]
 * - Generic/unknown treatments: reverses the initial order.
 * - Idempotent: multiple passes produce the exact same order.
 */
export function orderTreatments(treatments: string[] | undefined | null): string[] {
  if (!treatments || treatments.length === 0) {
    return [];
  }
  if (treatments.length === 1) {
    return [...treatments];
  }

  // Check if any recognized treatments with explicit ordering priorities are present
  const hasKnownPriority = treatments.some((t) => getTreatmentPriority(t) < 100);

  if (hasKnownPriority) {
    return [...treatments].sort((a, b) => getTreatmentPriority(a) - getTreatmentPriority(b));
  }

  // Fallback for custom or unrecognized treatments: reverse the initial order
  return [...treatments].reverse();
}
