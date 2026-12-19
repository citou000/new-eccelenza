import { useMemo } from "react";
import { useLocation } from "react-router";
import { useWorkspace } from "@/hooks/useWorkspace";
import { buildNavigationTrail, type NavigationTrail } from "@/utils/navigationTrail";

export function useNavigationTrail(): NavigationTrail {
  const access = useWorkspace();
  const location = useLocation();
  const { kind, id, name } =
    access.kind === "store"
      ? { kind: "store" as const, id: access.store.id, name: access.store.name }
      : { kind: "client" as const, id: access.client.id, name: access.client.name };

  return useMemo(
    () => buildNavigationTrail({ workspace: { id, name, kind } }, location.pathname),
    [id, kind, location.pathname, name],
  );
}
