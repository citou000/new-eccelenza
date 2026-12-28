BEGIN;

CREATE UNIQUE INDEX client_provisioning_login_email_idx
    ON private.client_provisioning (login_email);

REVOKE ALL ON FUNCTION public.create_client_organization(
    uuid, uuid, uuid, text, text, text, text, text, text, text, text, jsonb
) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.create_client_organization_from_branch(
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
    v_client_id uuid;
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

    v_request := jsonb_build_object(
        'company_id', v_company_id,
        'branch_id', p_branch_organization_id,
        'name', v_name,
        'business_contact_email', v_email
    );

    SELECT provisioning.*
    INTO v_existing
    FROM private.client_provisioning AS provisioning
    WHERE provisioning.provisioning_key = p_provisioning_key
    FOR UPDATE;
    IF FOUND THEN
        IF NOT EXISTS (
            SELECT 1
            FROM public.client_organizations AS client
            WHERE client.organization_id = v_existing.client_organization_id
              AND private.is_company_admin(client.company_id)
        ) THEN
            RAISE EXCEPTION 'Provisioning request is not available to this company'
                USING ERRCODE = '42501';
        END IF;
        IF v_existing.initial_request IS DISTINCT FROM v_request THEN
            RAISE EXCEPTION 'Idempotency key was already used with different client details'
                USING ERRCODE = '22023';
        END IF;
        RETURN v_existing.client_organization_id;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(v_email, 0));
    IF EXISTS (
        SELECT 1
        FROM private.client_provisioning AS provisioning
        WHERE provisioning.login_email = v_email
    ) OR EXISTS (
        SELECT 1
        FROM auth.users AS auth_user
        WHERE lower(auth_user.email) = v_email
    ) THEN
        RAISE EXCEPTION 'This email address is already associated with an account'
            USING ERRCODE = '23505';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.branches AS branch
        JOIN public.organizations AS branch_org
          ON branch_org.id = branch.organization_id
        WHERE branch.organization_id = p_branch_organization_id
          AND branch.parent_company_id = v_company_id
          AND branch_org.is_active
    ) THEN
        RAISE EXCEPTION 'The responsible branch must be active and belong to the company'
            USING ERRCODE = '23514';
    END IF;

    INSERT INTO public.organizations (name, type)
    VALUES (v_name, 'client')
    RETURNING id INTO v_client_id;

    INSERT INTO public.client_organizations (
        organization_id,
        company_id,
        business_contact_email
    )
    VALUES (v_client_id, v_company_id, v_email);

    INSERT INTO public.client_branch_assignments (
        client_organization_id,
        company_id,
        branch_organization_id,
        assigned_by
    )
    VALUES (v_client_id, v_company_id, p_branch_organization_id, auth.uid());

    INSERT INTO private.client_provisioning (
        client_organization_id,
        provisioning_key,
        initial_request,
        login_email,
        owner_full_name,
        provisioned_by,
        status
    )
    VALUES (
        v_client_id,
        p_provisioning_key,
        v_request,
        v_email,
        v_name,
        auth.uid(),
        'pending'
    );

    RETURN v_client_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_client_organization_from_branch(uuid, uuid, text, text)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_client_organization_from_branch(uuid, uuid, text, text)
    TO authenticated;

COMMIT;
