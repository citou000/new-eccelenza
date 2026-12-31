import { useCallback, useEffect, useRef, useState } from "react";
import { useAuth } from "@/hooks/useAuth.ts";
import { supabase } from "@/utils/supabase.ts";
import LoadingSpinner from "@/components/LoadingSpinner.tsx";
import { Toaster, toast } from "sonner";
import type { Tables } from "@/types/database.types";
import { Plus, Store } from "lucide-react";
import { Link } from "react-router";

type StoreMembershipWithStore = Pick<Tables<"store_memberships">, "id" | "role"> & {
  stores: Pick<Tables<"stores">, "id" | "name"> | null;
};

export default function StoreList() {
  const [loading, setLoading] = useState(false);

  const [stores, setStores] = useState<StoreMembershipWithStore[]>([]);

  const { user, loading: authLoading } = useAuth();
  const [submitting, setSubmitting] = useState(false);
  const [formError, setFormError] = useState<string | null>(null);
  const dialogRef = useRef<HTMLElement>(null);
  const [name, setName] = useState<string>("");

  const [newStoreFormOpen, setNewStoreFormOpen] = useState<boolean>(false);

  const handleProvision = async (event: React.SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    setFormError(null);

    const storeName = name.trim();

    if (!storeName) {
      setFormError("Ce champ est requis");
      return;
    }

    setSubmitting(true);

    try {
      const { data: storeId, error } = await supabase.rpc("create_store", {
        p_name: storeName,
      });

      if (error) throw error;

      console.log("Created store:", storeId);

      // Réinitialiser le formulaire
      setName("");

      // Fermer le popup
      setNewStoreFormOpen(false);

      // Actualiser la liste des boutiques
      await loadStore();

      toast.success("Boutique créée avec succès");
    } catch (e) {
      console.error("Création de boutique échouée :", e);
      toast.error("Erreur lors de la création de la boutique");
    } finally {
      setSubmitting(false);
    }
  };

  const loadStore = useCallback(async () => {
    if (authLoading) return;

    if (!user) {
      setStores([]);
      return;
    }

    setLoading(true);

    try {
      const { data } = await supabase
        .from("store_memberships")
        .select(
          `
                    id,
                    role,
                    stores (
                        id,
                        name
                    )
                `,
        )
        .eq("user_id", user.id);
      setStores(data ?? []);
    } catch (e) {
      console.error(e);
      toast.error("Erreur lors du chargement des boutiques");
    } finally {
      setLoading(false);
    }
  }, [user, authLoading]);

  useEffect(() => {
    void loadStore();
  }, [loadStore]);

  return (
    <>
      <Toaster position="top-center" />
      <main className="mx-auto w-full space-y-6 p-4 sm:p-6 lg:w-[70%] lg:p-8">
        <header className="flex flex-col justify-between gap-3 sm:flex-row sm:items-end">
          <div>
            <h1 className="text-2xl font-semibold">Liste des boutiques</h1>
            <p>La liste de toutes vos boutiques</p>
          </div>

          <button
            className="bg-primary text-white p-2 flex gap-2 rounded text-sm flex items-center"
            onClick={() => {
              setNewStoreFormOpen(true);
            }}
          >
            <Plus />
            <span>Nouvelle boutique</span>
          </button>
        </header>

        {newStoreFormOpen && (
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
                  setNewStoreFormOpen(false);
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
                  Créer une boutique
                </h2>
              </header>
              <form onSubmit={(event) => void handleProvision(event)} className={"space-y-6"}>
                <label>Nom de la boutique</label>
                <input
                  required
                  autoFocus
                  value={name}
                  onChange={(event) => {
                    setName(event.target.value);
                  }}
                  aria-invalid={Boolean(formError)}
                  className="mt-1.5 w-full rounded-lg border border-gray-300 px-3 py-2.5 text-sm focus:border-primary focus:outline-none focus:ring-primary/20"
                />
                <div className={"flex justify-end gap-3 border-gray-100 pt-4"}>
                  <button
                    type="button"
                    onClick={() => {
                      setNewStoreFormOpen(false);
                    }}
                    disabled={submitting}
                    className={
                      "rounded-lg border border-gray-300 px-4 py-2.5 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-60"
                    }
                  >
                    Annuler
                  </button>
                  <button
                    type="submit"
                    disabled={submitting && !name.trim()}
                    className={
                      "bg-primary py-2 px-4 text-white rounded disabled:opacity-60 disabled:cursor-not-allowed"
                    }
                  >
                    {submitting ? <LoadingSpinner size={6} /> : "Créer"}
                  </button>
                </div>
              </form>
            </section>
          </div>
        )}

        <div>
          {authLoading || loading ? (
            <LoadingSpinner />
          ) : stores.length > 0 ? (
            <section className="grid grid-cols-1 gap-4 px-2 py-2 sm:grid-cols-2 lg:grid-cols-3">
              {stores.map(
                (storeUnit) =>
                  storeUnit.stores && (
                    <Link
                      key={storeUnit.id}
                      className="flex w-full min-w-0 cursor-pointer items-center gap-4 rounded-xl border border-gray-200 bg-white px-4 py-4 transition-colors hover:bg-gray-50"
                      to={`/store/${storeUnit.stores.id}`}
                    >
                      <div className="flex size-11 shrink-0 items-center justify-center rounded-lg bg-gray-100">
                        <Store color="gray" />
                      </div>
                      <p
                        className="min-w-0 flex-1 truncate text-sm font-medium text-gray-900"
                        title={storeUnit.stores.name}
                      >
                        {storeUnit.stores.name}
                      </p>
                    </Link>
                  ),
              )}
            </section>
          ) : (
            // <div className="flex flex-col items-center justify-center gap-4 rounded-xl border border-gray-200 bg-white p-6 text-gray-500">

            //   <p>Aucune boutique trouvée.</p>
            // </div>
            <div className="flex flex-col items-center justify-center py-16 gap-4 rounded-xl border border-gray-200 bg-white text-gray-500">
              <Store size={48} strokeWidth={1.5} className="text-muted-foreground" />

              <div className="flex flex-col items-center text-center">
                <h3>Pas encore de boutiques</h3>
                <p>Ajoutez votre première boutique pour commencer.</p>
              </div>

              <button
                className="bg-primary text-white p-2 flex gap-2 rounded text-sm flex items-center"
                onClick={() => {
                  setNewStoreFormOpen(true);
                }}
              >
                <Plus />
                <span>Nouvelle boutique</span>
              </button>
            </div>
          )}
        </div>
      </main>
    </>
  );
}
