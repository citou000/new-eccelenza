import { describe, it } from "node:test";
import assert from "node:assert/strict";
import type { WorkspaceAccess } from "../src/types/workspace.ts";
import {
  canAccessWorkspacePermission,
  canManageStoreTeam,
} from "../src/utils/workspacePermissions.ts";

const storeId = "store-a";

function storeAccess(
  localRole: WorkspaceAccess["kind"] extends "store"
    ? never
    : "store_owner" | "store_admin" | "stock_manager" | "order_manager" | null,
): WorkspaceAccess {
  return {
    kind: "store",
    store: { id: storeId, name: "Magasin A", is_active: true },
    localRole,
    isStoreOwner: localRole === "store_owner",
    isStoreAdmin: localRole === "store_owner" || localRole === "store_admin",
  };
}

const clientAccess: WorkspaceAccess = {
  kind: "client",
  client: { id: "client-a", name: "Client A" },
  isClientOwner: true,
};

void describe("Workspace permissions", () => {
  void it("gives store owners and store administrators every store module", () => {
    for (const role of ["store_owner", "store_admin"] as const) {
      const access = storeAccess(role);
      assert.equal(canAccessWorkspacePermission(access, "manage_store"), true);
      assert.equal(canAccessWorkspacePermission(access, "manage_team"), true);
      assert.equal(canAccessWorkspacePermission(access, "manage_clients"), true);
      assert.equal(canAccessWorkspacePermission(access, "manage_stock"), true);
      assert.equal(canAccessWorkspacePermission(access, "manage_orders"), true);
      assert.equal(canManageStoreTeam(access), true);
    }
  });

  void it("limits stock managers to stock permissions", () => {
    const stockManager = storeAccess("stock_manager");
    assert.equal(canAccessWorkspacePermission(stockManager, "manage_stock"), true);
    assert.equal(canAccessWorkspacePermission(stockManager, "manage_clients"), false);
    assert.equal(canAccessWorkspacePermission(stockManager, "manage_orders"), false);
    assert.equal(canAccessWorkspacePermission(stockManager, "manage_team"), false);
    assert.equal(canManageStoreTeam(stockManager), false);
  });

  void it("limits order managers to order permissions", () => {
    const orderManager = storeAccess("order_manager");
    assert.equal(canAccessWorkspacePermission(orderManager, "manage_orders"), true);
    assert.equal(canAccessWorkspacePermission(orderManager, "manage_stock"), false);
    assert.equal(canAccessWorkspacePermission(orderManager, "manage_clients"), false);
    assert.equal(canAccessWorkspacePermission(orderManager, "manage_team"), false);
  });

  void it("keeps client owners on their own order module only", () => {
    assert.equal(canAccessWorkspacePermission(clientAccess, "manage_orders"), true);
    assert.equal(canAccessWorkspacePermission(clientAccess, "manage_stock"), false);
    assert.equal(canAccessWorkspacePermission(clientAccess, "manage_clients"), false);
    assert.equal(canAccessWorkspacePermission(clientAccess, "manage_team"), false);
    assert.equal(canManageStoreTeam(clientAccess), false);
  });
});
