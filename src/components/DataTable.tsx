import React, { useMemo, useState } from "react";
import { ArrowUp, ArrowDown, ArrowUpDown } from "lucide-react";
import TableSkeleton from "@/components/TableSkeleton";
import {
  getNestedValue,
  getNextSortDirection,
  sortDataset,
  type SortDirection,
} from "@/utils/tableSorting";
import type { LensData } from "@/types/lens.types";

// Re-export LensData for backwards compatibility with any existing components
export type { LensData };

/**
 * Column definition for DataTable
 */
export interface DataTableHeader<T = any> {
  /** Data property path to retrieve (e.g. "name" or nested "user.profile.name") */
  key: string;
  /** Column heading displayed in the table header */
  label: React.ReactNode;
  /** Whether the column supports sorting. Defaults to false. */
  sortable?: boolean;
  /** Optional custom cell-rendering function receiving (value, row) */
  render?: (value: any, row: T) => React.ReactNode;
  /** Optional function receiving the row and returning the value used for sorting */
  sortValue?: (row: T) => any;
  /** Optional explicit data type hint ("string", "number", "date") */
  type?: "string" | "number" | "date" | string;
  /** Optional CSS classes for the header cell */
  headerClassName?: string;
  /** Optional CSS classes for the table body cells of this column */
  className?: string;
  /** Responsive visibility tier:
   * - "always" / undefined: visible across mobile, tablet, and desktop
   * - "tablet": hidden on mobile, visible on tablet (md:) and desktop
   * - "desktop": hidden on mobile and tablet, visible only on desktop (lg:)
   */
  responsive?: "always" | "tablet" | "desktop";
}

/**
 * Props for DataTable component
 */
export interface DataTableProps<T = any> {
  /** Column definitions */
  headers?: DataTableHeader<T>[];
  /** The dataset to display */
  data?: readonly T[];
  /** The property or function used to uniquely identify each row. Defaults to "id" */
  rowKey?: string | ((row: T) => string | number);
  /** Optional callback when a row is clicked */
  onRowClick?: (row: T) => void;
  /** Key of the currently selected row for highlighting */
  selectedRowKey?: string | number | null;
  /** Whether the table is currently in a loading state */
  isLoading?: boolean;
  /** Custom empty state node displayed when the dataset is completely empty */
  emptyState?: React.ReactNode;
  /** Custom empty message when no items match filters */
  emptyMessage?: React.ReactNode;
  /** Total count of items matching filters (used for pagination/load more banner) */
  totalFilteredCount?: number;
  /** Callback triggered when user clicks load more */
  onLoadMore?: () => void;
  /** Optional additional wrapper class names */
  className?: string;

  // Legacy props for seamless backwards compatibility
  products?: readonly T[];
  selectedLens?: T | null;
  isInventoryEmpty?: boolean;
  onSelectLens?: (lens: T) => void;
}

export default function DataTable<T extends Record<string, any>>({
  headers,
  data,
  rowKey = "id",
  onRowClick,
  selectedRowKey,
  isLoading = false,
  emptyState,
  emptyMessage,
  totalFilteredCount,
  onLoadMore,
  className = "",
  // Legacy props
  products,
  selectedLens,
  isInventoryEmpty,
  onSelectLens,
}: DataTableProps<T>) {
  // Normalize input data: prefer `data`, fallback to `products`
  const rawData: readonly T[] = useMemo(() => {
    return data ?? products ?? [];
  }, [data, products]);

  // Client-side single-column sorting state
  // Initial render: no active sort (preserves original order)
  const [sortKey, setSortKey] = useState<string | null>(null);
  const [sortDirection, setSortDirection] = useState<SortDirection | null>(null);

  // Active header column config
  const activeHeader = useMemo(() => {
    if (!sortKey || !headers) return null;
    return headers.find((h) => h.key === sortKey) ?? null;
  }, [sortKey, headers]);

  // Handle header click to cycle sorting states
  const handleHeaderClick = (header: DataTableHeader<T>) => {
    if (!header.sortable) return;

    if (sortKey === header.key) {
      // Same column clicked: cycle asc -> desc -> unsorted
      const nextDir = getNextSortDirection(sortDirection);
      setSortDirection(nextDir);
      if (nextDir === null) {
        setSortKey(null);
      }
    } else {
      // Different column clicked: replace sort and start in ascending order
      setSortKey(header.key);
      setSortDirection("asc");
    }
  };

  // Compute sorted data immutably
  // If data changes while active sort is applied, automatically re-applies sort to new data
  const displayedData = useMemo(() => {
    if (!sortDirection || !activeHeader) {
      return rawData;
    }
    return sortDataset(rawData, activeHeader, sortDirection);
  }, [rawData, sortDirection, activeHeader]);

  // Unified row click handler
  const handleRowClick = (row: T) => {
    if (onRowClick) {
      onRowClick(row);
    } else if (onSelectLens) {
      onSelectLens(row);
    }
  };

  // Helper to extract unique row key
  const resolveRowKey = (row: T, index: number): string | number => {
    if (typeof rowKey === "function") {
      return rowKey(row);
    }
    const val = getNestedValue(row, rowKey || "id");
    return val !== undefined && val !== null ? String(val) : index;
  };

  // 1. Loading state
  if (isLoading) {
    return (
      <div className="w-full flex items-center justify-center flex-1">
        <TableSkeleton />
      </div>
    );
  }

  // 2. Global empty state (when inventory/dataset is completely empty)
  if (isInventoryEmpty && emptyState) {
    return <>{emptyState}</>;
  }

  // If no custom headers provided, fallback gracefully
  if (!headers || headers.length === 0) {
    return (
      <div className="bg-white rounded-xl border border-gray-300 p-8 text-center text-xs text-gray-500">
        Aucune colonne définie pour la table.
      </div>
    );
  }

  const isClickableRow = Boolean(onRowClick || onSelectLens);

  return (
    <div
      className={`bg-white rounded-xl border border-gray-300 shadow-xs overflow-hidden transition-all flex max-h-[calc(100vh-20rem)] min-h-0 flex-col ${className}`}
    >
      <div className="min-h-0 flex-1 overflow-auto">
        <table className="w-full text-left text-sm border-collapse bg-white">
          <thead>
            <tr className="border-b border-gray-200 text-gray-600 font-semibold text-xs uppercase tracking-wider">
              {headers.map((header) => {
                const isSorted = sortKey === header.key && sortDirection !== null;
                const ariaSortValue = !header.sortable
                  ? undefined
                  : isSorted
                    ? sortDirection === "asc"
                      ? "ascending"
                      : "descending"
                    : "none";

                const responsiveClass =
                  header.responsive === "desktop"
                    ? "hidden lg:table-cell"
                    : header.responsive === "tablet"
                      ? "hidden md:table-cell"
                      : "";

                if (header.sortable) {
                  return (
                    <th
                      key={header.key}
                      scope="col"
                      aria-sort={ariaSortValue}
                      className={`sticky top-0 z-10 bg-gray-50/80 p-0 whitespace-nowrap select-none ${responsiveClass} ${header.headerClassName ?? ""}`}
                    >
                      <button
                        type="button"
                        onClick={() => handleHeaderClick(header)}
                        className="w-full h-full py-2.5 px-3 sm:py-3.5 sm:px-4 flex items-center justify-between gap-1.5 sm:gap-2 text-left cursor-pointer hover:text-gray-900 group focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary focus-visible:ring-inset transition-colors"
                        aria-label={`${
                          typeof header.label === "string" ? header.label : header.key
                        }, ${
                          isSorted
                            ? sortDirection === "asc"
                              ? "tri croissant"
                              : "tri décroissant"
                            : "non trié"
                        }. Cliquer pour trier`}
                      >
                        <span className="truncate">{header.label}</span>
                        <span
                          aria-hidden="true"
                          className="shrink-0 flex items-center justify-center text-gray-500"
                        >
                          {isSorted ? (
                            sortDirection === "asc" ? (
                              <ArrowUp className="size-3.5 text-primary stroke-[2.5]" />
                            ) : (
                              <ArrowDown className="size-3.5 text-primary stroke-[2.5]" />
                            )
                          ) : (
                            <ArrowUpDown className="size-3.5 text-gray-400 opacity-0 group-hover:opacity-70 transition-opacity" />
                          )}
                        </span>
                      </button>
                    </th>
                  );
                }

                // Non-sortable column header (static, not interactive)
                return (
                  <th
                    key={header.key}
                    scope="col"
                    className={`sticky top-0 z-10 bg-gray-50/80 py-2.5 px-3 sm:py-3.5 sm:px-4 whitespace-nowrap text-left ${responsiveClass} ${header.headerClassName ?? ""}`}
                  >
                    <span>{header.label}</span>
                  </th>
                );
              })}
            </tr>
          </thead>
          <tbody className="divide-y divide-gray-100">
            {displayedData.length === 0 ? (
              <tr>
                <td colSpan={headers.length} className="py-16 text-center">
                  {emptyMessage ?? (
                    <div className="flex flex-col items-center justify-center gap-2 text-gray-500">
                      <p className="text-sm font-medium text-gray-700">Aucune donnée trouvée</p>
                      <p className="text-xs text-gray-400">
                        Aucun élément ne correspond aux filtres de recherche.
                      </p>
                    </div>
                  )}
                </td>
              </tr>
            ) : (
              displayedData.map((row, rowIndex) => {
                const currentKey = resolveRowKey(row, rowIndex);
                const isSelected =
                  selectedRowKey !== undefined && selectedRowKey !== null
                    ? String(selectedRowKey) === String(currentKey)
                    : selectedLens && resolveRowKey(selectedLens, -1) === currentKey;

                return (
                  <tr
                    key={currentKey}
                    onClick={isClickableRow ? () => handleRowClick(row) : undefined}
                    className={`transition-colors group ${
                      isClickableRow ? "cursor-pointer hover:bg-primary/5" : ""
                    } ${isSelected ? "bg-primary/10 border-l-4 border-l-primary" : ""}`}
                  >
                    {headers.map((header) => {
                      const responsiveClass =
                        header.responsive === "desktop"
                          ? "hidden lg:table-cell"
                          : header.responsive === "tablet"
                            ? "hidden md:table-cell"
                            : "";

                      // 1. Resolve raw nested property value
                      const rawValue = getNestedValue(row, header.key);

                      // 2. Resolve rendered cell (custom render if provided, else raw value)
                      let cellContent: React.ReactNode;
                      if (header.render) {
                        cellContent = header.render(rawValue, row);
                      } else if (rawValue === null || rawValue === undefined) {
                        cellContent = "";
                      } else if (typeof rawValue === "boolean") {
                        cellContent = String(rawValue);
                      } else {
                        cellContent = rawValue;
                      }

                      return (
                        <td
                          key={header.key}
                          className={`py-2.5 px-3 sm:py-3.5 sm:px-4 ${responsiveClass} ${header.className ?? ""}`}
                        >
                          {cellContent}
                        </td>
                      );
                    })}
                  </tr>
                );
              })
            )}
          </tbody>
        </table>
      </div>

      {/* Load more action */}
      {displayedData.length > 0 &&
        totalFilteredCount !== undefined &&
        totalFilteredCount > displayedData.length &&
        onLoadMore && (
          <div className="flex justify-end border-t border-gray-200 bg-gray-50/80 px-4 py-3">
            <button
              type="button"
              onClick={onLoadMore}
              className="bg-primary hover:bg-primary-hover text-white px-4 py-1.5 rounded-lg flex items-center gap-1.5 font-medium transition-colors cursor-pointer shadow-xs focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary"
            >
              <span>Charger plus</span>
            </button>
          </div>
        )}
    </div>
  );
}
