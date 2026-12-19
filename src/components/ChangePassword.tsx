import { Mail } from "lucide-react";
import { toast, Toaster } from "sonner";
import { type FormEvent } from "react";

export default function ChangePassword() {
  const handleSubmit = (e: FormEvent) => {
    e.preventDefault();
    toast.info("Un email de réinitialisation a été envoyé si l'adresse existe.");
  };

  return (
    <>
      <Toaster position="top-center" />
      <form onSubmit={handleSubmit}>
        <div className="flex flex-col items-center justify-center">
          <div className="w-full mb-5">
            <h1 className="text-2xl font-bold">Mot de passe oublié</h1>
            <p className="text-xs text-gray-500">
              Entrez votre addresse mail pour modifier votre mot de passe
            </p>
          </div>
          <div className="w-full space-y-5">
            <div>
              <label htmlFor="mail" className="text-gray-700 uppercase text-xs font-semibold mb-1">
                Email
              </label>
              <div className="relative w-full">
                <Mail className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-gray-400" />
                <input
                  type="email"
                  id="mail"
                  required
                  className="w-full border border-gray-200 pr-4 py-2.5 pl-9 rounded-lg text-gray-500 outline-0 focus:border-primary/50 focus:bg-white text-sm"
                  placeholder="nom@optique.com"
                />
              </div>
            </div>

            <div>
              <button
                type="submit"
                className="w-full bg-primary py-2.5 rounded-lg text-white transition-all text-sm cursor-pointer disabled:opacity-50 flex justify-center items-center font-medium"
              >
                Envoyer le code
              </button>
            </div>
          </div>
        </div>
      </form>
    </>
  );
}
