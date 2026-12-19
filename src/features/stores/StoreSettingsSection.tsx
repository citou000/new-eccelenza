import { useEffect, useState, type FormEvent } from "react";
import { toast } from "sonner";
import LoadingSpinner from "@/components/LoadingSpinner";
import { useWorkspace } from "@/hooks/useWorkspace";
import { updateStore, type StoreDetails } from "@/services/store.service";
import { supabase } from "@/utils/supabase";
import { canManageStore } from "@/utils/workspacePermissions";

const EMPTY_STORE_DETAILS: StoreDetails = {
  address: null,
  locality: null,
  postal_code: null,
  country_code: null,
  contact_email: null,
  contact_phone: null,
  currency_code: null,
  timezone: null,
};

function nullableValue(value: string) {
  return value.trim() || null;
}

export default function StoreSettingsSection() {
  const access = useWorkspace();
  const isStore = access.kind === "store";
  const storeId = isStore ? access.store.id : null;
  const canManage = isStore && canManageStore(access);
  const updateWorkspaceName = access.updateWorkspaceName;
  const [name, setName] = useState(isStore ? access.store.name : "");
  const [details, setDetails] = useState<StoreDetails>(EMPTY_STORE_DETAILS);
  const [loading, setLoading] = useState(Boolean(canManage));
  const [loadError, setLoadError] = useState<string | null>(null);
  const [reloadCount, setReloadCount] = useState(0);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!storeId || !canManage) {
      setLoading(false);
      return;
    }
    let active = true;
    setLoadError(null);
    void (async () => {
      try {
        const { data, error } = await supabase
          .from("stores")
          .select(
            "address, locality, postal_code, country_code, contact_email, contact_phone, currency_code, timezone",
          )
          .eq("id", storeId)
          .maybeSingle();
        if (error) throw error;
        if (!data) throw new Error("Les informations de ce magasin sont introuvables.");
        if (active) setDetails(data);
      } catch (error: unknown) {
        console.error("Could not load store details:", error);
        if (active) {
          const message =
            error instanceof Error ? error.message : "Impossible de charger le magasin.";
          setLoadError(message);
          toast.error(message);
        }
      } finally {
        if (active) setLoading(false);
      }
    })();
    return () => {
      active = false;
    };
  }, [canManage, reloadCount, storeId]);

  const updateDetail = (field: keyof StoreDetails, value: string) => {
    setDetails((current) => ({ ...current, [field]: nullableValue(value) }));
  };

  const handleSave = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!storeId) return;
    setSaving(true);
    try {
      const normalizedDetails = {
        ...details,
        country_code: details.country_code?.toUpperCase() ?? null,
        currency_code: details.currency_code?.toUpperCase() ?? null,
      };
      await updateStore(storeId, name, normalizedDetails);
      setDetails(normalizedDetails);
      updateWorkspaceName(name.trim());
      toast.success("Les informations du magasin ont été enregistrées.");
    } catch (error: unknown) {
      console.error("Store settings update failed:", error);
      toast.error(
        error instanceof Error ? error.message : "Impossible d'enregistrer les informations.",
      );
    } finally {
      setSaving(false);
    }
  };

  if (!canManage) return null;

  return (
    <section className="rounded-xl border border-gray-200 bg-white p-5">
      <h2 className="font-semibold">Informations du magasin</h2>
      {loading ? (
        <div className="flex justify-center py-6">
          <LoadingSpinner />
        </div>
      ) : loadError ? (
        <div className="mt-4">
          <p role="alert" className="text-sm text-red-700">
            {loadError}
          </p>
          <button
            type="button"
            onClick={() => {
              setLoading(true);
              setReloadCount((count) => count + 1);
            }}
            className="mt-3 rounded-lg border px-3 py-2 text-sm"
          >
            Réessayer
          </button>
        </div>
      ) : (
        <form
          onSubmit={(event) => void handleSave(event)}
          className="mt-4 grid gap-3 sm:grid-cols-2"
        >
          <label className="text-xs font-medium text-gray-700 sm:col-span-2">
            Nom du magasin
            <input
              required
              maxLength={160}
              value={name}
              onChange={(event) => setName(event.target.value)}
              className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
            />
          </label>
          <label className="text-xs font-medium text-gray-700 sm:col-span-2">
            Adresse
            <input
              value={details.address ?? ""}
              onChange={(event) => updateDetail("address", event.target.value)}
              className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
            />
          </label>
          <label className="text-xs font-medium text-gray-700">
            Ville
            <input
              value={details.locality ?? ""}
              onChange={(event) => updateDetail("locality", event.target.value)}
              className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
            />
          </label>
          <label className="text-xs font-medium text-gray-700">
            Code postal
            <input
              value={details.postal_code ?? ""}
              onChange={(event) => updateDetail("postal_code", event.target.value)}
              className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
            />
          </label>
          <label className="text-xs font-medium text-gray-700">
            Pays (ISO 3166-1 alpha-2)
            <input
              maxLength={2}
              value={details.country_code ?? ""}
              onChange={(event) => updateDetail("country_code", event.target.value)}
              className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm uppercase"
            />
          </label>
          <label className="text-xs font-medium text-gray-700">
            Devise (ISO 4217)
            <input
              maxLength={3}
              value={details.currency_code ?? ""}
              onChange={(event) => updateDetail("currency_code", event.target.value)}
              className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm uppercase"
            />
          </label>
          <label className="text-xs font-medium text-gray-700">
            Email de contact
            <input
              type="email"
              value={details.contact_email ?? ""}
              onChange={(event) => updateDetail("contact_email", event.target.value)}
              className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
            />
          </label>
          <label className="text-xs font-medium text-gray-700">
            Téléphone
            <input
              value={details.contact_phone ?? ""}
              onChange={(event) => updateDetail("contact_phone", event.target.value)}
              className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
            />
          </label>
          <label className="text-xs font-medium text-gray-700">
            Fuseau horaire
            <input
              value={details.timezone ?? ""}
              onChange={(event) => updateDetail("timezone", event.target.value)}
              placeholder="Europe/Paris"
              className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2 text-sm"
            />
          </label>
          <div className="sm:col-span-2">
            <button
              type="submit"
              disabled={saving || !name.trim()}
              className="rounded-lg bg-primary px-4 py-2 text-sm font-medium text-white disabled:opacity-60"
            >
              {saving ? <LoadingSpinner /> : "Enregistrer"}
            </button>
          </div>
        </form>
      )}
    </section>
  );
}
