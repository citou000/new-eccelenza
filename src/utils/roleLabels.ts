export function getRoleLabel(role: string | null | undefined): string {
  const labels: Record<string, string> = {
    store_owner: "Propriétaire du magasin",
    store_admin: "Administrateur du magasin",
    stock_manager: "Responsable du stock",
    order_manager: "Responsable des commandes",
    client_owner: "Client",
  };
  if (!role) return "—";
  return labels[role] ?? role;
}
