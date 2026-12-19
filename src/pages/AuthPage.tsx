import { Link, Outlet } from "react-router";
import logo from "@/assets/logo.svg";
import logoWhite from "@/assets/logo_white.svg";

const currentYear = new Date().getFullYear();

export default function AuthPage() {
  return (
    <div className="flex-1 flex flex-col justify-center lg:items-start items-center w-full z-10 bg-white min-h-svh">
      <div className="flex justify-between flex-col items-center gap-3 h-full lg:ml-5">
        <header className="lg:hidden flex items-center">
          <Link to="/">
            <img src={logo} alt="Logo" className="brand-logo h-10 w-auto object-contain" />
          </Link>
        </header>
        <main className="flex-1 w-full max-w-md py-6 px-4 h-full min-w-0 lg:ml-5">
          <Outlet />
        </main>
        <div className="text-center text-xs text-gray-400 z-30 absolute bottom-2">
          © {currentYear} ECCELENZA Optique & Vision. Tous droits réservés.
        </div>
      </div>

      <div
        className="auth-panel hidden lg:flex absolute inset-y-0 right-0 w-[55%] flex-col items-center justify-center p-12 z-0"
        style={{
          clipPath: "polygon(18% 0, 100% 0, 100% 100%, 0% 100%)",
        }}
      >
        <div className="relative z-10 flex flex-col items-center text-center max-w-lg pl-12">
          <div className="mb-8 transition-transform hover:scale-105 duration-300">
            <img
              src={logoWhite}
              alt="Eccelenza Logo Blanc"
              className="brand-logo h-36 sm:h-44 w-auto object-contain"
            />
          </div>
        </div>
      </div>
    </div>
  );
}
