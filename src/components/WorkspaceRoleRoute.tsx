import { Navigate, Outlet } from "react-router";
import { useWorkspace } from "@/hooks/useWorkspace";
import { canAccessWorkspacePermission, type StorePermission } from "@/utils/workspacePermissions";

function getWorkspaceId(access: ReturnType<typeof useWorkspace>): string {
  return access.kind === "store" ? `store/${access.store.id}` : access.client.id;
}

export default function WorkspaceRoleRoute({ permission }: { permission: StorePermission }) {
  const access = useWorkspace();
  return canAccessWorkspacePermission(access, permission) ? (
    <Outlet />
  ) : (
    <Navigate to={`/${getWorkspaceId(access)}`} replace />
  );
}
