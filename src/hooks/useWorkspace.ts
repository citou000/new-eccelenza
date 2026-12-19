import { useContext, useMemo } from "react";
import { WorkspaceContext } from "@/context/WorkspaceContext";

export function useWorkspace() {
  const context = useContext(WorkspaceContext);
  if (!context) throw new Error("useWorkspace must be used within a workspace.");
  return useMemo(
    () => ({ ...context.access, updateWorkspaceName: context.updateWorkspaceName }),
    [context.access, context.updateWorkspaceName],
  );
}

export function useOptionalWorkspace() {
  const context = useContext(WorkspaceContext);
  return useMemo(
    () =>
      context ? { ...context.access, updateWorkspaceName: context.updateWorkspaceName } : null,
    [context],
  );
}
