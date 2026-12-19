import { supabase } from "@/utils/supabase";
import type { InvitationRole } from "@/types/workspace";

export type OneTimeCredentials = {
  loginEmail: string;
  temporaryPassword: string;
};

function parseOneTimeCredentials(value: unknown): OneTimeCredentials {
  if (
    typeof value !== "object" ||
    value === null ||
    !("displayOnce" in value) ||
    value.displayOnce !== true ||
    !("loginEmail" in value) ||
    typeof value.loginEmail !== "string" ||
    !("temporaryPassword" in value) ||
    typeof value.temporaryPassword !== "string"
  ) {
    throw new Error("Le service n'a pas retourné les identifiants temporaires attendus.");
  }
  return { loginEmail: value.loginEmail, temporaryPassword: value.temporaryPassword };
}

export async function inviteStoreTeammate(input: {
  storeId: string;
  email: string;
  role: InvitationRole;
  requestKey: string;
}): Promise<string> {
  const { data, error } = await supabase.functions.invoke("invite-store-teammate", {
    body: {
      storeId: input.storeId,
      email: input.email.trim(),
      role: input.role,
      requestKey: input.requestKey,
    },
  });
  if (error) {
    const response = "context" in error && error.context instanceof Response ? error.context : null;
    if (response) {
      const body: unknown = await response
        .clone()
        .json()
        .catch(() => undefined);
      if (
        typeof body === "object" &&
        body !== null &&
        "error" in body &&
        typeof body.error === "string"
      ) {
        throw new Error(body.error);
      }
    }
    throw new Error("Impossible de joindre le service d'invitation. Vérifiez votre connexion.");
  }
  if (
    typeof data !== "object" ||
    data === null ||
    !("invitationId" in data) ||
    typeof data.invitationId !== "string"
  ) {
    throw new Error("L'invitation n'a pas retourné d'identifiant valide.");
  }
  return data.invitationId;
}

export async function provisionClientOrganization(input: {
  provisioningKey: string;
  storeId: string;
  name: string;
  businessContactEmail: string;
}): Promise<{ clientId: string } & OneTimeCredentials> {
  const { data, error } = await supabase.functions.invoke("provision-client", {
    body: {
      ...input,
      businessContactEmail: input.businessContactEmail.trim().toLowerCase(),
      name: input.name.trim(),
    },
  });
  if (error) {
    const response = "context" in error ? error.context : null;
    if (response instanceof Response) {
      const body: unknown = await response
        .clone()
        .json()
        .catch(() => undefined);
      if (
        typeof body === "object" &&
        body !== null &&
        "error" in body &&
        typeof body.error === "string"
      ) {
        throw new Error(body.error);
      }
    }
    throw error;
  }
  const credentials = parseOneTimeCredentials(data);
  if (
    typeof data !== "object" ||
    data === null ||
    !("clientId" in data) ||
    typeof data.clientId !== "string"
  ) {
    throw new Error("Le service n'a pas confirmé la création du client.");
  }
  return { clientId: data.clientId, ...credentials };
}

export async function reissueClientCredentials(clientId: string): Promise<OneTimeCredentials> {
  const { data, error } = await supabase.functions.invoke("reissue-client-credential", {
    body: { clientId },
  });
  if (error) throw error;
  return parseOneTimeCredentials(data);
}

export async function acceptStoreInvitation(invitationId: string): Promise<string> {
  const { data, error } = await supabase.rpc("accept_store_invitation", {
    p_invitation_id: invitationId,
  });
  if (error) {
    if (error.code === "P0002") {
      throw new Error("Cette invitation n'existe pas ou n'est plus disponible.");
    }
    if (error.code === "42501") {
      if (error.message.includes("does not match")) {
        throw new Error("Connectez-vous avec l'adresse e-mail qui a reçu cette invitation.");
      }
      if (error.message.includes("identity must be verified")) {
        throw new Error("Vérifiez l'adresse e-mail invitée avant d'accepter l'invitation.");
      }
      throw new Error("Vous n'êtes pas autorisé à accepter cette invitation.");
    }
    if (error.code === "22023") {
      throw new Error("Cette invitation est expirée, révoquée ou a déjà été utilisée.");
    }
    if (error.code === "23505") {
      throw new Error("Votre compte possède déjà un rôle différent dans ce magasin.");
    }
    throw new Error("Impossible de vérifier l'invitation. Vérifiez votre connexion et réessayez.");
  }
  if (data === null)
    throw new Error("Cette invitation a expiré. Demandez-en une nouvelle à l'administrateur.");
  if (typeof data !== "string") throw new Error("L'invitation n'a pas été acceptée.");
  return data;
}
