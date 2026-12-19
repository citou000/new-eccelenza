
import { useState } from "react";
import { Navigate, Link } from "react-router";
import {
  Package,
  Users,
  Warehouse,
  UserRoundPlus,
  X,
  Mail,
  ChevronDown,
} from "lucide-react";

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

type InvitationRole = "stock_manager" | "order_manager";

export default function StoreWorkspacePage() {
  const access = useWorkspace();

  const [inviteOpen, setInviteOpen] = useState(false);
  const [inviteEmail, setInviteEmail] = useState("");
  const [inviteRole, setInviteRole] =
      useState<InvitationRole>("stock_manager");
  const [inviteError, setInviteError] = useState<string | null>(null);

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

  const handleInviteSubmit = (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setInviteError(null);

    const email = inviteEmail.trim().toLowerCase();

    if (!email) {
      setInviteError("Veuillez saisir une adresse e-mail.");
      return;
    }

    // Backend invitation à connecter ultérieurement.
    console.log("Invitation à préparer :", {
      storeId: store.id,
      email,
      role: inviteRole,
    });

    setInviteEmail("");
    setInviteRole("stock_manager");
    setInviteOpen(false);
  };

  return (
      <main className="mx-auto w-full min-w-0 space-y-6 px-4 py-6 text-gray-900 sm:px-6 lg:w-[70%] lg:px-0 lg:py-8">
        <BackButton to="/store" />

        <header className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <p className="text-sm text-gray-500">Espace de travail</p>
            <h1 className="mt-1 text-2xl font-semibold text-gray-900">
              {store.name}
            </h1>
          </div>

          {isStoreAdmin && (
              <button
                  type="button"
                  onClick={() => setInviteOpen(true)}
                  className="inline-flex items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2.5 text-sm font-medium text-white transition-opacity hover:opacity-90"
              >
                <UserRoundPlus size={18} />
                Inviter
              </button>
          )}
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

        {/* Modal d'invitation */}
        {inviteOpen && (
            <div
                className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm"
                onMouseDown={(event) => {
                  if (event.target === event.currentTarget) {
                    setInviteOpen(false);
                  }
                }}
            >
              <section
                  role="dialog"
                  aria-modal="true"
                  aria-labelledby="invite-heading"
                  className="w-full max-w-md rounded-2xl bg-white p-6 shadow-2xl"
              >
                <header className="mb-6 flex items-start justify-between">
                  <div>
                    <h2
                        id="invite-heading"
                        className="text-xl font-semibold text-gray-900"
                    >
                      Inviter un membre
                    </h2>
                    <p className="mt-1 text-sm text-gray-500">
                      Invitez une personne à rejoindre {store.name}.
                    </p>
                  </div>

                  <button
                      type="button"
                      onClick={() => setInviteOpen(false)}
                      className="rounded-lg p-2 text-gray-500 hover:bg-gray-100"
                      aria-label="Fermer"
                  >
                    <X size={20} />
                  </button>
                </header>

                <form onSubmit={handleInviteSubmit} className="space-y-5">
                  <div>
                    <label
                        htmlFor="invite-email"
                        className="mb-1.5 block text-sm font-medium text-gray-700"
                    >
                      Adresse e-mail
                    </label>

                    <div className="relative">
                      <Mail
                          size={18}
                          className="absolute left-3 top-1/2 -translate-y-1/2 text-gray-400"
                      />

                      <input
                          id="invite-email"
                          type="email"
                          required
                          autoFocus
                          placeholder="exemple@email.com"
                          value={inviteEmail}
                          onChange={(event) => setInviteEmail(event.target.value)}
                          className="w-full rounded-lg border border-gray-300 py-2.5 pl-10 pr-3 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20"
                      />
                    </div>
                  </div>

                  <div>
                    <label
                        htmlFor="invite-role"
                        className="mb-1.5 block text-sm font-medium text-gray-700"
                    >
                      Rôle du membre
                    </label>

                    <div className="relative">
                      <select
                          id="invite-role"
                          value={inviteRole}
                          onChange={(event) =>
                              setInviteRole(event.target.value as InvitationRole)
                          }
                          className="w-full appearance-none rounded-lg border border-gray-300 bg-white px-3 py-2.5 pr-10 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20"
                      >
                        <option value="stock_manager">
                          Gestionnaire de stock
                        </option>
                        <option value="order_manager">
                          Gestionnaire des commandes
                        </option>
                      </select>

                      <ChevronDown
                          size={18}
                          className="pointer-events-none absolute right-3 top-1/2 -translate-y-1/2 text-gray-400"
                      />
                    </div>
                  </div>

                  {inviteError && (
                      <p className="text-sm text-red-600" role="alert">
                        {inviteError}
                      </p>
                  )}

                  <footer className="flex justify-end gap-3 border-t border-gray-100 pt-4">
                    <button
                        type="button"
                        onClick={() => setInviteOpen(false)}
                        className="rounded-lg border border-gray-300 px-4 py-2.5 text-sm font-medium text-gray-700 hover:bg-gray-50"
                    >
                      Annuler
                    </button>

                    <button
                        type="submit"
                        className="inline-flex items-center gap-2 rounded-lg bg-primary px-4 py-2.5 text-sm font-medium text-white hover:opacity-90"
                    >
                      <UserRoundPlus size={16} />
                      Envoyer l'invitation
                    </button>
                  </footer>
                </form>
              </section>
            </div>
        )}
      </main>
  );
}
