BEGIN
;
CREATE OR REPLACE FUNCTION private._submit_order(
    p_customer_name text,
    p_lens_type text,
    p_lens_design text,
    p_refraction_index numeric,
    p_prescriptions jsonb,
    p_customer_phone text,
    p_reference text,
    p_mount_height numeric,
    p_treatments text[],
    p_quantity integer,
    p_is_backorder boolean
) RETURNS jsonb
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path = ''
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_organization_id uuid;
    v_membership_count integer;
    v_order public.orders%ROWTYPE;
    v_item jsonb;
    v_side_of_eye text;
    v_sphere numeric;
    v_cylinder numeric;
    v_axis numeric;
    v_addition numeric;
    v_lens_product_id uuid;
    v_available_quantity integer;
    v_allocations jsonb := '[]'::jsonb;
    v_missing_eyes text[] := ARRAY[]::text[];
    v_allocation record;
    v_movement_id uuid;
    v_movement_ids uuid[] := ARRAY[]::uuid[];
    v_linked_movement_count integer;
    v_is_backorder boolean := p_is_backorder;
    v_is_cylindrical_progressive boolean := false;
    v_created_at timestamptz;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Utilisateur non authentifié.' USING ERRCODE = '42501';
    END IF;

    SELECT
        count(*)::integer,
        (array_agg(m.organization_id ORDER BY m.created_at NULLS LAST, m.organization_id))[1]
    INTO v_membership_count, v_organization_id
    FROM public.members AS m
    WHERE m.user_id = v_user_id;

    IF v_membership_count = 0 THEN
        RAISE EXCEPTION 'Aucune organisation associée à cet utilisateur.' USING ERRCODE = '42501';
    END IF;

    IF v_membership_count <> 1 THEN
        RAISE EXCEPTION 'Une seule organisation doit être associée à cet utilisateur.';
    END IF;

    IF NULLIF(btrim(COALESCE(p_customer_name, '')), '') IS NULL THEN
        RAISE EXCEPTION 'Le nom du client est obligatoire.';
    END IF;

    IF p_lens_type IS NULL
        OR p_lens_type NOT IN ('UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX') THEN
        RAISE EXCEPTION 'Type de verre invalide.';
    END IF;

    IF p_lens_type = 'PROGRESSIF' THEN
        IF p_lens_design IS NULL
            OR p_lens_design NOT IN ('PREMIERE_GAMME', 'DEUXIEME_GAMME', 'TROISIEME_GAMME') THEN
            RAISE EXCEPTION 'Le design du verre progressif est invalide.';
        END IF;
    ELSIF p_lens_design IS NOT NULL THEN
        RAISE EXCEPTION 'Les verres non progressifs ne possèdent pas de design.';
    END IF;

    IF p_refraction_index IS NULL
        OR p_refraction_index NOT IN (1.500, 1.560, 1.600, 1.670, 1.740) THEN
        RAISE EXCEPTION 'Indice de réfraction invalide.';
    END IF;

    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'La quantité de paires doit être supérieure à zéro.';
    END IF;

    IF p_lens_type = 'PROGRESSIF'
        AND (p_mount_height IS NULL OR p_mount_height <= 0) THEN
        RAISE EXCEPTION 'La hauteur de montage est obligatoire pour un verre progressif.';
    END IF;

    IF p_mount_height IS NOT NULL AND p_mount_height < 0 THEN
        RAISE EXCEPTION 'La hauteur de montage ne peut pas être négative.';
    END IF;

    IF p_treatments IS NULL
        OR cardinality(p_treatments) = 0
        OR cardinality(p_treatments) <> cardinality(ARRAY(
            SELECT DISTINCT requested.value
            FROM unnest(p_treatments) AS requested(value)
        )) THEN
        RAISE EXCEPTION 'Sélectionnez des traitements valides sans doublon.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM unnest(p_treatments) AS requested(value)
        WHERE NOT EXISTS (
            SELECT 1
            FROM public.treatment AS treatment
            WHERE treatment.code = requested.value
        )
    ) THEN
        RAISE EXCEPTION 'Un ou plusieurs codes de traitement sont inconnus.';
    END IF;

    IF p_prescriptions IS NULL OR jsonb_typeof(p_prescriptions) <> 'array' THEN
        RAISE EXCEPTION 'Les prescriptions doivent être fournies sous forme de tableau.';
    END IF;

    IF jsonb_array_length(p_prescriptions) <> 2
        OR NOT EXISTS (
            SELECT 1 FROM jsonb_array_elements(p_prescriptions) AS p(value)
            WHERE upper(btrim(COALESCE(p.value->>'side_of_eye', ''))) = 'RIGHT'
        )
        OR NOT EXISTS (
            SELECT 1 FROM jsonb_array_elements(p_prescriptions) AS p(value)
            WHERE upper(btrim(COALESCE(p.value->>'side_of_eye', ''))) = 'LEFT'
        ) THEN
        RAISE EXCEPTION 'Les prescriptions des deux yeux sont obligatoires.';
    END IF;

    FOR v_item IN SELECT p.value FROM jsonb_array_elements(p_prescriptions) AS p(value)
    LOOP
        v_side_of_eye := upper(btrim(COALESCE(v_item->>'side_of_eye', '')));
        v_sphere := NULLIF(replace(btrim(COALESCE(v_item->>'sphere', '')), ',', '.'), '')::numeric;
        v_cylinder := NULLIF(replace(btrim(COALESCE(v_item->>'cylinder', '')), ',', '.'), '')::numeric;
        v_axis := NULLIF(replace(btrim(COALESCE(v_item->>'axis', '')), ',', '.'), '')::numeric;
        v_addition := COALESCE(
            NULLIF(replace(btrim(COALESCE(v_item->>'addition', '')), ',', '.'), '')::numeric,
            0
        );

        IF v_side_of_eye NOT IN ('RIGHT', 'LEFT')
            OR v_sphere IS NULL
            OR v_cylinder IS NULL
            OR v_addition < 0 THEN
            RAISE EXCEPTION 'Sphère, cylindre, addition ou côté invalide.';
        END IF;

        IF v_cylinder = 0 AND v_axis IS NOT NULL THEN
            RAISE EXCEPTION 'Un cylindre nul ne doit pas avoir d’axe.';
        END IF;

        IF v_cylinder <> 0 AND (
            v_axis IS NULL OR v_axis < 0 OR v_axis > 180 OR v_axis <> trunc(v_axis)
        ) THEN
            RAISE EXCEPTION 'Un cylindre non nul exige un axe entier entre 0 et 180.';
        END IF;

        IF p_lens_type = 'PROGRESSIF' AND v_addition <= 0 THEN
            RAISE EXCEPTION 'L’addition d’une prescription progressive doit être positive.';
        END IF;

        IF p_lens_type = 'PROGRESSIF' AND v_cylinder <> 0 THEN
            v_is_backorder := true;
            v_is_cylindrical_progressive := true;
        END IF;
    END LOOP;

    IF NOT v_is_backorder THEN
        FOR v_item IN
            SELECT p.value
            FROM jsonb_array_elements(p_prescriptions) AS p(value)
            ORDER BY upper(p.value->>'side_of_eye')
        LOOP
            v_side_of_eye := upper(btrim(v_item->>'side_of_eye'));
            v_sphere := replace(btrim(v_item->>'sphere'), ',', '.')::numeric;
            v_cylinder := replace(btrim(v_item->>'cylinder'), ',', '.')::numeric;
            v_axis := NULLIF(replace(btrim(COALESCE(v_item->>'axis', '')), ',', '.'), '')::numeric;
            v_addition := COALESCE(
                NULLIF(replace(btrim(COALESCE(v_item->>'addition', '')), ',', '.'), '')::numeric,
                0
            );

            SELECT lp.id, lp.quantity
            INTO v_lens_product_id, v_available_quantity
            FROM public.lens_product AS lp
            WHERE lp.organization_id = v_organization_id
              AND lp.type_of_lens = p_lens_type
              AND lp.lens_design IS NOT DISTINCT FROM p_lens_design
              AND lp.refraction_index = p_refraction_index
              AND lp.side_of_eye = CASE
                    WHEN p_lens_type IN ('UNIFOCAL', 'EYEZEN', 'MYOPIX') THEN 'UNIVERSAL'
                    ELSE v_side_of_eye
                  END
              AND lp.sphere = v_sphere
              AND lp.cylinder = v_cylinder
              AND lp.axis IS NOT DISTINCT FROM v_axis
              AND lp.addition IS NOT DISTINCT FROM CASE
                    WHEN p_lens_type IN ('PROGRESSIF', 'BIFOCAUX') THEN v_addition
                    ELSE NULL
                  END
              AND lp.quantity - COALESCE((
                    SELECT sum((allocation.value->>'quantity')::integer)
                    FROM jsonb_array_elements(v_allocations) AS allocation(value)
                    WHERE allocation.value->>'lens_product_id' = lp.id::text
                  ), 0) >= p_quantity
              AND NOT EXISTS (
                    SELECT 1
                    FROM unnest(p_treatments) AS requested(value)
                    WHERE NOT EXISTS (
                        SELECT 1
                        FROM public.lens_product_treatment AS lpt
                        JOIN public.treatment AS treatment
                          ON treatment.treatment_id = lpt.treatment_id
                        WHERE lpt.lens_id = lp.id
                          AND treatment.code = requested.value
                    )
                  )
              AND NOT EXISTS (
                    SELECT 1
                    FROM public.lens_product_treatment AS lpt
                    JOIN public.treatment AS treatment
                      ON treatment.treatment_id = lpt.treatment_id
                    WHERE lpt.lens_id = lp.id
                      AND NOT EXISTS (
                            SELECT 1
                            FROM unnest(p_treatments) AS requested(value)
                            WHERE treatment.code = requested.value
                      )
                  )
            ORDER BY (lp.side_of_eye = v_side_of_eye) DESC, lp.quantity DESC, lp.id
            LIMIT 1
            FOR UPDATE OF lp;

            IF NOT FOUND THEN
                v_missing_eyes := array_append(v_missing_eyes, v_side_of_eye);
            ELSE
                v_allocations := v_allocations || jsonb_build_array(
                    jsonb_build_object('lens_product_id', v_lens_product_id, 'quantity', p_quantity)
                );
            END IF;
        END LOOP;

        IF cardinality(v_missing_eyes) > 0 THEN
            RETURN jsonb_build_object(
                'success', false,
                'available', false,
                'is_backorder', false,
                'message_code', 'out_of_stock',
                'missing_eyes', to_jsonb(v_missing_eyes)
            );
        END IF;

        FOR v_allocation IN
            SELECT
                (allocation.value->>'lens_product_id')::uuid AS lens_product_id,
                sum((allocation.value->>'quantity')::integer)::integer AS quantity
            FROM jsonb_array_elements(v_allocations) AS allocation(value)
            GROUP BY (allocation.value->>'lens_product_id')::uuid
        LOOP
            UPDATE public.lens_product
            SET quantity = quantity - v_allocation.quantity
            WHERE id = v_allocation.lens_product_id
              AND organization_id = v_organization_id
              AND quantity >= v_allocation.quantity;

            IF NOT FOUND THEN
                RAISE EXCEPTION 'Stock modifié pendant la commande; veuillez réessayer.';
            END IF;

            INSERT INTO public.stock_movements (
                organization_id,
                lens_product_id,
                created_by,
                movement_type,
                quantity
            )
            VALUES (
                v_organization_id,
                v_allocation.lens_product_id,
                (SELECT profile.id FROM public.profiles AS profile WHERE profile.id = v_user_id),
                'OUT',
                v_allocation.quantity
            )
            RETURNING id INTO v_movement_id;

            v_movement_ids := array_append(v_movement_ids, v_movement_id);
        END LOOP;
    END IF;

    v_created_at := clock_timestamp();
    INSERT INTO public.orders (
        organization_id,
        customer_name,
        customer_phone,
        reference,
        lens_type,
        lens_design,
        refraction_index,
        mount_height,
        treatments,
        quantity,
        status,
        is_backorder,
        created_at,
        expected_delivery_at
    )
    VALUES (
        v_organization_id,
        btrim(p_customer_name),
        NULLIF(btrim(COALESCE(p_customer_phone, '')), ''),
        NULLIF(btrim(COALESCE(p_reference, '')), ''),
        p_lens_type,
        p_lens_design,
        p_refraction_index,
        p_mount_height,
        p_treatments,
        p_quantity,
        'pending',
        v_is_backorder,
        v_created_at,
        CASE
            WHEN NOT v_is_backorder THEN NULL
            WHEN v_is_cylindrical_progressive THEN v_created_at + interval '12 days'
            ELSE v_created_at + interval '14 days'
        END
    )
    RETURNING * INTO v_order;

    IF cardinality(v_movement_ids) > 0 THEN
        UPDATE public.stock_movements
        SET order_id = v_order.id
        WHERE id = ANY(v_movement_ids);

        GET DIAGNOSTICS v_linked_movement_count = ROW_COUNT;
        IF v_linked_movement_count <> cardinality(v_movement_ids) THEN
            RAISE EXCEPTION 'Impossible de rattacher les mouvements à la commande.';
        END IF;
    END IF;

    INSERT INTO public.order_prescriptions (
        order_id,
        side_of_eye,
        sphere,
        cylinder,
        axis,
        addition
    )
    SELECT
        v_order.id,
        upper(btrim(prescription.value->>'side_of_eye')),
        replace(btrim(prescription.value->>'sphere'), ',', '.')::numeric,
        replace(btrim(prescription.value->>'cylinder'), ',', '.')::numeric,
        NULLIF(replace(btrim(COALESCE(prescription.value->>'axis', '')), ',', '.'), '')::numeric,
        COALESCE(
            NULLIF(replace(btrim(COALESCE(prescription.value->>'addition', '')), ',', '.'), '')::numeric,
            0
        )
    FROM jsonb_array_elements(p_prescriptions) AS prescription(value)
    ORDER BY upper(prescription.value->>'side_of_eye');

    RETURN jsonb_build_object(
        'success', true,
        'available', NOT v_is_backorder,
        'is_backorder', v_is_backorder,
        'expected_delivery_at', v_order.expected_delivery_at,
        'expected_wait_days_min', CASE
            WHEN v_is_cylindrical_progressive THEN 10
            WHEN v_is_backorder THEN 14
            ELSE NULL
        END,
        'expected_wait_days_max', CASE
            WHEN v_is_cylindrical_progressive THEN 12
            WHEN v_is_backorder THEN 14
            ELSE NULL
        END,
        'expected_wait_days', CASE
            WHEN v_is_cylindrical_progressive THEN 12
            WHEN v_is_backorder THEN 14
            ELSE NULL
        END,
        'order_id', v_order.id
    );
END;
$$
;
REVOKE ALL ON FUNCTION private._submit_order(
    text, text, text, numeric, jsonb, text, text, numeric, text[], integer, boolean
) FROM PUBLIC, anon, authenticated
;
COMMIT
