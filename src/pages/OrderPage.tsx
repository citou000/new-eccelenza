import { useEffect, useState, useCallback, useRef } from "react";
import {
  Search,
  Eye,
  CheckCircle2,
  Clock,
  ChevronDown,
  ChevronRight,
  Package,
  AlertTriangle,
  RefreshCw,
  Plus,
} from "lucide-react";
import { useNavigate, useParams, useSearchParams } from "react-router";
import { toast, Toaster } from "sonner";
import {
  fetchOrderById,
  fetchOrderCount,
  fetchOrdersPage,
  placeClientOrder,
  type ClientOrderItemInput,
} from "@/services/order.service";
import { completeOrderDelivery, startOrderProcessing } from "@/services/orderProcessing.service";
import { useTreatments } from "@/hooks/useTreatments";
import type { OrderData, OrderStatus } from "@/types/order.types";
import { useOrderRealtime } from "@/hooks/useOrderRealtime";
import {
  formatOrderQuantity,
  formatRefractionIndex,
  getOrderComposition,
  getOrderCompositionLabel,
  getLensTypeLabel,
  mergeOrderSnapshot,
} from "@/utils/orderData";
import { formatOrderTimeAgo } from "@/utils/orderDates";
import OrderDetailsDrawer from "@/components/OrderDetailsDrawer";
import LoadingSpinner from "@/components/LoadingSpinner";
import TableSkeleton from "@/components/TableSkeleton";
import { isNetworkError } from "@/utils/authErrors";
import { useWorkspace } from "@/hooks/useWorkspace";
import { canAccessWorkspacePermission } from "@/utils/workspacePermissions";
import ClientOrderForm from "@/features/orders/ClientOrderForm";
import BackButton from "@/components/BackButton.tsx";

const PAGE_SIZE = 50;
const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ORDER_STATUS_LABELS: Record<OrderStatus, string> = {
  pending: "En attente",
  processing: "En traitement",
  delivered: "Livré",
  cancelled: "Annulé",
};

export default function OrderPage() {
  const navigate = useNavigate();
  const access = useWorkspace();
  const workspaceId = access.kind === "store" ? access.store.id : access.client.id;
  const isClientView = access.kind === "client";
  const { treatments: treatmentCatalog } = useTreatments();
  const { id: organizationId } = useParams<{ id: string }>();
  const [searchParams, setSearchParams] = useSearchParams();

  const [orders, setOrders] = useState<OrderData[]>([]);
  const [totalOrderCount, setTotalOrderCount] = useState(0);
  const [unseenOrderIds, setUnseenOrderIds] = useState<Set<string>>(new Set());
  const [search, setSearch] = useState<string>("");
  const [statusFilter, setStatusFilter] = useState<string>("Tous");
  const [displayLimit, setDisplayLimit] = useState<number>(PAGE_SIZE);
  const [hasMore, setHasMore] = useState<boolean>(false);
  const [loadingMore, setLoadingMore] = useState<boolean>(false);
  const [loading, setLoading] = useState<boolean>(true);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [selectedOrder, setSelectedOrder] = useState<OrderData | null>(null);
  const [processingAvailable, setProcessingAvailable] = useState(true);
  const [startingProcessingId, setStartingProcessingId] = useState<string | null>(null);
  const [clientOrderFormOpen, setClientOrderFormOpen] = useState(false);
  const [submittingClientOrder, setSubmittingClientOrder] = useState(false);
  const loadedLimitRef = useRef<number>(PAGE_SIZE);
  const requestIdRef = useRef<number>(0);
  const ordersRef = useRef<OrderData[]>([]);
  const unseenOrderIdsRef = useRef(new Set<string>());
  const notifiedOrderIdsRef = useRef(new Set<string>());
  const currentOrganizationIdRef = useRef(organizationId);
  currentOrganizationIdRef.current = organizationId;

  const updateOrderList = useCallback((update: (current: OrderData[]) => OrderData[]) => {
    const updatedOrders = update(ordersRef.current);
    ordersRef.current = updatedOrders;
    setOrders(updatedOrders);
  }, []);

  const markOrderAsSeen = useCallback((orderId: string) => {
    if (!unseenOrderIdsRef.current.has(orderId)) return;

    const nextUnseenIds = new Set(unseenOrderIdsRef.current);
    nextUnseenIds.delete(orderId);
    unseenOrderIdsRef.current = nextUnseenIds;
    setUnseenOrderIds(nextUnseenIds);
  }, []);

  const openOrder = useCallback(
      (order: OrderData) => {
        markOrderAsSeen(order.id);
        setSelectedOrder(order);
      },
      [markOrderAsSeen],
  );

  const applyRefreshedOrder = useCallback(
      (order: OrderData) => {
        const mergedOrders = mergeOrderSnapshot(ordersRef.current, [order]);
        const mergedOrder = mergedOrders.find((item) => item.id === order.id) ?? order;
        updateOrderList(() => mergedOrders);
        setSelectedOrder((current) => (current?.id === order.id ? mergedOrder : current));
        return mergedOrder;
      },
      [updateOrderList],
  );

  const fetchOrder = useCallback(
      async (limit = PAGE_SIZE, showLoading = false, quiet = false) => {
        if (!organizationId || !UUID_REGEX.test(organizationId)) return;

        const requestId = ++requestIdRef.current;
        if (showLoading && limit === PAGE_SIZE) setLoading(true);
        if (!quiet) {
          setLoadingMore(limit > PAGE_SIZE);
          setErrorMessage(null);
        }

        try {
          const requestedLimit = Math.max(limit, PAGE_SIZE);
          const pageCount = Math.ceil(requestedLimit / PAGE_SIZE);
          const pages = await Promise.all(
              Array.from({ length: pageCount }, (_, pageIndex) =>
                  fetchOrdersPage(organizationId, {
                    offset: pageIndex * PAGE_SIZE,
                    limit: PAGE_SIZE,
                    exactCount: pageIndex === 0,
                  }),
              ),
          );

          const firstPage = pages[0];
          if (!firstPage) throw new Error("Unable to load orders.");
          if (firstPage.count === null) {
            throw new Error("Unable to determine the total number of orders.");
          }
          if (requestId !== requestIdRef.current) return;

          const formattedOrders = pages.flatMap((page) => page.orders).slice(0, requestedLimit);
          const mergedOrders = mergeOrderSnapshot(ordersRef.current, formattedOrders, quiet);

          updateOrderList(() => mergedOrders);
          setSelectedOrder((current) =>
              current ? (mergedOrders.find((order) => order.id === current.id) ?? current) : null,
          );
          setTotalOrderCount(firstPage.count);
          setProcessingAvailable(firstPage.processingAvailable);
          setHasMore(firstPage.count > mergedOrders.length);
          loadedLimitRef.current = mergedOrders.length;
        } catch (err: any) {
          if (requestId !== requestIdRef.current) return;
          console.error("Error loading orders:", err);
          if (isNetworkError(err)) {
            const msg = "Erreur de connexion réseau. Impossible de charger les commandes.";
            if (quiet) {
              toast.error("Impossible de resynchroniser les commandes.", {
                id: "orders-resync-error",
              });
            } else {
              setErrorMessage(msg);
              toast.error(msg);
            }
          } else {
            const msg = err?.message || "Erreur lors du chargement des commandes.";
            if (quiet) {
              toast.error("Impossible de resynchroniser les commandes.", {
                id: "orders-resync-error",
              });
            } else {
              setErrorMessage(msg);
              toast.error("Impossible de charger les commandes.");
            }
          }
        } finally {
          if (requestId === requestIdRef.current) {
            setLoading(false);
            if (!quiet) setLoadingMore(false);
          }
        }
      },
      [organizationId, updateOrderList],
  );

  useEffect(() => {
    if (!organizationId || !UUID_REGEX.test(organizationId)) {
      void navigate("/404", { replace: true });
      return;
    }

    ordersRef.current = [];
    setOrders([]);
    setTotalOrderCount(0);
    unseenOrderIdsRef.current = new Set();
    notifiedOrderIdsRef.current = new Set();
    setUnseenOrderIds(new Set());
    setSelectedOrder(null);
    setProcessingAvailable(true);
    loadedLimitRef.current = PAGE_SIZE;
    setDisplayLimit(PAGE_SIZE);
    void fetchOrder(PAGE_SIZE, true);
  }, [organizationId, navigate, fetchOrder]);

  useEffect(() => {
    const requestedOrderId = searchParams.get("orderId");
    const requestedOrder = orders.find((order) => order.id === requestedOrderId);
    if (!requestedOrder) return;

    openOrder(requestedOrder);
    const nextSearchParams = new URLSearchParams(searchParams);
    nextSearchParams.delete("orderId");
    setSearchParams(nextSearchParams, { replace: true });
  }, [openOrder, orders, searchParams, setSearchParams]);

  const handleRealtimeOrderEvent = useCallback(
      async (event: "INSERT" | "UPDATE", orderId: string) => {
        if (!organizationId) return;
        if (event === "INSERT") {
          if (notifiedOrderIdsRef.current.has(orderId)) return;
          notifiedOrderIdsRef.current.add(orderId);
        }

        try {
          const order = await fetchOrderById(organizationId, orderId);
          if (currentOrganizationIdRef.current !== organizationId) return;
          if (!order) {
            if (event === "INSERT") notifiedOrderIdsRef.current.delete(orderId);
            return;
          }

          const wasLoaded = ordersRef.current.some((loadedOrder) => loadedOrder.id === orderId);
          const refreshedOrder = applyRefreshedOrder(order);

          if (!wasLoaded) {
            loadedLimitRef.current += 1;
            setDisplayLimit((current) => current + 1);
          }

          if (event === "INSERT") {
            const nextUnseenIds = new Set(unseenOrderIdsRef.current);
            nextUnseenIds.add(orderId);
            unseenOrderIdsRef.current = nextUnseenIds;
            setUnseenOrderIds(nextUnseenIds);

            const reference = order.reference ?? `#${order.id.slice(0, 8)}`;
            toast("Nouvelle commande reçue", {
              id: `new-orders-${organizationId}`,
              description: [reference, order.clientName].filter(Boolean).join(" · "),
              action: {
                label: "Ouvrir",
                onClick: () => openOrder(refreshedOrder),
              },
            });

            try {
              setTotalOrderCount(await fetchOrderCount(organizationId));
            } catch (error) {
              console.error("Unable to refresh the order count:", error);
              toast.error("La commande est reçue, mais le compteur n'a pas pu être actualisé.");
            }
          }
        } catch (error) {
          if (event === "INSERT") notifiedOrderIdsRef.current.delete(orderId);
          console.error("Unable to synchronize an order from Realtime:", error);
          toast.error("Impossible d'actualiser une commande reçue.");
        }
      },
      [applyRefreshedOrder, openOrder, organizationId],
  );

  const handleRealtimeReconnect = useCallback(() => {
    void fetchOrder(Math.max(loadedLimitRef.current, PAGE_SIZE), false, true);
  }, [fetchOrder]);

  const realtimeStatus = useOrderRealtime(
      organizationId,
      handleRealtimeOrderEvent,
      handleRealtimeReconnect,
  );

  const handleUpdateStatus = async (orderId: string) => {
    try {
      await completeOrderDelivery(orderId);
      if (organizationId) {
        const latestOrder = await fetchOrderById(organizationId, orderId);
        if (latestOrder) applyRefreshedOrder(latestOrder);
      }
      toast.success("La commande est marquée comme livrée.");
    } catch (err: unknown) {
      console.error("Erreur lors de la livraison de la commande :", err);
      if (isNetworkError(err)) {
        toast.error("Erreur réseau. Le statut de la commande n'a pas été modifié.");
      } else {
        toast.error(err instanceof Error ? err.message : "Échec de la livraison de la commande.");
      }
    }
  };

  const handleCreateClientOrder = async (input: {
    reference: string;
    customerName: string;
    customerPhone: string;
    item: ClientOrderItemInput;
  }) => {
    setSubmittingClientOrder(true);
    try {
      await placeClientOrder({
        clientId: workspaceId,
        reference: input.reference || null,
        customerName: input.customerName || null,
        customerPhone: input.customerPhone || null,
        items: [input.item],
      });
      setClientOrderFormOpen(false);
      toast.success("La commande a été transmise à votre magasin responsable.");
      await fetchOrder(Math.max(loadedLimitRef.current, PAGE_SIZE), false, true);
    } catch (error: unknown) {
      console.error("Client order creation failed:", error);
      toast.error(error instanceof Error ? error.message : "Impossible d'envoyer la commande.");
    } finally {
      setSubmittingClientOrder(false);
    }
  };

  const handleStartProcessing = useCallback(
      async (orderId: string) => {
        if (!organizationId) return;
        if (!processingAvailable) {
          toast.error("La migration nécessaire au traitement des commandes n'est pas déployée.");
          return;
        }
        setStartingProcessingId(orderId);

        try {
          await startOrderProcessing(orderId);
          const latestOrder = await fetchOrderById(organizationId, orderId);
          if (latestOrder) applyRefreshedOrder(latestOrder);
          toast.success("Traitement commencé. La commande est en cours de traitement.");
        } catch (error: unknown) {
          console.error("Unable to start processing the order:", error);
          toast.error(
              isNetworkError(error)
                  ? "Erreur réseau. Le traitement n'a pas été démarré."
                  : error instanceof Error
                      ? error.message
                      : "Impossible de démarrer le traitement de cette commande.",
          );
        } finally {
          setStartingProcessingId(null);
        }
      },
      [applyRefreshedOrder, organizationId, processingAvailable],
  );

  // Filtrage des commandes
  const filteredOrders = orders.filter((ord) => {
    const term = search.trim().toLowerCase();
    const matchesSearch =
        term === "" ||
        ord.clientName.toLowerCase().includes(term) ||
        ord.storeName.toLowerCase().includes(term) ||
        ord.customerName.toLowerCase().includes(term) ||
        (ord.customerPhone && ord.customerPhone.toLowerCase().includes(term)) ||
        ord.lensType?.toLowerCase().includes(term) ||
        ord.lensDesign?.toLowerCase().includes(term) ||
        ord.reference?.toLowerCase().includes(term) ||
        ord.treatments.some((treatment) => treatment.toLowerCase().includes(term));

    const matchesStatus =
        statusFilter === "Tous" ||
        (statusFilter === "En attente" && ord.status === "pending") ||
        (statusFilter === "En traitement" && ord.status === "processing") ||
        (statusFilter === "Livrés" && ord.status === "delivered") ||
        (statusFilter === "Annulées" && ord.status === "cancelled");

    return matchesSearch && matchesStatus;
  });

  const visibleOrders = filteredOrders.slice(0, displayLimit);
  const formatDiopter = (val: number | null) => {
    if (val === null) return "—";
    return val > 0 ? `+${val.toFixed(2)}` : val.toFixed(2);
  };

  const getEyeSideLabel = (side: string | null) => {
    switch (side) {
      case "RIGHT":
        return "OD";
      case "LEFT":
        return "OG";
      case "UNIVERSAL":
        return "OE";
      case undefined:
      case null:
        return "Côté non renseigné";
      default:
        return side;
    }
  };
  const latestUnseenOrder = [...orders].reverse().find((order) => unseenOrderIds.has(order.id));

  return (
      <>
        <Toaster position="top-center" />
        <main className="mx-auto w-full min-w-0 space-y-6 px-4 py-6 text-gray-900 sm:px-6 lg:w-[70%] lg:px-0 lg:py-8">
          {!isClientView && <BackButton to={`/store/${organizationId}`} />}

          <div className="flex h-full min-h-0 w-full min-w-0 flex-col gap-6">
            {/* Header */}
            <header className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
              <div>
                <h1 className="text-2xl font-semibold text-gray-900">
                  {isClientView ? "Mes commandes" : "Vue d’ensemble des commandes"}
                </h1>
                <p className="mt-1 text-sm text-gray-500">
                  {isClientView
                      ? "Passez vos commandes de verres et suivez leur avancement en temps réel."
                      : "Suivi des commandes de verres et mise à jour des livraisons."}
                </p>
              </div>
              <div className="flex flex-wrap items-center gap-x-3 gap-y-2 text-xs">
                {access.kind === "client" && access.isClientOwner && (
                    <button
                        type="button"
                        onClick={() => setClientOrderFormOpen(true)}
                        className="inline-flex shrink-0 items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-primary/90 cursor-pointer"
                    >
                      <Plus className="size-4" />
                      Nouvelle commande
                    </button>
                )}
                <span className="text-gray-500">
                {totalOrderCount} commande{totalOrderCount === 1 ? "" : "s"}
              </span>
                {unseenOrderIds.size > 0 && (
                    <button
                        type="button"
                        onClick={() => latestUnseenOrder && openOrder(latestUnseenOrder)}
                        disabled={!latestUnseenOrder}
                        className="font-semibold text-primary hover:underline disabled:no-underline cursor-pointer"
                    >
                      {unseenOrderIds.size} nouvelle{unseenOrderIds.size === 1 ? "" : "s"} non consultée
                      {unseenOrderIds.size === 1 ? "" : "s"}
                    </button>
                )}
                {realtimeStatus !== "connected" && (
                    <span
                        role="status"
                        aria-live="polite"
                        className={realtimeStatus === "disconnected" ? "text-amber-700" : "text-gray-500"}
                    >
                  {realtimeStatus === "disconnected"
                      ? "Connexion temps réel interrompue — reconnexion en cours"
                      : "Connexion temps réel..."}
                </span>
                )}
              </div>
            </header>

            {/* Barre de recherche et Filtres */}
            <div className="flex flex-col sm:flex-row gap-3 justify-between items-center">
              <div className="relative w-full sm:w-80 lg:w-96">
                <Search className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-gray-400" />
                <input
                    type="text"
                    placeholder={
                      isClientView
                          ? "Rechercher par patient, référence, téléphone ou verre..."
                          : "Rechercher par client, téléphone ou type de verre..."
                    }
                    value={search}
                    onChange={(e) => {
                      setSearch(e.target.value);
                      setDisplayLimit(50);
                    }}
                    className="w-full pl-9 pr-4 py-2 text-xs bg-white border border-gray-200 focus:outline-none focus:border-primary/70 rounded-lg text-gray-900 shadow-xs"
                />
              </div>

              <div className="flex gap-1.5 w-full sm:w-auto overflow-x-auto pb-1 sm:pb-0">
                {["Tous", "En attente", "En traitement", "Livrés", "Annulées"].map((status) => (
                    <button
                        key={status}
                        onClick={() => {
                          setStatusFilter(status);
                          setDisplayLimit(50);
                        }}
                        className={`px-2.5 py-1 text-xs font-medium rounded-md whitespace-nowrap transition-colors cursor-pointer ${
                            statusFilter === status
                                ? "bg-primary/10 text-primary font-semibold border border-primary/20"
                                : "bg-white text-gray-600 hover:bg-gray-100 border border-gray-200"
                        }`}
                    >
                      {status}
                    </button>
                ))}
              </div>
            </div>

            {/* Content Table / Loader */}
            {loading ? (
                <div className="w-full flex-1">
                  <div className="text-xs text-gray-500 hidden">
                    <LoadingSpinner />
                  </div>
                  <TableSkeleton rows={8} />
                </div>
            ) : errorMessage ? (
                <div className="p-8 bg-white border border-gray-200 rounded-xl text-center flex flex-col items-center justify-center my-6">
                  <div className="p-3 bg-red-50 text-red-600 rounded-lg mb-3">
                    <AlertTriangle className="size-6" />
                  </div>
                  <h3 className="text-sm font-semibold text-gray-900 mb-1">
                    Erreur lors du chargement des commandes
                  </h3>
                  <p className="text-xs text-gray-500 max-w-md mb-4">{errorMessage}</p>
                  <button
                      onClick={() => void fetchOrder(displayLimit, true)}
                      className="inline-flex items-center gap-1.5 px-3 py-1.5 bg-gray-900 hover:bg-black text-white text-xs font-medium rounded-lg transition-colors cursor-pointer"
                  >
                    <RefreshCw className="size-3.5" />
                    <span>Réessayer</span>
                  </button>
                </div>
            ) : totalOrderCount === 0 ? (
                <section className="flex flex-col items-center justify-center rounded-xl border border-gray-200 bg-white px-6 py-12 text-center">
                  <div className="mb-3 flex size-12 items-center justify-center rounded-full bg-gray-100 text-gray-400">
                    <Package className="size-6" aria-hidden="true" />
                  </div>
                  <h2 className="text-sm font-semibold text-gray-900">
                    Aucune commande pour le moment
                  </h2>
                  <p className="mt-1 text-xs text-gray-500">
                    {isClientView
                        ? "Cliquez sur « Nouvelle commande » pour transmettre votre première commande de verres."
                        : "Les commandes de ce magasin apparaîtront ici."}
                  </p>
                </section>
            ) : (
                <section className="bg-white rounded-xl border border-gray-200 flex-1 min-h-0 w-full overflow-hidden flex flex-col">
                  <div className="border-b border-gray-100 px-4 py-3 text-sm font-medium text-gray-900">
                    Commandes ({filteredOrders.length})
                  </div>
                  <div className="flex-1 min-h-0 overflow-auto">
                    <table className="w-full table-fixed text-left text-sm border-collapse">
                      <thead>
                      <tr className="border-b border-gray-200 text-gray-500 font-semibold text-xs uppercase tracking-wider">
                        <th className="sticky top-0 z-10 w-[38%] bg-gray-50 py-3 px-2 sm:w-[27%] md:w-[18%] lg:w-[15%] xl:w-[14%] sm:px-4">
                          Patient
                        </th>
                        <th className="sticky top-0 z-10 hidden bg-gray-50 py-3 px-4 lg:table-cell">
                          Type de Verre
                        </th>
                        <th className="sticky top-0 z-10 hidden bg-gray-50 py-3 px-4 xl:table-cell">
                          Indice
                        </th>
                        <th className="sticky top-0 z-10 w-[62%] bg-gray-50 py-3 px-2 sm:w-[53%] md:w-[42%] lg:w-[35%] xl:w-[32%] sm:px-4">
                          <span className="lg:hidden">Prescription(s)</span>
                          <span className="hidden lg:inline">Verre(s) · OD / OG</span>
                        </th>
                        <th className="sticky top-0 z-10 hidden bg-gray-50 py-3 px-4 md:table-cell">
                          Qté
                        </th>
                        <th className="sticky top-0 z-10 hidden w-[20%] bg-gray-50 py-3 px-2 sm:table-cell sm:px-4 md:w-[18%] lg:w-[15%] xl:w-[14%]">
                          Statut
                        </th>
                        <th className="sticky top-0 z-10 hidden w-10 bg-gray-50 py-3 px-4 text-right md:table-cell">
                          <span className="sr-only">Détails</span>
                        </th>
                      </tr>
                      </thead>
                      <tbody className="divide-y divide-gray-100 bg-white">
                      {visibleOrders.length > 0 ? (
                          visibleOrders.map((ord) => (
                              <tr
                                  key={ord.id}
                                  onClick={() => openOrder(ord)}
                                  className={`hover:bg-gray-50 transition-colors cursor-pointer group ${
                                      selectedOrder?.id === ord.id ? "bg-gray-50/80" : ""
                                  }`}
                              >
                                {/* Patient and order composition */}
                                <td className="break-words py-3.5 px-2 sm:px-4">
                            <span className="text-xs font-semibold text-gray-900">
                              {ord.customerName}
                            </span>
                                  {ord.reference?.trim() && (
                                      <span className="mt-1 block truncate text-[10px] text-gray-500">
                                Réf. {ord.reference}
                              </span>
                                  )}
                                  <span className="mt-1 block text-[10px] text-gray-400">
                              {!isClientView && ord.clientName ? `${ord.clientName} · ` : ""}
                                    {formatOrderTimeAgo(ord.createdAt)}
                            </span>
                                  <span className="mt-1 block text-[10px] text-gray-500 sm:hidden">
                              {ORDER_STATUS_LABELS[ord.status]}
                            </span>
                                </td>

                                {/* Type de Verre */}
                                <td className="hidden py-3.5 px-4 lg:table-cell">
                            <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-medium bg-gray-100 text-gray-800 border border-gray-200">
                              <Eye className="size-3 text-gray-500 shrink-0" />
                              <span>{getLensTypeLabel(ord.lensType)}</span>
                            </span>
                                </td>

                                {/* Indice de réfraction */}
                                <td className="hidden py-3.5 px-4 font-mono text-xs text-gray-700 xl:table-cell">
                                  {formatRefractionIndex(ord.refractionIndex)}
                                </td>

                                {/* Only display prescriptions actually returned for this order. */}
                                <td className="py-3.5 px-2 sm:px-4">
                                  <div className="min-w-0 space-y-1">
                                    {getOrderCompositionLabel(getOrderComposition(ord.prescriptions)) && (
                                        <span className="inline-flex rounded-full border border-primary/20 bg-primary/5 px-2 py-0.5 text-[10px] font-semibold text-primary">
                                  {getOrderCompositionLabel(getOrderComposition(ord.prescriptions))}
                                </span>
                                    )}
                                    {ord.prescriptions.length > 0 ? (
                                        ord.prescriptions.map((prescription) => (
                                            <div
                                                key={prescription.id}
                                                className="whitespace-nowrap font-mono text-xs text-gray-700"
                                            >
                                    <span className="mr-1 font-semibold text-gray-500">
                                      {getEyeSideLabel(prescription.side_of_eye)}:
                                    </span>{" "}
                                              SPH {formatDiopter(prescription.sphere)} · CYL{" "}
                                              {formatDiopter(prescription.cylinder)}
                                            </div>
                                        ))
                                    ) : (
                                        <span className="text-xs text-gray-400">—</span>
                                    )}
                                  </div>
                                </td>

                                {/* Quantité */}
                                <td className="hidden py-3.5 px-4 whitespace-nowrap md:table-cell">
                            <span className="inline-flex items-center px-2.5 py-1 rounded-md text-xs font-semibold bg-gray-100 text-gray-800 border border-gray-200">
                              {formatOrderQuantity(
                                  ord.quantity,
                                  getOrderComposition(ord.prescriptions),
                              )}
                            </span>
                                </td>

                                {/* Statut */}
                                <td className="hidden py-3.5 px-2 whitespace-nowrap sm:table-cell sm:px-2">
                                  {ord.status === "delivered" ? (
                                      <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-medium bg-emerald-50 text-emerald-700 border border-emerald-200">
                                <CheckCircle2 className="size-3 text-emerald-600" /> Livré
                              </span>
                                  ) : ord.status === "cancelled" ? (
                                      <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-medium bg-rose-50 text-rose-700 border border-rose-200">
                                Annulé
                              </span>
                                  ) : ord.status === "pending" ? (
                                      <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-medium bg-amber-50 text-amber-700 border border-amber-200">
                                <Clock className="size-3 text-amber-600" /> En attente
                              </span>
                                  ) : (
                                      <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-medium bg-blue-50 text-blue-700 border border-blue-200">
                                <Clock className="size-3 text-blue-600" /> En traitement
                              </span>
                                  )}
                                </td>

                                {/* Flèche détail */}
                                <td className="hidden py-3.5 px-4 text-right whitespace-nowrap md:table-cell">
                                  <ChevronRight className="size-4 text-gray-400 group-hover:text-gray-700 transition-colors inline-block" />
                                </td>
                              </tr>
                          ))
                      ) : (
                          <tr>
                            <td colSpan={2} className="p-0 sm:hidden">
                              <div className="min-h-75 h-full flex flex-col items-center justify-center gap-2 text-xs text-gray-500">
                                <Package className="size-6 text-gray-300" />
                                <span>Aucune commande ne correspond aux filtres.</span>
                              </div>
                            </td>
                            <td colSpan={3} className="hidden p-0 sm:table-cell md:hidden">
                              <div className="min-h-75 h-full flex flex-col items-center justify-center gap-2 text-xs text-gray-500">
                                <Package className="size-6 text-gray-300" />
                                <span>Aucune commande ne correspond aux filtres.</span>
                              </div>
                            </td>
                            <td colSpan={5} className="hidden p-0 md:table-cell lg:hidden">
                              <div className="min-h-75 h-full flex flex-col items-center justify-center gap-2 text-xs text-gray-500">
                                <Package className="size-6 text-gray-300" />
                                <span>Aucune commande ne correspond aux filtres.</span>
                              </div>
                            </td>
                            <td colSpan={6} className="hidden p-0 lg:table-cell xl:hidden">
                              <div className="min-h-75 h-full flex flex-col items-center justify-center gap-2 text-xs text-gray-500">
                                <Package className="size-6 text-gray-300" />
                                <span>Aucune commande ne correspond aux filtres.</span>
                              </div>
                            </td>
                            <td colSpan={7} className="hidden p-0 xl:table-cell">
                              <div className="min-h-75 h-full flex flex-col items-center justify-center gap-2 text-xs text-gray-500">
                                <Package className="size-6 text-gray-300" />
                                <span>Aucune commande ne correspond aux filtres.</span>
                              </div>
                            </td>
                          </tr>
                      )}
                      </tbody>
                    </table>
                  </div>

                  {hasMore && (
                      <div className="flex justify-end border-t border-gray-200 bg-gray-50 px-4 py-3">
                        <button
                            onClick={() => {
                              const nextLimit = loadedLimitRef.current + PAGE_SIZE;
                              setDisplayLimit(nextLimit);
                              loadedLimitRef.current = nextLimit;
                              void fetchOrder(nextLimit);
                            }}
                            disabled={loadingMore}
                            className="bg-white hover:bg-gray-100 text-gray-800 border border-gray-200 px-3 py-1.5 rounded-md flex items-center gap-1.5 font-medium transition-colors cursor-pointer text-xs"
                        >
                          <ChevronDown className="size-3.5" />
                          <span>{loadingMore ? "Chargement..." : "Charger plus"}</span>
                        </button>
                      </div>
                  )}
                </section>
            )}

            {/* Drawer de détail de commande */}
            <OrderDetailsDrawer
                order={selectedOrder}
                onClose={() => setSelectedOrder(null)}
                onUpdateStatus={handleUpdateStatus}
                onStartProcessing={handleStartProcessing}
                isStartingProcessing={startingProcessingId === selectedOrder?.id}
                processingAvailable={processingAvailable}
                canManageOrders={
                    access.kind === "store" && canAccessWorkspacePermission(access, "manage_orders")
                }
                treatmentCatalog={treatmentCatalog}
            />
            {clientOrderFormOpen && (
                <ClientOrderForm
                    treatments={treatmentCatalog}
                    submitting={submittingClientOrder}
                    onClose={() => setClientOrderFormOpen(false)}
                    onSubmit={handleCreateClientOrder}
                />
            )}
          </div>
        </main>
      </>
  );
}