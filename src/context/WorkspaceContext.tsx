import { createContext } from "react";
import type { WorkspaceAccess } from "@/types/workspace";

export type WorkspaceContextValue = {
  access: WorkspaceAccess;
  updateWorkspaceName: (name: string) => void;
};

export const WorkspaceContext = createContext<WorkspaceContextValue | null>(null);
