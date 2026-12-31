import { supabase } from "@/utils/supabase";
import { getStockStatus, orderTreatments } from "@/utils/stock";
import type {
  LensCategory,
  LensData,
  LensSubmission,
  SideOfEye,
  Treatment,
} from "@/types/lens.types";
import type { Tables } from "@/types/database.types";
import type { Database, Json } from "@/types/database.types";
import type { LensBatchRow } from "@/utils/lensBatch";

type GeneratedArgs = Database["public"]["Functions"]["add_store_lens_product"]["Args"];

export type AddLensProductArgs = Omit<GeneratedArgs, "p_axis" | "p_addition"> & {
  p_axis: number | null;
  p_addition: number | null;
};

const LENS_FETCH_PAGE_SIZE = 500;

export type LensBatchSummary = {
  createdProducts: number;
  updatedProducts: number;
  processedRows: number;
};

type StoreLensRow = {
  id: string;
  lens_type: string;
  refraction_index: number | null;
  sphere: number;
  cylinder: number | null;
  axis: number | null;
  addition: number | null;
  side_of_eye: string;
  quantity_on_hand: number;
  treatment_labels: string[];
};

export async function fetchLenses(storeId: string): Promise<LensData[]> {
  // One RPC returns every lens of the store: the URL stays short whatever the stock size
  // (long "in" filters exceed the server header limit: "request headers too large").
  const { data, error } = await supabase.rpc("get_store_lenses", { p_store_id: storeId });
  if (error) throw error;

  return ((data ?? []) as StoreLensRow[]).map((row) => ({
    id: row.id,
    subCategory: (row.lens_type === "UNIFOCAL" ? "UNIFOCAUX" : row.lens_type) as LensCategory,
    lensDesign: null,
    refractionIndex: row.refraction_index as number,
    sphere: row.sphere,
    cylinder: row.cylinder ?? 0,
    axis: row.axis,
    addition: row.addition,
    side_of_eye: row.side_of_eye as SideOfEye,
    stock: row.quantity_on_hand,
    status: getStockStatus(row.quantity_on_hand),
    treatments: orderTreatments(row.treatment_labels ?? []),
  }));
}

export async function fetchTreatments(includeNonSelectable = false): Promise<Treatment[]> {
  const rows: Tables<"treatments">[] = [];
  let offset = 0;
  while (true) {
    let request = supabase.from("treatments").select("id, code, label, is_selectable, aliases");
    if (!includeNonSelectable) request = request.eq("is_selectable", true);
    const { data, error } = await request
      .order("label")
      .range(offset, offset + LENS_FETCH_PAGE_SIZE - 1);
    if (error) throw error;
    rows.push(...(data ?? []));
    if ((data?.length ?? 0) < LENS_FETCH_PAGE_SIZE) break;
    offset += LENS_FETCH_PAGE_SIZE;
  }

  return rows.map(({ id, code, label, aliases }) => ({
    treatment_id: id,
    code,
    label,
    aliases: aliases ?? [],
  }));
}

export async function createLens(storeId: string, lens: LensSubmission): Promise<string> {
  const numbers = [lens.refractionIndex, lens.sphere, lens.cylinder, lens.stock];
  if (numbers.some((value) => !Number.isFinite(value))) {
    throw new Error("Valeurs optiques numériques invalides.");
  }
  if (
    (lens.subCategory === "PROGRESSIF" &&
      (!Number.isFinite(lens.addition) || (lens.addition ?? 0) <= 0)) ||
    (lens.subCategory !== "PROGRESSIF" && lens.addition !== null)
  ) {
    throw new Error(
      "Une addition positive est obligatoire uniquement pour les verres progressifs.",
    );
  }
  if (!Number.isInteger(lens.stock) || lens.stock < 0) {
    throw new Error("La quantité en stock doit être un nombre entier positif ou nul.");
  }

  const lensType = lens.subCategory === "UNIFOCAUX" ? "UNIFOCAL" : lens.subCategory;
  const args: AddLensProductArgs = {
    p_store_id: storeId,
    p_lens_type: lensType,
    p_refraction_index: lens.refractionIndex,
    p_side_of_eye: lens.side_of_eye,
    p_sphere: lens.sphere,
    p_cylinder: lens.cylinder,
    p_axis: lens.axis,
    p_addition: lens.addition,
    p_treatment_ids: lens.treatmentIds,
    p_opening_quantity: lens.stock,
  };
  const { data, error } = await supabase.rpc("add_store_lens_product", args as GeneratedArgs);
  if (error) throw error;
  if (!data) throw new Error("L'ajout du verre n'a retourné aucun identifiant.");
  return data;
}

/** Sends validated CSV rows to the transactional batch RPC. */
export async function createLensBatch(
  storeId: string,
  rows: LensBatchRow[],
  fileName: string,
): Promise<LensBatchSummary> {
  if (!storeId) throw new Error("Magasin introuvable.");
  if (rows.length === 0) throw new Error("Aucune ligne valide à importer.");

  const payload = rows.map((row) => ({
    line: row.line,
    lens_type: row.lensType,
    side_of_eye: row.sideOfEye,
    sphere: row.sphere,
    cylinder: row.cylinder,
    addition: row.addition,
    quantity: row.quantity,
    treatment_codes: row.treatmentCodes,
  }));

  const { data, error } = await supabase.rpc("add_store_lens_products_batch", {
    p_store_id: storeId,
    p_rows: payload as unknown as Json,
    p_source_file: fileName,
  });
  if (error) throw error;

  const summary = (data ?? {}) as Partial<Record<string, unknown>>;
  const toCount = (value: unknown) =>
    typeof value === "number" && Number.isFinite(value) ? value : 0;

  return {
    createdProducts: toCount(summary.created_products),
    updatedProducts: toCount(summary.updated_products),
    processedRows: toCount(summary.processed_rows),
  };
}
