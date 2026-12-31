export type LensCategory = "UNIFOCAUX" | "PROGRESSIF" | "BIFOCAUX" | "EYEZEN" | "MYOPIX";
export type SideOfEye = "UNIVERSAL" | "LEFT" | "RIGHT";
export type StockStatus = "ok" | "low" | "out";

/** A lens as displayed (read from the DB) */
export interface LensData {
  id: string;
  subCategory: LensCategory;
  lensDesign: string | null;
  refractionIndex: number;
  sphere: number;
  cylinder: number;
  axis: number | null;
  addition: number | null;
  side_of_eye: SideOfEye;
  stock: number;
  status: StockStatus;
  treatments: string[];
}

/** A lens to create (no id, no status: both come from the DB or are derived) */
export interface LensSubmission {
  subCategory: LensCategory;
  refractionIndex: number;
  sphere: number;
  cylinder: number;
  axis: number | null;
  addition: number | null;
  side_of_eye: SideOfEye;
  stock: number;
  treatmentIds: number[];
}

export interface Treatment {
  treatment_id: number;
  code: string;
  label: string;
  aliases?: string[];
}

export type EyeSide = Record<LensCategory, SideOfEye[]>;
