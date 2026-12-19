import { Navigate, Link } from "react-router";
import { Package, Users, Warehouse } from "lucide-react";

import { useWorkspace } from "@/hooks/useWorkspace";
import { canAccessWorkspacePermission } from "@/utils/workspacePermissions";
import BackButton from "@/components/BackButton";

type ModuleCard = {
  title: string;
  description: string;
  to: string;
  allowed: boolean;
  icon: typeof Users;
};

export default function StoreWorkspacePage() {
  const access = useWorkspace();

  if (access.kind === "client") {
    return <Navigate to={`/${access.client.id}/order`} replace />;
  }

  const { store, localRole, isStoreAdmin } = access;

  const modules: ModuleCard[] = [
    {
      title: "Gestion des clients",
      description: "Accédez aux clients rattachés à ce magasin.",
      to: `/store/${store.id}/clients`,
      allowed: canAccessWorkspacePermission(access, "manage_clients"),
      icon: Users,
    },
    {
      title: "Gestion du stock",
      description: "Consultez et gérez le stock de ce magasin.",
      to: `/store/${store.id}/inventory`,
      allowed: canAccessWorkspacePermission(access, "manage_stock"),
      icon: Warehouse,
    },
    {
      title: "Gestion des commandes",
      description: "Consultez et gérez les commandes de ce magasin.",
      to: `/store/${store.id}/order`,
      allowed: canAccessWorkspacePermission(access, "manage_orders"),
      icon: Package,
    },
  ];

  const secondaryLinks =
      !isStoreAdmin && localRole === "stock_manager"
          ? [{ to: `/${store.id}/movement`, label: "Mouvements de stock" }]
          : [];

  return (
      <main className="mx-auto w-full min-w-0 space-y-6 px-4 py-6 text-gray-900 sm:px-6 lg:w-[70%] lg:px-0 lg:py-8">
        <BackButton to="/store" />

        <header>
          <p className="text-sm text-gray-500">Espace de travail</p>
          <h1 className="mt-1 text-2xl font-semibold text-gray-900">
            {store.name}
          </h1>
        </header>

        <section
            aria-label="Modules du magasin"
            className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3"
        >
          {modules
              .filter(({ allowed }) => allowed)
              .map(({ title, description, to, icon: Icon }) => (
                  <Link
                      key={title}
                      to={to}
                      className="block min-h-40 cursor-pointer rounded-xl border border-gray-200 bg-white p-5 transition-colors hover:border-gray-400 hover:bg-gray-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary focus-visible:ring-offset-2"
                  >
              <span className="mb-4 flex size-11 items-center justify-center rounded-lg bg-gray-100 text-gray-600">
                <Icon className="size-5" aria-hidden="true" />
              </span>

                    <h2 className="text-base font-semibold text-gray-900">
                      {title}
                    </h2>

                    <p className="mt-1 text-sm leading-5 text-gray-600">
                      {description}
                    </p>
                  </Link>
              ))}
        </section>

        {modules.every(({ allowed }) => !allowed) && (
            <p className="rounded-xl border border-dashed border-gray-300 bg-white p-6 text-sm text-gray-500">
              Aucun module opérationnel n’est défini pour votre rôle.
            </p>
        )}

        {secondaryLinks.length > 0 && (
            <nav
                aria-label="Autres outils du magasin"
                className="flex flex-wrap gap-x-5 gap-y-2"
            >
              {secondaryLinks.map(({ to, label }) => (
                  <Link
                      key={to}
                      to={to}
                      className="text-sm text-primary hover:underline"
                  >
                    {label}
                  </Link>
              ))}
            </nav>
        )}
      </main>
  );
}