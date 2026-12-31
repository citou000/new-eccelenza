import { useEffect, useState, useCallback, useRef } from "react";
import { Link, useParams, useNavigate } from "react-router";
import {
  ArrowDownLeft,
  ArrowUpRight,
  RefreshCw,
  Plus,
  Search,
  TrendingUp,
  TrendingDown,
  Layers,
  AlertTriangle,
  User,
  ChevronDown,
  ListFilter,
  Check,
} from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/utils/supabase";
import { fetchStockMovements, createMovementAndUpdateStock } from "@/services/movement.service";
import { fetchLenses } from "@/services/products.services";
import type { StockMovementItem } from "@/types/movement.types";
import type { LensData } from "@/types/lens.types";
import AddMovementModal, { type MovementSubmissionData } from "@/components/AddMovementModal";
import TableSkeleton from "@/components/TableSkeleton";
import { isNetworkError } from "@/utils/authErrors";
import BackButton from "@/components/BackButton.tsx";

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const FILTER_OPTIONS = [
  { id: "Tous", label: "Tous" },
  { id: "IN", label: "Entrées (IN)" },
  { id: "OUT", label: "Sorties (OUT)" },
  { id: "ADJUSTMENT", label: "Ajustements" },
  { id: "ORDER", label: "Commandes sans stock" },
  { id: "BACKORDER", label: "Commandes spéciales" },
] as const;

export default function MovementPage() {
  const navigate = useNavigate();
  const { id: organizationId } = useParams<{ id: string }>();

  const [movements, setMovements] = useState<StockMovementItem[]>([]);
  const [lenses, setLenses] = useState<LensData[]>([]);
  const [search, setSearch] = useState<string>("");
  const [typeFilter, setTypeFilter] = useState<string>("Tous");
  const [isLoading, setIsLoading] = useState<boolean>(true);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [isModalOpen, setIsModalOpen] = useState<boolean>(false);
  const [isFilterMenuOpen, setIsFilterMenuOpen] = useState<boolean>(false);
  const filterMenuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!isFilterMenuOpen) return;

    const closeOnOutsideClick = (event: MouseEvent) => {
      if (!filterMenuRef.current?.contains(event.target as Node)) {
        setIsFilterMenuOpen(false);
      }
    };

    document.addEventListener("mousedown", closeOnOutsideClick);
    return () => document.removeEventListener("mousedown", closeOnOutsideClick);
  }, [isFilterMenuOpen]);

  const loadData = useCallback(async () => {
    if (!organizationId || !UUID_REGEX.test(organizationId)) return;

    setIsLoading(true);
    setErrorMsg(null);

    try {
      const [movementsData, lensesData] = await Promise.all([
        fetchStockMovements(organizationId),
        fetchLenses(organizationId),
      ]);
      setMovements(movementsData);
      setLenses(lensesData);
    } catch (err: any) {
      console.error("Erreur de chargement des mouvements :", err);
      if (isNetworkError(err)) {
        const msg = "Erreur de connexion réseau. Impossible de charger les mouvements.";
        setErrorMsg(msg);
        toast.error(msg);
      } else {
        const msg = err?.message || "Impossible de charger les mouvements de stock.";
        setErrorMsg(msg);
        toast.error(msg);
      }
    } finally {
      setIsLoading(false);
    }
  }, [organizationId]);

  useEffect(() => {
    if (!organizationId || !UUID_REGEX.test(organizationId)) {
      void navigate("/404", { replace: true });
      return;
    }

    void loadData();

    // Abonnement temps réel aux changements de mouvements
    const channel = supabase
      .channel(`public:stock_movements:store_id=eq.${organizationId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "stock_movements",
          filter: `store_id=eq.${organizationId}`,
        },
        () => {
          void loadData();
        },
      )
      .subscribe();

    return () => {
      void supabase.removeChannel(channel);
    };
  }, [organizationId, navigate, loadData]);

  const handleAddMovement = async (data: MovementSubmissionData) => {
    if (!organizationId) return;

    try {
      await createMovementAndUpdateStock({
        storeId: organizationId,
        lensProductId: data.lensProductId,
        movementType: data.movementType,
        quantity: data.quantity,
        reason: data.reason,
      });

      toast.success("Mouvement de stock enregistré avec succès !");
      void loadData();
    } catch (err: any) {
      if (isNetworkError(err)) {
        toast.error("Erreur de connexion réseau. Impossible d'enregistrer le mouvement.");
      } else {
        toast.error(err?.message || "Échec de l'enregistrement du mouvement.");
      }
      throw err;
    }
  };

  const formatDiopter = (val?: number | null) => {
    if (val === undefined || val === null) return "0.00";
    return val > 0 ? `+${val.toFixed(2)}` : val.toFixed(2);
  };

  const formatDate = (isoString?: string) => {
    if (!isoString) return "-";
    try {
      const d = new Date(isoString);
      return new Intl.DateTimeFormat("fr-FR", {
        day: "2-digit",
        month: "short",
        year: "numeric",
        hour: "2-digit",
        minute: "2-digit",
      }).format(d);
    } catch {
      return isoString;
    }
  };

  // Filtrage
  const filteredMovements = movements.filter((mov) => {
    const term = search.trim().toLowerCase();
    const lens = mov.lens_product;
    const operator = mov.profiles?.full_name?.toLowerCase() || "";
    const lensType = lens?.type_of_lens?.toLowerCase() || "";
    const sphereText = lens?.sphere !== undefined ? formatDiopter(lens.sphere) : "";
    const cylText = lens?.cylinder !== undefined ? formatDiopter(lens.cylinder) : "";

    const matchesSearch =
      term === "" ||
      operator.includes(term) ||
      lensType.includes(term) ||
      sphereText.includes(term) ||
      cylText.includes(term) ||
      mov.reason.toLowerCase().includes(term) ||
      (mov.store?.name ?? "").toLowerCase().includes(term) ||
      (mov.order?.customer_name ?? "").toLowerCase().includes(term) ||
      (mov.order?.reference ?? "").toLowerCase().includes(term);

    const matchesType =
      typeFilter === "Tous" ||
      (typeFilter === "IN" && mov.movement_type === "IN") ||
      (typeFilter === "OUT" && mov.movement_type === "OUT") ||
      (typeFilter === "ADJUSTMENT" && mov.movement_type === "ADJUSTMENT") ||
      (typeFilter === "ORDER" && mov.movement_type === "ORDER") ||
      (typeFilter === "BACKORDER" && mov.movement_type === "BACKORDER");

    return matchesSearch && matchesType;
  });

  // KPI counts
  const totalIn = movements
    .filter((m) => m.movement_type === "IN")
    .reduce((acc, m) => acc + m.quantity, 0);
  const totalOut = movements
    .filter((m) => m.movement_type === "OUT")
    .reduce((acc, m) => acc + m.quantity, 0);
  const totalAdjustments = movements.filter((m) => m.movement_type === "ADJUSTMENT").length;

  return (
    <>
      <main className="mx-auto w-full min-w-0 space-y-6 px-4 py-6 sm:px-6 lg:w-[80%] lg:px-0 lg:py-8">
        <BackButton to={`/store/${organizationId}/inventory`} />
        {/* En-tête */}
        <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-4">
          <div>
            <h1 className="text-xl sm:text-2xl font-bold text-gray-900 tracking-tight">
              Mouvements de Stock
            </h1>
            <p className="text-xs sm:text-sm text-gray-500 mt-1">
              Historique et traçabilité complète des entrées, sorties et ajustements de verres.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {organizationId && (
              <Link
                to={`/store/${organizationId}/inventory`}
                className="inline-flex items-center rounded-lg border border-gray-300 bg-white px-3 py-2 text-xs font-medium text-gray-700 transition-colors hover:bg-gray-50 sm:px-4 sm:text-sm"
              >
                Retour au stock
              </Link>
            )}
            <button
              type="button"
              onClick={() => setIsModalOpen(true)}
              className="flex items-center gap-2 rounded-lg bg-primary px-3 py-2 text-xs font-medium text-white shadow-sm transition-colors hover:bg-primary/90 sm:px-4 sm:text-sm"
            >
              <Plus className="size-4" />
              <span>Ajuster le stock</span>
            </button>
          </div>
        </div>

        {/* Cartes KPI Mouvements */}
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3 sm:gap-4">
          <div className="bg-white p-4 rounded-xl border border-gray-200 shadow-xs flex flex-col justify-between">
            <div className="flex items-center justify-between text-gray-500">
              <span className="text-xs font-semibold uppercase tracking-wider">Total Actions</span>
              <Layers className="size-4 text-gray-400" />
            </div>
            <div className="mt-3">
              <span className="text-2xl font-bold font-mono text-gray-900">{movements.length}</span>
              <p className="text-[11px] text-gray-400 mt-0.5">mouvements répertoriés</p>
            </div>
          </div>

          <div className="bg-white p-4 rounded-xl border border-gray-200 shadow-xs flex flex-col justify-between">
            <div className="flex items-center justify-between text-emerald-600">
              <span className="text-xs font-semibold uppercase tracking-wider">Entrées (IN)</span>
              <TrendingUp className="size-4 text-emerald-600" />
            </div>
            <div className="mt-3">
              <span className="text-2xl font-bold font-mono text-emerald-600">+{totalIn}</span>
              <p className="text-[11px] text-gray-400 mt-0.5">unités ajoutées au stock</p>
            </div>
          </div>

          <div className="bg-white p-4 rounded-xl border border-gray-200 shadow-xs flex flex-col justify-between">
            <div className="flex items-center justify-between text-rose-600">
              <span className="text-xs font-semibold uppercase tracking-wider">Sorties (OUT)</span>
              <TrendingDown className="size-4 text-rose-600" />
            </div>
            <div className="mt-3">
              <span className="text-2xl font-bold font-mono text-rose-600">-{totalOut}</span>
              <p className="text-[11px] text-gray-400 mt-0.5">unités déstockées / vendues</p>
            </div>
          </div>

          <div className="bg-white p-4 rounded-xl border border-gray-200 shadow-xs flex flex-col justify-between">
            <div className="flex items-center justify-between text-blue-600">
              <span className="text-xs font-semibold uppercase tracking-wider">Ajustements</span>
              <RefreshCw className="size-4 text-blue-600" />
            </div>
            <div className="mt-3">
              <span className="text-2xl font-bold font-mono text-blue-600">{totalAdjustments}</span>
              <p className="text-[11px] text-gray-400 mt-0.5">recalibrages d'inventaire</p>
            </div>
          </div>
        </div>

        {/* Barre de Recherche et Filtres */}
        <div className="flex flex-col sm:flex-row gap-3 justify-between items-center">
          <div className="relative w-full sm:w-80 lg:w-96">
            <Search className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-gray-400" />
            <input
              type="text"
              placeholder="Rechercher par opérateur, verre ou dioptrie..."
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              className="w-full pl-9 pr-4 py-2 text-xs bg-white border border-gray-200 focus:outline-none focus:border-primary/70 rounded-lg text-gray-900 shadow-xs"
            />
          </div>

          <div className="relative w-full sm:w-auto" ref={filterMenuRef}>
            <button
              type="button"
              onClick={() => setIsFilterMenuOpen((prev) => !prev)}
              aria-haspopup="menu"
              aria-expanded={isFilterMenuOpen}
              className={`flex w-full items-center justify-between gap-2 rounded-lg border px-3 py-2 text-xs font-medium transition-colors cursor-pointer sm:w-auto ${
                typeFilter === "Tous"
                  ? "border-gray-200 bg-white text-gray-600 hover:bg-gray-50"
                  : "border-primary/30 bg-primary/10 text-primary"
              }`}
            >
              <span className="flex items-center gap-2">
                <ListFilter className="size-4 shrink-0" />
                <span>
                  {FILTER_OPTIONS.find((option) => option.id === typeFilter)?.label ?? "Tous"}
                </span>
              </span>
              <ChevronDown
                className={`size-4 shrink-0 transition-transform ${
                  isFilterMenuOpen ? "rotate-180" : ""
                }`}
              />
            </button>

            {isFilterMenuOpen && (
              <div
                role="menu"
                className="absolute right-0 z-30 mt-1 w-full min-w-48 rounded-xl border border-gray-200 bg-white p-1.5 shadow-lg sm:w-56"
              >
                {FILTER_OPTIONS.map((option) => (
                  <button
                    key={option.id}
                    type="button"
                    role="menuitem"
                    onClick={() => {
                      setTypeFilter(option.id);
                      setIsFilterMenuOpen(false);
                    }}
                    className={`flex w-full items-center justify-between gap-2 rounded-lg px-3 py-2 text-left text-xs transition-colors cursor-pointer ${
                      typeFilter === option.id
                        ? "bg-primary/10 font-semibold text-primary"
                        : "text-gray-700 hover:bg-gray-50"
                    }`}
                  >
                    <span>{option.label}</span>
                    {typeFilter === option.id && <Check className="size-3.5 shrink-0" />}
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>

        {/* Tableau des mouvements */}
        {isLoading ? (
          <div className="bg-white p-6 rounded-xl border border-gray-200">
            <TableSkeleton />
          </div>
        ) : errorMsg ? (
          <div className="p-8 bg-white border border-gray-200 rounded-xl text-center flex flex-col items-center justify-center">
            <div className="p-3 bg-red-50 text-red-600 rounded-lg mb-3">
              <AlertTriangle className="size-6" />
            </div>
            <h3 className="text-sm font-semibold text-gray-900 mb-1">
              Erreur lors du chargement des mouvements
            </h3>
            <p className="text-xs text-gray-500 max-w-md mb-4">{errorMsg}</p>
            <button
              onClick={() => void loadData()}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 bg-gray-900 hover:bg-black text-white text-xs font-medium rounded-lg transition-colors cursor-pointer"
            >
              <RefreshCw className="size-3.5" />
              <span>Réessayer</span>
            </button>
          </div>
        ) : (
          <div className="bg-white rounded-xl border border-gray-300 shadow-xs flex flex-col overflow-hidden">
            <div className="w-full overflow-x-auto">
              <table className="w-full text-left text-sm border-collapse">
                <thead>
                  <tr className="border-b border-gray-200 text-gray-500 font-semibold text-xs uppercase tracking-wider">
                    <th className="sticky top-0 z-10 bg-gray-50 py-3 px-4">Date & Heure</th>
                    <th className="sticky top-0 z-10 bg-gray-50 py-3 px-4">Type</th>
                    <th className="sticky top-0 z-10 bg-gray-50 py-3 px-4">Produit concerné</th>
                    <th className="sticky top-0 z-10 bg-gray-50 py-3 px-4">Quantité</th>
                    <th className="sticky top-0 z-10 bg-gray-50 py-3 px-4">Opérateur</th>
                    <th className="sticky top-0 z-10 bg-gray-50 py-3 px-4">Magasin / Motif</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-gray-100">
                  {filteredMovements.length > 0 ? (
                    filteredMovements.map((mov) => {
                      const lens = mov.lens_product;
                      return (
                        <tr key={mov.id} className="group transition-colors hover:bg-gray-50">
                          {/* Date & Heure */}
                          <td className="py-3.5 px-4 font-mono text-xs text-gray-500 whitespace-nowrap">
                            {formatDate(mov.created_at)}
                          </td>

                          {/* Type */}
                          <td className="py-3.5 px-4 whitespace-nowrap">
                            {mov.movement_type === "IN" && (
                              <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-semibold bg-emerald-50 text-emerald-700 border border-emerald-200">
                                <ArrowDownLeft className="size-3.5" />
                                <span>Entrée</span>
                              </span>
                            )}
                            {(mov.movement_type === "ORDER" ||
                              mov.movement_type === "BACKORDER") && (
                              <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-semibold bg-violet-50 text-violet-700 border border-violet-200">
                                <RefreshCw className="size-3.5" />
                                <span>
                                  {mov.movement_type === "BACKORDER"
                                    ? "Commande spéciale"
                                    : "Commande sans stock"}
                                </span>
                              </span>
                            )}
                            {mov.movement_type === "OUT" && (
                              <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-semibold bg-rose-50 text-rose-700 border border-rose-200">
                                <ArrowUpRight className="size-3.5" />
                                <span>Sortie</span>
                              </span>
                            )}
                            {mov.movement_type === "ADJUSTMENT" && (
                              <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-semibold bg-blue-50 text-blue-700 border border-blue-200">
                                <RefreshCw className="size-3.5" />
                                <span>Ajustement</span>
                              </span>
                            )}
                          </td>

                          {/* Produit concerné */}
                          <td className="py-3.5 px-4">
                            {lens ? (
                              <div className="flex flex-col">
                                <div className="flex items-center gap-2">
                                  <span className="font-semibold text-xs text-gray-900">
                                    {lens.type_of_lens}
                                  </span>
                                  <span className="text-[11px] text-gray-400 font-mono">
                                    ({lens.side_of_eye})
                                  </span>
                                </div>
                                <span className="font-mono text-xs text-gray-600">
                                  SPH: {formatDiopter(lens.sphere)} / CYL:{" "}
                                  {formatDiopter(lens.cylinder)}
                                </span>
                              </div>
                            ) : (
                              <div className="flex flex-col">
                                <span className="text-xs text-gray-600">
                                  {mov.movement_type === "BACKORDER"
                                    ? "Verre hors catalogue"
                                    : mov.movement_type === "ORDER"
                                      ? "Commande sans déstockage"
                                      : "Verre non spécifié"}
                                </span>
                                {mov.order && (
                                  <span className="text-[11px] text-gray-500">
                                    {mov.order.reference?.trim() || mov.order.customer_name}
                                  </span>
                                )}
                              </div>
                            )}
                          </td>

                          {/* Quantité */}
                          <td className="py-3.5 px-4 whitespace-nowrap font-mono font-bold text-xs">
                            {mov.movement_type === "IN" && (
                              <span className="text-emerald-600">+{mov.quantity} pcs</span>
                            )}
                            {mov.movement_type === "OUT" && (
                              <span className="text-rose-600">-{mov.quantity} pcs</span>
                            )}
                            {mov.movement_type === "ADJUSTMENT" && (
                              <span className="text-blue-600">{mov.quantity} pcs</span>
                            )}
                            {(mov.movement_type === "ORDER" ||
                              mov.movement_type === "BACKORDER") && (
                              <span className="flex flex-col text-violet-700">
                                <span>{mov.quantity} paire(s)</span>
                                <span className="text-[10px] font-normal">sans déstockage</span>
                              </span>
                            )}
                          </td>

                          {/* Opérateur */}
                          <td className="py-3.5 px-4 whitespace-nowrap">
                            <div className="flex items-center gap-2">
                              <div className="size-6 rounded-full bg-gray-100 text-gray-600 flex items-center justify-center font-bold text-[10px]">
                                {mov.profiles?.full_name ? (
                                  mov.profiles.full_name.charAt(0).toUpperCase()
                                ) : (
                                  <User className="size-3" />
                                )}
                              </div>
                              <span className="text-xs text-gray-800 font-medium">
                                {mov.profiles?.full_name || "Système / Admin"}
                              </span>
                            </div>
                          </td>

                          <td className="py-3.5 px-4 min-w-48">
                            <div className="flex flex-col gap-1">
                              <span className="text-xs font-medium text-gray-800">
                                {mov.store?.name ?? "Magasin inconnu"}
                              </span>
                              <span className="text-[11px] text-gray-500 whitespace-normal">
                                {mov.reason}
                              </span>
                            </div>
                          </td>
                        </tr>
                      );
                    })
                  ) : (
                    <tr>
                      <td colSpan={6} className="py-12 text-center text-xs text-gray-500">
                        Aucun mouvement de stock ne correspond aux critères de recherche.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </div>
        )}

        {/* Modal d'ajout de mouvement */}
        <AddMovementModal
          isOpen={isModalOpen}
          onClose={() => setIsModalOpen(false)}
          onSubmit={handleAddMovement}
          products={lenses}
          defaultMovementType="ADJUSTMENT"
        />
      </main>
    </>
  );
}
