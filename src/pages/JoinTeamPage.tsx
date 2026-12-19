import { useEffect, useState } from "react";
import { Link, useNavigate } from "react-router";
import { useAuth } from "@/hooks/useAuth";
import { loadUserWorkspaces } from "@/services/store.service";
import LoadingSpinner from "@/components/LoadingSpinner";
import { getHomeWorkspace, getWorkspaceLandingPath } from "@/utils/workspaceNavigation";

export default function JoinTeamPage() {
  const { user } = useAuth();
  const navigate = useNavigate();
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    if (!user) return;
    let active = true;
    setLoading(true);
    setLoadError(null);
    void loadUserWorkspaces(user.id)
      .then((items) => {
        if (!active) return;
        const home = getHomeWorkspace(items);
        if (home) {
          void navigate(getWorkspaceLandingPath(home), { replace: true });
          return;
        }
        setLoading(false);
      })
      .catch((error: unknown) => {
        if (!active) return;
        console.error("Could not load the user's workspaces:", error);
        setLoadError(error instanceof Error ? error.message : "Impossible de charger vos espaces.");
        setLoading(false);
      });

    return () => {
      active = false;
    };
  }, [user, navigate, attempt]);

  return (
    <main className="min-h-full w-full bg-gray-50 px-4 py-10 text-gray-900">
      <div className="mx-auto max-w-3xl space-y-6">
        {loading ? (
          <div className="flex justify-center py-12">
            <LoadingSpinner />
          </div>
        ) : loadError ? (
          <section className="rounded-xl border border-gray-200 bg-white p-6">
            <h1 className="text-lg font-semibold text-gray-900">Chargement impossible</h1>
            <p role="alert" className="mt-2 text-sm text-red-700">
              {loadError}
            </p>
            <button
              type="button"
              onClick={() => setAttempt((value) => value + 1)}
              className="mt-4 rounded-lg bg-gray-900 px-4 py-2 text-sm text-white"
            >
              Réessayer
            </button>
          </section>
        ) : (
          <section className="rounded-xl border border-gray-200 bg-white p-6">
            <h1 className="text-xl font-semibold">Aucun accès magasin</h1>
            <p className="mt-2 text-sm text-gray-600">
              Un administrateur doit vous inviter dans un magasin. Si vous souhaitez créer un
              magasin, inscrivez-vous avec une autre adresse email.
            </p>
            <div className="mt-4 flex gap-4 text-sm">
              <Link to="/signup" className="text-primary hover:underline">
                Créer un magasin
              </Link>
            </div>
          </section>
        )}
      </div>
    </main>
  );
}
