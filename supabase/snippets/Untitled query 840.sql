BEGIN;

-- 1. Migrer d'éventuelles anciennes valeurs si nécessaire
UPDATE public.store_memberships
SET role = 'store_owner'
WHERE role = 'owner';

-- 2. Contrainte de rôles limitée au personnel / gestion de boutique
ALTER TABLE public.store_memberships
    DROP CONSTRAINT IF EXISTS store_memberships_role_check;

ALTER TABLE public.store_memberships
    ADD CONSTRAINT store_memberships_role_check
    CHECK (role IN (
        'store_owner',
        'store_admin',
        'stock_manager',
        'order_manager'
    ));

-- 3. RPC create_store inchangée côté rôle ('store_owner')
CREATE OR REPLACE FUNCTION public.create_store(p_name text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_user_id uuid;
    v_name text;
    v_store_id uuid;
BEGIN
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    v_name := btrim(COALESCE(p_name, ''));
    IF char_length(v_name) NOT BETWEEN 1 AND 160
        OR v_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid store name is required'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.stores (name, created_by)
    VALUES (v_name, v_user_id)
    RETURNING id INTO v_store_id;

    INSERT INTO public.store_memberships (user_id, store_id, role, status)
    VALUES (v_user_id, v_store_id, 'store_owner', 'active')
    ON CONFLICT (user_id, store_id) DO NOTHING;

    RETURN v_store_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_store(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_store(text) TO authenticated;

COMMIT;