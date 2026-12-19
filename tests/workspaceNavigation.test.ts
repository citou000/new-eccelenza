import { describe, it } from "node:test";
import assert from "node:assert/strict";
import {
  getHomeWorkspace,
  getWorkspaceLandingPath,
  getWorkspaceLogoPath,
} from "../src/utils/workspaceNavigation.ts";
import type { WorkspaceItem } from "../src/types/workspace.ts";

const store: WorkspaceItem = {
  kind: "store",
  store: { id: "store-id", name: "Magasin A", is_active: true, role: "store_owner" },
};
const client: WorkspaceItem = {
  kind: "client",
  client: { id: "client-id", name: "Client A" },
};

void describe("Workspace navigation", () => {
  void it("routes a store member directly to the store workspace", () => {
    assert.equal(getHomeWorkspace([store]), store);
    assert.equal(getWorkspaceLandingPath(store), `/${store.store.id}`);
    assert.equal(getWorkspaceLogoPath(store), `/${store.store.id}`);
  });

  void it("prefers a store workspace when the user also owns a client account", () => {
    assert.equal(getHomeWorkspace([client, store]), store);
  });

  void it("routes client owners to their order workspace", () => {
    assert.equal(getHomeWorkspace([client]), client);
    assert.equal(getWorkspaceLandingPath(client), `/${client.client.id}/order`);
    assert.equal(getWorkspaceLogoPath(client), `/${client.client.id}/order`);
  });

  void it("returns no home workspace when the user has no membership", () => {
    assert.equal(getHomeWorkspace([]), undefined);
  });
});
