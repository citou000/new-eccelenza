export const AUTH_ERROR_MESSAGES: Record<string, string> = {
  invalid_credentials: "Email ou mot de passe incorrect.",
  invalid_grant: "Email ou mot de passe incorrect.",
  user_not_found: "Aucun compte ne correspond à cet email.",
  email_not_confirmed: "Veuillez confirmer votre email avant de vous connecter.",
  too_many_requests: "Trop de tentatives échouées. Patientez quelques minutes.",
  over_email_send_rate_limit: "Trop d'envois d'emails. Patientez avant de réessayer.",
  over_request_rate_limit: "Trop de requêtes. Veuillez patienter un instant.",
  user_already_exists: "Un compte existe déjà avec cette adresse email.",
  weak_password: "Le mot de passe doit comporter au moins 6 caractères.",
  signup_disabled: "Les inscriptions sont temporairement fermées.",
  network_error: "Erreur de connexion réseau. Vérifiez votre connexion internet.",
};

/**
 * Détecte si une erreur provient d'une déconnexion réseau ou d'un échec de fetch
 */
export function isNetworkError(error: unknown): boolean {
  if (typeof navigator !== "undefined" && !navigator.onLine) {
    return true;
  }

  if (!error) return false;

  const err = error as { name?: string; message?: string; status?: number; code?: string };
  const message = (
    typeof err.message === "string" ? err.message : typeof error === "string" ? error : ""
  ).toLowerCase();
  const name = String(err.name || "").toLowerCase();

  return (
    name === "authretryablefetcherror" ||
    (name === "typeerror" && message.includes("fetch")) ||
    message.includes("failed to fetch") ||
    message.includes("networkerror") ||
    message.includes("network request failed") ||
    message.includes("fetch failed") ||
    message.includes("net::err") ||
    message.includes("connection refused") ||
    message.includes("load failed") ||
    message.includes("offline") ||
    err.status === 0 ||
    err.code === "NETWORK_ERROR"
  );
}

/**
 * Traduit les erreurs d'authentification Supabase en français clair et informatif
 */
export const getAuthErrorMessage = (error?: any): string => {
  if (!error) {
    return "Une erreur inattendue est survenue. Veuillez réessayer.";
  }

  if (isNetworkError(error)) {
    return "Erreur de connexion réseau. Impossible de contacter le serveur d'authentification. Vérifiez votre connexion internet.";
  }

  const code = (typeof error === "string" ? error : error?.code || "").toLowerCase();
  const message = String(error?.message || "").toLowerCase();

  if (code && AUTH_ERROR_MESSAGES[code]) {
    return AUTH_ERROR_MESSAGES[code];
  }

  if (
    message.includes("invalid login credentials") ||
    message.includes("invalid grant") ||
    message.includes("bad credentials")
  ) {
    return "Email ou mot de passe incorrect.";
  }
  if (message.includes("user not found")) {
    return "Aucun compte ne correspond à cet email.";
  }
  if (message.includes("email not confirmed")) {
    return "Veuillez confirmer votre email avant de vous connecter.";
  }
  if (message.includes("already registered") || message.includes("user already exists")) {
    return "Un compte existe déjà avec cette adresse email.";
  }
  if (message.includes("password should be at least") || message.includes("weak password")) {
    return "Le mot de passe doit comporter au moins 6 caractères.";
  }
  if (message.includes("rate limit") || message.includes("too many requests")) {
    return "Trop de tentatives échouées. Patientez quelques minutes.";
  }

  return "Une erreur inattendue est survenue. Veuillez réessayer.";
};

/**
 * Traduit les erreurs de base de données et d'API en français
 */
export function getDataErrorMessage(
  error: any,
  action: "load" | "create" | "update" | "delete",
  subject?: string,
): string {
  if (isNetworkError(error)) {
    return `Erreur de connexion réseau. Impossible d'effectuer l'opération ${subject ? `sur ${subject}` : ""}. Vérifiez votre connexion internet.`;
  }

  const code = String(error?.code || "");
  const msg = String(error?.message || "");

  if (code === "23505") {
    return `${subject ? subject.charAt(0).toUpperCase() + subject.slice(1) : "Cet élément"} existe déjà dans la base de données.`;
  }
  if (code === "42501") {
    return `Vous n'avez pas les autorisations nécessaires pour cette opération ${subject ? `sur ${subject}` : ""}.`;
  }
  if (code === "23503") {
    return "L'élément lié est introuvable ou a été supprimé.";
  }
  if (code === "PGRST116") {
    return `${subject ? subject.charAt(0).toUpperCase() + subject.slice(1) : "Élément"} introuvable.`;
  }

  // Si c'est déjà un message en français (ex: lancé manuellement)
  if (error instanceof Error && msg && /[àâéèêëîïôöùûüç]/i.test(msg) && !msg.includes("fetch")) {
    return msg;
  }

  switch (action) {
    case "load":
      return `Impossible de charger ${subject || "les données"}. Veuillez vérifier votre connexion et réessayer.`;
    case "create":
      return `Impossible d'ajouter ${subject || "cet élément"}. Veuillez vérifier les données saisies.`;
    case "update":
      return `Échec de la mise à jour de ${subject || "cet élément"}. Veuillez réessayer.`;
    case "delete":
      return `Impossible de supprimer ${subject || "cet élément"}.`;
    default:
      return "Une erreur est survenue lors de l'opération.";
  }
}
