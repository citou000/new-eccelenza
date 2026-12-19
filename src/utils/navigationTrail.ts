export type TrailWorkspaceKind = "store" | "client";

export type NavigationTrailContext = {
  workspace: {
    id: string;
    name: string;
    kind: TrailWorkspaceKind;
  };
};

export type NavigationTrailItem = {
  label: string;
  to?: string;
  current?: boolean;
};

export type NavigationTrail = {
  items: NavigationTrailItem[];
  backFallback: string;
};

const SPACE_SELECTOR_PATH = "/join-team";

type DraftItem = { label: string; to?: string };

function getModule(pathname: string, workspaceId: string): string | null {
  const segments = pathname.split("/").filter(Boolean);
  if (segments[0] !== workspaceId) return null;
  return segments[1] ?? null;
}

function buildStoreItems(context: NavigationTrailContext, module: string | null): DraftItem[] {
  const { workspace } = context;
  if (module === null) return [{ label: workspace.name }];

  const items: DraftItem[] = [{ label: workspace.name, to: `/${workspace.id}` }];
  switch (module) {
    case "team":
      items.push({ label: "Équipe" });
      break;
    case "clients":
      items.push({ label: "Clients" });
      break;
    case "inventory":
      items.push({ label: "Stock" });
      break;
    case "movement":
      items.push({ label: "Stock", to: `/${workspace.id}/inventory` });
      items.push({ label: "Mouvements" });
      break;
    case "order":
      items.push({ label: "Commandes" });
      break;
    case "settings":
      items.push({ label: "Paramètres" });
      break;
    default:
      items.push({ label: module });
      break;
  }
  return items;
}

function buildClientItems(context: NavigationTrailContext, module: string | null): DraftItem[] {
  const { workspace } = context;
  const items: DraftItem[] = [{ label: workspace.name, to: `/${workspace.id}/order` }];

  switch (module) {
    case "settings":
      items.push({ label: "Paramètres" });
      break;
    case "order":
    default:
      items.push({ label: "Commandes" });
      break;
  }
  return items;
}

export function buildNavigationTrail(
  context: NavigationTrailContext,
  pathname: string,
): NavigationTrail {
  const { workspace } = context;
  const module = getModule(pathname, workspace.id);

  const draftItems =
    workspace.kind === "store"
      ? buildStoreItems(context, module)
      : buildClientItems(context, module);

  const lastIndex = draftItems.length - 1;
  const items: NavigationTrailItem[] = draftItems.map((item, index) => {
    if (index === lastIndex) return { label: item.label, current: true };
    return item.to ? { label: item.label, to: item.to } : { label: item.label };
  });

  const linkedItems = items.filter(
    (item, index) => index !== lastIndex && typeof item.to === "string",
  );
  const lastLinked = linkedItems[linkedItems.length - 1];
  const backFallback = lastLinked?.to ?? SPACE_SELECTOR_PATH;

  return { items, backFallback };
}

export function canGoBackInHistory(locationKey: string, historyIndex: unknown): boolean {
  if (locationKey !== "default") return true;
  return typeof historyIndex === "number" && historyIndex > 0;
}

export type BackDestination = { type: "history" } | { type: "path"; to: string };

export function resolveBackDestination(options: {
  hasHistory: boolean;
  fallback: string;
  currentPathname: string;
}): BackDestination {
  if (options.hasHistory) return { type: "history" };
  if (options.fallback && options.fallback !== options.currentPathname) {
    return { type: "path", to: options.fallback };
  }
  return { type: "path", to: SPACE_SELECTOR_PATH };
}
