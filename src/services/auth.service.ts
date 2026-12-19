import { supabase } from "@/utils/supabase";
import { getAuthErrorMessage, isNetworkError } from "@/utils/authErrors";
import { EXPLICIT_LOGOUT_FLAG } from "@/utils/authRedirect";

export async function login(email: string, password: string) {
  try {
    const { data, error } = await supabase.auth.signInWithPassword({
      email: email.trim(),
      password,
    });

    if (error) {
      throw new Error(getAuthErrorMessage(error));
    }

    return data;
  } catch (err: any) {
    if (isNetworkError(err)) {
      throw new Error(
        "Erreur de connexion réseau. Impossible de contacter le serveur d'authentification.",
      );
    }
    throw err instanceof Error ? err : new Error(getAuthErrorMessage(err));
  }
}

export async function logout() {
  sessionStorage.setItem(EXPLICIT_LOGOUT_FLAG, "1");
  try {
    const { error } = await supabase.auth.signOut();

    if (error) {
      throw new Error(getAuthErrorMessage(error));
    }
  } catch (err: any) {
    sessionStorage.removeItem(EXPLICIT_LOGOUT_FLAG);
    if (isNetworkError(err)) {
      throw new Error("Erreur de connexion réseau lors de la déconnexion.");
    }
    throw err instanceof Error ? err : new Error("Erreur lors de la déconnexion.");
  }
}
