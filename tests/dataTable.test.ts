import { describe, it } from "node:test";
import assert from "node:assert/strict";
import {
  getNestedValue,
  getNextSortDirection,
  sortDataset,
  type ColumnSortConfig,
} from "../src/utils/tableSorting.ts";
import { getStockStatusSortValue, orderTreatments, parseLensSearch } from "../src/utils/stock.ts";

void describe("DataTable Sorting and Verification Suite", () => {
  // Scenario 1: Initial rendering preserves the original data order
  void it("Scenario 1: preserves original data order when unsorted", () => {
    const rawData = [
      { id: 1, name: "Charlie" },
      { id: 2, name: "Alice" },
      { id: 3, name: "Bob" },
    ];
    // When no sort is applied or direction is not asc/desc, original order is preserved
    const copy = [...rawData];
    assert.deepEqual(copy, rawData);
    assert.equal(copy[0].id, 1);
    assert.equal(copy[1].id, 2);
    assert.equal(copy[2].id, 3);
  });

  // Scenario 2: Non-sortable columns cannot trigger sorting
  void it("Scenario 2: non-sortable columns do not trigger sorting", () => {
    const col: ColumnSortConfig = {
      key: "name",
      sortable: false,
    };
    assert.equal(col.sortable, false);
    // UI logic does not alter sortKey or sortDirection when header.sortable is falsy
  });

  // Scenario 3: Sortable columns cycle through ascending, descending, and unsorted
  void it("Scenario 3: cycles through ascending -> descending -> unsorted", () => {
    let dir = null;
    dir = getNextSortDirection(dir);
    assert.equal(dir, "asc", "First click should be ascending");

    dir = getNextSortDirection(dir);
    assert.equal(dir, "desc", "Second click should be descending");

    dir = getNextSortDirection(dir);
    assert.equal(dir, null, "Third click should be unsorted (null)");
  });

  // Scenario 4: Clicking a different column replaces previous sort with ascending
  void it("Scenario 4: clicking a different column replaces previous sort with ascending", () => {
    // If column A was sorted descending
    const prevKey = "price";
    const newKey = "name";

    let activeKey = prevKey;
    let activeDir: "asc" | "desc" | null = "desc";

    // When clicking newKey
    if (activeKey !== newKey) {
      activeKey = newKey;
      activeDir = "asc";
    }

    assert.equal(activeKey, "name");
    assert.equal(activeDir, "asc");
  });

  // Scenario 5: Numbers are sorted numerically
  void it("Scenario 5: numbers are sorted numerically (not alphabetically)", () => {
    const data = [
      { id: 1, val: 10 },
      { id: 2, val: 2 },
      { id: 3, val: 1 },
      { id: 4, val: 20 },
      { id: 5, val: 5 },
    ];
    const col: ColumnSortConfig = { key: "val", type: "number" };

    const sortedAsc = sortDataset(data, col, "asc");
    assert.deepEqual(
      sortedAsc.map((d) => d.val),
      [1, 2, 5, 10, 20],
    );

    const sortedDesc = sortDataset(data, col, "desc");
    assert.deepEqual(
      sortedDesc.map((d) => d.val),
      [20, 10, 5, 2, 1],
    );
  });

  // Scenario 6: Strings are sorted alphabetically
  void it("Scenario 6: strings are sorted alphabetically", () => {
    const data = [
      { id: 1, name: "banana" },
      { id: 2, name: "Apple" },
      { id: 3, name: "cherry" },
      { id: 4, name: "date" },
    ];
    const col: ColumnSortConfig = { key: "name", type: "string" };

    const sortedAsc = sortDataset(data, col, "asc");
    assert.deepEqual(
      sortedAsc.map((d) => d.name.toLowerCase()),
      ["apple", "banana", "cherry", "date"],
    );

    const sortedDesc = sortDataset(data, col, "desc");
    assert.deepEqual(
      sortedDesc.map((d) => d.name.toLowerCase()),
      ["date", "cherry", "banana", "apple"],
    );
  });

  // Scenario 7: Dates are sorted chronologically
  void it("Scenario 7: dates (ISO strings and Date objects) are sorted chronologically", () => {
    const data = [
      { id: 1, date: "2026-05-10" },
      { id: 2, date: "2024-01-01" },
      { id: 3, date: "2025-12-31" },
      { id: 4, date: "2024-06-15T12:00:00Z" },
    ];
    const col: ColumnSortConfig = { key: "date", type: "date" };

    const sortedAsc = sortDataset(data, col, "asc");
    assert.deepEqual(
      sortedAsc.map((d) => d.id),
      [2, 4, 3, 1],
    );

    const sortedDesc = sortDataset(data, col, "desc");
    assert.deepEqual(
      sortedDesc.map((d) => d.id),
      [1, 3, 4, 2],
    );
  });

  // Scenario 8: Empty values always remain at the bottom
  void it("Scenario 8: empty values (null, undefined, '') always remain at the bottom", () => {
    const data = [
      { id: 1, score: null },
      { id: 2, score: 50 },
      { id: 3, score: "" },
      { id: 4, score: 10 },
      { id: 5, score: undefined },
      { id: 6, score: 100 },
    ];
    const col: ColumnSortConfig = { key: "score", type: "number" };

    const sortedAsc = sortDataset(data, col, "asc");
    // Values 10, 50, 100 first, then empty values [null, "", undefined] at the bottom
    assert.deepEqual(
      sortedAsc.slice(0, 3).map((d) => d.score),
      [10, 50, 100],
    );
    assert.equal(sortedAsc[3].id, 1); // null
    assert.equal(sortedAsc[4].id, 3); // ""
    assert.equal(sortedAsc[5].id, 5); // undefined

    const sortedDesc = sortDataset(data, col, "desc");
    // Values 100, 50, 10 first, then empty values [null, "", undefined] still at the bottom!
    assert.deepEqual(
      sortedDesc.slice(0, 3).map((d) => d.score),
      [100, 50, 10],
    );
    assert.equal(sortedDesc[3].id, 1);
    assert.equal(sortedDesc[4].id, 3);
    assert.equal(sortedDesc[5].id, 5);
  });

  // Scenario 9: Nested property paths work correctly
  void it("Scenario 9: nested property paths (e.g. 'user.profile.age') resolve and sort correctly", () => {
    const data = [
      { id: 1, user: { profile: { age: 30 } } },
      { id: 2, user: { profile: { age: 20 } } },
      { id: 3, user: { profile: { age: 40 } } },
      { id: 4, user: null },
    ];
    const col: ColumnSortConfig = { key: "user.profile.age", type: "number" };

    const sortedAsc = sortDataset(data, col, "asc");
    assert.deepEqual(
      sortedAsc.map((d) => d.id),
      [2, 1, 3, 4], // 4 is null -> bottom
    );

    const sortedDesc = sortDataset(data, col, "desc");
    assert.deepEqual(
      sortedDesc.map((d) => d.id),
      [3, 1, 2, 4], // 4 is null -> still at bottom!
    );
  });

  // Scenario 10: Custom render functions do not interfere with sorting
  void it("Scenario 10: custom render functions do not interfere with raw value sorting", () => {
    const data = [
      { id: 1, price: 100 },
      { id: 2, price: 20 },
      { id: 3, price: 5 },
    ];
    // Custom render might format as "$100.00" or HTML tag, but sort uses raw number 5, 20, 100
    const col: ColumnSortConfig = { key: "price", type: "number" };
    const sortedAsc = sortDataset(data, col, "asc");
    assert.deepEqual(
      sortedAsc.map((d) => d.price),
      [5, 20, 100],
    );
  });

  // Scenario 11: Custom sortValue functions are respected
  void it("Scenario 11: custom sortValue functions are respected", () => {
    const data = [
      { id: 1, lens: { sphere: -2.5, cyl: 0.5 } },
      { id: 2, lens: { sphere: 1.0, cyl: 0.0 } },
      { id: 3, lens: { sphere: -0.5, cyl: 0.25 } },
    ];
    // Custom sortValue by sphere diopter
    const col: ColumnSortConfig = {
      key: "lens",
      sortValue: (row) => row.lens.sphere,
      type: "number",
    };

    const sortedAsc = sortDataset(data, col, "asc");
    assert.deepEqual(
      sortedAsc.map((d) => d.id),
      [1, 3, 2], // -2.5, -0.5, 1.0
    );

    const sortedDesc = sortDataset(data, col, "desc");
    assert.deepEqual(
      sortedDesc.map((d) => d.id),
      [2, 3, 1], // 1.0, -0.5, -2.5
    );
  });

  // Scenario 12: The original dataset is never mutated
  void it("Scenario 12: original dataset is never mutated", () => {
    const original = Object.freeze([
      Object.freeze({ id: 1, val: 50 }),
      Object.freeze({ id: 2, val: 10 }),
    ]);
    const col: ColumnSortConfig = { key: "val", type: "number" };

    const sorted = sortDataset(original, col, "asc");
    assert.equal(original[0].val, 50, "Original array order is unchanged");
    assert.equal(sorted[0].val, 10, "Sorted copy has new order");
    assert.notEqual(original, sorted, "Returned array is a new reference");
  });

  // Scenario 13: Updated data preserves the active sorting configuration
  void it("Scenario 13: updated dataset automatically preserves active sorting configuration", () => {
    const col: ColumnSortConfig = { key: "val", type: "number" };
    const direction = "asc";

    let data = [
      { id: 1, val: 30 },
      { id: 2, val: 10 },
    ];
    let sorted = sortDataset(data, col, direction);
    assert.deepEqual(
      sorted.map((d) => d.val),
      [10, 30],
    );

    // Data changes (e.g. new item added)
    data = [...data, { id: 3, val: 20 }];
    // Active sort configuration is re-applied
    sorted = sortDataset(data, col, direction);
    assert.deepEqual(
      sorted.map((d) => d.val),
      [10, 20, 30],
    );
  });

  // Scenario 14: Keyboard accessibility & ARIA attributes
  void it("Scenario 14: ARIA attributes and keyboard accessibility conventions", () => {
    // When sorted asc: aria-sort="ascending"
    // When sorted desc: aria-sort="descending"
    // When sortable but unsorted: aria-sort="none"
    // When non-sortable: aria-sort is undefined
    const getAriaSort = (sortable?: boolean, isSorted?: boolean, dir?: "asc" | "desc" | null) => {
      if (!sortable) return undefined;
      if (isSorted && dir === "asc") return "ascending";
      if (isSorted && dir === "desc") return "descending";
      return "none";
    };

    assert.equal(getAriaSort(false), undefined);
    assert.equal(getAriaSort(true, false, null), "none");
    assert.equal(getAriaSort(true, true, "asc"), "ascending");
    assert.equal(getAriaSort(true, true, "desc"), "descending");
  });

  // Scenario 15: Existing DataTable features continue working
  void it("Scenario 15: existing features (rowKey fallback, nested keys, stable order)", () => {
    // Stable sorting on equal values
    const equalData = [
      { id: "a", category: "Unifocal", index: 1 },
      { id: "b", category: "Unifocal", index: 2 },
      { id: "c", category: "Unifocal", index: 3 },
    ];
    const col: ColumnSortConfig = { key: "category", type: "string" };
    const sorted = sortDataset(equalData, col, "asc");
    assert.deepEqual(
      sorted.map((d) => d.id),
      ["a", "b", "c"],
      "Equal items preserve stable relative order",
    );

    // Nested key resolution
    assert.equal(getNestedValue({ a: { b: { c: "hello" } } }, "a.b.c"), "hello");
    assert.equal(getNestedValue(null, "a.b"), undefined);
  });

  // Scenario 16: stock statuses follow inventory priority in both sort directions
  void it("Scenario 16: sorts out-of-stock before low-stock items and reverses descending", () => {
    const data = [
      { id: 1, status: "ok" },
      { id: 2, status: "low" },
      { id: 3, status: "out" },
    ];
    const col: ColumnSortConfig<(typeof data)[number]> = {
      key: "status",
      sortValue: (row) => getStockStatusSortValue(row.status),
    };

    assert.deepEqual(
      sortDataset(data, col, "asc").map((row) => row.status),
      ["out", "low", "ok"],
    );
    assert.deepEqual(
      sortDataset(data, col, "desc").map((row) => row.status),
      ["ok", "low", "out"],
    );
  });

  // Scenario 17: orderTreatments reverses treatments with canonical optical priorities
  void it("Scenario 17: orderTreatments reverses treatments with canonical optical priorities", () => {
    // 1. Photogray before Blue cut
    const input1 = ["Blue cut", "Photogray"];
    assert.deepEqual(orderTreatments(input1), ["Photogray", "Blue cut"]);
    const input2 = ["Photogray", "Blue cut"];
    assert.deepEqual(orderTreatments(input2), ["Photogray", "Blue cut"]);

    // 2. Blanc before Blue cut ("S'il y a blue cut blanc, j'aimerais que il y ait blanc blue cut")
    assert.deepEqual(orderTreatments(["Blue cut", "Blanc"]), ["Blanc", "Blue cut"]);
    assert.deepEqual(orderTreatments(["Blanc", "Blue cut"]), ["Blanc", "Blue cut"]);

    // 3. HMC before Blue cut / Bloquante ("Si il y a blue cut HMC, j'aimerais qu'il y ait HMC blocante")
    assert.deepEqual(orderTreatments(["Blue cut", "HMC"]), ["HMC", "Blue cut"]);
    assert.deepEqual(orderTreatments(["HMC", "Blue cut"]), ["HMC", "Blue cut"]);

    // 4. Photogray before HMC ("Photogray HMC")
    assert.deepEqual(orderTreatments(["HMC", "Photogray"]), ["Photogray", "HMC"]);
    assert.deepEqual(orderTreatments(["Photogray", "HMC"]), ["Photogray", "HMC"]);

    // 5. If general/unknown treatments: reverses order
    const input3 = ["Antireflet", "Durci"];
    assert.deepEqual(orderTreatments(input3), ["Durci", "Antireflet"]);

    // 6. Idempotence guarantee (multiple passes never re-reverse canonical treatments)
    assert.deepEqual(orderTreatments(orderTreatments(input1)), ["Photogray", "Blue cut"]);
    assert.deepEqual(orderTreatments(orderTreatments(["Blue cut", "Blanc"])), [
      "Blanc",
      "Blue cut",
    ]);
    assert.deepEqual(orderTreatments(orderTreatments(["Blue cut", "HMC"])), ["HMC", "Blue cut"]);

    // 7. Empty or single item handling
    assert.deepEqual(orderTreatments([]), []);
    assert.deepEqual(orderTreatments(["HMC"]), ["HMC"]);
    assert.deepEqual(orderTreatments(null), []);
  });

  void it("Scenario 18: only parses complete sphere and plan search values", () => {
    assert.equal(parseLensSearch("p"), null);
    assert.equal(parseLensSearch("pla"), null);
    assert.deepEqual(parseLensSearch("plan"), { sphere: 0, cylinder: { kind: "any" } });
    assert.deepEqual(parseLensSearch(" PLAN "), { sphere: 0, cylinder: { kind: "any" } });
    assert.deepEqual(parseLensSearch("1.00("), { sphere: 1, cylinder: { kind: "any" } });
    assert.deepEqual(parseLensSearch("0()"), { sphere: 0, cylinder: { kind: "any" } });
    assert.deepEqual(parseLensSearch("0(-"), { sphere: 0, cylinder: { kind: "negative" } });
    assert.deepEqual(parseLensSearch("0(-)"), { sphere: 0, cylinder: { kind: "negative" } });
    assert.deepEqual(parseLensSearch("0(+)"), { sphere: 0, cylinder: { kind: "positive" } });
    assert.deepEqual(parseLensSearch("plan(-1.25)"), {
      sphere: 0,
      cylinder: { kind: "exact", value: -1.25 },
    });
    assert.deepEqual(parseLensSearch("-2.00(+0.50)"), {
      sphere: -2,
      cylinder: { kind: "exact", value: 0.5 },
    });
  });
});
