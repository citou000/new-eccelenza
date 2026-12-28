CREATE OR REPLACE FUNCTION public.password_change_required()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
    v_user_id uuid := auth.uid();
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    RETURN private.password_change_required();
END;
$$;

REVOKE ALL ON FUNCTION private.password_change_required()
    FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.password_change_required()
    FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.password_change_required() TO authenticated;

CREATE OR REPLACE FUNCTION public.service_get_client_provisioning_key(
    p_client_organization_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN (
        SELECT provisioning.provisioning_key
        FROM private.client_provisioning AS provisioning
        WHERE provisioning.client_organization_id = p_client_organization_id
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.service_claim_client_provisioning(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS TABLE (
    client_organization_id uuid,
    login_email text,
    owner_full_name text,
    auth_user_id uuid,
    status text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT *
    FROM private.claim_client_provisioning(p_provisioning_key, p_claim_token);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_find_client_provisioning_auth_user(
    p_provisioning_key uuid
)
RETURNS TABLE (auth_user_id uuid, email text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT *
    FROM private.find_client_provisioning_auth_user(p_provisioning_key);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_complete_client_provisioning(
    p_provisioning_key uuid,
    p_auth_user_id uuid,
    p_claim_token uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN private.complete_client_provisioning(
        p_provisioning_key,
        p_auth_user_id,
        p_claim_token
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.service_release_client_provisioning_claim(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    PERFORM private.release_client_provisioning_claim(p_provisioning_key, p_claim_token);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_start_client_credential_reissue(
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
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT *
    FROM private.start_client_credential_reissue(p_provisioning_key, p_claim_token);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_mark_client_credential_issued(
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
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    PERFORM private.mark_client_credential_issued(
        p_provisioning_key,
        p_credential_generation,
        p_claim_token
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.service_release_client_credential_claim(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    PERFORM private.release_client_credential_claim(p_provisioning_key, p_claim_token);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_get_password_change_state(p_user_id uuid)
RETURNS TABLE (password_change_required boolean, password_change_generation integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT *
    FROM private.get_password_change_state(p_user_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_complete_password_change(
    p_user_id uuid,
    p_password_change_generation integer
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    PERFORM private.complete_password_change(p_user_id, p_password_change_generation);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_record_invitation_delivery(
    p_invitation_id uuid,
    p_delivery_state text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    PERFORM private.record_invitation_delivery(p_invitation_id, p_delivery_state);
END;
$$;

REVOKE ALL ON FUNCTION public.service_get_client_provisioning_key(uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_claim_client_provisioning(uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_find_client_provisioning_auth_user(uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_complete_client_provisioning(uuid, uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_release_client_provisioning_claim(uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_start_client_credential_reissue(uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_mark_client_credential_issued(uuid, integer, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_release_client_credential_claim(uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_get_password_change_state(uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_complete_password_change(uuid, integer)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_record_invitation_delivery(uuid, text)
    FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.service_get_client_provisioning_key(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_claim_client_provisioning(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_find_client_provisioning_auth_user(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_complete_client_provisioning(uuid, uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_release_client_provisioning_claim(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_start_client_credential_reissue(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_mark_client_credential_issued(uuid, integer, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_release_client_credential_claim(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_get_password_change_state(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_complete_password_change(uuid, integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_record_invitation_delivery(uuid, text) TO service_role;
