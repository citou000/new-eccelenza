import type { Tables } from "./database.types";

export type StoreRole = Tables<"store_memberships">["role"];
export type InvitationRole = Tables<"store_invitations">["role"];

export interface StoreItem {
  id: string;
  name: string;
  is_active: boolean;
  role: StoreRole;
}

export interface ClientWorkspaceItem {
  id: string;
  name: string;
}

export type WorkspaceItem =
  | { kind: "store"; store: StoreItem }
  | { kind: "client"; client: ClientWorkspaceItem };

export type StoreWorkspaceAccess = {
  kind: "store";
  store: Pick<Tables<"stores">, "id" | "name" | "is_active">;
  localRole: StoreRole | null;
  isStoreOwner: boolean;
  isStoreAdmin: boolean;
};

export type ClientWorkspaceAccess = {
  kind: "client";
  client: { id: string; name: string };
  isClientOwner: true;
};

export type WorkspaceAccess = StoreWorkspaceAccess | ClientWorkspaceAccess;

export type storeModal = "none" | "join" | "create";
