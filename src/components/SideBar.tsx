import { useEffect, useRef, useState } from "react";
import { Link, NavLink, useNavigate } from "react-router";
import {
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  LogOut,
  type LucideIcon,
  Settings,
} from "lucide-react";
import { toast } from "sonner";

import logo from "@/assets/logo.svg";
import { useAuth } from "@/hooks/useAuth";
import { useOptionalWorkspace } from "@/hooks/useWorkspace";
import { logout } from "@/services/auth.service";
import { getRoleLabel } from "@/utils/roleLabels";
import { getUserDisplayName } from "@/utils/userDisplay";

export type SideBarItem = {
  title: string;
  icon: LucideIcon;
  path: string;
};

type SideBarProps = {
  items: SideBarItem[];
};

export default function SideBar({ items }: SideBarProps) {
  const { user } = useAuth();
  const access = useOptionalWorkspace();
  const navigate = useNavigate();

  const [isCollapsed, setIsCollapsed] = useState(true);
  const [isProfileMenuOpen, setIsProfileMenuOpen] = useState(false);
  const [avatarFailed, setAvatarFailed] = useState(false);

  const profileMenuRef = useRef<HTMLDivElement>(null);

  // User information
  const name = getUserDisplayName(user);
  const metadata = user?.user_metadata ?? {};

  const avatarCandidate = metadata.avatar_url ?? metadata.picture;
  const avatarUrl = typeof avatarCandidate === "string" ? avatarCandidate : null;

  const initials = name
    .split(/\s+/)
    .slice(0, 2)
    .map((part) => part[0])
    .join("")
    .toUpperCase();

  const role = access ? (access.kind === "store" ? access.localRole : "client_owner") : null;

  const storeName = access?.kind === "store" ? access.store.name : undefined;

  // Settings route
  const settingsPath = access
    ? access.kind === "store"
      ? `/store/${access.store.id}/settings`
      : "/settings"
    : "/settings";

  // Close profile menu when clicking outside
  useEffect(() => {
    function handleClickOutside(event: MouseEvent) {
      if (profileMenuRef.current && !profileMenuRef.current.contains(event.target as Node)) {
        setIsProfileMenuOpen(false);
      }
    }

    document.addEventListener("mousedown", handleClickOutside);

    return () => {
      document.removeEventListener("mousedown", handleClickOutside);
    };
  }, []);

  // Logout
  const handleLogout = async () => {
    setIsProfileMenuOpen(false);

    try {
      await logout();
      void navigate("/login", { replace: true });
    } catch (error: unknown) {
      toast.error(error instanceof Error ? error.message : "Impossible de fermer la session.");
    }
  };

  return (
    <aside
      className={`relative flex h-screen shrink-0 flex-col justify-between border-r border-gray-200 bg-white px-3 py-5 transition-all duration-300 ${
        isCollapsed ? "w-20" : "w-64"
      }`}
    >
      {/* Collapse button */}
      <button
        type="button"
        onClick={() => setIsCollapsed((prev) => !prev)}
        className="absolute -right-3 top-8 z-10 rounded-full border border-gray-200 bg-white p-1 text-gray-500 shadow-sm transition-colors hover:bg-gray-50"
        title={isCollapsed ? "Déplier la barre" : "Réduire la barre"}
        aria-label={isCollapsed ? "Déplier la sidebar" : "Réduire la sidebar"}
      >
        {isCollapsed ? <ChevronRight className="size-4" /> : <ChevronLeft className="size-4" />}
      </button>

      {/* Logo and navigation */}
      <div className="flex w-full flex-col gap-8">
        <div className="flex items-center justify-center">
          <Link to="/store">
            <img
              src={logo}
              alt="Logo Eccelenza"
              className={`brand-logo object-contain transition-all duration-300 ${
                isCollapsed ? "size-12" : "h-14 w-auto"
              }`}
            />
          </Link>
        </div>

        <nav className="w-full">
          <ul className="flex flex-col gap-1">
            {items.map((item) => {
              const Icon = item.icon;

              return (
                <li key={item.path}>
                  <NavLink
                    to={item.path}
                    end
                    title={isCollapsed ? item.title : undefined}
                    className={({ isActive }) =>
                      `flex items-center rounded-md px-3 py-2.5 transition-colors ${
                        isCollapsed ? "justify-center" : "gap-3"
                      } ${
                        isActive
                          ? "sidebar-link-active bg-gray-100 font-semibold text-gray-900"
                          : "text-gray-600 hover:bg-gray-50 hover:text-gray-900"
                      }`
                    }
                  >
                    <Icon className="size-5 shrink-0" />

                    {!isCollapsed && (
                      <span className="whitespace-nowrap text-sm font-medium">{item.title}</span>
                    )}
                  </NavLink>
                </li>
              );
            })}
          </ul>
        </nav>
      </div>

      {/* User profile */}
      <div className="relative w-full border-t border-gray-100 pt-3" ref={profileMenuRef}>
        {/* Profile dropdown */}
        {isProfileMenuOpen && (
          <div
            className={`absolute bottom-full z-50 mb-2 rounded-xl border border-gray-200 bg-white p-2 shadow-xl ${
              isCollapsed ? "left-full ml-2 w-56" : "left-0 right-0"
            }`}
          >
            <div className="border-b border-gray-100 px-3 py-2">
              <p className="truncate text-xs font-semibold text-gray-800">{name}</p>

              <p className="truncate text-[11px] text-gray-500">{user?.email}</p>

              {storeName && (
                <span className="mt-1.5 inline-block rounded bg-gray-100 px-1.5 py-0.5 text-[10px] font-medium text-gray-600">
                  {storeName}
                </span>
              )}
            </div>

            <div className="pt-1.5">
              <Link
                to={settingsPath}
                onClick={() => setIsProfileMenuOpen(false)}
                className="flex items-center gap-2.5 rounded-lg px-3 py-2 text-xs font-medium text-gray-700 transition-colors hover:bg-gray-100"
              >
                <Settings className="size-4 text-gray-500" />
                <span>Paramètres</span>
              </Link>

              <button
                type="button"
                onClick={() => void handleLogout()}
                className="flex w-full cursor-pointer items-center gap-2.5 rounded-lg px-3 py-2 text-left text-xs font-medium text-red-600 transition-colors hover:bg-red-50"
              >
                <LogOut className="size-4 text-red-500" />
                <span>Se déconnecter</span>
              </button>
            </div>
          </div>
        )}

        {/* Profile button */}
        <button
          type="button"
          onClick={() => setIsProfileMenuOpen((prev) => !prev)}
          title={isCollapsed ? name : undefined}
          aria-expanded={isProfileMenuOpen}
          aria-haspopup="true"
          className={`flex w-full cursor-pointer items-center rounded-lg py-2 transition-colors hover:bg-gray-50 ${
            isCollapsed ? "justify-center px-0" : "gap-3 px-2"
          } ${isProfileMenuOpen ? "bg-gray-100" : ""}`}
        >
          {/* Avatar */}
          <div className="flex size-9 shrink-0 items-center justify-center overflow-hidden rounded-full bg-gray-100 text-xs font-bold text-gray-700">
            {avatarUrl && !avatarFailed ? (
              <img
                src={avatarUrl}
                alt=""
                className="size-full object-cover"
                onError={() => setAvatarFailed(true)}
              />
            ) : (
              initials || "?"
            )}
          </div>

          {!isCollapsed && (
            <>
              <div className="flex min-w-0 flex-1 flex-col overflow-hidden text-left">
                <span className="truncate text-sm font-semibold text-gray-800">{name}</span>

                <span className="truncate text-xs text-gray-500">{getRoleLabel(role)}</span>
              </div>

              <ChevronDown
                className={`size-4 shrink-0 text-gray-400 transition-transform ${
                  isProfileMenuOpen ? "rotate-180" : ""
                }`}
              />
            </>
          )}
        </button>
      </div>
    </aside>
  );
}
