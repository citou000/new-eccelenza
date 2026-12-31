import { useEffect, useRef, useState } from "react";
import {
  AlertTriangle,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Eye,
  ListFilter,
  Plus,
  RefreshCw,
  RotateCcw,
  Search,
  Upload,
  Warehouse,
  XCircle,
} from "lucide-react";
import { useNavigate, useParams, useSearchParams } from "react-router";
import { toast } from "sonner";
import AddLensModal, { type GlassFormData } from "@/components/AddLensModal";
import ImportLensesModal from "@/components/ImportLensesModal";
import LensDetailsDrawer from "@/components/LensDetailsDrawer";
import TableSkeleton from "@/components/TableSkeleton";
import DataTable, { type DataTableHeader, type LensData } from "@/components/DataTable";
import { treatmentCombination } from "@/data/localData";
import { useLenses } from "@/hooks/useLenses";
import { useOptionalWorkspace } from "@/hooks/useWorkspace";
import { canAccessWorkspacePermission } from "@/utils/workspacePermissions";
import { isNetworkError } from "@/utils/authErrors";
import { getStockStatusSortValue, orderTreatments, parseLensSearch } from "@/utils/stock";
import { createMovementAndUpdateStock } from "@/services/movement.service";
import { createLensBatch } from "@/services/products.services";
import type { LensBatchSummary } from "@/services/products.services";
import type { LensBatchRow } from "@/utils/lensBatch";
import BackButton from "@/components/BackButton.tsx";

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const STOCK_STATUSES = ["Tous", "ok", "low", "out"] as const;
type InventoryStockStatus = (typeof STOCK_STATUSES)[number];

function isInventoryStockStatus(value: string | null): value is InventoryStockStatus {
  return STOCK_STATUSES.some((status) => status === value);
}

export default function InventoryPage() {
  const navigate = useNavigate();
  const [searchParams, setSearchParams] = useSearchParams();
  const [search, setSearch] = useState<string>("");
  const [selectedSubCategory, setSelectedSubCategory] = useState<string>("Tous");
  const [displayLimit, setDisplayLimit] = useState<number>(50);
  const [selectedLens, setSelectedLens] = useState<LensData | null>(null);
  const [isModalOpen, setIsModalOpen] = useState(false);
  const [isImportOpen, setIsImportOpen] = useState(false);
  const [isAddMenuOpen, setIsAddMenuOpen] = useState(false);
  const addMenuRef = useRef<HTMLDivElement>(null);
  const [selectedTreatments, setSelectedTreatments] = useState<string>("Tous");
  const [selectedStockStatus, setSelectedStockStatus] = useState<InventoryStockStatus>(() => {
    const status = searchParams.get("stockStatus");
    return isInventoryStockStatus(status) ? status : "Tous";
  });
  const [isFilterVisible, setIsFilterVisible] = useState(false);

  const { id: organizationId } = useParams<{ id: string }>();
  const validOrgId = organizationId && UUID_REGEX.test(organizationId) ? organizationId : undefined;

  const access = useOptionalWorkspace();
  const canImportLenses = access ? canAccessWorkspacePermission(access, "manage_stock") : false;

  const {
    lenses: products,
    setLenses: setProducts,
    isLoading,
    error,
    reload,
    addLens,
  } = useLenses(validOrgId);

  useEffect(() => {
    if (!organizationId || !UUID_REGEX.test(organizationId)) {
      void navigate("/404", { replace: true });
      return;
    }
  }, [organizationId, navigate]);

  useEffect(() => {
    if (!isAddMenuOpen) return;

    const closeOnOutsideClick = (event: MouseEvent) => {
      if (!addMenuRef.current?.contains(event.target as Node)) {
        setIsAddMenuOpen(false);
      }
    };

    document.addEventListener("mousedown", closeOnOutsideClick);
    return () => document.removeEventListener("mousedown", closeOnOutsideClick);
  }, [isAddMenuOpen]);

  useEffect(() => {
    const status = searchParams.get("stockStatus");
    const nextStatus = isInventoryStockStatus(status) ? status : "Tous";
    setSelectedStockStatus(nextStatus);
    setDisplayLimit(50);
  }, [searchParams]);

  const handleUpdateQuantity = async (lensId: string, newStock: number) => {
    const originalItem = products.find((p) => p.id === lensId);
    const originalStock = originalItem?.stock ?? 0;
    const newStatus: "ok" | "low" | "out" = newStock === 0 ? "out" : newStock <= 5 ? "low" : "ok";
    const diff = newStock - originalStock;

    // 1. Mise à jour optimiste dans l'état local React (UI réactive)
    setProducts((prev) =>
      prev.map((item) =>
        item.id === lensId ? { ...item, stock: newStock, status: newStatus } : item,
      ),
    );

    // 2. Requête Supabase
    try {
      if (organizationId && diff !== 0) {
        await createMovementAndUpdateStock({
          storeId: organizationId,
          lensProductId: lensId,
          movementType: "ADJUSTMENT",
          quantity: diff,
          reason: "Ajustement manuel depuis la page Inventaire",
        });
      }

      if (diff !== 0) reload();
      toast.success("Quantité et mouvement enregistrés avec succès dans la base de données.");
    } catch (err: any) {
      console.error("Erreur de mise à jour du stock :", err);
      // Rétablir la valeur précédente en cas d'échec
      const prevStatus: "ok" | "low" | "out" =
        originalStock === 0 ? "out" : originalStock <= 5 ? "low" : "ok";
      setProducts((prev) =>
        prev.map((item) =>
          item.id === lensId ? { ...item, stock: originalStock, status: prevStatus } : item,
        ),
      );

      if (isNetworkError(err)) {
        toast.error("Erreur de connexion réseau. Impossible de mettre à jour le stock.");
      } else {
        toast.error(err?.message || "Échec de la mise à jour de la quantité en base de données.");
      }
    }
  };

  const handleCategoryChange = (cat: string) => {
    const available =
      treatmentCombination.find((c) => c.LensType.toLowerCase() === cat.toLowerCase())
        ?.treatments ?? [];

    setSelectedSubCategory(cat);
    setSelectedTreatments((prev) => (available.includes(prev) ? prev : "Tous"));
    setDisplayLimit(50);
  };

  const handleStockStatusChange = (value: string) => {
    if (!isInventoryStockStatus(value)) return;
    setSelectedStockStatus(value);
    setSearchParams((current) => {
      const next = new URLSearchParams(current);
      if (value === "Tous") {
        next.delete("stockStatus");
      } else {
        next.set("stockStatus", value);
      }
      return next;
    });
    setDisplayLimit(50);
  };

  const handleTreatmentChange = (treatment: string) => {
    setSelectedTreatments(treatment);
    setDisplayLimit(50);
  };

  const resetFilters = () => {
    setSearch("");
    setSelectedSubCategory("Tous");
    setSelectedStockStatus("Tous");
    setSelectedTreatments("Tous");
    setDisplayLimit(50);
    setSearchParams((current) => {
      const next = new URLSearchParams(current);
      next.delete("stockStatus");
      return next;
    });
  };

  const hasActiveFilters =
    search.trim() !== "" ||
    selectedSubCategory !== "Tous" ||
    selectedStockStatus !== "Tous" ||
    selectedTreatments !== "Tous";

  const lensSearch = parseLensSearch(search);
  const hasIncompleteSearch = search.trim().length > 0 && lensSearch === null;

  const filteredProducts = products.filter((item) => {
    const itemSubCat = item.subCategory ? item.subCategory.toUpperCase().trim() : "";
    const selectedCat = selectedSubCategory.toUpperCase().trim();
    const normalizedSelected = selectedTreatments.toLowerCase().replace(/\s+/g, "");
    const normalizedItem = item.treatments.join("").toLowerCase().replace(/\s+/g, "");
    const normalizedItemReversed = [...item.treatments]
      .reverse()
      .join("")
      .toLowerCase()
      .replace(/\s+/g, "");

    const matchesTreatments =
      normalizedSelected === "tous" ||
      normalizedSelected === normalizedItem ||
      normalizedSelected === normalizedItemReversed;

    const matchesCategory = selectedCat === "TOUS" || itemSubCat === selectedCat;
    const matchesStockStatus =
      selectedStockStatus === "Tous" || item.status === selectedStockStatus;

    let matchesCylinder = true;
    if (lensSearch?.cylinder.kind === "positive") matchesCylinder = item.cylinder > 0;
    if (lensSearch?.cylinder.kind === "negative") matchesCylinder = item.cylinder < 0;
    if (lensSearch?.cylinder.kind === "exact") {
      matchesCylinder = item.cylinder === lensSearch.cylinder.value;
    }
    const matchesSearch =
      lensSearch === null || (item.sphere === lensSearch.sphere && matchesCylinder);

    return matchesSearch && matchesCategory && matchesTreatments && matchesStockStatus;
  });

  const visibleProducts = filteredProducts.slice(0, displayLimit);

  const handleAddLens = async (form: GlassFormData): Promise<boolean> => {
    try {
      await addLens({
        subCategory: form.categorie,
        refractionIndex: Number(form.indice_de_refraction),
        sphere: Number(form.sphere),
        cylinder: form.cylindre.trim() === "" ? 0 : Number(form.cylindre),
        axis: form.axis?.trim() === "" ? null : Number(form.axis),
        addition: form.categorie === "PROGRESSIF" ? Number(form.addition) : null,
        side_of_eye: form.cote_oeil,
        stock: form.quantite,
        treatmentIds: form.treatmentIds,
      });
      toast.success("Verre ajouté au stock avec succès !");
      setIsModalOpen(false);
      return true;
    } catch (error: unknown) {
      console.error("Erreur lors de l'ajout du verre :", error);

      toast.error(error instanceof Error ? error.message : "Impossible d'ajouter le verre.");

      return false;
    }
  };

  const handleImportLenses = async (
    rows: LensBatchRow[],
    fileName: string,
  ): Promise<LensBatchSummary> => {
    if (!organizationId) throw new Error("Magasin introuvable.");

    const summary = await createLensBatch(organizationId, rows, fileName);
    reload();
    toast.success(
      `Import terminé : ${summary.createdProducts} produit(s) créé(s), ${summary.updatedProducts} incrémenté(s).`,
    );
    return summary;
  };

  const formatDiopter = (val: number | null | undefined) =>
    val == null ? "—" : val > 0 ? `+${val.toFixed(2)}` : val.toFixed(2);

  const renderSideOfEye = (side: string) => {
    const s = side?.toUpperCase();
    if (s === "RIGHT") {
      return (
        <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-medium bg-blue-50 text-blue-700 border border-blue-200 whitespace-nowrap w-fit shrink-0">
          <span className="font-bold">OD</span>
          <span className="hidden md:inline text-[11px] text-blue-600 whitespace-nowrap">
            Droit
          </span>
        </span>
      );
    }
    if (s === "LEFT") {
      return (
        <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-medium bg-purple-50 text-purple-700 border border-purple-200 whitespace-nowrap w-fit shrink-0">
          <span className="font-bold">OG · </span>
          <span className="hidden md:inline text-[11px] text-purple-600 whitespace-nowrap">
            Gauche
          </span>
        </span>
      );
    }
    return (
      <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-medium bg-gray-100 text-gray-700 border border-gray-200 whitespace-nowrap w-fit shrink-0">
        <span className="font-bold">Univ.</span>
        <span className="hidden md:inline text-[11px] text-gray-500 whitespace-nowrap">
          · Les deux
        </span>
      </span>
    );
  };

  const lensHeaders: DataTableHeader<LensData>[] = [
    {
      key: "treatments",
      label: "Traitements",
      sortable: true,
      sortValue: (row) => orderTreatments(row.treatments).join(", "),
      responsive: "always",
      className: "text-xs font-medium text-gray-800",
      headerClassName: "whitespace-nowrap",
      render: (val: string[]) => {
        const ordered = orderTreatments(val);
        return ordered && ordered.length > 0 ? (
          <span className="text-xs text-gray-800 font-medium whitespace-normal sm:whitespace-nowrap leading-tight">
            {ordered.join(", ")}
          </span>
        ) : (
          <span className="text-xs text-gray-400 italic">Aucun</span>
        );
      },
    },
    {
      key: "subCategory",
      label: "Type de verre",
      sortable: true,
      responsive: "tablet",
      className: "whitespace-nowrap",
      headerClassName: "whitespace-nowrap",
      render: (val) => (
        <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-md text-xs font-medium bg-gray-100 text-gray-800 border border-gray-200/80">
          <Eye className="size-3 text-primary shrink-0" />
          <span>{val}</span>
        </span>
      ),
    },
    {
      key: "side_of_eye",
      label: "Côté (Œil)",
      sortable: true,
      responsive: "desktop",
      className: "whitespace-nowrap",
      headerClassName: "whitespace-nowrap",
      render: (val) => renderSideOfEye(val),
    },
    {
      key: "sphere",
      label: (
        <span>
          Correction<span className="hidden sm:inline"> (SPH/CYL)</span>
        </span>
      ),
      sortable: true,
      sortValue: (row) => row.sphere,
      responsive: "always",
      className: "whitespace-nowrap",
      headerClassName: "whitespace-nowrap",
      render: (_val, item) => (
        <div className="font-mono text-xs flex flex-col gap-0.5 sm:gap-1">
          <div className="inline-flex items-center gap-1">
            <span className="text-[10px] font-bold text-gray-400 uppercase w-6 sm:w-7 tracking-wide">
              SPH
            </span>
            <span className="font-semibold text-gray-900 bg-gray-100 px-1.5 py-0.5 rounded text-[11px] sm:text-xs">
              {formatDiopter(item.sphere)}
            </span>
          </div>
          <div className="inline-flex items-center gap-1">
            <span className="text-[10px] font-bold text-gray-400 uppercase w-6 sm:w-7 tracking-wide">
              CYL
            </span>
            <span className="font-medium text-gray-700 bg-gray-50 border border-gray-200/80 px-1.5 py-0.5 rounded text-[11px] sm:text-xs">
              {formatDiopter(item.cylinder)}
            </span>
          </div>
        </div>
      ),
    },
    {
      key: "stock",
      label: "Quantité",
      sortable: true,
      type: "number",
      responsive: "always",
      className: "whitespace-nowrap",
      headerClassName: "whitespace-nowrap",
      render: (val) => (
        <div className="flex items-baseline gap-1">
          <span className="text-sm sm:text-base font-bold font-mono text-gray-950">{val}</span>
          <span className="text-[11px] sm:text-xs text-gray-500 font-normal">pcs</span>
        </div>
      ),
    },
    {
      key: "status",
      label: "Statut",
      sortable: true,
      sortValue: (row) => getStockStatusSortValue(row.status),
      responsive: "desktop",
      className: "whitespace-nowrap",
      headerClassName: "whitespace-nowrap",
      render: (val) => (
        <>
          {val === "ok" && (
            <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-md text-xs font-medium bg-emerald-50 text-emerald-700 border border-emerald-200 whitespace-nowrap w-fit">
              <CheckCircle2 className="size-3.5" /> En stock
            </span>
          )}
          {val === "low" && (
            <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-md text-xs font-medium bg-amber-50 text-amber-700 border border-amber-200 whitespace-nowrap w-fit">
              <AlertTriangle className="size-3.5" /> Faible
            </span>
          )}
          {val === "out" && (
            <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-md text-xs font-medium bg-rose-50 text-rose-700 border border-rose-200 whitespace-nowrap w-fit">
              <XCircle className="size-3.5" /> Rupture
            </span>
          )}
        </>
      ),
    },
    {
      key: "actions",
      label: <span className="sr-only">Actions</span>,
      sortable: false,
      responsive: "tablet",
      headerClassName: "text-right w-10",
      className: "text-right whitespace-nowrap",
      render: () => (
        <div className="inline-flex items-center justify-center size-7 rounded-md text-gray-400 group-hover:text-primary group-hover:bg-primary/10 transition-colors">
          <ChevronRight className="size-4" />
        </div>
      ),
    },
  ];

  return (
    <>
      <aside></aside>
      <main className="mx-auto w-full min-w-0 space-y-6 px-4 py-6 sm:px-6 lg:w-[80%] lg:px-0 lg:py-8">
        <BackButton to={`/store/${organizationId}`} />
        {!error ? (
          <div className="space-y-6">
            {/* En-tête */}
            <div className="space-y-5">
              <header className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
                <div>
                  <h1 className="text-2xl font-semibold text-gray-900">Vue d’ensemble du stock</h1>
                  <p className="mt-1 text-sm text-gray-500">
                    Inventaire des verres unifocaux et progressifs.
                  </p>
                </div>

                <div className="flex flex-wrap items-center gap-2">
                  <div ref={addMenuRef} className="relative inline-flex shrink-0">
                    <button
                      type="button"
                      onClick={() => {
                        setIsAddMenuOpen(false);
                        setIsModalOpen(true);
                      }}
                      className="inline-flex items-center justify-center gap-2 rounded-l-lg bg-primary px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-primary/90"
                    >
                      <Plus className="size-4" />
                      <span>Ajouter</span>
                    </button>
                    <button
                      type="button"
                      aria-haspopup="menu"
                      aria-expanded={isAddMenuOpen}
                      aria-label="Autres options d’ajout"
                      onClick={() => setIsAddMenuOpen((open) => !open)}
                      className="inline-flex items-center justify-center rounded-r-lg border-l border-white/25 bg-primary px-2 py-2 text-white transition-colors hover:bg-primary/90"
                    >
                      <ChevronDown className="size-4" />
                    </button>

                    {isAddMenuOpen && (
                      <div
                        role="menu"
                        className="absolute right-0 top-full z-20 mt-1 w-56 overflow-hidden rounded-lg border border-gray-200 bg-white py-1 shadow-lg"
                      >
                        <button
                          type="button"
                          role="menuitem"
                          onClick={() => {
                            setIsAddMenuOpen(false);
                            setIsModalOpen(true);
                          }}
                          className="flex w-full items-center gap-2 px-3 py-2 text-left text-sm text-gray-700 transition-colors hover:bg-gray-50"
                        >
                          <Plus className="size-4 text-gray-400" />
                          <span>Ajouter un verre</span>
                        </button>
                        {canImportLenses && (
                          <button
                            type="button"
                            role="menuitem"
                            onClick={() => {
                              setIsAddMenuOpen(false);
                              setIsImportOpen(true);
                            }}
                            className="flex w-full items-center gap-2 px-3 py-2 text-left text-sm text-gray-700 transition-colors hover:bg-gray-50"
                          >
                            <Upload className="size-4 text-gray-400" />
                            <span>Ajout multiple</span>
                          </button>
                        )}
                      </div>
                    )}
                  </div>
                </div>
              </header>
              <section className="space-y-3 rounded-xl border border-gray-200 bg-white p-4">
                <div className="flex flex-col justify-between gap-3 lg:flex-row lg:items-center">
                  <div className="flex w-full flex-col gap-1 lg:flex-1">
                    <div className="flex items-center gap-2 w-full">
                      <div className="relative w-full">
                        <Search className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-gray-400" />
                        <input
                          type="text"
                          placeholder="Recherche par Sphère(cylindre)"
                          value={search}
                          onChange={(e) => {
                            setSearch(e.target.value);
                            setDisplayLimit(50);
                          }}
                          className="w-full rounded-lg border border-gray-300 bg-white py-2 pl-9 pr-4 text-sm text-gray-900 outline-none transition focus:border-primary focus:ring-2 focus:ring-primary/10"
                        />
                      </div>
                      <button
                        type="button"
                        aria-label="Afficher les filtres"
                        aria-expanded={isFilterVisible}
                        aria-controls="inventory-filters"
                        onClick={() => setIsFilterVisible((visible) => !visible)}
                        className={`lg:hidden flex items-center justify-center gap-2 shrink-0 rounded-lg border px-3 py-2 text-xs font-medium transition-colors cursor-pointer ${
                          isFilterVisible ||
                          selectedSubCategory !== "Tous" ||
                          selectedStockStatus !== "Tous" ||
                          selectedTreatments !== "Tous"
                            ? "bg-primary/10 border-primary/30 text-primary"
                            : "bg-white border-gray-200 text-gray-600 hover:bg-gray-50"
                        }`}
                      >
                        <ListFilter className="size-4" />
                        <span>Filtres</span>
                      </button>
                      <button
                        type="button"
                        onClick={resetFilters}
                        disabled={!hasActiveFilters}
                        aria-hidden={!hasActiveFilters}
                        title="Réinitialiser les filtres"
                        className={`lg:hidden shrink-0 rounded-lg border border-gray-200 bg-white px-3 py-2 text-xs font-medium text-gray-600 transition-opacity hover:bg-gray-50 ${
                          hasActiveFilters ? "visible opacity-100" : "invisible opacity-0"
                        }`}
                      >
                        <RotateCcw />
                      </button>
                    </div>
                    {hasIncompleteSearch && (
                      <p className="pl-1 text-[11px] text-gray-500">
                        Saisissez une sphère complète (ex. 0.00 ou plan), éventuellement suivie du
                        cylindre entre parenthèses.
                      </p>
                    )}
                  </div>

                  <div
                    id="inventory-filters"
                    className={`${isFilterVisible ? "flex" : "hidden"} lg:flex flex-col sm:flex-row justify-center lg:justify-end items-center gap-3 lg:flex-1`}
                  >
                    <select
                      aria-label="Filtrer par type de verre"
                      name="lens_category"
                      value={selectedSubCategory}
                      onChange={(e) => handleCategoryChange(e.target.value)}
                      className="w-full cursor-pointer rounded-lg border border-gray-300 bg-white px-3 py-2 text-sm font-medium text-gray-700 outline-none focus:border-primary focus:ring-2 focus:ring-primary/10 sm:w-auto"
                    >
                      <option value="Tous">Tous les types de verre</option>
                      <option value="UNIFOCAUX">UNIFOCAUX</option>
                      <option value="PROGRESSIF">PROGRESSIF</option>
                    </select>

                    <select
                      aria-label="Filtrer par état du stock"
                      name="stock_status"
                      value={selectedStockStatus}
                      onChange={(e) => handleStockStatusChange(e.target.value)}
                      className="w-full sm:w-auto px-2.5 py-2 text-xs font-medium rounded-md cursor-pointer outline-primary/45 bg-white text-gray-700 border border-gray-200"
                    >
                      <option value="Tous">Tous les états du stock</option>
                      <option value="ok">En stock</option>
                      <option value="low">Stock faible</option>
                      <option value="out">Rupture de stock</option>
                    </select>

                    <select
                      aria-label="Filtrer par traitement"
                      name="treatments_available"
                      value={selectedTreatments}
                      onChange={(e) => handleTreatmentChange(e.target.value)}
                      className="w-full sm:w-auto px-2.5 py-2 text-xs font-medium rounded-md cursor-pointer outline-primary/45 bg-white text-gray-700 border border-gray-200"
                    >
                      <option value="Tous">Tous les traitements</option>
                      {treatmentCombination
                        .find(
                          (item) =>
                            item.LensType.toLowerCase() === selectedSubCategory.toLowerCase(),
                        )
                        ?.treatments.map((treatment) => (
                          <option value={treatment} key={treatment}>
                            {treatment}
                          </option>
                        ))}
                    </select>
                    <button
                      type="button"
                      onClick={resetFilters}
                      disabled={!hasActiveFilters}
                      aria-hidden={!hasActiveFilters}
                      title="Réinitialiser les filtres"
                      className={`hidden lg:inline-flex shrink-0 items-center justify-center rounded-lg border border-gray-200 bg-white px-3 py-2 text-sm font-medium text-gray-600 transition-opacity hover:bg-gray-50 ${
                        hasActiveFilters ? "visible opacity-100" : "invisible opacity-0"
                      }`}
                    >
                      <RotateCcw size={15} color="#949494" />
                    </button>
                  </div>
                </div>
              </section>
            </div>

            {/* Tableau de l’inventaire */}
            {isLoading ? (
              <div className="w-full h-full flex items-center justify-center flex-1">
                <TableSkeleton />
              </div>
            ) : (
              <DataTable
                headers={lensHeaders}
                data={visibleProducts}
                rowKey="id"
                totalFilteredCount={filteredProducts.length}
                isLoading={isLoading}
                selectedRowKey={selectedLens?.id ?? null}
                onRowClick={(lens) => setSelectedLens(lens)}
                onLoadMore={() => setDisplayLimit((prev) => prev + 50)}
                isInventoryEmpty={products.length === 0}
                emptyState={
                  products.length === 0 ? (
                    <div className="w-full bg-white rounded-xl border border-gray-200 p-12 text-center flex-1">
                      <div className={"flex flex-col items-center justify-center text-center"}>
                        <div className="size-12 rounded-full bg-gray-100 flex items-center justify-center text-gray-400 mb-3">
                          <Warehouse className="size-6" />
                        </div>
                        <h3 className="text-sm font-semibold text-gray-900 mb-1">
                          Votre stock est vide
                        </h3>
                        <p className="text-xs text-gray-500 max-w-md">
                          Ajoutez vos premiers articles pour commencer.
                        </p>
                      </div>
                    </div>
                  ) : undefined
                }
                emptyMessage={
                  <div className="flex flex-col items-center justify-center gap-2 text-gray-500">
                    <div className="size-10 rounded-full bg-gray-100 flex items-center justify-center text-gray-400">
                      <Eye className="size-5" />
                    </div>
                    <p className="text-sm font-medium text-gray-700">
                      Aucun verre ne correspond à votre recherche
                    </p>
                    <p className="text-xs text-gray-400">
                      Modifiez votre filtre SPH/CYL ou sélectionnez une autre catégorie.
                    </p>
                  </div>
                }
              />
            )}

            <LensDetailsDrawer
              lens={selectedLens}
              onClose={() => setSelectedLens(null)}
              onUpdateQuantity={handleUpdateQuantity}
            />

            {/* Add Lens Modal */}
            <AddLensModal
              isOpen={isModalOpen}
              onClose={() => setIsModalOpen(false)}
              onSubmit={handleAddLens}
              // treatments={treatments}
            />

            <ImportLensesModal
              isOpen={isImportOpen}
              onClose={() => setIsImportOpen(false)}
              onSubmit={handleImportLenses}
            />
          </div>
        ) : (
          <div className="flex min-h-[50vh] w-full flex-col items-center justify-center text-center">
            <div className="w-full rounded-xl border border-gray-200 bg-white p-8">
              <div className="mb-4 rounded-full bg-red-50 p-3 text-red-600">
                <AlertTriangle className="size-8" />
              </div>
              <h2 className="mb-1 text-lg font-bold text-gray-900">
                Erreur lors du chargement des verres
              </h2>
              <p className="mx-auto mb-6 max-w-md text-sm text-gray-600">
                {error?.message ||
                  "Impossible de récupérer les données du stock. Veuillez vérifier votre connexion internet et réessayer."}
              </p>
              <button
                onClick={() => reload()}
                className="inline-flex items-center gap-2 rounded-lg bg-primary px-4 py-2 text-sm font-medium text-white shadow-sm transition-colors hover:bg-primary/90"
              >
                <RefreshCw className="size-4" />
                <span>Réessayer</span>
              </button>
            </div>
          </div>
        )}
      </main>
    </>
  );
}
