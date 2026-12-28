BEGIN;

CREATE OR REPLACE FUNCTION private.business_access_allowed()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, auth
AS $$
    SELECT auth.uid() IS NOT NULL;
$$;

DROP FUNCTION IF EXISTS public.service_get_password_change_state(uuid);
DROP FUNCTION IF EXISTS public.service_complete_password_change(uuid, integer);
DROP FUNCTION IF EXISTS public.password_change_required();
DROP FUNCTION IF EXISTS private.password_change_required();
DROP FUNCTION IF EXISTS private.get_password_change_state(uuid);
DROP FUNCTION IF EXISTS private.complete_password_change(uuid, integer);

CREATE OR REPLACE FUNCTION private.complete_client_provisioning(
    p_provisioning_key uuid,
    p_auth_user_id uuid,
    p_claim_token uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_provisioning private.client_provisioning%ROWTYPE;
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    SELECT provisioning.*
    INTO v_provisioning
    FROM private.client_provisioning AS provisioning
    WHERE provisioning.provisioning_key = p_provisioning_key
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Client provisioning request not found'
            USING ERRCODE = 'P0002';
    END IF;
    IF v_provisioning.status = 'active'
        AND v_provisioning.auth_user_id = p_auth_user_id THEN
        RETURN v_provisioning.client_organization_id;
    END IF;
    IF v_provisioning.provisioning_claim_token IS DISTINCT FROM p_claim_token THEN
        RAISE EXCEPTION 'Provisioning claim is no longer valid'
            USING ERRCODE = '40001';
    END IF;
    IF v_provisioning.auth_user_id IS NOT NULL
        AND v_provisioning.auth_user_id <> p_auth_user_id THEN
        RAISE EXCEPTION 'Provisioning request is already linked to another Auth account'
            USING ERRCODE = '23505';
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM auth.users AS auth_user
        WHERE auth_user.id = p_auth_user_id
          AND auth_user.raw_app_meta_data ->> 'eccelenza_client_provisioning_key'
              = p_provisioning_key::text
          AND lower(auth_user.email) = v_provisioning.login_email
    ) THEN
        RAISE EXCEPTION 'Auth account does not match this server provisioning request'
            USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.memberships AS current_membership (
        user_id, organization_id, role, status
    )
    VALUES (
        p_auth_user_id,
        v_provisioning.client_organization_id,
        'owner',
        'active'
    )
    ON CONFLICT (user_id, organization_id) DO UPDATE
    SET role = 'owner',
        status = 'active',
        updated_at = now()
    WHERE current_membership.status = 'revoked'
      AND current_membership.role = 'owner';

    IF NOT EXISTS (
        SELECT 1
        FROM public.memberships AS membership
        WHERE membership.user_id = p_auth_user_id
          AND membership.organization_id = v_provisioning.client_organization_id
          AND membership.role = 'owner'
          AND membership.status = 'active'
    ) THEN
        RAISE EXCEPTION 'Client owner membership could not be activated'
            USING ERRCODE = '23505';
    END IF;

    UPDATE private.client_provisioning
    SET auth_user_id = p_auth_user_id,
        status = 'active',
        last_credential_issued_at = now(),
        provisioning_claim_token = NULL,
        provisioning_claimed_at = NULL,
        updated_at = now()
    WHERE client_organization_id = v_provisioning.client_organization_id;
    RETURN v_provisioning.client_organization_id;
END;
$$;

CREATE OR REPLACE FUNCTION private.start_client_credential_reissue(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS TABLE (
    auth_user_id uuid,
    login_email text,
    owner_full_name text,
    credential_generation integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
DECLARE
    v_provisioning private.client_provisioning%ROWTYPE;
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    SELECT provisioning.*
    INTO v_provisioning
    FROM private.client_provisioning AS provisioning
    WHERE provisioning.provisioning_key = p_provisioning_key
    FOR UPDATE;
    IF NOT FOUND OR v_provisioning.status <> 'active'
        OR v_provisioning.auth_user_id IS NULL THEN
        RAISE EXCEPTION 'Active client provisioning was not found'
            USING ERRCODE = 'P0002';
    END IF;
    IF v_provisioning.credential_claim_token IS NOT NULL
        AND v_provisioning.credential_claimed_at > now() - interval '10 minutes' THEN
        RAISE EXCEPTION 'Credential reissue is already in progress'
            USING ERRCODE = '55P03';
    END IF;

    UPDATE private.client_provisioning AS target
    SET credential_generation = target.credential_generation + 1,
        credential_claim_token = p_claim_token,
        credential_claimed_at = now(),
        updated_at = now()
    WHERE target.client_organization_id = v_provisioning.client_organization_id
    RETURNING
        target.auth_user_id,
        target.login_email,
        target.owner_full_name,
        target.credential_generation
    INTO auth_user_id, login_email, owner_full_name, credential_generation;
    RETURN NEXT;
END;
$$;

CREATE OR REPLACE FUNCTION private.mark_client_credential_issued(
    p_provisioning_key uuid,
    p_credential_generation integer,
    p_claim_token uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    UPDATE private.client_provisioning AS target
    SET last_credential_issued_at = now(),
        credential_claim_token = NULL,
        credential_claimed_at = NULL,
        updated_at = now()
    WHERE target.provisioning_key = p_provisioning_key
      AND target.credential_generation = p_credential_generation
      AND target.credential_claim_token = p_claim_token
      AND target.status = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Credential generation is no longer current'
            USING ERRCODE = '40001';
    END IF;
END;
$$;

DROP TABLE private.user_security_state;

COMMIT;
