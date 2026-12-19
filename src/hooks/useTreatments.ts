import { useEffect, useState } from "react";
import { fetchTreatments } from "@/services/products.services";
import type { Treatment } from "@/types/lens.types";

export function useTreatments() {
  const [treatments, setTreatments] = useState<Treatment[]>([]);
  const [error, setError] = useState<Error | null>(null);

  useEffect(() => {
    let cancelled = false;
    fetchTreatments()
      .then((data) => {
        if (!cancelled) {
          setTreatments(data);
          setError(null);
        }
      })
      .catch((err) => {
        if (!cancelled) {
          setError(err as Error);
        }
      });
    return () => {
      cancelled = true;
    };
  }, []);

  return { treatments, error };
}
