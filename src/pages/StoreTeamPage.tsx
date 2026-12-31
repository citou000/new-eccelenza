import { useCallback, useEffect, useState } from "react";
import { useNavigate } from "react-router";
import { toast, Toaster } from "sonner";
import { UserRound, UserRoundPlus, X } from "lucide-react";
import LoadingSpinner from "@/components/LoadingSpinner";
import { useWorkspace } from "@/hooks/useWorkspace";
import { supabase } from "@/utils/supabase";
import InviteStoreModal from "@/components/InviteStoreModal";
import { canManageStoreTeam } from "@/utils/workspacePermissions";
import { getRoleLabel } from "@/utils/roleLabels";
import type { Tables } from "@/types/database.types";

type Teammate = {
  userId: string;
  name: string;
  role: Tables<"store_memberships">["role"];
  status: Tables<"store_memberships">["status"];
};
type Invitation = Pick<
  Tables<"store_invitations">,
  "id" | "invited_email" | "role" | "status" | "expires_at" | "delivery_state"
>;

export default function StoreTeamPage() {
  const access = useWorkspace();
  const navigate = useNavigate();
  const storeId = access.kind === "store" ? access.store.id : null;
  const canManage = canManageStoreTeam(access);
  const redirectPath =
    access.kind === "store" ? `/store/${access.store.id}` : `/${access.client.id}/order`;
  const [teammates, setTeammates] = useState<Teammate[]>([]);
  const [invitations, setInvitations] = useState<Invitation[]>([]);
  const [loading, setLoading] = useState(true);
  const [inviteModalOpen, setInviteModalOpen] = useState(false);

  const loadTeam = useCallback(async () => {
    if (!storeId) return;
    setLoading(true);
    try {
      const { error: expirationError } = await supabase.rpc("expire_store_invitations", {
        p_store_id: storeId,
      });
      if (expirationError) throw expirationError;
      const [membersResult, invitationsResult] = await Promise.all([
        supabase.from("store_memberships").select("user_id, role, status").eq("store_id", storeId),
        supabase
          .from("store_invitations")
          .select("id, invited_email, role, status, expires_at, delivery_state")
          .eq("store_id", storeId)
          .order("created_at", { ascending: false }),
      ]);
      if (membersResult.error) throw membersResult.error;
      if (invitationsResult.error) throw invitationsResult.error;
      const memberIds = [...new Set((membersResult.data ?? []).map(({ user_id }) => user_id))];
      const { data: profiles, error: profilesError } = memberIds.length
        ? await supabase.from("profiles").select("id, full_name").in("id", memberIds)
        : { data: [], error: null };
      if (profilesError) throw profilesError;
      const profileNames = new Map((profiles ?? []).map(({ id, full_name }) => [id, full_name]));
      setTeammates(
        (membersResult.data ?? []).map((member) => ({
          userId: member.user_id,
          name: profileNames.get(member.user_id) || "Utilisateur",
          role: member.role,
          status: member.status,
        })),
      );
      setInvitations(invitationsResult.data ?? []);
    } catch (error: unknown) {
      console.error("Could not load store team:", error);
      toast.error(error instanceof Error ? error.message : "Impossible de charger l'équipe.");
    } finally {
      setLoading(false);
    }
  }, [storeId]);

  useEffect(() => {
    if (!storeId || !canManage) {
      void navigate(redirectPath, { replace: true });
      return;
    }
    void loadTeam();
  }, [canManage, loadTeam, navigate, redirectPath, storeId]);

  const revokeInvitation = async (invitationId: string) => {
    try {
      const { error } = await supabase.rpc("revoke_store_invitation", {
        p_invitation_id: invitationId,
      });
      if (error) throw error;
      toast.success("Invitation révoquée.");
      await loadTeam();
    } catch (error: unknown) {
      toast.error(error instanceof Error ? error.message : "Impossible de révoquer l'invitation.");
    }
  };

  if (access.kind !== "store") return null;

  return (
    <>
      <Toaster position="top-center" />
      <main className="min-h-full space-y-6 p-4 sm:p-6 lg:p-8">
        <header className="flex flex-col justify-between gap-3 sm:flex-row sm:items-end">
          <div>
            <h1 className="text-2xl font-semibold">Équipe du magasin</h1>
            <p className="mt-1 text-sm text-gray-500">
              {access.store.name} · Les rôles sont choisis par l'administrateur et deviennent actifs
              après acceptation de l'invitation.
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-3">
            {canManage && (
              <button
                type="button"
                disabled={!storeId}
                onClick={() => setInviteModalOpen(true)}
                className="inline-flex shrink-0 items-center justify-center gap-2 rounded-lg px-4 py-2 text-sm font-medium text-white transition-colors disabled:opacity-60 border border-gray-300"
              >
                <UserRoundPlus className="size-4" aria-hidden="true" />
                Inviter
              </button>
            )}
          </div>
        </header>

        {inviteModalOpen && storeId && (
          <InviteStoreModal
            storeId={storeId}
            storeName={access.store.name}
            onClose={() => setInviteModalOpen(false)}
            onInvited={loadTeam}
          />
        )}

        {loading ? (
          <div className="flex justify-center py-10">
            <LoadingSpinner />
          </div>
        ) : (
          <div className="grid gap-6 lg:grid-cols-2">
            <section className="overflow-hidden rounded-xl border border-gray-200 bg-white">
              <h2 className="border-b border-gray-100 px-4 py-3 text-sm font-medium">
                Membres actifs
              </h2>
              {teammates.length ? (
                <ul className="divide-y divide-gray-100">
                  {teammates.map((member) => (
                    <li key={member.userId} className="flex items-center justify-between p-4">
                      <span className="inline-flex items-center gap-2 text-sm">
                        <UserRound className="size-4 text-gray-400" />
                        {member.name}
                      </span>
                      <span className="text-xs text-gray-500">
                        {getRoleLabel(member.role)}
                        {member.status !== "active" ? ` · ${member.status}` : ""}
                      </span>
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="p-6 text-sm text-gray-500">
                  Aucun membre n'a encore accepté une invitation.
                </p>
              )}
            </section>
            <section className="overflow-hidden rounded-xl border border-gray-200 bg-white">
              <h2 className="border-b border-gray-100 px-4 py-3 text-sm font-medium">
                Invitations
              </h2>
              {invitations.length ? (
                <ul className="divide-y divide-gray-100">
                  {invitations.map((invitation) => (
                    <li key={invitation.id} className="flex items-center justify-between gap-3 p-4">
                      <div className="min-w-0">
                        <p className="truncate text-sm">{invitation.invited_email}</p>
                        <p className="text-xs text-gray-500">
                          {getRoleLabel(invitation.role)} · {invitation.status} ·{" "}
                          {invitation.delivery_state}
                        </p>
                      </div>
                      {invitation.status === "pending" && (
                        <button
                          type="button"
                          aria-label="Révoquer l'invitation"
                          onClick={() => void revokeInvitation(invitation.id)}
                          className="rounded p-2 text-gray-500 hover:bg-red-50 hover:text-red-700"
                        >
                          <X className="size-4" />
                        </button>
                      )}
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="p-6 text-sm text-gray-500">Aucune invitation.</p>
              )}
            </section>
          </div>
        )}
      </main>
    </>
  );
}
