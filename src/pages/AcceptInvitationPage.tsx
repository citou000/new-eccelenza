import { useEffect, useState } from "react";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import { Eye, EyeOff, Lock, User } from "lucide-react";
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
  const [fullName, setFullName] = useState(() =>
    typeof user?.user_metadata.full_name === "string" ? user.user_metadata.full_name : "",
  );
  const [password, setPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [showPasswordConfirm, setShowPasswordConfirm] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const needsPasswordSetup =
    user?.user_metadata.invitation_id === invitationId &&
    user?.user_metadata.invitation_signup !== true &&
    user?.user_metadata.invitation_password_set !== true;

  useEffect(() => {
    if (!invitationId) toast.error("Le lien d'invitation est incomplet.");
  }, [invitationId]);

  const handleAccept = async (event: React.SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!user || !invitationId) return;
    if (needsPasswordSetup) {
      if (!fullName.trim()) {
        toast.error("Veuillez renseigner vos nom et prénoms.");
        return;
      }
      if (password.length < 8) {
        toast.error("Le mot de passe doit contenir au moins 8 caractères.");
        return;
      }
      if (password !== confirmPassword) {
        toast.error("Les mots de passe ne correspondent pas.");
        return;
      }
    }

    setSubmitting(true);
    try {
      if (needsPasswordSetup) {
        const name = fullName.trim();
        const { error: profileError } = await supabase
          .from("profiles")
          .update({ full_name: name })
          .eq("id", user.id);
        if (profileError) throw new Error("Impossible d'enregistrer vos nom et prénoms.");
        const { error } = await supabase.auth.updateUser({
          password,
          data: { full_name: name, invitation_password_set: true },
        });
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
                  <div>
                    <label htmlFor="accept-name" className="block text-sm font-medium">
                      Nom et prénoms
                    </label>
                    <div className="relative mt-1">
                      <User className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-gray-400" />
                      <input
                        id="accept-name"
                        type="text"
                        autoComplete="name"
                        required
                        disabled={submitting}
                        value={fullName}
                        onChange={(event) => setFullName(event.target.value)}
                        placeholder="John Doe"
                        className="w-full rounded-lg border border-gray-300 py-2 pl-9 pr-3 text-sm"
                      />
                    </div>
                  </div>
                  <div>
                    <label htmlFor="accept-password" className="block text-sm font-medium">
                      Choisir un mot de passe
                    </label>
                    <div className="relative mt-1">
                      <Lock className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-gray-400" />
                      <input
                        id="accept-password"
                        type={showPassword ? "text" : "password"}
                        autoComplete="new-password"
                        minLength={8}
                        required
                        disabled={submitting}
                        value={password}
                        onChange={(event) => setPassword(event.target.value)}
                        className="w-full rounded-lg border border-gray-300 py-2 pl-9 pr-10 text-sm"
                      />
                      <button
                        type="button"
                        tabIndex={-1}
                        aria-label={
                          showPassword ? "Masquer le mot de passe" : "Afficher le mot de passe"
                        }
                        onClick={() => setShowPassword(!showPassword)}
                        className="absolute right-3 top-1/2 -translate-y-1/2 cursor-pointer text-gray-400 hover:text-gray-600"
                      >
                        {showPassword ? <EyeOff size={16} /> : <Eye size={16} />}
                      </button>
                    </div>
                  </div>
                  <div>
                    <label htmlFor="accept-password-confirm" className="block text-sm font-medium">
                      Confirmer le mot de passe
                    </label>
                    <div className="relative mt-1">
                      <Lock className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-gray-400" />
                      <input
                        id="accept-password-confirm"
                        type={showPasswordConfirm ? "text" : "password"}
                        autoComplete="new-password"
                        minLength={8}
                        required
                        disabled={submitting}
                        value={confirmPassword}
                        onChange={(event) => setConfirmPassword(event.target.value)}
                        className="w-full rounded-lg border border-gray-300 py-2 pl-9 pr-10 text-sm"
                      />
                      <button
                        type="button"
                        tabIndex={-1}
                        aria-label={
                          showPasswordConfirm
                            ? "Masquer le mot de passe"
                            : "Afficher le mot de passe"
                        }
                        onClick={() => setShowPasswordConfirm(!showPasswordConfirm)}
                        className="absolute right-3 top-1/2 -translate-y-1/2 cursor-pointer text-gray-400 hover:text-gray-600"
                      >
                        {showPasswordConfirm ? <EyeOff size={16} /> : <Eye size={16} />}
                      </button>
                    </div>
                  </div>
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
