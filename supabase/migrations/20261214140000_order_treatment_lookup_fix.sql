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
            SELECT count(DISTINCT treatment.id)
            FROM public.treatments AS treatment
            WHERE treatment.id = ANY (v_treatment_ids)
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
