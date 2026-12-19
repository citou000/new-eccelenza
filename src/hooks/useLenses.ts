import { useCallback, useEffect, useState } from "react";
import { createLens, fetchLenses } from "@/services/products.services";
import type { LensData, LensSubmission } from "@/types/lens.types";

export function useLenses(organizationId: string | undefined) {
  const [lenses, setLenses] = useState<LensData[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<Error | null>(null);
  const [version, setVersion] = useState(0); // bump to refetch

  useEffect(() => {
    if (!organizationId) return;
    let cancelled = false; // ignore stale responses (org switch / unmount)

    async function load(id: string) {
      setIsLoading(true);
      try {
        const data = await fetchLenses(id);
        if (!cancelled) {
          setLenses(data);
          setError(null);
        }
      } catch (e) {
        if (!cancelled) setError(e as Error);
      } finally {
        if (!cancelled) setIsLoading(false);
      }
    }
    void load(organizationId);

    return () => {
      cancelled = true;
    };
  }, [organizationId, version]);

  const reload = useCallback(() => setVersion((v) => v + 1), []);

  const addLens = useCallback(
    async (lens: LensSubmission) => {
      if (!organizationId) throw new Error("Magasin introuvable");
      await createLens(organizationId, lens); // throws → the page shows the toast
      reload();
    },
    [organizationId, reload],
  );

  // setLenses is exposed temporarily: handleUpdateQuantity still needs it until updateStock moves into this hook (P0-2)
  return { lenses, setLenses, isLoading, error, reload, addLens };
}
