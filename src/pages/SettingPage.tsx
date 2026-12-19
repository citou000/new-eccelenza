import { useEffect, useState, type FormEvent } from "react";
import {
  ArrowLeft,
  Eye,
  EyeOff,
  LoaderCircle,
  LockKeyhole,
  Mail,
  Moon,
  Sun,
  UserRound,
} from "lucide-react";
import { useLocation, useNavigate, useParams } from "react-router";
import { toast, Toaster } from "sonner";

import { supabase } from "@/utils/supabase";
import { useTheme } from "@/hooks/useTheme";
import StoreSettingsSection from "@/features/stores/StoreSettingsSection";

// Passe cette constante à false pour désactiver
// temporairement ou définitivement la modification de l'e-mail.
const ENABLE_EMAIL_CHANGE = true;

export default function SettingPage({
  showStoreSettings = false,
}: {
  showStoreSettings?: boolean;
}) {
  const navigate = useNavigate();
  const location = useLocation();
  const { id: organizationId } = useParams<{ id: string }>();
  const { theme, setTheme } = useTheme();
  const [email, setEmail] = useState("");
  const [loading, setLoading] = useState(true);

  // Formulaire e-mail
  const [newEmail, setNewEmail] = useState("");
  const [emailLoading, setEmailLoading] = useState(false);

  // Formulaire mot de passe
  const [currentPassword, setCurrentPassword] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [passwordLoading, setPasswordLoading] = useState(false);

  const [showCurrentPassword, setShowCurrentPassword] = useState(false);
  const [showNewPassword, setShowNewPassword] = useState(false);
  const [showConfirmPassword, setShowConfirmPassword] = useState(false);

  useEffect(() => {
    async function loadUser() {
      const { data, error } = await supabase.auth.getUser();

      if (error) {
        toast.error("Impossible de récupérer ton compte.");
        setLoading(false);
        return;
      }

      if (!data.user) {
        toast.error("Tu dois être connecté pour accéder aux paramètres.");
        setLoading(false);
        return;
      }

      setEmail(data.user.email ?? "");
      setNewEmail(data.user.email ?? "");
      setLoading(false);
    }

    void loadUser();
  }, []);

  async function handleEmailChange(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();

    const normalizedEmail = newEmail.trim().toLowerCase();

    if (!normalizedEmail) {
      toast.error("Saisis une adresse e-mail.");
      return;
    }

    if (normalizedEmail === email.toLowerCase()) {
      toast.error("Cette adresse est déjà utilisée par ton compte.");
      return;
    }

    setEmailLoading(true);

    try {
      const { error } = await supabase.auth.updateUser({
        email: normalizedEmail,
      });

      if (error) {
        throw error;
      }

      toast.success(
        "Demande envoyée ! Consulte ta nouvelle boîte e-mail pour confirmer le changement.",
      );
    } catch (error) {
      const message =
        error instanceof Error ? error.message : "Impossible de modifier l'adresse e-mail.";

      toast.error(message);
    } finally {
      setEmailLoading(false);
    }
  }

  async function handlePasswordChange(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();

    if (!currentPassword || !newPassword || !confirmPassword) {
      toast.error("Remplis tous les champs du mot de passe.");
      return;
    }

    if (newPassword.length < 8) {
      toast.error("Le nouveau mot de passe doit contenir au moins 8 caractères.");
      return;
    }

    if (newPassword !== confirmPassword) {
      toast.error("Les deux nouveaux mots de passe ne correspondent pas.");
      return;
    }

    if (currentPassword === newPassword) {
      toast.error("Choisis un mot de passe différent de l'ancien.");
      return;
    }

    if (!email) {
      toast.error("Impossible de récupérer l'adresse de ton compte.");
      return;
    }

    setPasswordLoading(true);

    try {
      // Vérifier le mot de passe actuel.
      const { error: signInError } = await supabase.auth.signInWithPassword({
        email,
        password: currentPassword,
      });

      if (signInError) {
        throw new Error("Le mot de passe actuel est incorrect.");
      }

      // Modifier le mot de passe du compte existant.
      const { error: updateError } = await supabase.auth.updateUser({
        password: newPassword,
      });

      if (updateError) {
        throw updateError;
      }

      setCurrentPassword("");
      setNewPassword("");
      setConfirmPassword("");

      toast.success("Ton mot de passe a été modifié avec succès.");
    } catch (error) {
      const message =
        error instanceof Error ? error.message : "Impossible de modifier le mot de passe.";

      toast.error(message);
    } finally {
      setPasswordLoading(false);
    }
  }

  if (loading) {
    return (
      <div className="flex min-h-[300px] items-center justify-center">
        <LoaderCircle className="h-6 w-6 animate-spin text-gray-400" />
      </div>
    );
  }

  const locationState = location.state as { from?: unknown } | null;
  const returnTo =
    typeof locationState?.from === "string" &&
    locationState.from.startsWith("/") &&
    !locationState.from.startsWith("//")
      ? locationState.from
      : "/";

  return (
    <div className="w-full min-h-full bg-gray-50 p-4 sm:p-6 lg:p-8 text-gray-900">
      <Toaster position="top-center" />
      <div className="mx-auto w-full max-w-3xl space-y-8 pb-10">
        {!organizationId && (
          <button
            type="button"
            onClick={() => void navigate(returnTo)}
            className="flex items-center gap-1.5 text-xs text-gray-500 hover:text-gray-800 transition-colors cursor-pointer"
          >
            <ArrowLeft className="size-4" />
            <span>Retour</span>
          </button>
        )}

        {/* En-tête */}
        <div>
          <h1 className="text-xl sm:text-2xl font-bold tracking-tight text-gray-900">
            Paramètres du compte
          </h1>
          <p className="mt-1 text-xs sm:text-sm text-gray-500">
            Gère tes informations de connexion et la sécurité de ton compte Eccelenza.
          </p>
        </div>

        <section className="rounded-xl border border-gray-200 bg-white p-6 shadow-xs">
          <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
            <div className="flex items-center gap-3">
              <div className="rounded-lg bg-gray-100 p-2 text-gray-700">
                {theme === "dark" ? <Moon className="h-5 w-5" /> : <Sun className="h-5 w-5" />}
              </div>
              <div>
                <h2 className="text-sm font-semibold text-gray-900">Apparence</h2>
                <p className="text-xs text-gray-500">Choisis le thème clair ou sombre.</p>
              </div>
            </div>
            <button
              type="button"
              role="switch"
              aria-checked={theme === "dark"}
              onClick={() => setTheme(theme === "dark" ? "light" : "dark")}
              className={`relative inline-flex h-6 w-11 shrink-0 cursor-pointer items-center rounded-full transition-colors ${
                theme === "dark" ? "bg-primary" : "bg-gray-300"
              }`}
            >
              <span className="sr-only">Activer le thème sombre</span>
              <span
                className={`inline-block size-5 transform rounded-full bg-white shadow transition-transform ${
                  theme === "dark" ? "translate-x-5" : "translate-x-0.5"
                }`}
              />
            </button>
          </div>
          <p className="mt-3 text-right text-xs text-gray-500">
            Thème {theme === "dark" ? "sombre" : "clair"}
          </p>
        </section>

        {showStoreSettings && <StoreSettingsSection />}

        {/* Informations du compte */}
        <section className="rounded-xl border border-gray-200 bg-white p-6 shadow-xs">
          <div className="mb-5 flex items-center gap-3">
            <div className="rounded-lg bg-gray-100 p-2 text-gray-700">
              <UserRound className="h-5 w-5" />
            </div>

            <div>
              <h2 className="text-sm font-semibold text-gray-900">Mon compte</h2>
              <p className="text-xs text-gray-500">Informations de connexion actuelles</p>
            </div>
          </div>

          <div className="space-y-2">
            <label className="text-xs font-medium text-gray-700">Adresse e-mail actuelle</label>

            <div className="flex items-center gap-3 rounded-lg border border-gray-200 bg-gray-50 px-3 py-2.5">
              <Mail className="h-4 w-4 shrink-0 text-gray-400" />
              <span className="min-w-0 break-all text-xs font-medium text-gray-800">{email}</span>
            </div>
          </div>
        </section>

        {/* Modification de l'adresse e-mail */}
        {ENABLE_EMAIL_CHANGE && (
          <section className="rounded-xl border border-gray-200 bg-white p-6 shadow-xs">
            <div className="mb-5 flex items-center gap-3">
              <div className="rounded-lg bg-gray-100 p-2 text-gray-700">
                <Mail className="h-5 w-5" />
              </div>

              <div>
                <h2 className="text-sm font-semibold text-gray-900">Modifier l'adresse e-mail</h2>
                <p className="text-xs text-gray-500">Configure ton adresse e-mail de connexion.</p>
              </div>
            </div>

            <form onSubmit={handleEmailChange} className="space-y-4">
              <div className="space-y-1">
                <label htmlFor="new-email" className="text-xs font-medium text-gray-700">
                  Nouvelle adresse e-mail
                </label>

                <input
                  id="new-email"
                  type="email"
                  autoComplete="email"
                  required
                  value={newEmail}
                  onChange={(event) => setNewEmail(event.target.value)}
                  placeholder="nom@exemple.com"
                  className="w-full rounded-lg border border-gray-200 bg-white px-3 py-2 text-xs text-gray-900 outline-none transition focus:border-primary focus:ring-1 focus:ring-primary"
                />
              </div>

              <div className="rounded-lg border border-amber-200 bg-amber-50 p-3">
                <p className="text-xs text-amber-800">
                  Supabase peut demander une confirmation sur l'ancienne et la nouvelle adresse. Le
                  changement n'est pas nécessairement immédiat.
                </p>
              </div>

              <button
                type="submit"
                disabled={emailLoading}
                className="inline-flex items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2 text-xs font-medium text-white transition hover:bg-primary/90 disabled:cursor-not-allowed disabled:opacity-60 cursor-pointer"
              >
                {emailLoading && <LoaderCircle className="h-4 w-4 animate-spin" />}
                {emailLoading ? "Envoi en cours..." : "Modifier l'adresse"}
              </button>
            </form>
          </section>
        )}

        {/* Modification du mot de passe */}
        <section className="rounded-xl border border-gray-200 bg-white p-6 shadow-xs">
          <div className="mb-5 flex items-center gap-3">
            <div className="rounded-lg bg-gray-100 p-2 text-gray-700">
              <LockKeyhole className="h-5 w-5" />
            </div>

            <div>
              <h2 className="text-sm font-semibold text-gray-900">Modifier le mot de passe</h2>
              <p className="text-xs text-gray-500">
                Choisis un mot de passe fort pour protéger ton compte.
              </p>
            </div>
          </div>

          <form onSubmit={handlePasswordChange} className="space-y-4">
            {/* Mot de passe actuel */}
            <div className="space-y-1">
              <label htmlFor="current-password" className="text-xs font-medium text-gray-700">
                Mot de passe actuel
              </label>

              <div className="relative">
                <input
                  id="current-password"
                  type={showCurrentPassword ? "text" : "password"}
                  autoComplete="current-password"
                  required
                  value={currentPassword}
                  onChange={(event) => setCurrentPassword(event.target.value)}
                  className="w-full rounded-lg border border-gray-200 bg-white px-3 py-2 pr-10 text-xs text-gray-900 outline-none transition focus:border-primary focus:ring-1 focus:ring-primary"
                />

                <button
                  type="button"
                  onClick={() => setShowCurrentPassword((value) => !value)}
                  aria-label={
                    showCurrentPassword
                      ? "Masquer le mot de passe actuel"
                      : "Afficher le mot de passe actuel"
                  }
                  className="absolute inset-y-0 right-0 flex items-center px-3 text-gray-400 hover:text-gray-600 cursor-pointer"
                >
                  {showCurrentPassword ? (
                    <EyeOff className="h-4 w-4" />
                  ) : (
                    <Eye className="h-4 w-4" />
                  )}
                </button>
              </div>
            </div>

            {/* Nouveau mot de passe */}
            <div className="space-y-1">
              <label htmlFor="new-password" className="text-xs font-medium text-gray-700">
                Nouveau mot de passe
              </label>

              <div className="relative">
                <input
                  id="new-password"
                  type={showNewPassword ? "text" : "password"}
                  autoComplete="new-password"
                  required
                  minLength={8}
                  value={newPassword}
                  onChange={(event) => setNewPassword(event.target.value)}
                  className="w-full rounded-lg border border-gray-200 bg-white px-3 py-2 pr-10 text-xs text-gray-900 outline-none transition focus:border-primary focus:ring-1 focus:ring-primary"
                />

                <button
                  type="button"
                  onClick={() => setShowNewPassword((value) => !value)}
                  aria-label={
                    showNewPassword
                      ? "Masquer le nouveau mot de passe"
                      : "Afficher le nouveau mot de passe"
                  }
                  className="absolute inset-y-0 right-0 flex items-center px-3 text-gray-400 hover:text-gray-600 cursor-pointer"
                >
                  {showNewPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
                </button>
              </div>

              <p className="text-[11px] text-gray-500">Au moins 8 caractères.</p>
            </div>

            {/* Confirmation */}
            <div className="space-y-1">
              <label htmlFor="confirm-password" className="text-xs font-medium text-gray-700">
                Confirmer le nouveau mot de passe
              </label>

              <div className="relative">
                <input
                  id="confirm-password"
                  type={showConfirmPassword ? "text" : "password"}
                  autoComplete="new-password"
                  required
                  minLength={8}
                  value={confirmPassword}
                  onChange={(event) => setConfirmPassword(event.target.value)}
                  className="w-full rounded-lg border border-gray-200 bg-white px-3 py-2 pr-10 text-xs text-gray-900 outline-none transition focus:border-primary focus:ring-1 focus:ring-primary"
                />

                <button
                  type="button"
                  onClick={() => setShowConfirmPassword((value) => !value)}
                  aria-label={
                    showConfirmPassword ? "Masquer la confirmation" : "Afficher la confirmation"
                  }
                  className="absolute inset-y-0 right-0 flex items-center px-3 text-gray-400 hover:text-gray-600 cursor-pointer"
                >
                  {showConfirmPassword ? (
                    <EyeOff className="h-4 w-4" />
                  ) : (
                    <Eye className="h-4 w-4" />
                  )}
                </button>
              </div>
            </div>

            <button
              type="submit"
              disabled={passwordLoading}
              className="inline-flex items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2 text-xs font-medium text-white transition hover:bg-primary/90 disabled:cursor-not-allowed disabled:opacity-60 cursor-pointer"
            >
              {passwordLoading && <LoaderCircle className="h-4 w-4 animate-spin" />}
              {passwordLoading ? "Modification en cours..." : "Modifier le mot de passe"}
            </button>
          </form>
        </section>
      </div>
    </div>
  );
}
