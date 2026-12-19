import type { StoreWorkspaceAccess, WorkspaceAccess } from "@/types/workspace";

export type StorePermission =
  | "manage_store"
  | "manage_team"
  | "manage_clients"
  | "manage_stock"
  | "manage_orders";

export function canAccessWorkspacePermission(
  access: WorkspaceAccess,
  permission: StorePermission,
): boolean {
  if (access.kind === "client") {
    return permission === "manage_orders" && access.isClientOwner;
  }
  if (access.localRole === "store_owner" || access.localRole === "store_admin") return true;
  switch (permission) {
    case "manage_stock":
      return access.localRole === "stock_manager";
    case "manage_orders":
      return access.localRole === "order_manager";
    default:
      return false;
  }
}

export function canManageStoreTeam(access: WorkspaceAccess): boolean {
  return (
    access.kind === "store" &&
    (access.localRole === "store_owner" || access.localRole === "store_admin")
  );
}

export function canManageStore(access: StoreWorkspaceAccess): boolean {
  return access.isStoreOwner || access.isStoreAdmin;
}
