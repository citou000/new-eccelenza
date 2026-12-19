import { Mail, Lock, Eye, EyeOff, User, Building2, CheckCircle2, ArrowRight } from "lucide-react";
import { useState } from "react";
import { Link, useLocation } from "react-router";
import { supabase } from "@/utils/supabase";
import { toast, Toaster } from "sonner";
import LoadingSpinner from "./LoadingSpinner";
import { getAuthErrorMessage } from "@/utils/authErrors";
import { getSafeReturnPath } from "@/utils/authRedirect";

export default function SignUp() {
  const location = useLocation();
  const state = location.state as { from?: unknown } | null;
  const returnPath = getSafeReturnPath(state?.from);
  const invitationTarget = returnPath ? new URL(returnPath, window.location.origin) : null;
  const invitationId =
    invitationTarget?.pathname === "/accept-invitation"
      ? invitationTarget.searchParams.get("invitation_id")
      : null;
  const invitationRedirectTo =
    invitationId && invitationTarget ? invitationTarget.toString() : undefined;
  const [showPassword, setShowPassword] = useState<boolean>(false);
  const [showPasswordConfirm, setShowPasswordConfirm] = useState<boolean>(false);
  const [isLoading, setIsLoading] = useState<boolean>(false);
  const [isSignedUp, setIsSignedUp] = useState<boolean>(false);
  const [resending, setResending] = useState<boolean>(false);

  const [formData, setFormData] = useState({
    fullName: "",
    companyName: "",
    email: "",
    password: "",
    confirmPassword: "",
  });

  const handleSubmit = async (e: React.SubmitEvent<HTMLFormElement>) => {
    e.preventDefault();

    if (!formData.fullName.trim()) {
      toast.error("Veuillez renseigner votre nom complet.");
      return;
    }
    if (!invitationId && !formData.companyName.trim()) {
      toast.error("Veuillez renseigner le nom de votre magasin.");
      return;
    }
    if (!formData.email.includes("@")) {
      toast.error("L'adresse email n'est pas valide.");
      return;
    }
    if (formData.password.length < 6) {
      toast.error("Le mot de passe doit contenir au moins 6 caractères.");
      return;
    }
    if (formData.password !== formData.confirmPassword) {
      toast.error("Les mots de passe ne correspondent pas.");
      return;
    }

    setIsLoading(true);

    try {
      const { data, error: signUpError } = await supabase.auth.signUp({
        email: formData.email,
        password: formData.password,
        options: {
          data: invitationId
            ? {
                full_name: formData.fullName,
                invitation_id: invitationId,
                invitation_signup: true,
              }
            : {
                full_name: formData.fullName,
                signup_kind: "store",
                store_name: formData.companyName.trim(),
              },
          ...(invitationRedirectTo ? { emailRedirectTo: invitationRedirectTo } : {}),
        },
      });

      if (signUpError) {
        toast.error(getAuthErrorMessage(signUpError));
        setIsLoading(false);
        return;
      }

      if (data.user && data.session === null) {
        setIsSignedUp(true);
      }
    } catch (err) {
      toast.error(getAuthErrorMessage(err));
    } finally {
      setIsLoading(false);
    }
  };

  const handleResendEmail = async () => {
    setResending(true);
    try {
      const { error } = await supabase.auth.resend({
        type: "signup",
        email: formData.email,
        ...(invitationRedirectTo ? { options: { emailRedirectTo: invitationRedirectTo } } : {}),
      });
      if (error) throw error;
      toast.success("Un nouvel email de confirmation a été envoyé !");
    } catch (err) {
      toast.error(getAuthErrorMessage(err));
    } finally {
      setResending(false);
    }
  };

  const handleChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const { name, value } = e.target;
    setFormData((prev) => ({ ...prev, [name]: value }));
  };

  return (
    <>
      <Toaster />
      <div className="w-full max-w-sm transition-all duration-300 ease-in-out">
        {isSignedUp ? (
          /* Écran de confirmation d'email */
          <div className="space-y-6 text-center animate-in fade-in zoom-in-95 duration-300">
            <div className="mx-auto flex size-14 items-center justify-center rounded-full bg-emerald-100 text-emerald-600">
              <CheckCircle2 className="size-8" />
            </div>

            <div className="space-y-2">
              <h1 className="text-2xl font-bold text-gray-900">
                {invitationId ? "Confirmez votre adresse e-mail" : "Vérifiez votre boîte mail"}
              </h1>
              <p className="text-sm text-gray-600 leading-relaxed">
                {invitationId
                  ? "Un lien de confirmation a été envoyé à l'adresse invitée :"
                  : "Un lien de confirmation a été envoyé à l'adresse :"}
                <br />
                <span className="font-semibold text-gray-900">{formData.email}</span>
              </p>
            </div>

            <div className="rounded-lg bg-gray-50 border border-gray-100 p-4 text-xs text-gray-500 text-left space-y-2">
              <p className="font-medium text-gray-700">Prochaines étapes :</p>
              <ol className="list-decimal list-inside space-y-1">
                <li>Ouvrez votre messagerie.</li>
                <li>Cliquez sur le lien reçu dans l'email si la confirmation est activée.</li>
                {invitationId ? (
                  <li>Reprenez l'invitation pour rejoindre votre magasin.</li>
                ) : (
                  <li>Votre espace magasin sera prêt après connexion.</li>
                )}
              </ol>
            </div>

            <div className="space-y-3 pt-2">
              <a
                href={`https://${formData.email.split("@")[1] || "gmail.com"}`}
                target="_blank"
                rel="noopener noreferrer"
                className="w-full bg-primary hover:bg-primary/90 text-white font-medium py-2.5 rounded-lg transition-all text-sm inline-flex justify-center items-center gap-2"
              >
                Ouvrir ma messagerie <ArrowRight size={16} />
              </a>

              <button
                type="button"
                onClick={handleResendEmail}
                disabled={resending}
                className="w-full text-xs text-gray-500 hover:text-gray-700 font-medium py-2"
              >
                {resending ? "Envoi en cours..." : "Pas reçu d'email ? Renvoyer"}
              </button>
            </div>

            <div className="border-t border-gray-100 pt-4">
              <p className="text-xs text-gray-600 text-center">
                Avez-vous déjà un compte ?{" "}
                <Link
                  to="/login"
                  state={location.state}
                  className="text-primary hover:underline font-medium"
                >
                  Se connecter
                </Link>
              </p>
            </div>
          </div>
        ) : (
          /* Formulaire d'inscription */
          <form onSubmit={handleSubmit} className="space-y-4">
            <div>
              <h1 className="text-3xl font-bold text-gray-900">Créer un compte</h1>
              <p className="text-sm text-gray-600 mt-1">
                {invitationId
                  ? "Créez votre compte pour accepter l'invitation à rejoindre un magasin."
                  : "Créez votre compte et l'espace de votre magasin"}
              </p>
            </div>

            {!invitationId && (
              <div>
                <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                  Nom du magasin
                </label>
                <div className="relative w-full">
                  <Building2 className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-gray-400" />
                  <input
                    type="text"
                    name="companyName"
                    value={formData.companyName}
                    onChange={handleChange}
                    placeholder="Optique Excellence"
                    required
                    maxLength={160}
                    disabled={isLoading}
                    className="w-full pl-9 pr-4 py-2.5 text-sm bg-gray-50 border border-gray-200 rounded-lg focus:outline-none focus:border-primary/50 focus:bg-white transition-colors"
                  />
                </div>
              </div>
            )}

            {/* Nom complet */}
            <div>
              <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                Nom Complet
              </label>
              <div className="relative w-full">
                <User className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-gray-400" />
                <input
                  type="text"
                  name="fullName"
                  value={formData.fullName}
                  onChange={handleChange}
                  placeholder="John Doe"
                  required
                  disabled={isLoading}
                  className="w-full pl-9 pr-4 py-2.5 text-sm bg-gray-50 border border-gray-200 rounded-lg focus:outline-none focus:border-primary/50 focus:bg-white transition-colors"
                />
              </div>
            </div>

            {/* Email */}
            <div>
              <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                Adresse Email
              </label>
              <div className="relative w-full">
                <Mail className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-gray-400" />
                <input
                  type="email"
                  name="email"
                  value={formData.email}
                  onChange={handleChange}
                  placeholder="nom@optique.com"
                  required
                  disabled={isLoading}
                  className="w-full pl-9 pr-4 py-2.5 text-sm bg-gray-50 border border-gray-200 rounded-lg focus:outline-none focus:border-primary/50 focus:bg-white transition-colors"
                />
              </div>
            </div>

            {/* Mot de passe */}
            <div>
              <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                Mot de passe
              </label>
              <div className="relative">
                <Lock className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-gray-400" />
                <input
                  type={showPassword ? "text" : "password"}
                  name="password"
                  value={formData.password}
                  onChange={handleChange}
                  placeholder="••••••••"
                  required
                  disabled={isLoading}
                  className="w-full pl-9 pr-10 py-2.5 text-sm bg-gray-50 border border-gray-200 rounded-lg focus:outline-none focus:border-primary/50 focus:bg-white transition-colors"
                />
                <button
                  type="button"
                  tabIndex={-1}
                  onClick={() => setShowPassword(!showPassword)}
                  className="absolute right-3 top-1/2 -translate-y-1/2 text-gray-400 hover:text-gray-600 cursor-pointer"
                >
                  {showPassword ? <EyeOff size={16} /> : <Eye size={16} />}
                </button>
              </div>
            </div>

            {/* Confirmer le mot de passe */}
            <div>
              <label className="block text-xs font-semibold text-gray-700 uppercase mb-1">
                Confirmer le mot de passe
              </label>
              <div className="relative">
                <Lock className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-gray-400" />
                <input
                  type={showPassword ? "text" : "password"}
                  name="confirmPassword"
                  value={formData.confirmPassword}
                  onChange={handleChange}
                  placeholder="••••••••"
                  required
                  disabled={isLoading}
                  className="w-full pl-9 pr-10 py-2.5 text-sm bg-gray-50 border border-gray-200 rounded-lg focus:outline-none focus:border-primary/50 focus:bg-white transition-colors"
                />
                <button
                  type="button"
                  tabIndex={-1}
                  onClick={() => setShowPasswordConfirm(!showPasswordConfirm)}
                  className="absolute right-3 top-1/2 -translate-y-1/2 text-gray-400 hover:text-gray-600 cursor-pointer"
                >
                  {showPasswordConfirm ? <EyeOff size={16} /> : <Eye size={16} />}
                </button>
              </div>
            </div>

            {/* Bouton d'action principal */}
            <button
              type="submit"
              disabled={isLoading}
              className="w-full bg-primary hover:bg-primary/90 text-white font-medium py-2.5 rounded-lg transition-all text-sm cursor-pointer disabled:opacity-50 flex justify-center items-center h-10 mt-2"
            >
              {isLoading ? <LoadingSpinner /> : "S'inscrire"}
            </button>

            <p className="text-xs text-gray-600 text-center">
              Avez-vous déjà un compte ?{" "}
              <Link
                to="/login"
                state={location.state}
                className="text-primary hover:underline font-medium"
              >
                Se connecter
              </Link>
            </p>
          </form>
        )}
      </div>
    </>
  );
}
