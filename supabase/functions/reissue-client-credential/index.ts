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
  if (!body || !isUuid(body.clientId)) {
    return jsonResponse(400, { error: "Client is invalid." });
  }

  const { data: client, error: clientError } = await clients.userClient
    .from("clients")
    .select("id")
    .eq("id", body.clientId)
    .maybeSingle();
  if (clientError || !client) {
    return jsonResponse(404, { error: "Client was not found." });
  }

  const { data: assignment, error: assignmentError } = await clients.userClient
    .from("client_store_assignments")
    .select("store_id")
    .eq("client_id", body.clientId)
    .is("ended_at", null)
    .maybeSingle();
  if (assignmentError || !assignment) {
    return jsonResponse(404, { error: "Client store assignment was not found." });
  }

  const { data: adminMembership, error: authorizationError } = await clients.userClient
    .from("store_memberships")
    .select("id")
    .eq("user_id", userResult.user.id)
    .eq("store_id", assignment.store_id)
    .in("role", ["store_owner", "store_admin"])
    .eq("status", "active")
    .maybeSingle();
  if (authorizationError || !adminMembership) {
    return jsonResponse(403, { error: "Store administration permission is required." });
  }

  const { data: provisioningKey, error: lookupError } = await clients.serviceClient.rpc(
    "service_get_client_provisioning_key",
    { p_client_id: body.clientId },
  );
  if (lookupError || typeof provisioningKey !== "string") {
    return jsonResponse(404, { error: "Client credentials cannot be reissued." });
  }

  const claimToken = crypto.randomUUID();
  const { data: claims, error: claimError } = await clients.serviceClient.rpc(
    "service_start_client_credential_reissue",
    {
      p_provisioning_key: provisioningKey,
      p_claim_token: claimToken,
    },
  );
  if (claimError || !Array.isArray(claims) || claims.length !== 1) {
    return jsonResponse(claimError?.code === "55P03" ? 409 : 503, {
      error: "Credential reissue is already running or temporarily unavailable.",
    });
  }

  const claim = claims[0];
  const temporaryPassword = await generateTemporaryPassword();
  const { error: authError } = await clients.serviceClient.auth.admin.updateUserById(
    claim.auth_user_id,
    { password: temporaryPassword },
  );
  if (authError) {
    await clients.serviceClient.rpc("service_release_client_credential_claim", {
      p_provisioning_key: provisioningKey,
      p_claim_token: claimToken,
    });
    return jsonResponse(503, { error: "Temporary credentials could not be reissued." });
  }

  const { error: issuedError } = await clients.serviceClient.rpc(
    "service_mark_client_credential_issued",
    {
      p_provisioning_key: provisioningKey,
      p_credential_generation: claim.credential_generation,
      p_claim_token: claimToken,
    },
  );
  if (issuedError) {
    return jsonResponse(503, {
      error:
        "The password was rotated but the recovery state could not be finalized. Retry safely.",
    });
  }

  return jsonResponse(200, {
    loginEmail: claim.login_email,
    temporaryPassword,
    displayOnce: true,
  });
});
