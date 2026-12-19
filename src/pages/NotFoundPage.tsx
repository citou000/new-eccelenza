import React from "react";
import { useNavigate, Link } from "react-router";
import logo from "@/assets/logo.svg";
import { ArrowLeft, Building2 } from "lucide-react";

const currentYear = new Date().getFullYear();

export const NotFoundPage: React.FC = () => {
  const navigate = useNavigate();

  return (
    <div className="min-h-screen w-full bg-gray-50 flex flex-col justify-between text-gray-900">
      {/* Header minimaliste avec Logo */}
      <header className="z-10 w-full border-b border-gray-200 bg-white">
        <div className="flex w-full items-center px-4 py-3 sm:px-6 lg:px-8">
          <Link
              to="/store"
              className="flex shrink-0 items-center rounded-sm focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"
              aria-label="Accueil Eccelenza"
          >
            <img
                src={logo}
                alt="Eccelenza"
                className="h-8 w-auto object-contain"
            />
          </Link>
        </div>
      </header>

      {/* Contenu principal 404 */}
      <main className="w-full max-w-md mx-auto my-auto flex flex-col items-center text-center space-y-6 py-12">
        {/* Badge 404 minimaliste */}
        <div className="inline-flex items-center justify-center bg-white border border-gray-200 px-3 py-1 rounded-full text-xs font-mono font-medium text-gray-600">
          Erreur 404
        </div>

        {/* Titre & Description */}
        <div className="space-y-2">
          <h1 className="text-xl font-semibold text-gray-900 tracking-tight">Page introuvable</h1>
          <p className="text-xs text-gray-500 leading-relaxed max-w-xs mx-auto">
            La page que vous recherchez n'existe pas, a été déplacée ou nécessite des accès
            spécifiques.
          </p>
        </div>

        {/* Actions principales */}
        <div className="flex flex-col sm:flex-row items-center justify-center gap-2.5 w-full pt-2">
          {navigate(-1) ? (
            <button
              onClick={() => navigate(-1)}
              className="w-full sm:w-auto flex items-center justify-center gap-1.5 text-xs bg-white text-gray-700 hover:text-black border border-gray-200 hover:border-gray-300 font-medium px-4 py-2 rounded-lg transition-colors cursor-pointer"
            >
              <ArrowLeft size={14} />
              Page précédente
            </button>
          ) : (
            ""
          )}

          <Link
            to="/"
            className="w-full sm:w-auto flex items-center justify-center gap-1.5 text-xs bg-gray-900 hover:bg-black text-white font-medium px-4 py-2 rounded-lg transition-colors no-underline cursor-pointer"
          >
            <Building2 size={14} />
            Mes équipes
          </Link>
        </div>
      </main>

      {/* Footer */}
      <footer className="w-full max-w-5xl mx-auto text-center py-4 text-xs text-gray-400 border-t border-gray-200">
        © {currentYear} Eccelenza
      </footer>
    </div>
  );
};

export default NotFoundPage;
