import { describe, it } from "node:test";
import assert from "node:assert/strict";
import {
  buildNavigationTrail,
  canGoBackInHistory,
  resolveBackDestination,
  type NavigationTrailContext,
} from "../src/utils/navigationTrail.ts";

const storeId = "store-id";
const clientId = "client-id";

function storeContext(overrides: Partial<NavigationTrailContext> = {}): NavigationTrailContext {
  return {
    workspace: { id: storeId, name: "Magasin Centre", kind: "store" },
    ...overrides,
  };
}

function clientContext(): NavigationTrailContext {
  return {
    workspace: { id: clientId, name: "Optique Centrale", kind: "client" },
  };
}

void describe("Navigation trail", () => {
  void it("builds the store workspace trail with the store as current", () => {
    const trail = buildNavigationTrail(storeContext(), `/${storeId}`);
    assert.deepEqual(trail.items, [{ label: "Magasin Centre", current: true }]);
  });

  void it("builds store module trails under the store", () => {
    const clients = buildNavigationTrail(storeContext(), `/${storeId}/clients`);
    assert.deepEqual(clients.items, [
      { label: "Magasin Centre", to: `/${storeId}` },
      { label: "Clients", current: true },
    ]);
    assert.equal(clients.backFallback, `/${storeId}`);

    const stock = buildNavigationTrail(storeContext(), `/${storeId}/inventory`);
    assert.deepEqual(stock.items, [
      { label: "Magasin Centre", to: `/${storeId}` },
      { label: "Stock", current: true },
    ]);

    const movements = buildNavigationTrail(storeContext(), `/${storeId}/movement`);
    assert.deepEqual(movements.items, [
      { label: "Magasin Centre", to: `/${storeId}` },
      { label: "Stock", to: `/${storeId}/inventory` },
      { label: "Mouvements", current: true },
    ]);
    assert.equal(movements.backFallback, `/${storeId}/inventory`);

    const team = buildNavigationTrail(storeContext(), `/${storeId}/team`);
    assert.deepEqual(team.items, [
      { label: "Magasin Centre", to: `/${storeId}` },
      { label: "Équipe", current: true },
    ]);
  });

  void it("builds the client order trail with the client space link", () => {
    const trail = buildNavigationTrail(clientContext(), `/${clientId}/order`);
    assert.deepEqual(trail.items, [
      { label: "Optique Centrale", to: `/${clientId}/order` },
      { label: "Commandes", current: true },
    ]);
  });
});

void describe("Back navigation", () => {
  void it("uses history when the current entry is not the first one", () => {
    assert.equal(canGoBackInHistory("default", 0), false);
    assert.equal(canGoBackInHistory("default", undefined), false);
    assert.equal(canGoBackInHistory("default", 1), true);
    assert.equal(canGoBackInHistory("abc123", 0), true);
  });

  void it("falls back to the breadcrumb parent when history is unavailable", () => {
    assert.deepEqual(
      resolveBackDestination({
        hasHistory: false,
        fallback: `/${storeId}`,
        currentPathname: `/${storeId}/inventory`,
      }),
      { type: "path", to: `/${storeId}` },
    );
  });

  void it("uses the space selector when the fallback equals the current page", () => {
    assert.deepEqual(
      resolveBackDestination({
        hasHistory: false,
        fallback: `/${clientId}/order`,
        currentPathname: `/${clientId}/order`,
      }),
      { type: "path", to: "/join-team" },
    );
  });

  void it("prefers real history over the fallback", () => {
    assert.deepEqual(
      resolveBackDestination({
        hasHistory: true,
        fallback: `/${storeId}`,
        currentPathname: `/${storeId}/inventory`,
      }),
      { type: "history" },
    );
  });
});
