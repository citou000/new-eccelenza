import { useEffect, useState } from "react";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import { toast, Toaster } from "sonner";
import LoadingSpinner from "@/components/LoadingSpinner";
import { useAuth } from "@/hooks/useAuth";
import { acceptStoreInvitation } from "@/services/storeWorkflows.service";
import { supabase } from "@/utils/supabase";

export default function AcceptInvitationPage() {
  const { user } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const [searchParams] = useSearchParams();
  const invitationId = searchParams.get("invitation_id");
  const [password, setPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const needsPasswordSetup =
    user?.user_metadata.invitation_id === invitationId &&
    user?.user_metadata.invitation_signup !== true;

  useEffect(() => {
    if (!invitationId) toast.error("Le lien d'invitation est incomplet.");
  }, [invitationId]);

  const handleAccept = async (event: React.SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!user || !invitationId) return;
    if (needsPasswordSetup && password !== confirmPassword) {
      toast.error("Les mots de passe ne correspondent pas.");
      return;
    }

    setSubmitting(true);
    try {
      if (needsPasswordSetup) {
        const { error } = await supabase.auth.updateUser({ password });
        if (error) throw error;
      }
      const storeId = await acceptStoreInvitation(invitationId);
      void navigate(`/${storeId}`, { replace: true });
    } catch (error: unknown) {
      console.error("Store invitation acceptance failed:", error);
      toast.error(error instanceof Error ? error.message : "Impossible d'accepter l'invitation.");
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <>
      <Toaster position="top-center" />
      <main className="flex min-h-screen w-full items-center justify-center bg-gray-50 px-4 py-10">
        <section className="w-full max-w-md rounded-xl border border-gray-200 bg-white p-6">
          <h1 className="text-xl font-semibold">Invitation à une équipe</h1>
          <p className="mt-2 text-sm text-gray-600">
            Connecté comme {user?.email}. Le rôle et le magasin sont déterminés par l'invitation.
          </p>
          {!invitationId ? (
            <p role="alert" className="mt-4 text-sm text-red-700">
              Identifiant d'invitation manquant.
            </p>
          ) : !user ? (
            <div className="mt-5">
              <p className="text-sm text-amber-700">
                Connectez-vous avec l'adresse invitée pour continuer.
              </p>
              <button
                type="button"
                onClick={() =>
                  void navigate("/login", {
                    state: { from: `${location.pathname}${location.search}` },
                  })
                }
                className="mt-3 rounded-lg bg-gray-900 px-4 py-2 text-sm text-white"
              >
                Se connecter
              </button>
              <Link
                to="/signup"
                state={{ from: `${location.pathname}${location.search}` }}
                className="ml-3 text-sm font-medium text-primary hover:underline"
              >
                Créer un compte
              </Link>
            </div>
          ) : (
            <form onSubmit={handleAccept} className="mt-5 space-y-4">
              {needsPasswordSetup && (
                <>
                  <label className="block text-sm font-medium">
                    Choisir un mot de passe
                    <input
                      type="password"
                      minLength={8}
                      required
                      value={password}
                      onChange={(event) => setPassword(event.target.value)}
                      className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2"
                    />
                  </label>
                  <label className="block text-sm font-medium">
                    Confirmer le mot de passe
                    <input
                      type="password"
                      minLength={8}
                      required
                      value={confirmPassword}
                      onChange={(event) => setConfirmPassword(event.target.value)}
                      className="mt-1 w-full rounded-lg border border-gray-300 px-3 py-2"
                    />
                  </label>
                </>
              )}
              <button
                type="submit"
                disabled={submitting}
                className="flex w-full justify-center rounded-lg bg-primary px-4 py-2.5 text-sm font-medium text-white disabled:opacity-60"
              >
                {submitting ? <LoadingSpinner /> : "Accepter l'invitation"}
              </button>
            </form>
          )}
        </section>
      </main>
    </>
  );
}
