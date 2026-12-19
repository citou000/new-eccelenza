import { describe, it } from "node:test";
import assert from "node:assert/strict";
import {
  formatOrderQuantity,
  formatRefractionIndex,
  getLensTypeLabel,
  getOrderComposition,
  getOrderTreatmentLabel,
  mapOrderRow,
  mergeOrderSnapshot,
  orderOrderTreatments,
} from "../src/utils/orderData.ts";
import { getLensDesignLabel } from "../src/utils/lensDesign.ts";
import type { OrderData, OrderRowWithItems } from "../src/types/order.types.ts";

const makeOrder = (id: string, updatedAt: string): OrderData => ({
  id,
  customerName: "Client",
  customerPhone: "",
  clientName: "Optique Client",
  storeName: "Branche Centre",
  createdBy: "user-1",
  reference: null,
  items: [],
  lensType: "",
  lensDesign: "",
  refractionIndex: 0,
  mountHeight: 0,
  treatments: [],
  isBackorder: false,
  prescriptions: [],
  quantity: 0,
  status: "pending",
  createdAt: "2026-12-09T10:00:00Z",
  updatedAt,
  processingStartedAt: null,
  processingStartedBy: null,
  deliveredAt: null,
});

const makePrescription = (side_of_eye: "RIGHT" | "LEFT"): OrderData["prescriptions"][number] => ({
  id: `rx-${side_of_eye ?? "unknown"}`,
  order_item_id: "item-1",
  side_of_eye,
  sphere: -1,
  cylinder: -0.25,
  axis: 90,
  addition: 1.5,
});

void describe("Order data mapping", () => {
  void it("maps the current order schema and both eye prescriptions", () => {
    const row: OrderRowWithItems = {
      id: "order-1",
      client_organization_id: "client-1",
      responsible_branch_id: "branch-1",
      created_by: "user-1",
      reference: "REF-1",
      customer_name: "Client",
      customer_phone: null,
      status: "pending",
      created_at: "2026-12-09T10:00:00Z",
      updated_at: "2026-12-09T10:00:00Z",
      processing_started_at: null,
      processing_started_by: null,
      delivered_at: null,
      store_name: "Branche Centre",
      client_name: "Optique Client",
      items: [
        {
          id: "item-1",
          lens_type: "PROGRESSIF",
          lens_design: "Design A",
          refraction_index: 1.6,
          mount_height: 18,
          quantity: 1,
          is_backorder: false,
          prescriptions: [
            {
              id: "rx-left",
              order_item_id: "item-1",
              side_of_eye: "LEFT",
              sphere: -1,
              cylinder: -0.25,
              axis: 80,
              addition: 1.5,
            },
            {
              id: "rx-right",
              order_item_id: "item-1",
              side_of_eye: "RIGHT",
              sphere: -1.25,
              cylinder: -0.5,
              axis: 90,
              addition: 1.5,
            },
          ],
          treatments: ["Bluecut", "HMC", "Photogray"],
        },
      ],
    };

    assert.deepEqual(mapOrderRow(row), {
      id: "order-1",
      customerName: "Client",
      customerPhone: "",
      clientName: "Optique Client",
      storeName: "Branche Centre",
      createdBy: "user-1",
      reference: "REF-1",
      items: [
        {
          ...row.items[0],
          treatments: ["Photogray", "HMC", "Bluecut"],
          prescriptions: [row.items[0].prescriptions[1], row.items[0].prescriptions[0]],
        },
      ],
      lensType: "PROGRESSIF",
      lensDesign: "Design A",
      refractionIndex: 1.6,
      mountHeight: 18,
      treatments: ["Photogray", "HMC", "Bluecut"],
      isBackorder: false,
      prescriptions: [row.items[0].prescriptions[1], row.items[0].prescriptions[0]],
      quantity: 1,
      status: "pending",
      createdAt: "2026-12-09T10:00:00Z",
      updatedAt: "2026-12-09T10:00:00Z",
      processingStartedAt: null,
      processingStartedBy: null,
      deliveredAt: null,
    });
  });

  void it("displays lens design labels instead of underscored codes", () => {
    assert.equal(getLensDesignLabel("ANCOR_1_50"), "Ancor 1.50");
    assert.equal(getLensDesignLabel("NUCLEO_5D_NEAR"), "Nucleo 5D Near");
    assert.equal(getLensDesignLabel("CUSTOM_DESIGN"), "Custom Design");
    assert.equal(getLensDesignLabel(null), null);
  });

  void it("recognizes pairs and single-eye orders only from recorded eye sides", () => {
    const right = getOrderComposition([makePrescription("RIGHT")]);
    const left = getOrderComposition([makePrescription("LEFT")]);
    const pair = getOrderComposition([makePrescription("LEFT"), makePrescription("RIGHT")]);

    assert.deepEqual(right, { kind: "single", side: "RIGHT" });
    assert.deepEqual(left, { kind: "single", side: "LEFT" });
    assert.deepEqual(pair, { kind: "pair" });
    assert.deepEqual(getOrderComposition([]), { kind: "unspecified" });
    assert.equal(formatOrderQuantity(2, right), "2 verres");
    assert.equal(formatOrderQuantity(1, pair), "1 paire");
  });

  void it("prioritizes the complete photochromic family and deduplicates deterministically", () => {
    assert.deepEqual(orderOrderTreatments(["HMC", "Bluecut", "Photogray"]), [
      "Photogray",
      "HMC",
      "Bluecut",
    ]);
    assert.deepEqual(orderOrderTreatments(["Bluecut", "Photobrun"]), ["Photobrun", "Bluecut"]);
    assert.deepEqual(orderOrderTreatments(["Bluecut", "HMC", "Photogray", "Photobrun"]), [
      "Photogray",
      "Photobrun",
      "HMC",
      "Bluecut",
    ]);
    assert.deepEqual(orderOrderTreatments(["Bluecut", "Photo[Blue]", "HMC", "Photobrun"]), [
      "Photobrun",
      "Photo[Blue]",
      "HMC",
      "Bluecut",
    ]);
    assert.deepEqual(orderOrderTreatments(["Bluecut", "HMC", "Anti-reflet", "HMC", "Blue Cut"]), [
      "HMC",
      "Bluecut",
      "Anti-reflet",
    ]);
  });

  void it("formats numeric and catalog-provided refractive-index labels", () => {
    assert.equal(formatRefractionIndex(1.6), "1.60");
    assert.equal(formatRefractionIndex("1.60"), "1.60");
    assert.equal(formatRefractionIndex("1.60 MR8"), "1.60 MR8");
    assert.equal(formatRefractionIndex("Polycarbonate 1.59"), "Polycarbonate 1.59");
    assert.equal(getLensTypeLabel("PROGRESSIF"), "Progressif");
    assert.equal(getLensTypeLabel("UNIFOCAL"), "Unifocal");
  });

  void it("uses treatment catalog labels and removes underscores as a fallback", () => {
    assert.equal(
      getOrderTreatmentLabel("PHOTO_GRAY", [{ code: "PHOTO_GRAY", label: "PhotoGray" }]),
      "PhotoGray",
    );
    assert.equal(getOrderTreatmentLabel("BLUE_CUT"), "BLUE CUT");
  });

  void it("maps orders without line items without fabricating prescription data", () => {
    const createdAt = "2026-12-09T10:00:00Z";
    const order = mapOrderRow({
      id: "legacy-order",
      client_organization_id: "client-1",
      responsible_branch_id: "branch-1",
      created_by: "user-1",
      reference: null,
      customer_name: "Client",
      customer_phone: null,
      status: "pending",
      created_at: createdAt,
      updated_at: createdAt,
      processing_started_at: null,
      processing_started_by: null,
      delivered_at: null,
      store_name: "Branche Centre",
      client_name: "Optique Client",
      items: [],
    });

    assert.equal(order.updatedAt, createdAt);
    assert.equal(order.reference, null);
    assert.equal(order.processingStartedAt, null);
    assert.equal(order.processingStartedBy, null);
    assert.deepEqual(order.items, []);
    assert.deepEqual(order.prescriptions, []);
  });

  void it("merges refreshed orders without moving existing rows", () => {
    const currentOrders = [makeOrder("existing", "2026-12-09T10:00:00Z")];
    const refreshedOrders = [
      {
        ...makeOrder("existing", "2026-12-09T10:05:00Z"),
        status: "processing" as const,
      },
      makeOrder("new", "2026-12-09T10:04:00Z"),
    ];

    const merged = mergeOrderSnapshot(currentOrders, refreshedOrders);

    assert.deepEqual(
      merged.map(({ id, status }) => ({ id, status })),
      [
        { id: "existing", status: "processing" },
        { id: "new", status: "pending" },
      ],
    );
  });

  void it("drops rows absent from a complete resynchronization snapshot", () => {
    const merged = mergeOrderSnapshot([makeOrder("existing", "2026-12-09T10:00:00Z")], [], true);

    assert.deepEqual(merged, []);
  });
});
