import { useCallback, useEffect, useRef, useState } from "react";
import { Link, Navigate, Outlet, useParams } from "react-router";
import { ArrowLeftRight, Package } from "lucide-react";
// import NavigationBar from "@/components/NavigationBar";
import LoadingSpinner from "@/components/LoadingSpinner";
import { resolveWorkspaceAccess } from "@/services/store.service";
import { useAuth } from "@/hooks/useAuth";
import { WorkspaceContext } from "@/context/WorkspaceContext";
import type { WorkspaceAccess } from "@/types/workspace";
import type { SideBarItem } from "@/components/SideBar.tsx";
import SideBar from "@/components/SideBar.tsx";

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type AccessPhase = "loading" | "ready" | "error" | "unavailable" | "forbidden";

type AccessState = {
  workspaceId: string | undefined;
  phase: AccessPhase;
  access: WorkspaceAccess | null;
  errorMessage: string | null;
};

function LoadingScreen() {
  return (
    <div className="flex h-screen w-full items-center justify-center">
      <LoadingSpinner />
    </div>
  );
}

function AccessErrorScreen({ message, onRetry }: { message: string; onRetry: () => void }) {
  return (
    <div className="flex min-h-screen items-center justify-center p-6">
      <section className="max-w-md space-y-3 text-center">
        <h1 className="text-lg font-semibold text-gray-900">Vérification des accès impossible</h1>
        <p role="alert" className="text-sm text-red-700">
          {message}
        </p>
        <button
          type="button"
          onClick={onRetry}
          className="rounded-lg bg-gray-900 px-4 py-2 text-sm text-white"
        >
          Réessayer
        </button>
      </section>
    </div>
  );
}

function UnavailableWorkspaceScreen() {
  return (
    <div className="flex min-h-screen items-center justify-center p-6">
      <section className="max-w-md space-y-3 text-center">
        <h1 className="text-lg font-semibold text-gray-900">Espace inaccessible</h1>
        <p role="alert" className="text-sm text-gray-600">
          Ce magasin ou ce client n’existe pas, n’est plus actif, ou vous n’avez pas accès à cet
          espace.
        </p>
        <Link to="/" className="inline-flex rounded-lg bg-gray-900 px-4 py-2 text-sm text-white">
          Retour à mon espace
        </Link>
      </section>
    </div>
  );
}

export default function InventoryLayout() {
  const { id: workspaceId } = useParams<{ id: string }>();
  // const location = useLocation();
  const { user } = useAuth();
  const [state, setState] = useState<AccessState>({
    workspaceId: undefined,
    phase: "loading",
    access: null,
    errorMessage: null,
  });
  const requestIdRef = useRef(0);

  const updateWorkspaceName = useCallback((name: string) => {
    setState((current) => {
      if (!current.access) return current;
      if (current.access.kind === "store") {
        return {
          ...current,
          access: {
            ...current.access,
            store: { ...current.access.store, name },
          },
        };
      }
      return {
        ...current,
        access: {
          ...current.access,
          client: { ...current.access.client, name },
        },
      };
    });
  }, []);

  const loadAccess = useCallback(async () => {
    if (!user || !workspaceId || !UUID_REGEX.test(workspaceId)) return;
    const requestId = ++requestIdRef.current;
    setState({
      workspaceId,
      phase: "loading",
      access: null,
      errorMessage: null,
    });

    try {
      const result = await resolveWorkspaceAccess(user.id, workspaceId);
      if (requestId !== requestIdRef.current) return;

      if (result.status === "unavailable") {
        setState({
          workspaceId,
          phase: "unavailable",
          access: null,
          errorMessage: null,
        });
        return;
      }
      if (result.status === "forbidden") {
        setState({
          workspaceId,
          phase: "forbidden",
          access: null,
          errorMessage: null,
        });
        return;
      }

      setState({
        workspaceId,
        phase: "ready",
        access: result.access,
        errorMessage: null,
      });
    } catch (error: unknown) {
      if (requestId !== requestIdRef.current) return;
      console.error("Could not verify access to the selected workspace:", error);
      setState({
        workspaceId,
        phase: "error",
        access: null,
        errorMessage: error instanceof Error ? error.message : "Impossible de vérifier vos accès.",
      });
    }
  }, [workspaceId, user]);

  useEffect(() => {
    void loadAccess();
    return () => {
      requestIdRef.current += 1;
    };
  }, [loadAccess]);

  if (!workspaceId || !UUID_REGEX.test(workspaceId)) return <Navigate to="/404" replace />;

  const current: AccessState =
    state.workspaceId === workspaceId
      ? state
      : {
          workspaceId,
          phase: "loading",
          access: null,
          errorMessage: null,
        };

  if (current.phase === "forbidden") return <Navigate to="/" replace />;
  if (current.phase === "unavailable") return <UnavailableWorkspaceScreen />;
  if (current.phase === "error") {
    return (
      <AccessErrorScreen
        message={current.errorMessage ?? "Impossible de vérifier vos accès."}
        onRetry={() => void loadAccess()}
      />
    );
  }
  if (current.phase !== "ready" || !current.access) return <LoadingScreen />;

  const { access } = current;
  const workspaceKey = access.kind === "store" ? access.store.id : access.client.id;
  const menus: SideBarItem[] = [
    {
      title: "Inventaire",
      icon: Package,
      path: "inventory",
    },
    {
      title: "Mouvements",
      icon: ArrowLeftRight,
      path: "movement",
    },
  ];
  // const isStoreWorkspace = access.kind === "store";
  // const isClientsPage = isStoreWorkspace && location.pathname === `/${workspaceKey}/clients`;

  return (
    <WorkspaceContext.Provider value={{ access, updateWorkspaceName }}>
      <div className="flex min-h-screen w-full bg-gray-50">
        <SideBar items={menus} />
        {/*{(!isStoreWorkspace || isClientsPage) && <NavigationBar />}*/}
        <main className="min-w-0 flex-1 bg-gray-50">
          <Outlet key={workspaceKey} />
        </main>
      </div>
    </WorkspaceContext.Provider>
  );
}
