import { useState } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { toast } from "sonner";
import { ChevronDown, LogOut, Settings, UserRoundPlus } from "lucide-react";
import eccelenzaLogo from "@/assets/logo.svg";
import { logout } from "@/services/auth.service";
import { useAuth } from "@/hooks/useAuth";
import { useOptionalWorkspace } from "@/hooks/useWorkspace";
import { getRoleLabel } from "@/utils/roleLabels";
import { getUserDisplayName } from "@/utils/userDisplay";
import { canManageStoreTeam } from "@/utils/workspacePermissions";
import InviteStoreModal from "@/components/InviteStoreModal";

export default function AppHeader({ roleOverride = null }: { roleOverride?: string | null }) {
  const { user } = useAuth();
  const access = useOptionalWorkspace();
  const navigate = useNavigate();
  const location = useLocation();
  const [menuOpen, setMenuOpen] = useState(false);
  const [avatarFailed, setAvatarFailed] = useState(false);
  const [inviteOpen, setInviteOpen] = useState(false);

  const metadata = user?.user_metadata ?? {};
  const name = getUserDisplayName(user);
  const avatarCandidate = metadata.avatar_url ?? metadata.picture;
  const avatarUrl = typeof avatarCandidate === "string" ? avatarCandidate : null;
  const isStore = access?.kind === "store";
  const storeName = isStore ? access.store.name : undefined;
  const role = isStore ? access.localRole : roleOverride;
  const storeId = isStore ? access.store.id : null;
  const normalizedPath = location.pathname.replace(/\/+$/, "");
  const storeBasePath = storeId ? `/store/${storeId}` : null;
  const isStoreSection =
    Boolean(storeBasePath) &&
    (normalizedPath === storeBasePath || normalizedPath.startsWith(`${storeBasePath}/`));
  const canInvite = isStoreSection && access && canManageStoreTeam(access);
  const logoPath = "/store";
  const settingsPath = isStore ? `/store/${access.store.id}/settings` : "/settings";
  const initials = name
    .split(/\s+/)
    .slice(0, 2)
    .map((part) => part[0])
    .join("")
    .toUpperCase();
  const signOut = async () => {
    try {
      await logout();
      void navigate("/login", { replace: true });
    } catch (error: unknown) {
      toast.error(error instanceof Error ? error.message : "Impossible de fermer la session.");
    }
  };

  return (
    <>
      <header className="z-10 w-full border-b border-gray-200 bg-white">
        <div className="flex w-full items-center justify-between gap-2 px-4 py-3 sm:gap-4 sm:px-6 lg:px-8">
          <Link
            to={logoPath}
            className="flex shrink-0 items-center rounded-sm focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"
            aria-label="Accueil Eccelenza"
          >
            <img src={eccelenzaLogo} alt="Eccelenza" className="h-8 w-auto object-contain" />
          </Link>

          <div className="flex min-w-0 items-center gap-2 sm:gap-3">
            {canInvite && access?.kind === "store" && (
              <button
                type="button"
                onClick={() => setInviteOpen(true)}
                className="inline-flex shrink-0 items-center justify-center gap-2 rounded-lg px-3 py-2 text-sm font-medium transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 sm:px-4 border border-gray-300"
              >
                <UserRoundPlus className="size-4" aria-hidden="true" />
                Inviter
              </button>
            )}
            <div className="relative min-w-0">
              <button
                type="button"
                aria-haspopup="menu"
                aria-expanded={menuOpen}
                onClick={() => setMenuOpen((open) => !open)}
                className="flex w-full cursor-pointer items-center gap-2 rounded-lg p-1.5 text-left transition-colors hover:bg-gray-50 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary sm:w-auto"
              >
                <span className="flex size-9 shrink-0 items-center justify-center overflow-hidden rounded-full bg-gray-100 text-xs font-semibold text-gray-700">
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
                </span>
                <span className="min-w-0">
                  <span className="block truncate text-sm font-medium text-gray-900">{name}</span>
                  {role && (
                    <span className="block truncate text-xs text-gray-500">
                      {getRoleLabel(role)}
                    </span>
                  )}
                </span>
                <ChevronDown className="size-4 shrink-0 text-gray-500" aria-hidden="true" />
              </button>
              {menuOpen && (
                <div
                  role="menu"
                  className="absolute right-0 top-full z-20 mt-2 w-48 rounded-lg border border-gray-200 bg-white p-1 shadow-lg"
                >
                  <Link
                    role="menuitem"
                    to={settingsPath}
                    onClick={() => setMenuOpen(false)}
                    className="flex items-center gap-2 rounded-md px-3 py-2 text-sm text-gray-700 hover:bg-gray-50"
                  >
                    <Settings className="size-4 text-gray-500" aria-hidden="true" />
                    Paramètre
                  </Link>
                  <button
                    type="button"
                    role="menuitem"
                    onClick={() => void signOut()}
                    className="flex w-full items-center gap-2 rounded-md px-3 py-2 text-left text-sm text-red-600 hover:bg-red-50"
                  >
                    <LogOut className="size-4 text-red-600" aria-hidden="true" />
                    Se déconnecter
                  </button>
                </div>
              )}
            </div>
          </div>
        </div>
      </header>
      {inviteOpen && canInvite && access?.kind === "store" && storeId && (
        <InviteStoreModal
          storeId={storeId}
          onClose={() => setInviteOpen(false)}
          storeName={storeName}
        />
      )}
    </>
  );
}
