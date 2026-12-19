import { handleOptions, isUuid, jsonResponse, readJson } from "../_shared/http.ts";
import { createRequestClients } from "../_shared/supabase.ts";

const allowedRoles = new Set(["store_admin", "stock_manager", "order_manager"]);

Deno.serve(async (request: Request) => {
  const optionsResponse = handleOptions(request);
  if (optionsResponse) return optionsResponse;
  if (request.method !== "POST") return jsonResponse(405, { error: "Method not allowed." });

  const clients = createRequestClients(request);
  if (!clients) return jsonResponse(401, { error: "Authentication is required." });
  const { data: userResult, error: userError } = await clients.userClient.auth.getUser(
    clients.accessToken,
  );
  if (userError || !userResult.user) {
    return jsonResponse(401, { error: "Authentication is required." });
  }

  const body = await readJson(request);
  if (
    !body ||
    !isUuid(body.requestKey) ||
    !isUuid(body.storeId) ||
    typeof body.email !== "string" ||
    body.email.trim().length > 254 ||
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(body.email.trim()) ||
    typeof body.role !== "string" ||
    !allowedRoles.has(body.role)
  ) {
    return jsonResponse(400, {
      code: "INVALID_INVITATION",
      error: "L'adresse e-mail ou le rôle de l'invitation est invalide.",
    });
  }

  const email = body.email.trim().toLowerCase();
  const expiresAt = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString();
  const { data: invitationId, error: invitationError } = await clients.userClient.rpc(
    "create_store_invitation",
    {
      p_request_key: body.requestKey,
      p_store_id: body.storeId,
      p_invited_email: email,
      p_role: body.role,
      p_expires_at: expiresAt,
    },
  );
  if (invitationError || typeof invitationId !== "string") {
    if (invitationError?.code === "42501") {
      return jsonResponse(403, {
        code: "INVITATION_FORBIDDEN",
        error: "Vous n'êtes pas autorisé à inviter un membre dans ce magasin.",
      });
    }
    if (invitationError?.code === "22023" || invitationError?.code === "23514") {
      return jsonResponse(400, {
        code: "INVALID_INVITATION",
        error: "Les informations de l'invitation sont invalides.",
      });
    }
    if (invitationError?.code === "23505") {
      return jsonResponse(409, {
        code: "INVITATION_CONFLICT",
        error: invitationError.details?.includes("store_invitations_one_pending_idx")
          ? "Une invitation est déjà en attente pour cette adresse dans ce magasin."
          : "Cette invitation est déjà en cours de traitement. Réessayez.",
      });
    }
    console.error("Could not create store invitation:", invitationError);
    return jsonResponse(500, {
      code: "INVITATION_CREATE_FAILED",
      error: "Impossible de créer l'invitation pour le moment.",
    });
  }

  const siteUrl = Deno.env.get("SITE_URL") ?? "http://localhost:3000";
  const redirectTo = new URL("/accept-invitation", siteUrl);
  redirectTo.searchParams.set("invitation_id", invitationId);

  const { error: inviteError } = await clients.serviceClient.auth.admin.inviteUserByEmail(email, {
    data: { invitation_id: invitationId },
    redirectTo: redirectTo.toString(),
  });

  if (inviteError) {
    const alreadyRegistered =
      inviteError.code === "email_exists" || inviteError.code === "user_already_exists";
    if (!alreadyRegistered) {
      const { error: deliveryStateError } = await clients.serviceClient.rpc(
        "service_record_invitation_delivery",
        {
          p_invitation_id: invitationId,
          p_delivery_state: "failed",
        },
      );
      if (deliveryStateError) {
        console.error("Could not record failed invitation delivery:", deliveryStateError);
      }
      return jsonResponse(502, {
        code: "INVITATION_DELIVERY_FAILED",
        error: "L'e-mail d'invitation n'a pas pu être envoyé. Vous pouvez réessayer.",
      });
    }

    const { error: linkError } = await clients.anonymousClient.auth.signInWithOtp({
      email,
      options: {
        shouldCreateUser: false,
        emailRedirectTo: redirectTo.toString(),
      },
    });
    if (linkError) {
      const { error: deliveryStateError } = await clients.serviceClient.rpc(
        "service_record_invitation_delivery",
        {
          p_invitation_id: invitationId,
          p_delivery_state: "failed",
        },
      );
      if (deliveryStateError) {
        console.error("Could not record failed invitation delivery:", deliveryStateError);
      }
      return jsonResponse(502, {
        code: "INVITATION_DELIVERY_FAILED",
        error: "L'e-mail d'invitation n'a pas pu être envoyé. Vous pouvez réessayer.",
      });
    }
  }

  const { error: deliveryError } = await clients.serviceClient.rpc(
    "service_record_invitation_delivery",
    {
      p_invitation_id: invitationId,
      p_delivery_state: "sent",
    },
  );
  if (deliveryError) {
    console.error("Could not confirm store invitation delivery:", deliveryError);
    return jsonResponse(503, {
      code: "INVITATION_DELIVERY_UNCONFIRMED",
      error:
        "L'e-mail a peut-être été envoyé, mais son statut n'a pas pu être confirmé. Réessayez.",
    });
  }

  return jsonResponse(200, { invitationId, status: "pending" });
});
