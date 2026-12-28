CREATE OR REPLACE FUNCTION private.is_branch_company_admin(p_branch_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.branches AS branch
        JOIN public.organizations AS branch_org
          ON branch_org.id = branch.organization_id
        JOIN public.organizations AS company_org
          ON company_org.id = branch.parent_company_id
        WHERE branch.organization_id = p_branch_id
          AND branch_org.type = 'branch'
          AND branch_org.is_active
          AND company_org.type = 'company'
          AND company_org.is_active
          AND private.is_company_admin(company_org.id)
    );
$$;

CREATE OR REPLACE FUNCTION private.can_manage_branch_stock(p_branch_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT auth.uid() IS NOT NULL
       AND private.business_access_allowed()
       AND (
            private.has_branch_role(p_branch_id, ARRAY['stock_manager']::text[])
            OR private.is_branch_company_admin(p_branch_id)
       );
$$;

CREATE OR REPLACE FUNCTION private.can_manage_branch_orders(p_branch_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT auth.uid() IS NOT NULL
       AND private.business_access_allowed()
       AND (
            private.has_branch_role(p_branch_id, ARRAY['order_manager']::text[])
            OR private.is_branch_company_admin(p_branch_id)
       );
$$;

REVOKE ALL ON FUNCTION private.is_branch_company_admin(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_manage_branch_stock(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_manage_branch_orders(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.is_branch_company_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_manage_branch_stock(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.can_manage_client(p_client_organization_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.client_organizations AS client
        WHERE client.organization_id = p_client_organization_id
          AND private.is_company_admin(client.company_id)
    );
$$;

CREATE OR REPLACE FUNCTION private.can_view_client(p_client_organization_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.is_client_owner(p_client_organization_id)
        OR EXISTS (
            SELECT 1
            FROM public.client_organizations AS client
            WHERE client.organization_id = p_client_organization_id
              AND private.is_company_admin(client.company_id)
        )
        OR EXISTS (
            SELECT 1
            FROM public.orders AS order_row
            WHERE order_row.client_organization_id = p_client_organization_id
              AND private.has_branch_role(
                    order_row.responsible_branch_id,
                    ARRAY['order_manager']::text[]
              )
        );
$$;

CREATE OR REPLACE FUNCTION private.can_view_order(
    p_client_organization_id uuid,
    p_branch_organization_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.is_client_owner(p_client_organization_id)
        OR private.has_branch_role(
            p_branch_organization_id,
            ARRAY['order_manager']::text[]
        )
        OR private.is_branch_company_admin(p_branch_organization_id);
$$;

DROP POLICY IF EXISTS organizations_update_authorized ON public.organizations;
CREATE POLICY organizations_update_authorized
    ON public.organizations FOR UPDATE TO authenticated
    USING (
        (type = 'company' AND private.is_company_admin(id))
        OR (
            type = 'branch'
            AND (
                private.has_branch_role(id, ARRAY['branch_admin']::text[])
                OR private.is_branch_company_admin(id)
            )
        )
        OR (type = 'client' AND private.can_manage_client(id))
    )
    WITH CHECK (
        (type = 'company' AND private.is_company_admin(id))
        OR (
            type = 'branch'
            AND (
                private.has_branch_role(id, ARRAY['branch_admin']::text[])
                OR private.is_branch_company_admin(id)
            )
        )
        OR (type = 'client' AND private.can_manage_client(id))
    );

DROP POLICY IF EXISTS client_branch_assignments_read_authorized
    ON public.client_branch_assignments;
CREATE POLICY client_branch_assignments_read_authorized
    ON public.client_branch_assignments FOR SELECT TO authenticated
    USING (private.can_manage_client(client_organization_id));

DROP POLICY IF EXISTS branch_stock_read_authorized ON public.branch_stock;
CREATE POLICY branch_stock_read_authorized
    ON public.branch_stock FOR SELECT TO authenticated
    USING (private.can_manage_branch_stock(branch_organization_id));

DROP POLICY IF EXISTS stock_movements_read_authorized ON public.stock_movements;
CREATE POLICY stock_movements_read_authorized
    ON public.stock_movements FOR SELECT TO authenticated
    USING (private.can_manage_branch_stock(branch_organization_id));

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
    IF NOT private.can_manage_branch_stock(p_branch_organization_id) THEN
        RAISE EXCEPTION 'Stock manager or owning company administrator permission is required'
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
    IF NOT private.can_manage_branch_stock(p_branch_organization_id) THEN
        RAISE EXCEPTION 'Stock manager or owning company administrator permission is required'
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
    IF NOT FOUND OR NOT private.can_manage_branch_orders(v_branch_id) THEN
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
    IF NOT FOUND OR NOT private.can_manage_branch_orders(v_branch_id) THEN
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

COMMENT ON FUNCTION private.is_branch_company_admin(uuid) IS
    'Checks company-admin authority using the real active branch-to-company relationship.';
COMMENT ON FUNCTION private.can_manage_branch_stock(uuid) IS
    'Allows a branch stock_manager or that branch parent company active administrator.';
COMMENT ON FUNCTION private.can_manage_branch_orders(uuid) IS
    'Allows a branch order_manager or that branch parent company active administrator.';
