import { Mail, Lock, Eye, EyeOff } from "lucide-react";
import { useState } from "react";
import { Link, useLocation } from "react-router";
import { supabase } from "@/utils/supabase";
import { toast, Toaster } from "sonner";
import LoadingSpinner from "./LoadingSpinner";
import { getAuthErrorMessage } from "@/utils/authErrors";

export default function Login() {
  const location = useLocation();
  const [showPassword, setShowPassword] = useState<boolean>(false);
  const [isLoading, setIsLoading] = useState<boolean>(false);

  const [formData, setFormData] = useState({
    email: "",
    password: "",
  });

  const handleSubmit = async (e: React.SubmitEvent<HTMLFormElement>) => {
    e.preventDefault();

    // Validation légère d'entrée
    if (!formData.email.includes("@")) {
      toast.error("L'adresse email n'est pas valide.");
      return;
    }

    setIsLoading(true);

    try {
      const { error: loginError } = await supabase.auth.signInWithPassword({
        email: formData.email,
        password: formData.password,
      });

      if (loginError) {
        toast.error(getAuthErrorMessage(loginError));
        setIsLoading(false);
        return;
      }

      // Succès : Le Guard 'PublicRoute' écoute le changement de session dans Supabase
      // et redirige automatiquement vers '/' ou '/join-team'.
    } catch (err) {
      toast.error(getAuthErrorMessage(err));
      setIsLoading(false);
    }
  };

  const handleChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const { name, value } = e.target;
    setFormData((prev) => ({ ...prev, [name]: value }));
  };

  return (
    <>
      <Toaster />
      <form onSubmit={handleSubmit} className="space-y-4 w-full max-w-sm">
        <div className="space-y-4">
          <div>
            <h1 className="text-3xl font-bold text-gray-900">Bienvenue sur Eccelenza</h1>
            <p className="text-sm text-gray-600 mt-1">
              Connectez-vous pour accéder à l'espace de gestion
            </p>
          </div>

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
                placeholder="nom@gmail.com"
                required
                disabled={isLoading}
                className="w-full pl-9 pr-4 py-2.5 text-sm bg-gray-50 border border-gray-200 rounded-lg focus:outline-none focus:border-primary/50 focus:bg-white transition-colors"
              />
            </div>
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
              onClick={() => setShowPassword(!showPassword)}
              className="absolute right-3 top-1/2 -translate-y-1/2 text-gray-400 hover:text-gray-600 cursor-pointer"
            >
              {showPassword ? <EyeOff size={16} /> : <Eye size={16} />}
            </button>
          </div>
        </div>

        {/* Mot de passe oublié */}
        <div className="flex justify-end">
          <Link to="/forgot-password" className="text-xs text-primary hover:underline font-medium">
            Mot de passe oublié ?
          </Link>
        </div>

        {/* Bouton d'action principal */}
        <button
          type="submit"
          disabled={isLoading}
          className="w-full bg-primary hover:bg-primary/90 text-white font-medium py-2.5 rounded-lg transition-all text-sm cursor-pointer disabled:opacity-50 flex justify-center items-center h-10"
        >
          {isLoading ? <LoadingSpinner /> : "Se connecter"}
        </button>

        <p className="text-xs text-gray-600 text-center">
          Vous n'avez pas de compte ?{" "}
          <Link
            to="/signup"
            state={location.state}
            className="text-primary hover:underline font-medium"
          >
            Inscrivez-vous
          </Link>
        </p>
      </form>
    </>
  );
}
