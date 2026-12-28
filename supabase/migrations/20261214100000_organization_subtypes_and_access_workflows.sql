CREATE TABLE public.branches (
    organization_id uuid PRIMARY KEY REFERENCES public.organizations (id) ON DELETE CASCADE,
    parent_company_id uuid NOT NULL REFERENCES public.organizations (id) ON DELETE RESTRICT,
    address text,
    locality text,
    postal_code text,
    country_code text CHECK (country_code IS NULL OR country_code ~ '^[A-Z]{2}$'),
    contact_email text,
    contact_phone text,
    currency_code text CHECK (currency_code IS NULL OR currency_code ~ '^[A-Z]{3}$'),
    timezone text,
    UNIQUE (organization_id, parent_company_id)
);

CREATE INDEX branches_parent_company_idx ON public.branches (parent_company_id);

CREATE TABLE public.client_organizations (
    organization_id uuid PRIMARY KEY REFERENCES public.organizations (id) ON DELETE CASCADE,
    company_id uuid NOT NULL REFERENCES public.organizations (id) ON DELETE RESTRICT,
    business_contact_email text NOT NULL CHECK (
        business_contact_email = lower(btrim(business_contact_email))
        AND business_contact_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    ),
    address text,
    locality text,
    postal_code text,
    country_code text CHECK (country_code IS NULL OR country_code ~ '^[A-Z]{2}$'),
    contact_phone text,
    business_information jsonb NOT NULL DEFAULT '{}'::jsonb,
    UNIQUE (organization_id, company_id)
);

CREATE INDEX client_organizations_company_idx ON public.client_organizations (company_id);

CREATE OR REPLACE FUNCTION private.validate_branch_parent()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.organizations AS branch_org
        JOIN public.organizations AS company_org
          ON company_org.id = NEW.parent_company_id
        WHERE branch_org.id = NEW.organization_id
          AND branch_org.type = 'branch'
          AND company_org.type = 'company'
    ) THEN
        RAISE EXCEPTION 'A branch must reference a branch organization and a company'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER branches_validate_parent
    BEFORE INSERT OR UPDATE OF organization_id, parent_company_id ON public.branches
    FOR EACH ROW EXECUTE FUNCTION private.validate_branch_parent();

CREATE OR REPLACE FUNCTION private.validate_client_company()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.organizations AS client_org
        JOIN public.organizations AS company_org
          ON company_org.id = NEW.company_id
        WHERE client_org.id = NEW.organization_id
          AND client_org.type = 'client'
          AND company_org.type = 'company'
    ) THEN
        RAISE EXCEPTION 'A client organization must reference a client and a company'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER client_organizations_validate_company
    BEFORE INSERT OR UPDATE OF organization_id, company_id ON public.client_organizations
    FOR EACH ROW EXECUTE FUNCTION private.validate_client_company();

CREATE TABLE public.client_branch_assignments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    client_organization_id uuid NOT NULL,
    company_id uuid NOT NULL,
    branch_organization_id uuid NOT NULL,
    assigned_by uuid REFERENCES auth.users (id) ON DELETE SET NULL,
    assigned_at timestamptz NOT NULL DEFAULT now(),
    ended_at timestamptz,
    FOREIGN KEY (client_organization_id, company_id)
        REFERENCES public.client_organizations (organization_id, company_id)
        ON DELETE RESTRICT,
    FOREIGN KEY (branch_organization_id, company_id)
        REFERENCES public.branches (organization_id, parent_company_id)
        ON DELETE RESTRICT,
    CHECK (ended_at IS NULL OR ended_at > assigned_at)
);

CREATE UNIQUE INDEX client_branch_assignments_one_current_idx
    ON public.client_branch_assignments (client_organization_id)
    WHERE ended_at IS NULL;
CREATE INDEX client_branch_assignments_history_idx
    ON public.client_branch_assignments (client_organization_id, assigned_at DESC);
CREATE INDEX client_branch_assignments_branch_current_idx
    ON public.client_branch_assignments (branch_organization_id)
    WHERE ended_at IS NULL;

CREATE TABLE public.branch_invitations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    request_key uuid NOT NULL UNIQUE,
    branch_organization_id uuid NOT NULL REFERENCES public.branches (organization_id) ON DELETE CASCADE,
    invited_email text NOT NULL CHECK (
        invited_email = lower(btrim(invited_email))
        AND invited_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    ),
    role text NOT NULL CHECK (role IN ('branch_admin', 'stock_manager', 'order_manager')),
    invited_by uuid NOT NULL REFERENCES auth.users (id) ON DELETE RESTRICT,
    auth_user_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'accepted', 'expired', 'revoked')),
    delivery_state text NOT NULL DEFAULT 'pending'
        CHECK (delivery_state IN ('pending', 'sent', 'failed')),
    created_at timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL,
    accepted_at timestamptz,
    revoked_at timestamptz,
    CHECK (expires_at > created_at),
    CHECK (
        (status = 'accepted' AND accepted_at IS NOT NULL AND auth_user_id IS NOT NULL)
        OR status <> 'accepted'
    ),
    CHECK ((status = 'revoked') = (revoked_at IS NOT NULL))
);

CREATE UNIQUE INDEX branch_invitations_one_pending_idx
    ON public.branch_invitations (branch_organization_id, invited_email)
    WHERE status = 'pending';
CREATE INDEX branch_invitations_status_expiry_idx
    ON public.branch_invitations (status, expires_at);

CREATE TABLE private.user_security_state (
    user_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
    password_change_required boolean NOT NULL DEFAULT false,
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE private.client_provisioning (
    client_organization_id uuid PRIMARY KEY
        REFERENCES public.client_organizations (organization_id) ON DELETE CASCADE,
    provisioning_key uuid NOT NULL UNIQUE,
    initial_request jsonb NOT NULL CHECK (jsonb_typeof(initial_request) = 'object'),
    login_email text NOT NULL CHECK (login_email = lower(btrim(login_email))),
    owner_full_name text NOT NULL CHECK (char_length(btrim(owner_full_name)) BETWEEN 1 AND 160),
    auth_user_id uuid UNIQUE REFERENCES auth.users (id) ON DELETE RESTRICT,
    provisioned_by uuid REFERENCES auth.users (id) ON DELETE SET NULL,
    status text NOT NULL CHECK (status IN ('pending', 'active', 'failed')),
    credential_generation integer NOT NULL DEFAULT 1 CHECK (credential_generation > 0),
    last_credential_issued_at timestamptz,
    provisioning_claim_token uuid,
    provisioning_claimed_at timestamptz,
    credential_claim_token uuid,
    credential_claimed_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (status <> 'active' OR auth_user_id IS NOT NULL),
    CHECK ((provisioning_claim_token IS NULL) = (provisioning_claimed_at IS NULL)),
    CHECK ((credential_claim_token IS NULL) = (credential_claimed_at IS NULL))
);

CREATE TRIGGER client_provisioning_set_updated_at
    BEFORE UPDATE ON private.client_provisioning
    FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

ALTER TABLE private.user_security_state
    ADD COLUMN password_change_generation integer NOT NULL DEFAULT 1
        CHECK (password_change_generation > 0);

REVOKE ALL ON ALL TABLES IN SCHEMA private FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA private FROM PUBLIC, anon, authenticated;

COMMENT ON TABLE public.branches IS
    'Branch organization subtype; parent_company_id must identify a company organization.';
COMMENT ON TABLE public.client_organizations IS
    'Client business entity and contact details, distinct from Auth accounts.';
COMMENT ON TABLE public.client_branch_assignments IS
    'Append-only assignment history with at most one current responsible branch per client.';
COMMENT ON TABLE public.branch_invitations IS
    'Server-managed branch invitation lifecycle; role and branch are fixed by the inviter.';
COMMENT ON TABLE private.user_security_state IS
    'Non-exposed account security state used by RLS to enforce first-login password changes.';
COMMENT ON TABLE private.client_provisioning IS
    'Private mapping to the one initial client owner Auth account; never stores passwords.';
