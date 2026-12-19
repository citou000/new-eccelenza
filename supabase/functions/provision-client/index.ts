import { handleOptions, isUuid, jsonResponse, readJson } from "../_shared/http.ts";
import { createRequestClients, generateTemporaryPassword } from "../_shared/supabase.ts";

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
    !isUuid(body.provisioningKey) ||
    !isUuid(body.storeId) ||
    typeof body.name !== "string" ||
    typeof body.businessContactEmail !== "string"
  ) {
    return jsonResponse(400, { error: "Client details are invalid." });
  }

  const { data: pendingClientId, error: updateError } = await clients.userClient.rpc(
    "update_pending_client_provisioning",
    {
      p_provisioning_key: body.provisioningKey,
      p_store_id: body.storeId,
      p_name: body.name,
      p_business_contact_email: body.businessContactEmail,
    },
  );
  if (updateError) {
    if (updateError.code === "23505") {
      return jsonResponse(409, {
        error: "Cette adresse e-mail est déjà utilisée par un compte ou une autre boutique.",
      });
    }
    if (updateError.code === "42501") {
      return jsonResponse(403, { error: "La demande de création n’est pas autorisée." });
    }
    if (updateError.code === "22023") {
      return jsonResponse(400, { error: "Le nom ou l’adresse e-mail n’est pas valide." });
    }
    return jsonResponse(503, { error: "La demande de création est temporairement indisponible." });
  }

  const { data: createdClientId, error: createError } = pendingClientId
    ? { data: pendingClientId, error: null }
    : await clients.userClient.rpc("create_client_from_store", {
        p_provisioning_key: body.provisioningKey,
        p_store_id: body.storeId,
        p_name: body.name,
        p_business_contact_email: body.businessContactEmail,
      });
  const clientId = createdClientId;
  if (createError || typeof clientId !== "string") {
    if (createError?.code === "23505") {
      return jsonResponse(409, {
        error: "Cette adresse e-mail est déjà utilisée par un compte ou une autre boutique.",
      });
    }
    if (createError?.code === "42501") {
      return jsonResponse(403, {
        error: "Vous n’êtes pas autorisé à créer un client pour ce magasin.",
      });
    }
    if (createError?.code === "22023" || createError?.code === "23514") {
      return jsonResponse(400, {
        error: "Le nom, l’adresse e-mail ou le magasin n’est pas valide.",
      });
    }
    return jsonResponse(503, { error: "Le client n’a pas pu être préparé. Réessayez." });
  }

  const claimToken = crypto.randomUUID();
  const { data: claimRows, error: claimError } = await clients.serviceClient.rpc(
    "service_claim_client_provisioning",
    {
      p_provisioning_key: body.provisioningKey,
      p_claim_token: claimToken,
    },
  );
  if (claimError || !Array.isArray(claimRows) || claimRows.length !== 1) {
    return jsonResponse(claimError?.code === "55P03" ? 409 : 503, {
      error: "Client provisioning is already running or temporarily unavailable.",
    });
  }

  const claim = claimRows[0];
  if (claim.status === "active") {
    return jsonResponse(409, {
      error: "This client account is already provisioned. Use credential reissue if needed.",
      clientId,
    });
  }

  let temporaryPassword: string;
  let authUserId: string;
  try {
    const { data: recoveredUsers, error: recoveryError } = await clients.serviceClient.rpc(
      "service_find_client_provisioning_auth_user",
      {
        p_provisioning_key: body.provisioningKey,
      },
    );
    if (recoveryError) throw recoveryError;
    if (Array.isArray(recoveredUsers) && recoveredUsers.length > 1) {
      throw new Error("Provisioning identity is not unique.");
    }

    if (Array.isArray(recoveredUsers) && recoveredUsers.length === 1) {
      const recovered = recoveredUsers[0];
      if (typeof recovered.auth_user_id !== "string" || recovered.email !== claim.login_email) {
        throw new Error("Provisioning identity did not match.");
      }
      authUserId = recovered.auth_user_id;
      temporaryPassword = await generateTemporaryPassword();
      const { error: passwordError } = await clients.serviceClient.auth.admin.updateUserById(
        authUserId,
        { password: temporaryPassword },
      );
      if (passwordError) throw passwordError;
    } else {
      temporaryPassword = await generateTemporaryPassword();
      const { data: created, error: createUserError } =
        await clients.serviceClient.auth.admin.createUser({
          email: claim.login_email,
          password: temporaryPassword,
          email_confirm: true,
          app_metadata: {
            eccelenza_client_provisioning_key: body.provisioningKey,
          },
          user_metadata: { full_name: claim.owner_full_name },
        });
      if (createUserError?.code === "email_exists") {
        await clients.serviceClient.rpc("service_release_client_provisioning_claim", {
          p_provisioning_key: body.provisioningKey,
          p_claim_token: claimToken,
        });
        return jsonResponse(409, {
          error:
            "Cette adresse e-mail vient d’être utilisée par un autre compte pendant la création. Corrigez l’adresse puis réessayez; la boutique en attente conservera son magasin.",
        });
      }
      if (createUserError || !created.user)
        throw createUserError ?? new Error("Auth user missing.");
      authUserId = created.user.id;
    }

    const { error: completeError } = await clients.serviceClient.rpc(
      "service_complete_client_provisioning",
      {
        p_provisioning_key: body.provisioningKey,
        p_auth_user_id: authUserId,
        p_claim_token: claimToken,
      },
    );
    if (completeError) throw completeError;
  } catch {
    await clients.serviceClient.rpc("service_release_client_provisioning_claim", {
      p_provisioning_key: body.provisioningKey,
      p_claim_token: claimToken,
    });
    return jsonResponse(503, {
      error: "Client provisioning could not be completed. Retry with the same request key.",
    });
  }

  return jsonResponse(200, {
    clientId,
    loginEmail: claim.login_email,
    temporaryPassword,
    displayOnce: true,
  });
});
