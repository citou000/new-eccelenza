BEGIN;

CREATE TABLE IF NOT EXISTS public.clients (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    name text NOT NULL CHECK (btrim(name) <> ''),
    phone text,
    email text,
    locality text,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE public.clients IS
    'Customer contacts managed by a tenant organization. organization_id identifies the managing/receiving shop, not the client contact or a supplier.';
COMMENT ON COLUMN public.clients.organization_id IS
    'Tenant organization responsible for managing this client record; clients are contacts, not organizations or suppliers.';

CREATE INDEX IF NOT EXISTS clients_organization_id_name_idx
    ON public.clients (organization_id, name);

CREATE OR REPLACE FUNCTION private.set_clients_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at := pg_catalog.now();
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS clients_set_updated_at ON public.clients;
CREATE TRIGGER clients_set_updated_at
    BEFORE UPDATE ON public.clients
    FOR EACH ROW
    EXECUTE FUNCTION private.set_clients_updated_at();

ALTER TABLE public.clients ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.clients TO authenticated;

DROP POLICY IF EXISTS "Organization members manage their clients" ON public.clients;
CREATE POLICY "Organization members manage their clients"
    ON public.clients
    FOR ALL
    TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.members AS member
            WHERE member.organization_id = clients.organization_id
              AND member.user_id = (SELECT auth.uid())
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1
            FROM public.members AS member
            WHERE member.organization_id = clients.organization_id
              AND member.user_id = (SELECT auth.uid())
        )
    );

COMMIT;
