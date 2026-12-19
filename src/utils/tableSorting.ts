/**
 * Utilities for DataTable property resolution, value comparison, and client-side sorting.
 */

export type SortDirection = "asc" | "desc";

export interface ColumnSortConfig<T = any> {
  key: string;
  sortable?: boolean;
  sortValue?: (row: T) => any;
  type?: "string" | "number" | "date" | string;
}

/**
 * Standard ISO 8601 date string pattern.
 * Matches YYYY-MM-DD or full ISO timestamps (e.g. 2026-11-02T08:00:00Z).
 */
const ISO_DATE_REGEX =
  /^\d{4}-\d{2}-\d{2}(?:[T\s]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?)?$/;

/**
 * Checks whether a given value is a standard ISO date string.
 */
export function isIsoDateString(val: unknown): val is string {
  return typeof val === "string" && ISO_DATE_REGEX.test(val.trim());
}

/**
 * Resolves a direct or nested property path (e.g. "user.profile.name") from an object.
 */
export function getNestedValue(obj: any, path: string): any {
  if (obj === null || obj === undefined || !path) {
    return undefined;
  }

  // Fast path for flat object properties
  if (path in obj) {
    return obj[path];
  }

  const segments = path.split(".");
  let current = obj;
  for (const segment of segments) {
    if (current === null || current === undefined) {
      return undefined;
    }
    current = current[segment];
  }
  return current;
}

/**
 * Checks if a value is considered empty: null, undefined, or empty string ("").
 */
export function isEmptyValue(val: unknown): boolean {
  return val === null || val === undefined || val === "";
}

/**
 * Compares two non-empty values based on their detected or explicit type.
 * Returns negative if a < b, positive if a > b, 0 if equal.
 */
export function compareValues(a: any, b: any, typeHint?: string): number {
  // 1. Date comparison
  const isDateExplicit = typeHint === "date";
  const isDateA = a instanceof Date || (typeof a === "string" && isIsoDateString(a));
  const isDateB = b instanceof Date || (typeof b === "string" && isIsoDateString(b));

  if (isDateExplicit || (isDateA && isDateB)) {
    const timeA = a instanceof Date ? a.getTime() : new Date(a).getTime();
    const timeB = b instanceof Date ? b.getTime() : new Date(b).getTime();
    const validA = !isNaN(timeA);
    const validB = !isNaN(timeB);

    if (!validA && !validB) return 0;
    if (!validA) return 1;
    if (!validB) return -1;
    return timeA < timeB ? -1 : timeA > timeB ? 1 : 0;
  }

  // 2. Numeric comparison
  const isNumberExplicit = typeHint === "number";
  const numA = typeof a === "number" ? a : isNumberExplicit ? Number(a) : NaN;
  const numB = typeof b === "number" ? b : isNumberExplicit ? Number(b) : NaN;

  if (!isNaN(numA) && !isNaN(numB)) {
    return numA - numB;
  }

  // Also check if both strings parse into valid finite numbers when compared
  if (typeof a === "string" && typeof b === "string" && a.trim() !== "" && b.trim() !== "") {
    const parsedA = Number(a);
    const parsedB = Number(b);
    if (!isNaN(parsedA) && !isNaN(parsedB)) {
      return parsedA - parsedB;
    }
  }

  // 3. String comparison (fallback with natural sort order)
  const strA = String(a);
  const strB = String(b);
  return strA.localeCompare(strB, undefined, { numeric: true, sensitivity: "base" });
}

/**
 * Determines the next sort direction following the three-state cycle:
 * 1. ascending ("asc")
 * 2. descending ("desc")
 * 3. unsorted (null)
 */
export function getNextSortDirection(current: SortDirection | null): SortDirection | null {
  if (current === null) return "asc";
  if (current === "asc") return "desc";
  return null;
}

/**
 * Sorts a dataset immutably using the specified column and direction.
 * Empty values (null, undefined, "") ALWAYS appear at the bottom regardless of sort direction.
 * Equal elements preserve their relative order (stable sort).
 */
export function sortDataset<T>(
  data: readonly T[],
  column: ColumnSortConfig<T>,
  direction: SortDirection,
): T[] {
  // Create an indexed copy to guarantee stable sorting across all engines
  const indexed = data.map((item, index) => ({ item, index }));

  indexed.sort((rowA, rowB) => {
    // Resolve sorting values
    const valA = column.sortValue
      ? column.sortValue(rowA.item)
      : getNestedValue(rowA.item, column.key);
    const valB = column.sortValue
      ? column.sortValue(rowB.item)
      : getNestedValue(rowB.item, column.key);

    const aEmpty = isEmptyValue(valA);
    const bEmpty = isEmptyValue(valB);

    // Empty values rule: empty values ALWAYS appear at the bottom
    if (aEmpty && bEmpty) {
      return rowA.index - rowB.index;
    }
    if (aEmpty) {
      return 1; // rowA goes to bottom
    }
    if (bEmpty) {
      return -1; // rowB goes to bottom
    }

    const comparison = compareValues(valA, valB, column.type);
    if (comparison === 0) {
      return rowA.index - rowB.index; // preserve stable ordering
    }

    return direction === "asc" ? comparison : -comparison;
  });

  return indexed.map((entry) => entry.item);
}
