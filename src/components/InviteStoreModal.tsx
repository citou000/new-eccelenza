import React, { useState } from "react";
import { toast } from "sonner";
import { MailPlus, X } from "lucide-react";
import LoadingSpinner from "@/components/LoadingSpinner";
import { inviteStoreTeammate } from "@/services/storeWorkflows.service";
import type { InvitationRole } from "@/types/workspace";

const STORE_ROLES: InvitationRole[] = ["store_admin", "stock_manager", "order_manager"];

type InviteStoreModalProps = {
  storeId: string;
  storeName: string | undefined;
  onClose: () => void;
  onInvited?: () => void | Promise<void>;
};

export default function InviteStoreModal({
  storeId,
  onClose,
  onInvited,
  storeName,
}: InviteStoreModalProps) {
  const [email, setEmail] = useState("");
  const [selectedRole, setSelectedRole] = useState<InvitationRole>("store_admin");
  const [requestKey] = useState(() => crypto.randomUUID());
  const [saving, setSaving] = useState(false);

  const handleInvite = async (event: React.SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    setSaving(true);
    try {
      await inviteStoreTeammate({
        storeId,
        email,
        role: selectedRole,
        requestKey,
      });
      toast.success("Invitation envoyée avec succès.");
      setSaving(false);
      onClose();
      void onInvited?.();
    } catch (error: unknown) {
      console.error("Envoi de l'invitation a échoué :", error);
      toast.error(
        error instanceof Error
          ? error.message
          : "Impossible d'envoyer l'invitation. Vérifiez votre connexion et réessayez.",
      );
      setSaving(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4 backdrop-blur-sm"
      onKeyDown={(event) => {
        if (event.key === "Escape" && !saving) {
          event.preventDefault();
          onClose();
        }
      }}
    >
      <section
        role="dialog"
        aria-modal="true"
        aria-labelledby="invite-member-heading"
        className="max-h-[90vh] w-full max-w-lg overflow-y-auto rounded-2xl border border-gray-200 bg-white p-5 shadow-2xl sm:p-7"
      >
        <header className="mb-5 flex items-start justify-between gap-3">
          <div>
            <h2 id="invite-member-heading" className="text-xl font-semibold text-gray-900">
              Inviter un membre
            </h2>
            <p className="mt-1 text-sm text-gray-500">
              Une invitation sera envoyée. L'adhésion {storeName ? `à ${storeName}` : ""} sera créée
              après acceptation.
            </p>
          </div>
          <button
            type="button"
            aria-label="Fermer"
            disabled={saving}
            onClick={onClose}
            className="rounded-md p-1 text-gray-500 transition-colors hover:bg-gray-100 hover:text-gray-900 disabled:opacity-50"
          >
            <X className="size-5" aria-hidden="true" />
          </button>
        </header>
        <form onSubmit={handleInvite} className="space-y-4">
          <label className="block text-sm font-medium text-gray-700">
            Email professionnel
            <input
              autoFocus
              type="email"
              required
              maxLength={254}
              value={email}
              onChange={(event) => setEmail(event.target.value)}
              className="mt-1.5 w-full rounded-lg border border-gray-300 px-3 py-2.5 text-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20"
            />
          </label>
          <label className="block text-sm font-medium text-gray-700">
            Rôle
            <select
              value={selectedRole}
              onChange={(event) => setSelectedRole(event.target.value as InvitationRole)}
              className="mt-1.5 w-full rounded-lg border border-gray-300 bg-white px-3 py-2.5 text-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20"
            >
              {STORE_ROLES.map((role) => (
                <option key={role} value={role}>
                  {role === "store_admin"
                    ? "Administrateur du magasin"
                    : role === "stock_manager"
                      ? "Responsable du stock"
                      : "Responsable des commandes"}
                </option>
              ))}
            </select>
          </label>
          <div className="flex justify-end gap-3 border-t border-gray-100 pt-4">
            <button
              type="button"
              disabled={saving}
              onClick={onClose}
              className="rounded-lg border border-gray-300 px-4 py-2.5 text-sm font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-60"
            >
              Annuler
            </button>
            <button
              type="submit"
              disabled={saving || !email.trim()}
              className="inline-flex items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2.5 text-sm font-medium text-white transition-colors hover:bg-primary/90 disabled:opacity-60"
            >
              {saving ? <LoadingSpinner /> : <MailPlus className="size-4" aria-hidden="true" />}
              Envoyer l'invitation
            </button>
          </div>
        </form>
      </section>
    </div>
  );
}
