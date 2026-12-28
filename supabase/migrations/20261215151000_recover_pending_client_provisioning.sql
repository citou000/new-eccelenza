BEGIN;

CREATE OR REPLACE FUNCTION public.update_pending_client_provisioning(
    p_provisioning_key uuid,
    p_branch_organization_id uuid,
    p_name text,
    p_business_contact_email text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_name text := btrim(COALESCE(p_name, ''));
    v_email text := lower(btrim(COALESCE(p_business_contact_email, '')));
    v_company_id uuid;
    v_existing private.client_provisioning%ROWTYPE;
    v_request jsonb;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF char_length(v_name) NOT BETWEEN 1 AND 160 OR v_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid client organization name is required'
            USING ERRCODE = '22023';
    END IF;
    IF char_length(v_email) > 254
        OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' THEN
        RAISE EXCEPTION 'A valid business contact email is required'
            USING ERRCODE = '22023';
    END IF;

    SELECT branch.parent_company_id
    INTO v_company_id
    FROM public.branches AS branch
    JOIN public.organizations AS branch_org
      ON branch_org.id = branch.organization_id
    WHERE branch.organization_id = p_branch_organization_id
      AND branch_org.type = 'branch'
      AND branch_org.is_active;
    IF v_company_id IS NULL OR NOT private.is_company_admin(v_company_id) THEN
        RAISE EXCEPTION 'An active branch administered by the current company administrator is required'
            USING ERRCODE = '42501';
    END IF;

    SELECT provisioning.*
    INTO v_existing
    FROM private.client_provisioning AS provisioning
    WHERE provisioning.provisioning_key = p_provisioning_key
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM public.client_organizations AS client
        WHERE client.organization_id = v_existing.client_organization_id
          AND client.company_id = v_company_id
    ) OR v_existing.initial_request ->> 'branch_id' <> p_branch_organization_id::text THEN
        RAISE EXCEPTION 'Provisioning request is not available for this branch'
            USING ERRCODE = '42501';
    END IF;

    v_request := jsonb_build_object(
        'company_id', v_company_id,
        'branch_id', p_branch_organization_id,
        'name', v_name,
        'business_contact_email', v_email
    );
    IF v_existing.initial_request IS DISTINCT FROM v_request THEN
        IF v_existing.status <> 'pending'
            OR v_existing.auth_user_id IS NOT NULL
            OR EXISTS (
                SELECT 1
                FROM auth.users AS auth_user
                WHERE auth_user.raw_app_meta_data ->> 'eccelenza_client_provisioning_key'
                    = p_provisioning_key::text
            ) THEN
            RAISE EXCEPTION 'This provisioning request cannot be changed after account creation started'
                USING ERRCODE = '22023';
        END IF;

        PERFORM pg_advisory_xact_lock(hashtextextended(v_email, 0));
        IF EXISTS (
            SELECT 1
            FROM private.client_provisioning AS provisioning
            WHERE provisioning.login_email = v_email
              AND provisioning.provisioning_key <> p_provisioning_key
        ) OR EXISTS (
            SELECT 1
            FROM auth.users AS auth_user
            WHERE lower(auth_user.email) = v_email
        ) THEN
            RAISE EXCEPTION 'This email address is already associated with an account'
                USING ERRCODE = '23505';
        END IF;

        UPDATE public.organizations
        SET name = v_name
        WHERE id = v_existing.client_organization_id;
        UPDATE public.client_organizations
        SET business_contact_email = v_email
        WHERE organization_id = v_existing.client_organization_id;
        UPDATE private.client_provisioning
        SET initial_request = v_request,
            login_email = v_email,
            owner_full_name = v_name
        WHERE client_organization_id = v_existing.client_organization_id;
    END IF;

    RETURN v_existing.client_organization_id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_pending_client_provisioning(uuid, uuid, text, text)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_pending_client_provisioning(uuid, uuid, text, text)
    TO authenticated;

COMMIT;
