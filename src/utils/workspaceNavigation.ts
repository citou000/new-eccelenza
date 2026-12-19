import type { WorkspaceItem } from "@/types/workspace";

export function getHomeWorkspace(workspaces: WorkspaceItem[]): WorkspaceItem | undefined {
  return workspaces.find((item) => item.kind === "store") ?? workspaces[0];
}

export function getWorkspaceLandingPath(workspace: WorkspaceItem): string {
  if (workspace.kind === "client") return `/${workspace.client.id}/order`;
  return `/${workspace.store.id}`;
}

export function getWorkspaceLogoPath(workspace: WorkspaceItem): string {
  return getWorkspaceLandingPath(workspace);
}
