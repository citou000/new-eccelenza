CREATE OR REPLACE FUNCTION private.validate_order_scope()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND (
        NEW.client_organization_id IS DISTINCT FROM OLD.client_organization_id
        OR NEW.responsible_branch_id IS DISTINCT FROM OLD.responsible_branch_id
        OR NEW.created_by IS DISTINCT FROM OLD.created_by
    ) THEN
        RAISE EXCEPTION 'Order ownership and responsible branch are immutable'
            USING ERRCODE = '23514';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.client_organizations AS client
        JOIN public.branches AS branch
          ON branch.organization_id = NEW.responsible_branch_id
         AND branch.parent_company_id = client.company_id
        WHERE client.organization_id = NEW.client_organization_id
    ) THEN
        RAISE EXCEPTION 'The order branch must belong to the client company'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER orders_validate_scope
    BEFORE INSERT OR UPDATE ON public.orders
    FOR EACH ROW EXECUTE FUNCTION private.validate_order_scope();
REVOKE ALL ON FUNCTION private.validate_order_scope() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.guard_organization_type()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
    IF NEW.type IS DISTINCT FROM OLD.type THEN
        RAISE EXCEPTION 'Organization type is immutable'
            USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER organizations_type_immutable
    BEFORE UPDATE OF type ON public.organizations
    FOR EACH ROW EXECUTE FUNCTION private.guard_organization_type();
REVOKE ALL ON FUNCTION private.guard_organization_type()
    FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.assert_organization_subtype(p_organization_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_type text;
BEGIN
    SELECT organization.type
    INTO v_type
    FROM public.organizations AS organization
    WHERE organization.id = p_organization_id;
    IF NOT FOUND OR v_type = 'company' THEN
        RETURN;
    END IF;
    IF v_type = 'branch' AND NOT EXISTS (
        SELECT 1 FROM public.branches AS branch
        WHERE branch.organization_id = p_organization_id
    ) THEN
        RAISE EXCEPTION 'Branch organizations require a branches subtype row'
            USING ERRCODE = '23514';
    END IF;
    IF v_type = 'client' AND NOT EXISTS (
        SELECT 1 FROM public.client_organizations AS client
        WHERE client.organization_id = p_organization_id
    ) THEN
        RAISE EXCEPTION 'Client organizations require a client_organizations subtype row'
            USING ERRCODE = '23514';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.validate_organization_subtype_link()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
DECLARE
    v_new_organization_id uuid;
    v_old_organization_id uuid;
BEGIN
    IF TG_TABLE_NAME = 'organizations' THEN
        v_new_organization_id := (to_jsonb(NEW) ->> 'id')::uuid;
        v_old_organization_id := (to_jsonb(OLD) ->> 'id')::uuid;
    ELSE
        v_new_organization_id := (to_jsonb(NEW) ->> 'organization_id')::uuid;
        v_old_organization_id := (to_jsonb(OLD) ->> 'organization_id')::uuid;
    END IF;
    IF v_new_organization_id IS NOT NULL THEN
        PERFORM private.assert_organization_subtype(v_new_organization_id);
    END IF;
    IF v_old_organization_id IS NOT NULL
        AND v_old_organization_id IS DISTINCT FROM v_new_organization_id THEN
        PERFORM private.assert_organization_subtype(v_old_organization_id);
    END IF;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER organizations_require_subtype
    AFTER INSERT OR UPDATE ON public.organizations
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION private.validate_organization_subtype_link();
CREATE CONSTRAINT TRIGGER branches_require_organization
    AFTER INSERT OR UPDATE OR DELETE ON public.branches
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION private.validate_organization_subtype_link();
CREATE CONSTRAINT TRIGGER clients_require_organization
    AFTER INSERT OR UPDATE OR DELETE ON public.client_organizations
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION private.validate_organization_subtype_link();
REVOKE ALL ON FUNCTION private.assert_organization_subtype(uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.validate_organization_subtype_link()
    FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.assert_client_current_assignment(
    p_client_organization_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_count integer;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.client_organizations AS client
        WHERE client.organization_id = p_client_organization_id
    ) THEN
        RETURN;
    END IF;
    SELECT count(*)::integer
    INTO v_count
    FROM public.client_branch_assignments AS assignment
    WHERE assignment.client_organization_id = p_client_organization_id
      AND assignment.ended_at IS NULL;
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'Each client organization must have exactly one current branch assignment'
            USING ERRCODE = '23514';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.validate_client_current_assignment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
DECLARE
    v_new_client_organization_id uuid;
    v_old_client_organization_id uuid;
BEGIN
    IF TG_TABLE_NAME = 'client_organizations' THEN
        v_new_client_organization_id := (to_jsonb(NEW) ->> 'organization_id')::uuid;
        v_old_client_organization_id := (to_jsonb(OLD) ->> 'organization_id')::uuid;
    ELSE
        v_new_client_organization_id := (to_jsonb(NEW) ->> 'client_organization_id')::uuid;
        v_old_client_organization_id := (to_jsonb(OLD) ->> 'client_organization_id')::uuid;
    END IF;
    IF v_new_client_organization_id IS NOT NULL THEN
        PERFORM private.assert_client_current_assignment(v_new_client_organization_id);
    END IF;
    IF v_old_client_organization_id IS NOT NULL
        AND v_old_client_organization_id IS DISTINCT FROM v_new_client_organization_id THEN
        PERFORM private.assert_client_current_assignment(v_old_client_organization_id);
    END IF;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER client_organizations_require_assignment
    AFTER INSERT OR UPDATE ON public.client_organizations
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION private.validate_client_current_assignment();
CREATE CONSTRAINT TRIGGER client_branch_assignments_require_current
    AFTER INSERT OR UPDATE OR DELETE ON public.client_branch_assignments
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION private.validate_client_current_assignment();
REVOKE ALL ON FUNCTION private.assert_client_current_assignment(uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.validate_client_current_assignment()
    FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.guard_order_status_transition()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
        (OLD.status = 'pending' AND NEW.status IN ('processing', 'cancelled'))
        OR (OLD.status = 'processing' AND NEW.status IN ('delivered', 'cancelled'))
    ) THEN
        RAISE EXCEPTION 'Invalid order status transition: % to %', OLD.status, NEW.status
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER orders_status_transition_guard
    BEFORE UPDATE OF status ON public.orders
    FOR EACH ROW EXECUTE FUNCTION private.guard_order_status_transition();
REVOKE ALL ON FUNCTION private.guard_order_status_transition()
    FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.guard_client_assignment_history()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Client branch assignment history cannot be deleted'
            USING ERRCODE = '55000';
    END IF;
    IF OLD.ended_at IS NOT NULL
        OR NEW.id IS DISTINCT FROM OLD.id
        OR NEW.client_organization_id IS DISTINCT FROM OLD.client_organization_id
        OR NEW.company_id IS DISTINCT FROM OLD.company_id
        OR NEW.branch_organization_id IS DISTINCT FROM OLD.branch_organization_id
        OR NEW.assigned_by IS DISTINCT FROM OLD.assigned_by
        OR NEW.assigned_at IS DISTINCT FROM OLD.assigned_at
        OR NEW.ended_at IS NULL THEN
        RAISE EXCEPTION 'Only the current assignment may be closed; assignment history is immutable'
            USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER client_branch_assignments_preserve_history
    BEFORE UPDATE OR DELETE ON public.client_branch_assignments
    FOR EACH ROW EXECUTE FUNCTION private.guard_client_assignment_history();
REVOKE ALL ON FUNCTION private.guard_client_assignment_history()
    FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.validate_order_item_prescriptions()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_item_id uuid;
    v_lens_type text;
    v_prescription_count integer;
BEGIN
    IF TG_TABLE_NAME = 'order_items' THEN
        v_item_id := COALESCE(NEW.id, OLD.id);
    ELSE
        v_item_id := COALESCE(NEW.order_item_id, OLD.order_item_id);
    END IF;

    SELECT item.lens_type
    INTO v_lens_type
    FROM public.order_items AS item
    WHERE item.id = v_item_id;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    SELECT count(*)
    INTO v_prescription_count
    FROM public.order_prescriptions AS prescription
    WHERE prescription.order_item_id = v_item_id;

    IF v_prescription_count NOT BETWEEN 1 AND 2 THEN
        RAISE EXCEPTION 'Each order item must have one or two eye prescriptions'
            USING ERRCODE = '23514';
    END IF;

    IF v_lens_type = 'PROGRESSIF' AND EXISTS (
        SELECT 1
        FROM public.order_prescriptions AS prescription
        WHERE prescription.order_item_id = v_item_id
          AND (prescription.addition IS NULL OR prescription.addition <= 0)
    ) THEN
        RAISE EXCEPTION 'Progressive prescriptions require a positive addition'
            USING ERRCODE = '23514';
    END IF;

    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER order_items_require_prescriptions
    AFTER INSERT OR UPDATE ON public.order_items
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION private.validate_order_item_prescriptions();
CREATE CONSTRAINT TRIGGER prescriptions_validate_item
    AFTER INSERT OR UPDATE OR DELETE ON public.order_prescriptions
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION private.validate_order_item_prescriptions();
REVOKE ALL ON FUNCTION private.validate_order_item_prescriptions()
    FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.prevent_stock_movement_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
    RAISE EXCEPTION 'Stock movements are append-only'
        USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER stock_movements_append_only
    BEFORE UPDATE OR DELETE ON public.stock_movements
    FOR EACH ROW EXECUTE FUNCTION private.prevent_stock_movement_mutation();
REVOKE ALL ON FUNCTION private.prevent_stock_movement_mutation()
    FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.create_branch(
    p_company_id uuid,
    p_name text,
    p_address text DEFAULT NULL,
    p_locality text DEFAULT NULL,
    p_postal_code text DEFAULT NULL,
    p_country_code text DEFAULT NULL,
    p_contact_email text DEFAULT NULL,
    p_contact_phone text DEFAULT NULL,
    p_currency_code text DEFAULT NULL,
    p_timezone text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_name text := btrim(COALESCE(p_name, ''));
    v_branch_id uuid;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.is_company_admin(p_company_id) THEN
        RAISE EXCEPTION 'Only the company administrator can create a branch'
            USING ERRCODE = '42501';
    END IF;
    IF char_length(v_name) NOT BETWEEN 1 AND 160 OR v_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid branch name is required'
            USING ERRCODE = '22023';
    END IF;
    IF p_country_code IS NOT NULL AND p_country_code !~ '^[A-Z]{2}$' THEN
        RAISE EXCEPTION 'Country code must be a two-letter uppercase code'
            USING ERRCODE = '22023';
    END IF;
    IF p_currency_code IS NOT NULL AND p_currency_code !~ '^[A-Z]{3}$' THEN
        RAISE EXCEPTION 'Currency code must be a three-letter uppercase code'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.organizations (name, type)
    VALUES (v_name, 'branch')
    RETURNING id INTO v_branch_id;

    INSERT INTO public.branches (
        organization_id,
        parent_company_id,
        address,
        locality,
        postal_code,
        country_code,
        contact_email,
        contact_phone,
        currency_code,
        timezone
    )
    VALUES (
        v_branch_id,
        p_company_id,
        NULLIF(btrim(p_address), ''),
        NULLIF(btrim(p_locality), ''),
        NULLIF(btrim(p_postal_code), ''),
        p_country_code,
        NULLIF(lower(btrim(p_contact_email)), ''),
        NULLIF(btrim(p_contact_phone), ''),
        p_currency_code,
        NULLIF(btrim(p_timezone), '')
    );

    RETURN v_branch_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_branch(
    uuid, text, text, text, text, text, text, text, text, text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_branch(
    uuid, text, text, text, text, text, text, text, text, text
) TO authenticated;

CREATE OR REPLACE FUNCTION public.assign_client_to_branch(
    p_client_organization_id uuid,
    p_branch_organization_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_company_id uuid;
    v_current_assignment_id uuid;
    v_current_assigned_at timestamptz;
    v_assignment_id uuid;
    v_assigned_at timestamptz := clock_timestamp();
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;

    SELECT client.company_id
    INTO v_company_id
    FROM public.client_organizations AS client
    WHERE client.organization_id = p_client_organization_id
    FOR UPDATE;

    IF NOT FOUND OR NOT private.is_company_admin(v_company_id) THEN
        RAISE EXCEPTION 'Only the owning company administrator can reassign a client'
            USING ERRCODE = '42501';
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
        RAISE EXCEPTION 'The responsible branch must be active and belong to the client company'
            USING ERRCODE = '23514';
    END IF;

    SELECT assignment.id, assignment.assigned_at
    INTO v_current_assignment_id, v_current_assigned_at
    FROM public.client_branch_assignments AS assignment
    WHERE assignment.client_organization_id = p_client_organization_id
      AND assignment.ended_at IS NULL
    FOR UPDATE;

    IF FOUND AND EXISTS (
        SELECT 1
        FROM public.client_branch_assignments AS assignment
        WHERE assignment.id = v_current_assignment_id
          AND assignment.branch_organization_id = p_branch_organization_id
    ) THEN
        RETURN v_current_assignment_id;
    END IF;

    IF v_current_assignment_id IS NOT NULL THEN
        v_assigned_at := GREATEST(
            v_assigned_at,
            v_current_assigned_at + interval '1 microsecond'
        );
        UPDATE public.client_branch_assignments
        SET ended_at = v_assigned_at
        WHERE id = v_current_assignment_id;
    END IF;

    INSERT INTO public.client_branch_assignments (
        client_organization_id,
        company_id,
        branch_organization_id,
        assigned_by,
        assigned_at
    )
    VALUES (
        p_client_organization_id,
        v_company_id,
        p_branch_organization_id,
        auth.uid(),
        v_assigned_at
    )
    RETURNING id INTO v_assignment_id;

    RETURN v_assignment_id;
END;
$$;

REVOKE ALL ON FUNCTION public.assign_client_to_branch(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_client_to_branch(uuid, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.update_branch_details(
    p_branch_organization_id uuid,
    p_name text,
    p_address text,
    p_locality text,
    p_postal_code text,
    p_country_code text,
    p_contact_email text,
    p_contact_phone text,
    p_currency_code text,
    p_timezone text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_parent_company_id uuid;
    v_name text := btrim(COALESCE(p_name, ''));
BEGIN
    SELECT branch.parent_company_id
    INTO v_parent_company_id
    FROM public.branches AS branch
    WHERE branch.organization_id = p_branch_organization_id;
    IF NOT FOUND OR NOT (
        private.is_company_admin(v_parent_company_id)
        OR private.has_branch_role(
            p_branch_organization_id,
            ARRAY['branch_admin']::text[]
        )
    ) THEN
        RAISE EXCEPTION 'Branch administration permission is required'
            USING ERRCODE = '42501';
    END IF;
    IF char_length(v_name) NOT BETWEEN 1 AND 160 OR v_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid branch name is required'
            USING ERRCODE = '22023';
    END IF;
    IF p_country_code IS NOT NULL AND p_country_code !~ '^[A-Z]{2}$' THEN
        RAISE EXCEPTION 'Country code must be a two-letter uppercase code'
            USING ERRCODE = '22023';
    END IF;
    IF p_currency_code IS NOT NULL AND p_currency_code !~ '^[A-Z]{3}$' THEN
        RAISE EXCEPTION 'Currency code must be a three-letter uppercase code'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.organizations
    SET name = v_name
    WHERE id = p_branch_organization_id;
    UPDATE public.branches
    SET address = NULLIF(btrim(p_address), ''),
        locality = NULLIF(btrim(p_locality), ''),
        postal_code = NULLIF(btrim(p_postal_code), ''),
        country_code = p_country_code,
        contact_email = NULLIF(lower(btrim(p_contact_email)), ''),
        contact_phone = NULLIF(btrim(p_contact_phone), ''),
        currency_code = p_currency_code,
        timezone = NULLIF(btrim(p_timezone), '')
    WHERE organization_id = p_branch_organization_id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_branch_details(
    uuid, text, text, text, text, text, text, text, text, text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_branch_details(
    uuid, text, text, text, text, text, text, text, text, text
) TO authenticated;

CREATE OR REPLACE FUNCTION public.update_client_organization_details(
    p_client_organization_id uuid,
    p_name text,
    p_business_contact_email text,
    p_address text,
    p_locality text,
    p_postal_code text,
    p_country_code text,
    p_contact_phone text,
    p_business_information jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_name text := btrim(COALESCE(p_name, ''));
    v_email text := lower(btrim(COALESCE(p_business_contact_email, '')));
BEGIN
    IF NOT private.can_manage_client(p_client_organization_id) THEN
        RAISE EXCEPTION 'Company or assigned branch administration is required'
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
    IF p_country_code IS NOT NULL AND p_country_code !~ '^[A-Z]{2}$' THEN
        RAISE EXCEPTION 'Country code must be a two-letter uppercase code'
            USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(COALESCE(p_business_information, '{}'::jsonb)) <> 'object' THEN
        RAISE EXCEPTION 'Business information must be a JSON object'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.organizations
    SET name = v_name
    WHERE id = p_client_organization_id;
    UPDATE public.client_organizations
    SET business_contact_email = v_email,
        address = NULLIF(btrim(p_address), ''),
        locality = NULLIF(btrim(p_locality), ''),
        postal_code = NULLIF(btrim(p_postal_code), ''),
        country_code = p_country_code,
        contact_phone = NULLIF(btrim(p_contact_phone), ''),
        business_information = COALESCE(p_business_information, '{}'::jsonb)
    WHERE organization_id = p_client_organization_id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_client_organization_details(
    uuid, text, text, text, text, text, text, text, jsonb
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_client_organization_details(
    uuid, text, text, text, text, text, text, text, jsonb
) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_client_organization(
    p_provisioning_key uuid,
    p_company_id uuid,
    p_branch_organization_id uuid,
    p_name text,
    p_business_contact_email text,
    p_owner_full_name text,
    p_address text DEFAULT NULL,
    p_locality text DEFAULT NULL,
    p_postal_code text DEFAULT NULL,
    p_country_code text DEFAULT NULL,
    p_contact_phone text DEFAULT NULL,
    p_business_information jsonb DEFAULT '{}'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_name text := btrim(COALESCE(p_name, ''));
    v_email text := lower(btrim(COALESCE(p_business_contact_email, '')));
    v_owner_name text := btrim(COALESCE(p_owner_full_name, ''));
    v_existing private.client_provisioning%ROWTYPE;
    v_client_id uuid;
    v_request jsonb;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.is_company_admin(p_company_id) THEN
        RAISE EXCEPTION 'Only the company administrator can create client organizations'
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
    IF char_length(v_owner_name) NOT BETWEEN 1 AND 160 OR v_owner_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid initial client owner name is required'
            USING ERRCODE = '22023';
    END IF;
    IF p_country_code IS NOT NULL AND p_country_code !~ '^[A-Z]{2}$' THEN
        RAISE EXCEPTION 'Country code must be a two-letter uppercase code'
            USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(COALESCE(p_business_information, '{}'::jsonb)) <> 'object' THEN
        RAISE EXCEPTION 'Business information must be a JSON object'
            USING ERRCODE = '22023';
    END IF;
    v_request := jsonb_build_object(
        'company_id', p_company_id,
        'branch_id', p_branch_organization_id,
        'name', v_name,
        'business_contact_email', v_email,
        'owner_full_name', v_owner_name,
        'address', NULLIF(btrim(p_address), ''),
        'locality', NULLIF(btrim(p_locality), ''),
        'postal_code', NULLIF(btrim(p_postal_code), ''),
        'country_code', p_country_code,
        'contact_phone', NULLIF(btrim(p_contact_phone), ''),
        'business_information', COALESCE(p_business_information, '{}'::jsonb)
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

    IF NOT EXISTS (
        SELECT 1
        FROM public.branches AS branch
        JOIN public.organizations AS branch_org
          ON branch_org.id = branch.organization_id
        WHERE branch.organization_id = p_branch_organization_id
          AND branch.parent_company_id = p_company_id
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
        business_contact_email,
        address,
        locality,
        postal_code,
        country_code,
        contact_phone,
        business_information
    )
    VALUES (
        v_client_id,
        p_company_id,
        v_email,
        NULLIF(btrim(p_address), ''),
        NULLIF(btrim(p_locality), ''),
        NULLIF(btrim(p_postal_code), ''),
        p_country_code,
        NULLIF(btrim(p_contact_phone), ''),
        COALESCE(p_business_information, '{}'::jsonb)
    );

    INSERT INTO public.client_branch_assignments (
        client_organization_id,
        company_id,
        branch_organization_id,
        assigned_by
    )
    VALUES (v_client_id, p_company_id, p_branch_organization_id, auth.uid());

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
        v_owner_name,
        auth.uid(),
        'pending'
    );

    RETURN v_client_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_client_organization(
    uuid, uuid, uuid, text, text, text, text, text, text, text, text, jsonb
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_client_organization(
    uuid, uuid, uuid, text, text, text, text, text, text, text, text, jsonb
) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_branch_invitation(
    p_request_key uuid,
    p_branch_organization_id uuid,
    p_invited_email text,
    p_role text,
    p_expires_at timestamptz
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_email text := lower(btrim(COALESCE(p_invited_email, '')));
    v_invitation_id uuid;
    v_existing public.branch_invitations%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.has_branch_role(
        p_branch_organization_id,
        ARRAY['branch_admin']::text[]
    ) AND NOT EXISTS (
        SELECT 1
        FROM public.branches AS branch
        WHERE branch.organization_id = p_branch_organization_id
          AND private.is_company_admin(branch.parent_company_id)
    ) THEN
        RAISE EXCEPTION 'A branch administrator or its company administrator must invite teammates'
            USING ERRCODE = '42501';
    END IF;
    IF p_role NOT IN ('branch_admin', 'stock_manager', 'order_manager') THEN
        RAISE EXCEPTION 'Invalid branch invitation role'
            USING ERRCODE = '22023';
    END IF;
    IF char_length(v_email) > 254
        OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' THEN
        RAISE EXCEPTION 'A valid invitee email is required'
            USING ERRCODE = '22023';
    END IF;
    IF p_expires_at <= now() OR p_expires_at > now() + interval '30 days' THEN
        RAISE EXCEPTION 'Invitation expiration must be within 30 days'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.branch_invitations
    SET status = 'expired'
    WHERE branch_organization_id = p_branch_organization_id
      AND status = 'pending'
      AND expires_at <= now();

    SELECT invitation.*
    INTO v_existing
    FROM public.branch_invitations AS invitation
    WHERE invitation.request_key = p_request_key
    FOR UPDATE;
    IF FOUND THEN
        IF v_existing.branch_organization_id <> p_branch_organization_id
            OR v_existing.invited_email <> v_email
            OR v_existing.role <> p_role
            OR v_existing.invited_by <> auth.uid() THEN
            RAISE EXCEPTION 'Invitation request key was reused with different details'
                USING ERRCODE = '22023';
        END IF;
        RETURN v_existing.id;
    END IF;

    INSERT INTO public.branch_invitations (
        request_key,
        branch_organization_id,
        invited_email,
        role,
        invited_by,
        expires_at
    )
    VALUES (
        p_request_key,
        p_branch_organization_id,
        v_email,
        p_role,
        auth.uid(),
        p_expires_at
    )
    RETURNING id INTO v_invitation_id;

    RETURN v_invitation_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_branch_invitation(uuid, uuid, text, text, timestamptz)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_branch_invitation(uuid, uuid, text, text, timestamptz)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.revoke_branch_invitation(p_invitation_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_branch_id uuid;
    v_status text;
BEGIN
    SELECT invitation.branch_organization_id, invitation.status
    INTO v_branch_id, v_status
    FROM public.branch_invitations AS invitation
    WHERE invitation.id = p_invitation_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation not found'
            USING ERRCODE = 'P0002';
    END IF;
    IF NOT private.can_view_invitation(v_branch_id) THEN
        RAISE EXCEPTION 'Branch or company administration permission is required'
            USING ERRCODE = '42501';
    END IF;
    IF v_status = 'revoked' THEN
        RETURN;
    END IF;
    IF v_status <> 'pending' THEN
        RAISE EXCEPTION 'Only a pending invitation can be revoked'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.branch_invitations
    SET status = 'revoked',
        revoked_at = now()
    WHERE id = p_invitation_id;
END;
$$;

REVOKE ALL ON FUNCTION public.revoke_branch_invitation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_branch_invitation(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.expire_branch_invitations(p_branch_organization_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_expired_count integer;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed()
        OR NOT private.can_view_invitation(p_branch_organization_id) THEN
        RAISE EXCEPTION 'Branch or company administration permission is required'
            USING ERRCODE = '42501';
    END IF;

    UPDATE public.branch_invitations
    SET status = 'expired'
    WHERE branch_organization_id = p_branch_organization_id
      AND status = 'pending'
      AND expires_at <= now();
    GET DIAGNOSTICS v_expired_count = ROW_COUNT;
    RETURN v_expired_count;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_branch_invitations(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.expire_branch_invitations(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.record_invitation_delivery(
    p_invitation_id uuid,
    p_delivery_state text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    IF p_delivery_state NOT IN ('sent', 'failed') THEN
        RAISE EXCEPTION 'Invalid invitation delivery state'
            USING ERRCODE = '22023';
    END IF;
    UPDATE public.branch_invitations
    SET delivery_state = p_delivery_state
    WHERE id = p_invitation_id
      AND status = 'pending';
END;
$$;

CREATE OR REPLACE FUNCTION public.accept_branch_invitation(p_invitation_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_invitation public.branch_invitations%ROWTYPE;
    v_user auth.users%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;

    SELECT auth_user.*
    INTO v_user
    FROM auth.users AS auth_user
    WHERE auth_user.id = auth.uid();

    IF v_user.email IS NULL OR v_user.email_confirmed_at IS NULL THEN
        RAISE EXCEPTION 'The invited email identity must be verified'
            USING ERRCODE = '42501';
    END IF;

    SELECT invitation.*
    INTO v_invitation
    FROM public.branch_invitations AS invitation
    WHERE invitation.id = p_invitation_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF lower(v_user.email) <> v_invitation.invited_email THEN
        RAISE EXCEPTION 'Authenticated email does not match the invitation'
            USING ERRCODE = '42501';
    END IF;

    IF v_invitation.status = 'accepted'
        AND v_invitation.auth_user_id = auth.uid() THEN
        RETURN v_invitation.branch_organization_id;
    END IF;
    IF v_invitation.expires_at <= now() AND v_invitation.status = 'pending' THEN
        UPDATE public.branch_invitations
        SET status = 'expired'
        WHERE id = v_invitation.id;
        RETURN NULL;
    END IF;
    IF v_invitation.status <> 'pending' OR v_invitation.delivery_state <> 'sent' THEN
        RAISE EXCEPTION 'Invitation is expired, revoked, or no longer pending'
            USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM public.memberships AS inviter_membership
        WHERE inviter_membership.user_id = v_invitation.invited_by
          AND inviter_membership.organization_id = v_invitation.branch_organization_id
          AND inviter_membership.role = 'branch_admin'
          AND inviter_membership.status = 'active'
        UNION ALL
        SELECT 1
        FROM public.branches AS branch
        JOIN public.memberships AS inviter_membership
          ON inviter_membership.organization_id = branch.parent_company_id
        WHERE branch.organization_id = v_invitation.branch_organization_id
          AND inviter_membership.user_id = v_invitation.invited_by
          AND inviter_membership.role = 'company_admin'
          AND inviter_membership.status = 'active'
    ) THEN
        RAISE EXCEPTION 'The inviting administrator is no longer authorized'
            USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM public.organizations AS branch_org
        JOIN public.branches AS branch
          ON branch.organization_id = branch_org.id
        JOIN public.organizations AS company_org
          ON company_org.id = branch.parent_company_id
        WHERE branch_org.id = v_invitation.branch_organization_id
          AND branch_org.type = 'branch'
          AND branch_org.is_active
          AND company_org.is_active
    ) THEN
        RAISE EXCEPTION 'The invited branch is no longer active'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.memberships AS current_membership (user_id, organization_id, role, status)
    VALUES (
        auth.uid(),
        v_invitation.branch_organization_id,
        v_invitation.role,
        'active'
    )
    ON CONFLICT (user_id, organization_id) DO UPDATE
    SET role = EXCLUDED.role,
        status = 'active',
        updated_at = now()
    WHERE current_membership.status = 'revoked';

    IF NOT EXISTS (
        SELECT 1
        FROM public.memberships AS membership
        WHERE membership.user_id = auth.uid()
          AND membership.organization_id = v_invitation.branch_organization_id
          AND membership.role = v_invitation.role
          AND membership.status = 'active'
    ) THEN
        RAISE EXCEPTION 'An active membership already exists with a different role'
            USING ERRCODE = '23505';
    END IF;

    UPDATE public.branch_invitations
    SET status = 'accepted',
        auth_user_id = auth.uid(),
        accepted_at = now()
    WHERE id = v_invitation.id;

    RETURN v_invitation.branch_organization_id;
END;
$$;

REVOKE ALL ON FUNCTION public.accept_branch_invitation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_branch_invitation(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.claim_client_provisioning(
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
    IF v_provisioning.status = 'active' THEN
        RETURN QUERY SELECT
            v_provisioning.client_organization_id,
            v_provisioning.login_email,
            v_provisioning.owner_full_name,
            v_provisioning.auth_user_id,
            v_provisioning.status;
        RETURN;
    END IF;
    IF v_provisioning.provisioning_claim_token IS NOT NULL
        AND v_provisioning.provisioning_claimed_at > now() - interval '10 minutes' THEN
        RAISE EXCEPTION 'Client provisioning is already in progress'
            USING ERRCODE = '55P03';
    END IF;

    UPDATE private.client_provisioning AS target
    SET provisioning_claim_token = p_claim_token,
        provisioning_claimed_at = now(),
        updated_at = now()
    WHERE target.client_organization_id = v_provisioning.client_organization_id;

    RETURN QUERY SELECT
        v_provisioning.client_organization_id,
        v_provisioning.login_email,
        v_provisioning.owner_full_name,
        v_provisioning.auth_user_id,
        v_provisioning.status;
END;
$$;

CREATE OR REPLACE FUNCTION private.find_client_provisioning_auth_user(
    p_provisioning_key uuid
)
RETURNS TABLE (auth_user_id uuid, email text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, auth
AS $$
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT auth_user.id, auth_user.email::text
    FROM auth.users AS auth_user
    WHERE auth_user.raw_app_meta_data ->> 'eccelenza_client_provisioning_key'
        = p_provisioning_key::text
    LIMIT 2;
END;
$$;

CREATE OR REPLACE FUNCTION private.release_client_provisioning_claim(
    p_provisioning_key uuid,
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
    UPDATE private.client_provisioning
    SET provisioning_claim_token = NULL,
        provisioning_claimed_at = NULL,
        updated_at = now()
    WHERE provisioning_key = p_provisioning_key
      AND provisioning_claim_token = p_claim_token;
END;
$$;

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

    INSERT INTO private.user_security_state (
        user_id,
        password_change_required,
        password_change_generation
    )
    VALUES (p_auth_user_id, true, 1)
    ON CONFLICT (user_id) DO UPDATE
    SET password_change_required = true,
        password_change_generation =
            private.user_security_state.password_change_generation + 1,
        updated_at = now();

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

    UPDATE private.user_security_state AS state
    SET password_change_required = true,
        password_change_generation = state.password_change_generation + 1,
        updated_at = now()
    WHERE state.user_id = v_provisioning.auth_user_id;
    IF NOT FOUND THEN
        INSERT INTO private.user_security_state (
            user_id,
            password_change_required,
            password_change_generation
        )
        VALUES (v_provisioning.auth_user_id, true, 1);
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
DECLARE
    v_auth_user_id uuid;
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
      AND target.status = 'active'
    RETURNING target.auth_user_id INTO v_auth_user_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Credential generation is no longer current'
            USING ERRCODE = '40001';
    END IF;
    UPDATE private.user_security_state
    SET password_change_generation = password_change_generation + 1,
        password_change_required = true,
        updated_at = now()
    WHERE user_id = v_auth_user_id;
END;
$$;

CREATE OR REPLACE FUNCTION private.release_client_credential_claim(
    p_provisioning_key uuid,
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
    UPDATE private.client_provisioning
    SET credential_claim_token = NULL,
        credential_claimed_at = NULL,
        updated_at = now()
    WHERE provisioning_key = p_provisioning_key
      AND credential_claim_token = p_claim_token;
END;
$$;

CREATE OR REPLACE FUNCTION private.get_password_change_state(p_user_id uuid)
RETURNS TABLE (password_change_required boolean, password_change_generation integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT state.password_change_required, state.password_change_generation
    FROM private.user_security_state AS state
    WHERE state.user_id = p_user_id;
END;
$$;

CREATE OR REPLACE FUNCTION private.complete_password_change(
    p_user_id uuid,
    p_password_change_generation integer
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
    UPDATE private.user_security_state AS state
    SET password_change_required = false,
        updated_at = now()
    WHERE state.user_id = p_user_id
      AND state.password_change_required
      AND state.password_change_generation = p_password_change_generation
      AND NOT EXISTS (
          SELECT 1
          FROM private.client_provisioning AS provisioning
          WHERE provisioning.auth_user_id = p_user_id
            AND provisioning.credential_claim_token IS NOT NULL
            AND provisioning.credential_claimed_at > now() - interval '10 minutes'
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Password change is stale or no longer pending'
            USING ERRCODE = '40001';
    END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.claim_client_provisioning(uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.find_client_provisioning_auth_user(uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.release_client_provisioning_claim(uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.complete_client_provisioning(uuid, uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.start_client_credential_reissue(uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.mark_client_credential_issued(uuid, integer, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.release_client_credential_claim(uuid, uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.get_password_change_state(uuid)
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.complete_password_change(uuid, integer)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.claim_client_provisioning(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.find_client_provisioning_auth_user(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.release_client_provisioning_claim(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.complete_client_provisioning(uuid, uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.start_client_credential_reissue(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.mark_client_credential_issued(uuid, integer, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.release_client_credential_claim(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.get_password_change_state(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.complete_password_change(uuid, integer) TO service_role;
REVOKE ALL ON FUNCTION private.record_invitation_delivery(uuid, text)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.record_invitation_delivery(uuid, text) TO service_role;

CREATE OR REPLACE FUNCTION public.adjust_branch_stock(
    p_branch_organization_id uuid,
    p_lens_product_id uuid,
    p_movement_type text,
    p_quantity integer,
    p_reason text
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_stock public.branch_stock%ROWTYPE;
    v_delta integer;
    v_new_quantity integer;
    v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.has_branch_role(
        p_branch_organization_id,
        ARRAY['stock_manager']::text[]
    ) THEN
        RAISE EXCEPTION 'Stock manager membership is required'
            USING ERRCODE = '42501';
    END IF;
    IF p_movement_type NOT IN ('IN', 'OUT', 'ADJUSTMENT') OR p_quantity = 0 THEN
        RAISE EXCEPTION 'Invalid stock movement'
            USING ERRCODE = '22023';
    END IF;
    IF p_movement_type IN ('IN', 'OUT') AND p_quantity < 0 THEN
        RAISE EXCEPTION 'IN and OUT quantities must be positive'
            USING ERRCODE = '22023';
    END IF;
    IF char_length(v_reason) NOT BETWEEN 1 AND 500 THEN
        RAISE EXCEPTION 'A stock movement reason is required'
            USING ERRCODE = '22023';
    END IF;

    SELECT stock.*
    INTO v_stock
    FROM public.branch_stock AS stock
    WHERE stock.branch_organization_id = p_branch_organization_id
      AND stock.lens_product_id = p_lens_product_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lens reference is not stocked at this branch'
            USING ERRCODE = 'P0002';
    END IF;

    v_delta := CASE
        WHEN p_movement_type = 'IN' THEN p_quantity
        WHEN p_movement_type = 'OUT' THEN -p_quantity
        ELSE p_quantity
    END;
    v_new_quantity := v_stock.quantity_on_hand + v_delta;
    IF v_new_quantity < 0 THEN
        RAISE EXCEPTION 'Stock cannot become negative'
            USING ERRCODE = '23514';
    END IF;

    UPDATE public.branch_stock
    SET quantity_on_hand = v_new_quantity,
        updated_at = now()
    WHERE id = v_stock.id;

    INSERT INTO public.stock_movements (
        branch_organization_id,
        lens_product_id,
        created_by,
        movement_type,
        quantity_change,
        quantity_after,
        reason
    )
    VALUES (
        p_branch_organization_id,
        p_lens_product_id,
        auth.uid(),
        p_movement_type,
        v_delta,
        v_new_quantity,
        v_reason
    );

    RETURN v_new_quantity;
END;
$$;

REVOKE ALL ON FUNCTION public.adjust_branch_stock(uuid, uuid, text, integer, text)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adjust_branch_stock(uuid, uuid, text, integer, text)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.add_branch_lens_product(
    p_branch_organization_id uuid,
    p_lens_type text,
    p_refraction_index numeric,
    p_side_of_eye text,
    p_sphere numeric,
    p_cylinder numeric,
    p_axis smallint,
    p_addition numeric,
    p_treatment_ids integer[],
    p_opening_quantity integer
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_treatment_ids integer[] := ARRAY(
        SELECT DISTINCT treatment_id
        FROM unnest(COALESCE(p_treatment_ids, ARRAY[]::integer[])) AS selected(treatment_id)
        ORDER BY treatment_id
    );
    v_product_id uuid;
    v_fingerprint text;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.has_branch_role(
        p_branch_organization_id,
        ARRAY['stock_manager']::text[]
    ) THEN
        RAISE EXCEPTION 'Stock manager membership is required'
            USING ERRCODE = '42501';
    END IF;
    IF p_lens_type IS NULL
        OR p_lens_type NOT IN ('UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX')
        OR p_side_of_eye IS NULL
        OR p_side_of_eye NOT IN ('UNIVERSAL', 'LEFT', 'RIGHT')
        OR p_refraction_index IS NULL OR p_refraction_index <= 0
        OR p_sphere IS NULL OR p_sphere NOT BETWEEN -40 AND 40
        OR p_cylinder IS NULL OR p_cylinder NOT BETWEEN -20 AND 20
        OR p_opening_quantity IS NULL OR p_opening_quantity < 0 THEN
        RAISE EXCEPTION 'Invalid optical reference or opening stock quantity'
            USING ERRCODE = '22023';
    END IF;
    IF p_axis IS NOT NULL AND p_axis NOT BETWEEN 0 AND 180 THEN
        RAISE EXCEPTION 'Axis must be between 0 and 180'
            USING ERRCODE = '22023';
    END IF;
    IF p_lens_type = 'PROGRESSIF' AND (p_addition IS NULL OR p_addition <= 0) THEN
        RAISE EXCEPTION 'Progressive lenses require a positive addition'
            USING ERRCODE = '22023';
    END IF;
    IF p_lens_type <> 'PROGRESSIF' AND p_addition IS NOT NULL AND p_addition <= 0 THEN
        RAISE EXCEPTION 'Addition must be positive when supplied'
            USING ERRCODE = '22023';
    END IF;
    IF cardinality(v_treatment_ids) <> (
        SELECT count(*)::integer
        FROM public.treatments AS treatment
        WHERE treatment.id = ANY (v_treatment_ids)
          AND treatment.is_selectable
    ) THEN
        RAISE EXCEPTION 'An unknown or unavailable treatment was selected'
            USING ERRCODE = '22023';
    END IF;

    v_fingerprint := md5(jsonb_build_object(
        'lens_type', p_lens_type,
        'refraction_index', p_refraction_index,
        'side_of_eye', p_side_of_eye,
        'sphere', p_sphere,
        'cylinder', p_cylinder,
        'axis', p_axis,
        'addition', p_addition,
        'treatment_ids', v_treatment_ids
    )::text);
    PERFORM pg_advisory_xact_lock(hashtext(v_fingerprint));

    SELECT product.id
    INTO v_product_id
    FROM public.lens_products AS product
    WHERE product.lens_type = p_lens_type
      AND product.refraction_index = p_refraction_index
      AND product.side_of_eye = p_side_of_eye
      AND product.sphere = p_sphere
      AND product.cylinder = p_cylinder
      AND product.axis IS NOT DISTINCT FROM p_axis
      AND product.addition IS NOT DISTINCT FROM p_addition
      AND COALESCE((
          SELECT array_agg(mapping.treatment_id ORDER BY mapping.treatment_id)
          FROM public.lens_product_treatments AS mapping
          WHERE mapping.lens_product_id = product.id
      ), ARRAY[]::integer[]) = v_treatment_ids
    LIMIT 1;

    IF v_product_id IS NULL THEN
        INSERT INTO public.lens_products (
            lens_type,
            refraction_index,
            side_of_eye,
            sphere,
            cylinder,
            axis,
            addition
        )
        VALUES (
            p_lens_type,
            p_refraction_index,
            p_side_of_eye,
            p_sphere,
            p_cylinder,
            p_axis,
            p_addition
        )
        RETURNING id INTO v_product_id;

        INSERT INTO public.lens_product_treatments (lens_product_id, treatment_id)
        SELECT v_product_id, treatment_id
        FROM unnest(v_treatment_ids) AS selected(treatment_id);
    END IF;

    INSERT INTO public.branch_stock (
        branch_organization_id,
        lens_product_id,
        quantity_on_hand
    )
    VALUES (p_branch_organization_id, v_product_id, p_opening_quantity);

    IF p_opening_quantity > 0 THEN
        INSERT INTO public.stock_movements (
            branch_organization_id,
            lens_product_id,
            created_by,
            movement_type,
            quantity_change,
            quantity_after,
            reason
        )
        VALUES (
            p_branch_organization_id,
            v_product_id,
            auth.uid(),
            'IN',
            p_opening_quantity,
            p_opening_quantity,
            'Opening stock'
        );
    END IF;

    RETURN v_product_id;
END;
$$;

REVOKE ALL ON FUNCTION public.add_branch_lens_product(
    uuid, text, numeric, text, numeric, numeric, smallint, numeric, integer[], integer
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_branch_lens_product(
    uuid, text, numeric, text, numeric, numeric, smallint, numeric, integer[], integer
) TO authenticated;

CREATE OR REPLACE FUNCTION public.place_client_order(
    p_client_organization_id uuid,
    p_reference text,
    p_customer_name text,
    p_customer_phone text,
    p_items jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_branch_id uuid;
    v_order_id uuid;
    v_item jsonb;
    v_rx jsonb;
    v_item_id uuid;
    v_lens_type text;
    v_lens_design text;
    v_refraction_index numeric;
    v_mount_height numeric;
    v_quantity integer;
    v_allow_backorder boolean;
    v_is_backorder boolean;
    v_treatment_ids integer[];
    v_product_id uuid;
    v_requested integer;
    v_available integer;
    v_rx_ordinality integer;
    v_rx_count integer;
    v_distinct_eyes integer;
    v_client_company_id uuid;
    v_stock_request record;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.is_client_owner(p_client_organization_id) THEN
        RAISE EXCEPTION 'An active client owner membership is required to place this order'
            USING ERRCODE = '42501';
    END IF;
    IF jsonb_typeof(p_items) <> 'array'
        OR jsonb_array_length(p_items) NOT BETWEEN 1 AND 20 THEN
        RAISE EXCEPTION 'An order must contain between one and twenty lens items'
            USING ERRCODE = '22023';
    END IF;

    SELECT client.company_id
    INTO v_client_company_id
    FROM public.client_organizations AS client
    WHERE client.organization_id = p_client_organization_id;

    SELECT assignment.branch_organization_id
    INTO v_branch_id
    FROM public.client_branch_assignments AS assignment
    JOIN public.branches AS branch
      ON branch.organization_id = assignment.branch_organization_id
    JOIN public.organizations AS branch_org
      ON branch_org.id = branch.organization_id
    WHERE assignment.client_organization_id = p_client_organization_id
      AND assignment.company_id = v_client_company_id
      AND assignment.ended_at IS NULL
      AND branch_org.is_active
    FOR SHARE OF assignment;

    IF v_branch_id IS NULL THEN
        RAISE EXCEPTION 'The client has no active responsible branch'
            USING ERRCODE = '23514';
    END IF;

    -- Lock branch stock in a stable order to prevent double allocation and lock-order deadlocks.
    PERFORM stock.id
    FROM public.branch_stock AS stock
    WHERE stock.branch_organization_id = v_branch_id
    ORDER BY stock.lens_product_id
    FOR UPDATE OF stock;

    INSERT INTO public.orders (
        client_organization_id,
        responsible_branch_id,
        created_by,
        reference,
        customer_name,
        customer_phone
    )
    VALUES (
        p_client_organization_id,
        v_branch_id,
        auth.uid(),
        NULLIF(btrim(p_reference), ''),
        NULLIF(btrim(p_customer_name), ''),
        NULLIF(btrim(p_customer_phone), '')
    )
    RETURNING id INTO v_order_id;

    FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
    LOOP
        v_lens_type := upper(btrim(COALESCE(v_item ->> 'lens_type', '')));
        v_lens_design := NULLIF(btrim(v_item ->> 'lens_design'), '');
        v_refraction_index := NULLIF(v_item ->> 'refraction_index', '')::numeric;
        v_mount_height := NULLIF(v_item ->> 'mount_height', '')::numeric;
        v_quantity := NULLIF(v_item ->> 'quantity', '')::integer;
        v_allow_backorder := COALESCE((v_item ->> 'allow_backorder')::boolean, false);

        IF v_lens_type NOT IN ('UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX')
            OR v_refraction_index IS NULL
            OR v_refraction_index <= 0
            OR v_quantity IS NULL
            OR v_quantity <= 0 THEN
            RAISE EXCEPTION 'Invalid lens type, refractive index, or quantity'
                USING ERRCODE = '22023';
        END IF;
        IF v_mount_height IS NOT NULL AND v_mount_height <= 0 THEN
            RAISE EXCEPTION 'Mount height must be positive'
                USING ERRCODE = '22023';
        END IF;
        IF v_lens_type = 'PROGRESSIF' AND v_mount_height IS NULL THEN
            RAISE EXCEPTION 'Progressive orders require mount height'
                USING ERRCODE = '22023';
        END IF;
        IF jsonb_typeof(v_item -> 'prescriptions') <> 'array'
            OR jsonb_array_length(v_item -> 'prescriptions') NOT BETWEEN 1 AND 2 THEN
            RAISE EXCEPTION 'Each lens item requires one or two eye prescriptions'
                USING ERRCODE = '22023';
        END IF;

        SELECT count(*), count(DISTINCT upper(btrim(value ->> 'side_of_eye')))
        INTO v_rx_count, v_distinct_eyes
        FROM jsonb_array_elements(v_item -> 'prescriptions');
        IF v_rx_count <> v_distinct_eyes OR EXISTS (
            SELECT 1
            FROM jsonb_array_elements(v_item -> 'prescriptions') AS rx(value)
            WHERE upper(btrim(COALESCE(rx.value ->> 'side_of_eye', ''))) NOT IN ('RIGHT', 'LEFT')
                OR NULLIF(rx.value ->> 'sphere', '') IS NULL
        ) THEN
            RAISE EXCEPTION 'Prescription eye sides must be unique RIGHT/LEFT values with sphere'
                USING ERRCODE = '22023';
        END IF;
        IF v_lens_type = 'PROGRESSIF' AND EXISTS (
            SELECT 1
            FROM jsonb_array_elements(v_item -> 'prescriptions') AS rx(value)
            WHERE NULLIF(rx.value ->> 'addition', '')::numeric IS NULL
               OR NULLIF(rx.value ->> 'addition', '')::numeric <= 0
        ) THEN
            RAISE EXCEPTION 'Progressive prescriptions require a positive addition'
                USING ERRCODE = '22023';
        END IF;

        v_treatment_ids := ARRAY(
            SELECT DISTINCT value::integer
            FROM jsonb_array_elements_text(
                COALESCE(v_item -> 'treatment_ids', '[]'::jsonb)
            )
        );
        IF cardinality(v_treatment_ids) <> (
            SELECT count(DISTINCT id)
            FROM public.treatments
            WHERE id = ANY (v_treatment_ids)
        ) THEN
            RAISE EXCEPTION 'An order contains an unknown treatment'
                USING ERRCODE = '22023';
        END IF;

        v_is_backorder := false;
        FOR v_rx, v_rx_ordinality IN
            SELECT value, ordinality::integer
            FROM jsonb_array_elements(v_item -> 'prescriptions')
                WITH ORDINALITY AS prescription(value, ordinality)
        LOOP
            v_product_id := NULLIF(v_rx ->> 'stock_lens_product_id', '')::uuid;
            SELECT product.id, stock.quantity_on_hand
            INTO v_product_id, v_available
            FROM public.lens_products AS product
            JOIN public.branch_stock AS stock
              ON stock.lens_product_id = product.id
             AND stock.branch_organization_id = v_branch_id
            WHERE (v_product_id IS NULL OR product.id = v_product_id)
              AND product.lens_type = v_lens_type
              AND product.refraction_index = v_refraction_index
              AND product.sphere = (v_rx ->> 'sphere')::numeric
              AND product.cylinder = COALESCE(NULLIF(v_rx ->> 'cylinder', '')::numeric, 0)
              AND product.side_of_eye IN (
                  upper(btrim(v_rx ->> 'side_of_eye')),
                  'UNIVERSAL'
              )
              AND product.addition IS NOT DISTINCT FROM
                  NULLIF(v_rx ->> 'addition', '')::numeric
              AND (
                  product.axis IS NULL
                  OR product.axis = NULLIF(v_rx ->> 'axis', '')::smallint
              )
              AND (
                  SELECT count(*)
                  FROM public.lens_product_treatments AS mapping
                  WHERE mapping.lens_product_id = product.id
              ) = cardinality(v_treatment_ids)
              AND NOT EXISTS (
                  SELECT 1
                  FROM public.lens_product_treatments AS mapping
                  WHERE mapping.lens_product_id = product.id
                    AND NOT (mapping.treatment_id = ANY (v_treatment_ids))
              )
            ORDER BY (stock.quantity_on_hand >= v_quantity) DESC,
                     (product.side_of_eye = upper(btrim(v_rx ->> 'side_of_eye'))) DESC,
                     stock.quantity_on_hand DESC,
                     product.id
            LIMIT 1;

            IF NOT FOUND THEN
                v_is_backorder := true;
                CONTINUE;
            END IF;

            v_item := jsonb_set(
                v_item,
                ARRAY['prescriptions', (v_rx_ordinality - 1)::text, 'stock_lens_product_id'],
                to_jsonb(v_product_id::text),
                true
            );
            v_requested := v_quantity;
            IF v_available < v_requested THEN
                v_is_backorder := true;
            END IF;
        END LOOP;

        FOR v_stock_request IN
            SELECT
                NULLIF(prescription.value ->> 'stock_lens_product_id', '')::uuid AS product_id,
                count(*)::integer * v_quantity AS requested_quantity
            FROM jsonb_array_elements(v_item -> 'prescriptions') AS prescription(value)
            WHERE NULLIF(prescription.value ->> 'stock_lens_product_id', '') IS NOT NULL
            GROUP BY 1
        LOOP
            SELECT stock.quantity_on_hand
            INTO v_available
            FROM public.branch_stock AS stock
            WHERE stock.branch_organization_id = v_branch_id
              AND stock.lens_product_id = v_stock_request.product_id;

            IF v_available < v_stock_request.requested_quantity THEN
                v_is_backorder := true;
            END IF;
        END LOOP;

        IF v_is_backorder AND NOT v_allow_backorder THEN
            RAISE EXCEPTION 'Insufficient or incompatible branch stock'
                USING ERRCODE = '23514';
        END IF;

        INSERT INTO public.order_items (
            order_id,
            lens_type,
            lens_design,
            refraction_index,
            mount_height,
            quantity,
            is_backorder
        )
        VALUES (
            v_order_id,
            v_lens_type,
            v_lens_design,
            v_refraction_index,
            v_mount_height,
            v_quantity,
            v_is_backorder
        )
        RETURNING id INTO v_item_id;

        FOR v_rx IN SELECT value FROM jsonb_array_elements(v_item -> 'prescriptions')
        LOOP
            INSERT INTO public.order_prescriptions (
                order_item_id,
                side_of_eye,
                sphere,
                cylinder,
                axis,
                addition,
                stock_lens_product_id
            )
            VALUES (
                v_item_id,
                upper(btrim(v_rx ->> 'side_of_eye')),
                (v_rx ->> 'sphere')::numeric,
                COALESCE(NULLIF(v_rx ->> 'cylinder', '')::numeric, 0),
                NULLIF(v_rx ->> 'axis', '')::smallint,
                NULLIF(v_rx ->> 'addition', '')::numeric,
                NULLIF(v_rx ->> 'stock_lens_product_id', '')::uuid
            );
        END LOOP;

        INSERT INTO public.order_item_treatments (order_item_id, treatment_id)
        SELECT v_item_id, treatment_id
        FROM unnest(v_treatment_ids) AS treatment_id
        ON CONFLICT DO NOTHING;

        FOR v_stock_request IN
            SELECT
                NULLIF(rx.value ->> 'stock_lens_product_id', '')::uuid AS product_id,
                count(*)::integer * v_quantity AS requested_quantity
            FROM jsonb_array_elements(v_item -> 'prescriptions') AS rx(value)
            WHERE NULLIF(rx.value ->> 'stock_lens_product_id', '') IS NOT NULL
            GROUP BY 1
            ORDER BY 1
        LOOP
            SELECT stock.quantity_on_hand
            INTO v_available
            FROM public.branch_stock AS stock
            WHERE stock.branch_organization_id = v_branch_id
              AND stock.lens_product_id = v_stock_request.product_id
            FOR UPDATE;

            IF v_available IS NOT NULL
                AND NOT v_is_backorder
                AND v_available >= v_stock_request.requested_quantity THEN
                v_available := v_available - v_stock_request.requested_quantity;
                UPDATE public.branch_stock
                SET quantity_on_hand = v_available,
                    updated_at = now()
                WHERE branch_organization_id = v_branch_id
                  AND lens_product_id = v_stock_request.product_id;

                INSERT INTO public.stock_movements (
                    branch_organization_id,
                    lens_product_id,
                    created_by,
                    movement_type,
                    quantity_change,
                    requested_quantity,
                    quantity_after,
                    reason,
                    order_id
                )
                VALUES (
                    v_branch_id,
                    v_stock_request.product_id,
                    auth.uid(),
                    'ORDER',
                    -v_stock_request.requested_quantity,
                    0,
                    v_available,
                    'Order stock deduction',
                    v_order_id
                );
            ELSIF v_is_backorder AND v_available IS NOT NULL THEN
                INSERT INTO public.stock_movements (
                    branch_organization_id,
                    lens_product_id,
                    created_by,
                    movement_type,
                    quantity_change,
                    requested_quantity,
                    quantity_after,
                    reason,
                    order_id
                )
                VALUES (
                    v_branch_id,
                    v_stock_request.product_id,
                    auth.uid(),
                    'BACKORDER',
                    0,
                    v_stock_request.requested_quantity,
                    v_available,
                    'Order backorder',
                    v_order_id
                );
            END IF;
        END LOOP;
    END LOOP;

    RETURN v_order_id;
END;
$$;

REVOKE ALL ON FUNCTION public.place_client_order(uuid, text, text, text, jsonb)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.place_client_order(uuid, text, text, text, jsonb)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.start_order_processing(p_order_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_branch_id uuid;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;
    SELECT order_row.responsible_branch_id
    INTO v_branch_id
    FROM public.orders AS order_row
    WHERE order_row.id = p_order_id
      AND order_row.status = 'pending'
    FOR UPDATE;
    IF NOT FOUND OR NOT private.has_branch_role(
        v_branch_id,
        ARRAY['branch_admin', 'order_manager']::text[]
    ) THEN
        RAISE EXCEPTION 'Order is unavailable or branch order permission is missing'
            USING ERRCODE = '42501';
    END IF;

    UPDATE public.orders
    SET status = 'processing',
        processing_started_at = now(),
        processing_started_by = auth.uid()
    WHERE id = p_order_id;
    RETURN p_order_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_order_delivery(p_order_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_branch_id uuid;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
            USING ERRCODE = '42501';
    END IF;
    SELECT order_row.responsible_branch_id
    INTO v_branch_id
    FROM public.orders AS order_row
    WHERE order_row.id = p_order_id
      AND order_row.status = 'processing'
    FOR UPDATE;
    IF NOT FOUND OR NOT private.has_branch_role(
        v_branch_id,
        ARRAY['branch_admin', 'order_manager']::text[]
    ) THEN
        RAISE EXCEPTION 'Order is unavailable or branch order permission is missing'
            USING ERRCODE = '42501';
    END IF;

    UPDATE public.orders
    SET status = 'delivered',
        delivered_at = now()
    WHERE id = p_order_id;
    RETURN p_order_id;
END;
$$;

REVOKE ALL ON FUNCTION public.start_order_processing(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_order_delivery(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.start_order_processing(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_order_delivery(uuid) TO authenticated;

COMMENT ON FUNCTION public.create_branch(uuid, text, text, text, text, text, text, text, text, text) IS
    'Creates a branch and subtype only for an active company_admin membership.';
COMMENT ON FUNCTION public.assign_client_to_branch(uuid, uuid) IS
    'Closes the current client assignment and appends a same-company assignment history row.';
COMMENT ON FUNCTION public.place_client_order(uuid, text, text, text, jsonb) IS
    'Resolves current client assignment server-side, snapshots the branch, and commits order plus stock changes atomically.';
