import { useCallback, useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router";
import { toast, Toaster } from "sonner";
import { Copy, KeyRound, Plus, Users } from "lucide-react";
import LoadingSpinner from "@/components/LoadingSpinner";
import { useWorkspace } from "@/hooks/useWorkspace";
import { useAuth } from "@/hooks/useAuth";
import { supabase } from "@/utils/supabase";
import {
  provisionClientOrganization,
  reissueClientCredentials,
  type OneTimeCredentials,
} from "@/services/storeWorkflows.service";
import BackButton from "@/components/BackButton.tsx";

type StoreOption = { id: string; name: string };
type ClientRow = {
  id: string;
  name: string;
  businessContactEmail: string;
};
type CredentialDisplay = OneTimeCredentials & { clientName: string };

export default function ClientManagementPage() {
  const access = useWorkspace();
  const { user } = useAuth();
  const navigate = useNavigate();
  const storeId = access.kind === "store" ? access.store.id : null;
  const storeName = access.kind === "store" ? access.store.name : null;
  const canManage = access.kind === "store" && access.isStoreAdmin;
  const redirectPath =
    access.kind === "store" ? `/store/${access.store.id}` : `/${access.client.id}/order`;
  const [stores, setStores] = useState<StoreOption[]>([]);
  const [clients, setClients] = useState<ClientRow[]>([]);
  const [storeSelections, setStoreSelections] = useState<Record<string, string>>({});
  const [loading, setLoading] = useState(true);
  const [submitting, setSubmitting] = useState(false);
  const [createFormOpen, setCreateFormOpen] = useState(false);
  const [pageError, setPageError] = useState<string | null>(null);
  const [formError, setFormError] = useState<string | null>(null);
  const [credentials, setCredentials] = useState<CredentialDisplay | null>(null);
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [provisioningKey, setProvisioningKey] = useState(() => crypto.randomUUID());
  const dialogRef = useRef<HTMLElement>(null);
  const createButtonRef = useRef<HTMLButtonElement>(null);
  const wasCreateDialogOpen = useRef(false);
  const submittingRef = useRef(false);

  const loadData = useCallback(async () => {
    if (!storeId || !user) return;
    setLoading(true);
    setPageError(null);
    try {
      const [assignmentsResult, adminMembershipsResult] = await Promise.all([
        supabase
          .from("client_store_assignments")
          .select("client_id")
          .eq("store_id", storeId)
          .is("ended_at", null),
        supabase
          .from("store_memberships")
          .select("store_id")
          .eq("user_id", user.id)
          .eq("status", "active")
          .in("role", ["store_owner", "store_admin"]),
      ]);
      if (assignmentsResult.error) throw assignmentsResult.error;
      if (adminMembershipsResult.error) throw adminMembershipsResult.error;

      const adminStoreIds = [
        ...new Set((adminMembershipsResult.data ?? []).map(({ store_id }) => store_id)),
      ];
      const { data: storeRows, error: storesError } = adminStoreIds.length
        ? await supabase
            .from("stores")
            .select("id, name")
            .in("id", adminStoreIds)
            .eq("is_active", true)
        : { data: [], error: null };
      if (storesError) throw storesError;
      setStores(storeRows ?? []);

      const clientIds = [
        ...new Set((assignmentsResult.data ?? []).map(({ client_id }) => client_id)),
      ];
      if (!clientIds.length) {
        setClients([]);
        return;
      }
      const { data: clientRows, error: clientsError } = await supabase
        .from("clients")
        .select("id, name, business_contact_email")
        .in("id", clientIds);
      if (clientsError) throw clientsError;
      setClients(
        (clientRows ?? []).map((client) => ({
          id: client.id,
          name: client.name,
          businessContactEmail: client.business_contact_email,
        })),
      );
    } catch (error: unknown) {
      console.error("Could not load store clients:", error);
      setPageError(error instanceof Error ? error.message : "Impossible de charger les clients.");
    } finally {
      setLoading(false);
    }
  }, [storeId, user]);

  useEffect(() => {
    if (!storeId || !canManage) {
      void navigate(redirectPath, { replace: true });
      return;
    }
    void loadData();
  }, [canManage, loadData, navigate, redirectPath, storeId]);

  useEffect(() => {
    if (!createFormOpen) {
      if (wasCreateDialogOpen.current) createButtonRef.current?.focus();
      wasCreateDialogOpen.current = false;
      return;
    }

    wasCreateDialogOpen.current = true;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = previousOverflow;
    };
  }, [createFormOpen]);

  const handleProvision = async (event: React.SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    setFormError(null);
    if (!storeId) {
      setFormError("Ouvrez la gestion des clients depuis l’espace du magasin.");
      return;
    }
    const businessName = name.trim();
    const businessEmail = email.trim().toLowerCase();
    if (!businessName) {
      setFormError("Saisissez le nom commercial de la boutique.");
      return;
    }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(businessEmail)) {
      setFormError("Saisissez une adresse e-mail valide.");
      return;
    }
    submittingRef.current = true;
    setSubmitting(true);
    try {
      const result = await provisionClientOrganization({
        provisioningKey,
        storeId,
        name: businessName,
        businessContactEmail: businessEmail,
      });
      setCredentials({
        loginEmail: result.loginEmail,
        temporaryPassword: result.temporaryPassword,
        clientName: businessName,
      });
      setName("");
      setEmail("");
      setProvisioningKey(crypto.randomUUID());
      setCreateFormOpen(false);
      toast.success("La boutique et son compte ont été créés.");
      await loadData();
    } catch (error: unknown) {
      console.error("Client account provisioning failed:", error);
      setFormError(
        error instanceof Error
          ? error.message
          : "Impossible de créer le compte. Vos informations sont conservées; réessayez.",
      );
    } finally {
      submittingRef.current = false;
      setSubmitting(false);
    }
  };

  const handleReissue = async (client: ClientRow) => {
    setSubmitting(true);
    try {
      const result = await reissueClientCredentials(client.id);
      setCredentials({ ...result, clientName: client.name });
    } catch (error: unknown) {
      console.error("Client credential reissue failed:", error);
      toast.error(
        error instanceof Error ? error.message : "Impossible de réémettre les identifiants.",
      );
    } finally {
      setSubmitting(false);
    }
  };

  const handleReassign = async (client: ClientRow) => {
    if (!storeId) return;
    const nextStoreId = storeSelections[client.id] ?? storeId;
    if (nextStoreId === storeId) return;
    try {
      const { error } = await supabase.rpc("assign_client_to_store", {
        p_client_id: client.id,
        p_store_id: nextStoreId,
      });
      if (error) throw error;
      toast.success(
        "Le magasin responsable a été mis à jour. Les commandes existantes conservent leur magasin historique.",
      );
      await loadData();
    } catch (error: unknown) {
      toast.error(error instanceof Error ? error.message : "Impossible de transférer le client.");
    }
  };

  const copyCredentials = async () => {
    if (!credentials) return;
    try {
      await navigator.clipboard.writeText(
        `Identifiant : ${credentials.loginEmail}\nMot de passe temporaire : ${credentials.temporaryPassword}`,
      );
      toast.success("Identifiants copiés. Fermez cette fenêtre après les avoir transmis.");
    } catch (error) {
      console.error("Could not copy one-time credentials:", error);
      toast.error("Copie impossible. Sélectionnez les identifiants manuellement.");
    }
  };

  if (access.kind !== "store") return null;

  return (
    <>
      <Toaster position="top-center" />
      <main className="mx-auto w-full min-w-0 space-y-6 px-4 py-6 sm:px-6 lg:w-[70%] lg:px-0 lg:py-8">
        <BackButton to={`/store/${storeId}`} />
        <header className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
          <div>
            <h1 className="text-2xl font-semibold">Clients du magasin</h1>
            <p className="mt-1 text-sm text-gray-500">
              Chaque client est rattaché à un magasin. Les commandes conservent leur magasin
              historique.
            </p>
          </div>
          {canManage && (
            <button
              ref={createButtonRef}
              type="button"
              aria-expanded={createFormOpen}
              aria-controls="create-client-form"
              onClick={() => {
                setFormError(null);
                setCreateFormOpen(true);
              }}
              className="inline-flex shrink-0 items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-primary/90"
            >
              <Plus className="size-4" />
              Nouveau client
            </button>
          )}
        </header>

        {canManage && createFormOpen && (
          <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm">
            <section
              ref={dialogRef}
              id="create-client-form"
              role="dialog"
              aria-modal="true"
              aria-labelledby="create-client-heading"
              aria-describedby="create-client-description"
              onKeyDown={(event) => {
                if (event.key === "Escape" && !submitting) {
                  event.preventDefault();
                  setCreateFormOpen(false);
                }
                if (event.key === "Tab") {
                  const focusable = dialogRef.current?.querySelectorAll<HTMLElement>(
                    'button:not(:disabled), input:not(:disabled), [href], [tabindex]:not([tabindex="-1"])',
                  );
                  if (!focusable?.length) return;
                  const first = focusable[0];
                  const last = focusable[focusable.length - 1];
                  if (event.shiftKey && document.activeElement === first) {
                    event.preventDefault();
                    last.focus();
                  } else if (!event.shiftKey && document.activeElement === last) {
                    event.preventDefault();
                    first.focus();
                  }
                }
              }}
              className="max-h-[90vh] w-full max-w-lg overflow-y-auto rounded-2xl border border-gray-200 bg-white p-5 shadow-2xl sm:p-7"
            >
              <header className="mb-6">
                <h2 id="create-client-heading" className="text-xl font-semibold text-gray-900">
                  Créer une boutique cliente
                </h2>
                <p id="create-client-description" className="mt-1 text-sm text-gray-500">
                  Magasin responsable : {storeName ?? "non déterminé"}.
                </p>
              </header>
              <form onSubmit={(event) => void handleProvision(event)} className="space-y-5">
                <label className="block text-sm font-medium text-gray-700">
                  Nom commercial
                  <input
                    autoFocus
                    required
                    maxLength={160}
                    value={name}
                    onChange={(event) => setName(event.target.value)}
                    aria-invalid={Boolean(formError && !name.trim())}
                    className="mt-1.5 w-full rounded-lg border border-gray-300 px-3 py-2.5 text-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20"
                  />
                </label>
                <label className="block text-sm font-medium text-gray-700">
                  Adresse e-mail de la boutique
                  <input
                    required
                    type="email"
                    maxLength={254}
                    value={email}
                    onChange={(event) => setEmail(event.target.value)}
                    aria-invalid={Boolean(
                      formError && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim()),
                    )}
                    className="mt-1.5 w-full rounded-lg border border-gray-300 px-3 py-2.5 text-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20"
                  />
                </label>
                <p className="text-xs leading-5 text-gray-500">
                  Un seul compte sera créé pour cette boutique. Son identifiant sera cette adresse;
                  un mot de passe temporaire sera généré et affiché après la création.
                </p>
                {formError && (
                  <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">
                    {formError}
                  </p>
                )}
                <div className="flex justify-end gap-3 border-t border-gray-100 pt-4">
                  <button
                    type="button"
                    disabled={submitting}
                    onClick={() => setCreateFormOpen(false)}
                    className="rounded-lg border border-gray-300 px-4 py-2.5 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-60"
                  >
                    Annuler
                  </button>
                  <button
                    type="submit"
                    disabled={submitting || !storeId}
                    className="inline-flex items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2.5 text-sm font-medium text-white transition-colors hover:bg-primary/90 disabled:opacity-60"
                  >
                    {submitting ? <LoadingSpinner /> : <Plus className="size-4" />}
                    Créer le compte
                  </button>
                </div>
              </form>
            </section>
          </div>
        )}

        {pageError && (
          <p
            role="alert"
            className="rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-700"
          >
            {pageError}
          </p>
        )}
        {loading ? (
          <div className="flex justify-center py-10">
            <LoadingSpinner />
          </div>
        ) : (
          <section className="overflow-hidden rounded-xl border border-gray-200 bg-white">
            <div className="border-b border-gray-100 px-4 py-3 text-sm font-medium">
              Clients ({clients.length})
            </div>
            {clients.length ? (
              <ul className="divide-y divide-gray-100">
                {clients.map((client) => (
                  <li
                    key={client.id}
                    className="flex flex-col gap-3 p-4 sm:flex-row sm:items-center sm:justify-between"
                  >
                    <div>
                      <h2 className="font-medium">{client.name}</h2>
                      <p className="text-sm text-gray-500">
                        {client.businessContactEmail} · {storeName}
                      </p>
                    </div>
                    {canManage && (
                      <div className="flex flex-wrap gap-2">
                        <select
                          aria-label={`Magasin responsable pour ${client.name}`}
                          value={storeSelections[client.id] ?? storeId ?? ""}
                          onChange={(event) =>
                            setStoreSelections((current) => ({
                              ...current,
                              [client.id]: event.target.value,
                            }))
                          }
                          className="rounded-lg border border-gray-300 px-2 py-1.5 text-xs"
                        >
                          {stores.map((store) => (
                            <option key={store.id} value={store.id}>
                              {store.name}
                            </option>
                          ))}
                        </select>
                        <button
                          type="button"
                          onClick={() => void handleReassign(client)}
                          className="rounded-lg border border-gray-300 px-3 py-2 text-xs font-medium hover:bg-gray-50"
                        >
                          Transférer
                        </button>
                        <button
                          type="button"
                          disabled={submitting}
                          onClick={() => void handleReissue(client)}
                          className="inline-flex items-center gap-2 rounded-lg border border-gray-300 px-3 py-2 text-xs font-medium hover:bg-gray-50 disabled:opacity-60"
                        >
                          <KeyRound className="size-4" /> Réémettre un mot de passe
                        </button>
                      </div>
                    )}
                  </li>
                ))}
              </ul>
            ) : !pageError ? (
              <div className="flex flex-col items-center justify-center px-6 py-12 text-center">
                <div className="mb-3 flex size-12 items-center justify-center rounded-full bg-gray-100 text-gray-400">
                  <Users className="size-6" aria-hidden="true" />
                </div>
                <h3 className="text-sm font-semibold text-gray-900">Pas encore de clients</h3>
                <p className="mt-1 text-xs text-gray-500">
                  Créez votre premier client pour commencer.
                </p>
              </div>
            ) : null}
          </section>
        )}
      </main>

      {credentials && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm">
          <section
            role="dialog"
            aria-modal="true"
            aria-labelledby="credentials-heading"
            className="max-h-[90vh] w-full max-w-lg space-y-4 overflow-y-auto rounded-xl border border-gray-200 bg-white p-6 shadow-xl"
          >
            <h2 id="credentials-heading" className="text-lg font-semibold">
              Identifiants temporaires — {credentials.clientName}
            </h2>
            <p className="text-sm text-amber-800">
              Cette fenêtre ne réapparaîtra pas après fermeture. Le client devra changer le mot de
              passe à sa première connexion.
            </p>
            <label className="block text-xs font-medium text-gray-600">
              Identifiant
              <input
                readOnly
                value={credentials.loginEmail}
                className="mt-1 w-full rounded-lg border border-gray-300 bg-gray-50 px-3 py-2 font-mono text-sm"
              />
            </label>
            <label className="block text-xs font-medium text-gray-600">
              Mot de passe temporaire
              <input
                readOnly
                value={credentials.temporaryPassword}
                className="mt-1 w-full rounded-lg border border-gray-300 bg-gray-50 px-3 py-2 font-mono text-sm"
              />
            </label>
            <div className="flex justify-end gap-3">
              <button
                type="button"
                onClick={() => void copyCredentials()}
                className="inline-flex items-center gap-2 rounded-lg border border-gray-300 px-4 py-2 text-sm"
              >
                <Copy className="size-4" /> Copier
              </button>
              <button
                type="button"
                onClick={() => setCredentials(null)}
                className="rounded-lg bg-gray-900 px-4 py-2 text-sm text-white"
              >
                Fermer
              </button>
            </div>
          </section>
        </div>
      )}
    </>
  );
}
