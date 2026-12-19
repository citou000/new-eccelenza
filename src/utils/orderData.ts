import type { OrderData, OrderItemData, OrderRowWithItems } from "@/types/order.types";

const getPrescriptionOrder = (sideOfEye: string | null) =>
  sideOfEye === "RIGHT" ? 0 : sideOfEye === "LEFT" ? 1 : 2;

export type OrderComposition =
  | { kind: "pair" }
  | { kind: "single"; side: "RIGHT" | "LEFT" }
  | { kind: "unspecified" };

type PrescriptionSide = Pick<OrderData["prescriptions"][number], "side_of_eye">;

export function getOrderComposition(prescriptions: readonly PrescriptionSide[]): OrderComposition {
  const sides = new Set(prescriptions.map(({ side_of_eye }) => side_of_eye));

  if (sides.has("RIGHT") && sides.has("LEFT")) {
    return { kind: "pair" };
  }

  const singleSide = prescriptions[0]?.side_of_eye;
  if (prescriptions.length === 1 && (singleSide === "RIGHT" || singleSide === "LEFT")) {
    return { kind: "single", side: singleSide };
  }

  return { kind: "unspecified" };
}

export function getOrderCompositionLabel(composition: OrderComposition): string | null {
  switch (composition.kind) {
    case "pair":
      return "Paire";
    case "single":
      return composition.side === "RIGHT" ? "Verre unique · OD" : "Verre unique · OG";
    case "unspecified":
      return null;
  }
}

export function formatOrderQuantity(
  quantity: number | null,
  composition: OrderComposition,
): string {
  if (quantity === null) return "—";

  const unit =
    composition.kind === "pair"
      ? quantity === 1
        ? "paire"
        : "paires"
      : composition.kind === "single"
        ? quantity === 1
          ? "verre"
          : "verres"
        : quantity === 1
          ? "unité"
          : "unités";

  return `${quantity} ${unit}`;
}

export function formatRefractionIndex(value: number | string | null): string {
  if (value === null) return "—";
  if (typeof value === "number") return Number.isFinite(value) ? value.toFixed(2) : String(value);

  const trimmed = value.trim();
  if (!trimmed) return "—";

  if (/^[+-]?\d+(?:[.,]\d+)?$/.test(trimmed)) {
    const numericValue = Number(trimmed.replace(",", "."));
    if (Number.isFinite(numericValue)) return numericValue.toFixed(2);
  }

  return trimmed;
}

export function getLensTypeLabel(lensType: string | null): string {
  switch (lensType?.toUpperCase()) {
    case "PROGRESSIF":
      return "Progressif";
    case "UNIFOCAL":
      return "Unifocal";
    case "BIFOCAUX":
      return "Bifocaux";
    case "EYEZEN":
      return "Eyezen";
    case "MYOPIX":
      return "Myopix";
    default:
      return lensType ?? "—";
  }
}

const normalizeTreatment = (treatment: string) =>
  treatment
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]/gu, "");

const getOrderTreatmentPriority = (treatment: string): number => {
  const normalized = normalizeTreatment(treatment);
  if (!normalized.startsWith("photo")) {
    if (normalized.includes("hmc")) return 3;
    if (normalized.includes("bluecut")) return 4;
    return 5;
  }

  const photoType = normalized.slice("photo".length);
  if (/^(gray|grey|gris)/.test(photoType)) return 0;
  if (/^(brun|brown)/.test(photoType)) return 1;
  return 2;
};

export function orderOrderTreatments(treatments: readonly string[] | null | undefined): string[] {
  const uniqueTreatments = new Map<string, string>();

  for (const treatment of treatments ?? []) {
    const label = treatment.trim();
    const key = normalizeTreatment(label);
    if (key && !uniqueTreatments.has(key)) uniqueTreatments.set(key, label);
  }

  return [...uniqueTreatments.values()].sort((a, b) => {
    const priorityDifference = getOrderTreatmentPriority(a) - getOrderTreatmentPriority(b);
    if (priorityDifference !== 0) return priorityDifference;
    const normalizedA = normalizeTreatment(a);
    const normalizedB = normalizeTreatment(b);
    return normalizedA < normalizedB ? -1 : normalizedA > normalizedB ? 1 : 0;
  });
}

export function getOrderTreatmentLabel(
  treatment: string,
  catalog: readonly { code: string; label: string }[] = [],
): string {
  const normalizedTreatment = normalizeTreatment(treatment);
  const catalogEntry = catalog.find(
    ({ code, label }) =>
      normalizeTreatment(code) === normalizedTreatment ||
      normalizeTreatment(label) === normalizedTreatment,
  );

  return catalogEntry?.label ?? treatment.trim().replace(/_+/g, " ").replace(/\s+/g, " ");
}

export function mapOrderRow(row: OrderRowWithItems): OrderData {
  const items = row.items.map((item) => ({
    ...item,
    prescriptions: [...item.prescriptions].sort(
      (a, b) => getPrescriptionOrder(a.side_of_eye) - getPrescriptionOrder(b.side_of_eye),
    ),
    treatments: orderOrderTreatments(item.treatments),
  }));
  const firstItem: OrderItemData | undefined = items[0];

  return {
    id: row.id,
    customerName: row.customer_name ?? "",
    customerPhone: row.customer_phone ?? "",
    clientName: row.client_name,
    storeName: row.store_name,
    createdBy: row.created_by,
    reference: row.reference,
    items,
    lensType: firstItem?.lens_type ?? "",
    lensDesign: firstItem?.lens_design ?? "",
    refractionIndex: firstItem?.refraction_index ?? 0,
    mountHeight: firstItem?.mount_height ?? 0,
    treatments: firstItem?.treatments ?? [],
    isBackorder: firstItem?.is_backorder ?? false,
    prescriptions: firstItem?.prescriptions ?? [],
    quantity: firstItem?.quantity ?? 0,
    status: row.status,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
    processingStartedAt: row.processing_started_at,
    processingStartedBy: row.processing_started_by,
    deliveredAt: row.delivered_at,
  };
}

export function mergeOrderSnapshot(
  currentOrders: OrderData[],
  refreshedOrders: OrderData[],
  removeMissing = false,
): OrderData[] {
  const refreshedById = new Map(refreshedOrders.map((order) => [order.id, order]));
  const seenIds = new Set(currentOrders.map((order) => order.id));

  const mergedOrders = currentOrders.flatMap((currentOrder) => {
    const refreshedOrder = refreshedById.get(currentOrder.id);
    if (!refreshedOrder) return removeMissing ? [] : [currentOrder];

    const currentTimestamp = Date.parse(currentOrder.updatedAt);
    const refreshedTimestamp = Date.parse(refreshedOrder.updatedAt);
    return [currentTimestamp > refreshedTimestamp ? currentOrder : refreshedOrder];
  });

  for (const order of refreshedOrders) {
    if (!seenIds.has(order.id)) {
      mergedOrders.push(order);
      seenIds.add(order.id);
    }
  }

  return mergedOrders;
}
