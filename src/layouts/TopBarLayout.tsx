import { useEffect, useState } from "react";
import { Outlet } from "react-router";
import AppHeader from "@/components/AppHeader";
import { useAuth } from "@/hooks/useAuth";
import { loadUserWorkspaces } from "@/services/store.service";
import { getHomeWorkspace } from "@/utils/workspaceNavigation";

export default function TopBarLayout() {
  const { user } = useAuth();
  const [role, setRole] = useState<string | null>(null);

  useEffect(() => {
    setRole(null);
    if (!user) return;
    let active = true;
    void loadUserWorkspaces(user.id)
      .then((workspaces) => {
        if (!active) return;
        const home = getHomeWorkspace(workspaces);
        if (!home) return;
        setRole(home.kind === "store" ? home.store.role : "client_owner");
      })
      .catch((error: unknown) => {
        console.error("Could not load the account role:", error);
      });
    return () => {
      active = false;
    };
  }, [user]);

  return (
    <div className="flex min-h-screen w-full flex-col bg-gray-50">
      <AppHeader roleOverride={role} />
      <main className="min-w-0 flex-1">
        <Outlet />
      </main>
    </div>
  );
}
