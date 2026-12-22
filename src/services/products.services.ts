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
import type { Database } from "@/types/database.types";

type GeneratedArgs =
  Database["public"]["Functions"]["add_store_lens_product"]["Args"];

export type AddLensProductArgs = Omit<
  GeneratedArgs,
  "p_axis" | "p_addition"
> & {
  p_axis: number | null;
  p_addition: number | null;
};

const LENS_FETCH_PAGE_SIZE = 500;

export async function fetchLenses(storeId: string): Promise<LensData[]> {
  const { data: stockRows, error: stockError } = await supabase
    .from("store_stock")
    .select("lens_product_id, quantity_on_hand")
    .eq("store_id", storeId);
  if (stockError) throw stockError;
  if (!stockRows?.length) return [];

  const productIds = [
    ...new Set(stockRows.map(({ lens_product_id }) => lens_product_id)),
  ];
  const [productsResult, mappingsResult, treatments] = await Promise.all([
    supabase.from("lens_products").select("*").in("id", productIds),
    supabase
      .from("lens_product_treatments")
      .select("*")
      .in("lens_product_id", productIds),
    fetchTreatments(),
  ]);
  if (productsResult.error) throw productsResult.error;
  if (mappingsResult.error) throw mappingsResult.error;

  const productById = new Map(
    (productsResult.data ?? []).map((product) => [product.id, product]),
  );
  const stockByProduct = new Map(
    stockRows.map((stock) => [stock.lens_product_id, stock.quantity_on_hand]),
  );
  const treatmentsById = new Map(
    treatments.map(({ treatment_id, label }) => [treatment_id, label]),
  );
  const treatmentIdsByProduct = new Map<string, number[]>();
  for (const mapping of mappingsResult.data ?? []) {
    const bucket = treatmentIdsByProduct.get(mapping.lens_product_id) ?? [];
    bucket.push(mapping.treatment_id);
    treatmentIdsByProduct.set(mapping.lens_product_id, bucket);
  }

  return productIds.flatMap((id) => {
    const product = productById.get(id);
    if (!product) return [];
    const stock = stockByProduct.get(id) ?? 0;
    return [
      {
        id: product.id,
        subCategory: (product.lens_type === "UNIFOCAL"
          ? "UNIFOCAUX"
          : product.lens_type) as LensCategory,
        lensDesign: null,
        refractionIndex: product.refraction_index,
        sphere: product.sphere,
        cylinder: product.cylinder,
        axis: product.axis,
        addition: product.addition,
        side_of_eye: product.side_of_eye as SideOfEye,
        stock,
        status: getStockStatus(stock),
        treatments: orderTreatments(
          (treatmentIdsByProduct.get(id) ?? [])
            .map((treatmentId) => treatmentsById.get(treatmentId))
            .filter((label): label is string => Boolean(label)),
        ),
      },
    ];
  });
}

export async function fetchTreatments(): Promise<Treatment[]> {
  const rows: Tables<"treatments">[] = [];
  let offset = 0;
  while (true) {
    const { data, error } = await supabase
      .from("treatments")
      .select("id, code, label, is_selectable")
      .eq("is_selectable", true)
      .order("label")
      .range(offset, offset + LENS_FETCH_PAGE_SIZE - 1);
    if (error) throw error;
    rows.push(...(data ?? []));
    if ((data?.length ?? 0) < LENS_FETCH_PAGE_SIZE) break;
    offset += LENS_FETCH_PAGE_SIZE;
  }

  return rows.map(({ id, code, label }) => ({ treatment_id: id, code, label }));
}

export async function createLens(
  storeId: string,
  lens: LensSubmission,
): Promise<string> {
  const numbers = [
    lens.refractionIndex,
    lens.sphere,
    lens.cylinder,
    lens.stock,
  ];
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
    throw new Error(
      "La quantité en stock doit être un nombre entier positif ou nul.",
    );
  }

  const lensType =
    lens.subCategory === "UNIFOCAUX" ? "UNIFOCAL" : lens.subCategory;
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
  if (!data)
    throw new Error("L'ajout du verre n'a retourné aucun identifiant.");
  return data;
}
