CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE TABLE public.organizations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 1 AND 160),
    type text NOT NULL CHECK (type IN ('company', 'branch', 'client')),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX organizations_type_active_idx
    ON public.organizations (type, is_active);

CREATE TABLE public.profiles (
    id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
    full_name text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.memberships (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
    organization_id uuid NOT NULL REFERENCES public.organizations (id) ON DELETE CASCADE,
    role text NOT NULL,
    status text NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'suspended', 'revoked')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, organization_id),
    CONSTRAINT memberships_role_check CHECK (
        role IN ('company_admin', 'branch_admin', 'stock_manager', 'order_manager', 'owner')
    )
);

CREATE INDEX memberships_user_status_idx
    ON public.memberships (user_id, status);
CREATE INDEX memberships_organization_role_status_idx
    ON public.memberships (organization_id, role, status);

CREATE TABLE private.company_signup_provisioning (
    auth_user_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
    organization_id uuid NOT NULL UNIQUE REFERENCES public.organizations (id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION private.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
    NEW.updated_at := pg_catalog.now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER organizations_set_updated_at
    BEFORE UPDATE ON public.organizations
    FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TRIGGER profiles_set_updated_at
    BEFORE UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE TRIGGER memberships_set_updated_at
    BEFORE UPDATE ON public.memberships
    FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();

CREATE OR REPLACE FUNCTION private.validate_membership_role()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_organization_type text;
BEGIN
    SELECT organization.type
    INTO v_organization_type
    FROM public.organizations AS organization
    WHERE organization.id = NEW.organization_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Membership organization does not exist'
            USING ERRCODE = '23503';
    END IF;

    IF NOT (
        (v_organization_type = 'company' AND NEW.role = 'company_admin')
        OR (
            v_organization_type = 'branch'
            AND NEW.role IN ('branch_admin', 'stock_manager', 'order_manager')
        )
        OR (v_organization_type = 'client' AND NEW.role = 'owner')
    ) THEN
        RAISE EXCEPTION 'Role % is invalid for organization type %',
            NEW.role, v_organization_type
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.validate_membership_role() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER memberships_validate_role
    BEFORE INSERT OR UPDATE OF organization_id, role ON public.memberships
    FOR EACH ROW EXECUTE FUNCTION private.validate_membership_role();

CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
DECLARE
    v_full_name text;
    v_company_name text;
    v_company_id uuid;
BEGIN
    v_full_name := NULLIF(btrim(NEW.raw_user_meta_data ->> 'full_name'), '');

    INSERT INTO public.profiles (id, full_name)
    VALUES (NEW.id, COALESCE(v_full_name, ''))
    ON CONFLICT (id) DO UPDATE
    SET full_name = CASE
        WHEN EXCLUDED.full_name <> '' THEN EXCLUDED.full_name
        ELSE public.profiles.full_name
    END;

    IF NEW.raw_user_meta_data ->> 'signup_kind' IS DISTINCT FROM 'company' THEN
        RETURN NEW;
    END IF;

    v_company_name := btrim(COALESCE(NEW.raw_user_meta_data ->> 'company_name', ''));
    IF char_length(v_company_name) NOT BETWEEN 1 AND 160
        OR v_company_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid company name is required'
            USING ERRCODE = '22023';
    END IF;

    SELECT signup.organization_id
    INTO v_company_id
    FROM private.company_signup_provisioning AS signup
    WHERE signup.auth_user_id = NEW.id
    FOR UPDATE;

    IF v_company_id IS NULL THEN
        INSERT INTO public.organizations (name, type)
        VALUES (v_company_name, 'company')
        RETURNING id INTO v_company_id;

        INSERT INTO private.company_signup_provisioning (auth_user_id, organization_id)
        VALUES (NEW.id, v_company_id);
    END IF;

    INSERT INTO public.memberships (user_id, organization_id, role, status)
    VALUES (NEW.id, v_company_id, 'company_admin', 'active')
    ON CONFLICT (user_id, organization_id) DO NOTHING;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_auth_user() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER on_auth_user_created_eccelenza
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_auth_user();

COMMENT ON TABLE public.organizations IS
    'Companies, branches, and client organizations. Organizations are not Auth accounts.';
COMMENT ON TABLE public.profiles IS
    'Person profile keyed to Supabase Auth; organization roles are stored on memberships.';
COMMENT ON TABLE public.memberships IS
    'User-to-organization membership; users may hold memberships in multiple organizations.';
COMMENT ON TABLE private.company_signup_provisioning IS
    'Private idempotency mapping for self-service company initialization; does not limit memberships.';
COMMENT ON FUNCTION public.handle_new_auth_user() IS
    'Creates a profile for each Auth user and atomically initializes a company only for company signup metadata, always keyed by NEW.id.';
