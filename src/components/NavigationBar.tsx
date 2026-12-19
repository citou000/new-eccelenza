import { ArrowLeft, ChevronRight } from "lucide-react";
import { Link, useLocation, useNavigate } from "react-router";
import { useNavigationTrail } from "@/hooks/useNavigationTrail";
import { canGoBackInHistory, resolveBackDestination } from "@/utils/navigationTrail";

export default function NavigationBar() {
  const navigate = useNavigate();
  const location = useLocation();
  const { items, backFallback } = useNavigationTrail();

  const handleBack = () => {
    const historyState = window.history.state as { idx?: unknown } | null;
    const hasHistory = canGoBackInHistory(location.key, historyState?.idx);
    const destination = resolveBackDestination({
      hasHistory,
      fallback: backFallback,
      currentPathname: location.pathname,
    });

    if (destination.type === "history") {
      void navigate(-1);
      return;
    }
    void navigate(destination.to);
  };

  return (
    <div className="border-b border-gray-200 bg-gray-50">
      <div className="mx-auto flex w-full min-w-0 flex-wrap items-center gap-x-3 gap-y-2 px-4 py-2.5 sm:px-6 lg:w-[70%] lg:px-0">
        <button
          type="button"
          onClick={handleBack}
          className="inline-flex shrink-0 items-center gap-1.5 rounded-md px-1.5 py-1 text-xs font-medium text-primary transition-colors hover:text-primary-hover hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"
        >
          <ArrowLeft className="size-4" aria-hidden="true" />
          <span>Retour</span>
        </button>

        <nav aria-label="Fil d’Ariane" className="min-w-0">
          <ol className="flex min-w-0 flex-wrap items-center gap-x-1 gap-y-1 text-xs text-gray-500">
            {items.map((item, index) => {
              const isLast = index === items.length - 1;
              return (
                <li key={`${item.label}-${index}`} className="flex min-w-0 items-center gap-x-1">
                  {index > 0 && (
                    <ChevronRight className="size-3.5 shrink-0 text-gray-400" aria-hidden="true" />
                  )}
                  {isLast || !item.to ? (
                    <span
                      aria-current={isLast ? "page" : undefined}
                      className={`max-w-[11rem] truncate sm:max-w-[18rem] ${
                        isLast ? "font-medium text-gray-900" : "text-gray-500"
                      }`}
                    >
                      {item.label}
                    </span>
                  ) : (
                    <Link
                      to={item.to}
                      className="max-w-[11rem] truncate text-gray-600 transition-colors hover:text-gray-900 hover:underline sm:max-w-[18rem]"
                    >
                      {item.label}
                    </Link>
                  )}
                </li>
              );
            })}
          </ol>
        </nav>
      </div>
    </div>
  );
}
