BEGIN
;
CREATE SCHEMA IF NOT EXISTS private
;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated
;
ALTER TABLE public.orders
    ADD COLUMN IF NOT EXISTS expected_delivery_at timestamptz
;
ALTER TABLE public.lens_product
    ADD COLUMN IF NOT EXISTS seed_batch text,
    ADD COLUMN IF NOT EXISTS seed_key text
;
CREATE UNIQUE INDEX IF NOT EXISTS idx_lens_product_seed_key
    ON public.lens_product (organization_id, seed_key)
    WHERE seed_key IS NOT NULL
;
CREATE UNIQUE INDEX IF NOT EXISTS idx_treatment_code_unique
    ON public.treatment (code)
;
REVOKE INSERT ON TABLE public.orders, public.order_prescriptions FROM anon, authenticated
;
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.lens_product'::regclass
          AND conname = 'lens_product_supported_type_check'
    ) THEN
        ALTER TABLE public.lens_product
            ADD CONSTRAINT lens_product_supported_type_check
            CHECK (
                type_of_lens IS NOT NULL
                AND type_of_lens IN ('UNIFOCAL', 'BIFOCAUX', 'PROGRESSIF', 'EYEZEN', 'MYOPIX')
            )
            NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.lens_product'::regclass
          AND conname = 'lens_product_refraction_index_check'
    ) THEN
        ALTER TABLE public.lens_product
            ADD CONSTRAINT lens_product_refraction_index_check
            CHECK (
                refraction_index IS NOT NULL
                AND refraction_index IN (1.500, 1.560, 1.600, 1.670, 1.740)
            )
            NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.lens_product'::regclass
          AND conname = 'lens_product_organization_required_check'
    ) THEN
        ALTER TABLE public.lens_product
            ADD CONSTRAINT lens_product_organization_required_check
            CHECK (organization_id IS NOT NULL)
            NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.lens_product'::regclass
          AND conname = 'lens_product_optical_fields_check'
    ) THEN
        ALTER TABLE public.lens_product
            ADD CONSTRAINT lens_product_optical_fields_check
            CHECK (
                sphere IS NOT NULL
                AND cylinder IS NOT NULL
                AND (
                    (cylinder = 0 AND axis IS NULL)
                    OR (
                        cylinder <> 0
                        AND axis IS NOT NULL
                        AND axis BETWEEN 0 AND 180
                        AND axis = trunc(axis)
                    )
                )
            )
            NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.lens_product'::regclass
          AND conname = 'lens_product_type_design_addition_check'
    ) THEN
        ALTER TABLE public.lens_product
            ADD CONSTRAINT lens_product_type_design_addition_check
            CHECK (
                CASE type_of_lens
                    WHEN 'PROGRESSIF' THEN
                        lens_design IS NOT NULL
                        AND lens_design IN (
                            'PREMIERE_GAMME',
                            'DEUXIEME_GAMME',
                            'TROISIEME_GAMME'
                        )
                        AND cylinder = 0
                        AND axis IS NULL
                        AND addition IS NOT NULL
                        AND addition > 0
                    ELSE
                        lens_design IS NULL
                END
            )
            NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.lens_product'::regclass
          AND conname = 'lens_product_design_value_check'
    ) THEN
        ALTER TABLE public.lens_product
            ADD CONSTRAINT lens_product_design_value_check
            CHECK (
                lens_design IS NULL
                OR lens_design IN (
                    'PREMIERE_GAMME',
                    'DEUXIEME_GAMME',
                    'TROISIEME_GAMME'
                )
            )
            NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.treatment'::regclass
          AND conname = 'treatment_allowed_code_label_check'
    ) THEN
        ALTER TABLE public.treatment
            ADD CONSTRAINT treatment_allowed_code_label_check
            CHECK (
                code IS NOT NULL
                AND label IS NOT NULL
                AND (code, label) IN (
                    ('PHOTOGRAY', 'Photogray'),
                    ('HMC_BLUE', 'HMC Blue'),
                    ('HMC_GREEN', 'HMC Green'),
                    ('PHOTOBRUN', 'PhotoBrun'),
                    ('WHITE', 'Blanc'),
                    ('BLUE_CUT', 'Blue-cut')
                )
            )
            NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.order_prescriptions'::regclass
          AND conname = 'order_prescriptions_axis_consistency_check'
    ) THEN
        ALTER TABLE public.order_prescriptions
            ADD CONSTRAINT order_prescriptions_axis_consistency_check
            CHECK (
                (cylinder IS NULL AND axis IS NULL)
                OR (cylinder = 0 AND axis IS NULL)
                OR (
                    cylinder <> 0
                    AND axis IS NOT NULL
                    AND axis BETWEEN 0 AND 180
                    AND axis = trunc(axis)
                )
            )
            NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.orders'::regclass
          AND conname = 'orders_lens_design_check'
    ) THEN
        ALTER TABLE public.orders
            ADD CONSTRAINT orders_lens_design_check
            CHECK (
                lens_type IS NOT NULL
                AND lens_type IN ('UNIFOCAL', 'BIFOCAUX', 'PROGRESSIF', 'EYEZEN', 'MYOPIX')
                AND (
                    (lens_type = 'PROGRESSIF' AND lens_design IS NOT NULL AND lens_design IN (
                        'PREMIERE_GAMME',
                        'DEUXIEME_GAMME',
                        'TROISIEME_GAMME'
                    ))
                    OR (lens_type <> 'PROGRESSIF' AND lens_design IS NULL)
                )
            )
            NOT VALID;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.orders'::regclass
          AND conname = 'orders_delivery_deadline_check'
    ) THEN
        ALTER TABLE public.orders
            ADD CONSTRAINT orders_delivery_deadline_check
            CHECK (
                is_backorder IS NOT NULL
                AND (
                    (
                        is_backorder
                        AND created_at IS NOT NULL
                        AND expected_delivery_at IS NOT NULL
                        AND expected_delivery_at IN (
                            created_at + interval '12 days',
                            created_at + interval '14 days'
                        )
                    )
                    OR (NOT is_backorder AND expected_delivery_at IS NULL)
                )
            )
            NOT VALID;
    END IF;
END;
$$
;
CREATE OR REPLACE FUNCTION private.seed_eccelenza_lome_inventory()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_organization_id constant uuid := '59ed7d62-8585-45a6-89b3-8708ef5e80b8';
    v_seed_batch constant text := 'eccelenza-lome-fictional-v1';
    v_count integer;
BEGIN
    IF (
        SELECT count(*)
        FROM public.organizations
        WHERE id = v_organization_id
          AND lower(name) = lower('Eccelenza Lomé')
          AND org_type = 'management'
    ) <> 1 THEN
        RAISE EXCEPTION 'Eccelenza Lomé does not match the audited organization UUID.';
    END IF;

    DELETE FROM public.lens_product_treatment AS lpt
    USING public.lens_product AS lp
    WHERE lpt.lens_id = lp.id
      AND lp.organization_id = v_organization_id
      AND lp.seed_batch = v_seed_batch;

    WITH product_data(
        seed_key,
        type_of_lens,
        lens_design,
        refraction_index,
        side_of_eye,
        sphere,
        cylinder,
        axis,
        addition,
        quantity,
        treatment_codes
    ) AS (
        VALUES
            ('u150-r-1', 'UNIFOCAL', NULL, 1.500, 'RIGHT', -1.00, 0.00, NULL, NULL, 30, ARRAY['BLUE_CUT','HMC_BLUE']::text[]),
            ('u150-l-1', 'UNIFOCAL', NULL, 1.500, 'LEFT', -1.00, 0.00, NULL, NULL, 28, ARRAY['BLUE_CUT','HMC_BLUE']::text[]),
            ('u156-r-2', 'UNIFOCAL', NULL, 1.560, 'RIGHT', 2.00, -0.50, 180, NULL, 2, ARRAY['PHOTOGRAY']::text[]),
            ('u156-l-2', 'UNIFOCAL', NULL, 1.560, 'LEFT', 2.00, -0.50, 180, NULL, 1, ARRAY['PHOTOGRAY']::text[]),
            ('u160-r-3', 'UNIFOCAL', NULL, 1.600, 'RIGHT', -3.50, -1.00, 90, NULL, 0, ARRAY['HMC_GREEN','WHITE']::text[]),
            ('u160-l-3', 'UNIFOCAL', NULL, 1.600, 'LEFT', -3.50, -1.00, 90, NULL, 1, ARRAY['HMC_GREEN','WHITE']::text[]),
            ('u167-l-4', 'UNIFOCAL', NULL, 1.670, 'LEFT', 4.50, 0.00, NULL, NULL, 1, ARRAY['WHITE']::text[]),
            ('u174-univ-5', 'UNIFOCAL', NULL, 1.740, 'UNIVERSAL', -5.00, 0.00, NULL, NULL, 8, ARRAY['PHOTOBRUN','BLUE_CUT']::text[]),
            ('b150-r-1', 'BIFOCAUX', NULL, 1.500, 'RIGHT', -2.00, 0.00, NULL, 1.50, 8, ARRAY['HMC_BLUE']::text[]),
            ('b150-l-1', 'BIFOCAUX', NULL, 1.500, 'LEFT', -2.00, 0.00, NULL, 1.50, 7, ARRAY['HMC_BLUE']::text[]),
            ('b156-r-2', 'BIFOCAUX', NULL, 1.560, 'RIGHT', 0.50, -0.50, 90, 2.00, 1, ARRAY['HMC_GREEN','BLUE_CUT']::text[]),
            ('b156-l-2', 'BIFOCAUX', NULL, 1.560, 'LEFT', 0.50, -0.50, 90, 2.00, 0, ARRAY['HMC_GREEN','BLUE_CUT']::text[]),
            ('b167-univ-3', 'BIFOCAUX', NULL, 1.670, 'UNIVERSAL', 2.00, 0.00, NULL, 2.50, 4, ARRAY['PHOTOBRUN']::text[]),
            ('p1-r-1', 'PROGRESSIF', 'PREMIERE_GAMME', 1.560, 'RIGHT', -1.00, 0.00, NULL, 1.00, 25, ARRAY['BLUE_CUT','HMC_BLUE']::text[]),
            ('p1-l-1', 'PROGRESSIF', 'PREMIERE_GAMME', 1.560, 'LEFT', -1.00, 0.00, NULL, 1.00, 20, ARRAY['BLUE_CUT','HMC_BLUE']::text[]),
            ('p2-r-2', 'PROGRESSIF', 'DEUXIEME_GAMME', 1.600, 'RIGHT', 1.00, 0.00, NULL, 2.00, 2, ARRAY['HMC_GREEN']::text[]),
            ('p2-l-2', 'PROGRESSIF', 'DEUXIEME_GAMME', 1.600, 'LEFT', 1.00, 0.00, NULL, 2.00, 1, ARRAY['HMC_GREEN']::text[]),
            ('p3-r-3', 'PROGRESSIF', 'TROISIEME_GAMME', 1.670, 'RIGHT', -2.50, 0.00, NULL, 2.50, 0, ARRAY['PHOTOBRUN','WHITE']::text[]),
            ('p3-l-3', 'PROGRESSIF', 'TROISIEME_GAMME', 1.670, 'LEFT', -2.50, 0.00, NULL, 2.50, 1, ARRAY['PHOTOBRUN','WHITE']::text[]),
            ('p1-univ-4', 'PROGRESSIF', 'PREMIERE_GAMME', 1.500, 'UNIVERSAL', 0.50, 0.00, NULL, 1.50, 3, ARRAY['WHITE','PHOTOGRAY']::text[]),
            ('p2-r-5', 'PROGRESSIF', 'DEUXIEME_GAMME', 1.740, 'RIGHT', 3.00, 0.00, NULL, 3.00, 0, ARRAY['BLUE_CUT']::text[]),
            ('p2-l-5', 'PROGRESSIF', 'DEUXIEME_GAMME', 1.740, 'LEFT', 3.00, 0.00, NULL, 3.00, 0, ARRAY['BLUE_CUT']::text[]),
            ('e150-r-1', 'EYEZEN', NULL, 1.500, 'RIGHT', -1.00, 0.00, NULL, NULL, 4, ARRAY['WHITE']::text[]),
            ('e156-l-2', 'EYEZEN', NULL, 1.560, 'LEFT', 1.50, -0.75, 45, NULL, 1, ARRAY['HMC_BLUE','BLUE_CUT']::text[]),
            ('m156-r-1', 'MYOPIX', NULL, 1.560, 'RIGHT', -2.00, 0.00, NULL, NULL, 5, ARRAY['HMC_GREEN']::text[]),
            ('m160-l-2', 'MYOPIX', NULL, 1.600, 'LEFT', -4.00, -1.00, 90, NULL, 0, ARRAY['PHOTOBRUN']::text[])
    ),
    upserted AS (
        INSERT INTO public.lens_product (
            organization_id,
            type_of_lens,
            lens_design,
            refraction_index,
            side_of_eye,
            quantity,
            sphere,
            cylinder,
            axis,
            addition,
            seed_batch,
            seed_key
        )
        SELECT
            v_organization_id,
            data.type_of_lens,
            data.lens_design,
            data.refraction_index,
            data.side_of_eye,
            data.quantity,
            data.sphere,
            data.cylinder,
            data.axis,
            data.addition,
            v_seed_batch,
            data.seed_key
        FROM product_data AS data
        ON CONFLICT (organization_id, seed_key) WHERE seed_key IS NOT NULL
        DO UPDATE SET
            type_of_lens = EXCLUDED.type_of_lens,
            lens_design = EXCLUDED.lens_design,
            refraction_index = EXCLUDED.refraction_index,
            side_of_eye = EXCLUDED.side_of_eye,
            quantity = EXCLUDED.quantity,
            sphere = EXCLUDED.sphere,
            cylinder = EXCLUDED.cylinder,
            axis = EXCLUDED.axis,
            addition = EXCLUDED.addition,
            seed_batch = EXCLUDED.seed_batch
        RETURNING id, seed_key
    )
    INSERT INTO public.lens_product_treatment (lens_id, treatment_id)
    SELECT upserted.id, treatment.treatment_id
    FROM upserted
    JOIN product_data AS data USING (seed_key)
    CROSS JOIN LATERAL unnest(data.treatment_codes) AS requested(code)
    JOIN public.treatment AS treatment ON treatment.code = requested.code;

    SELECT count(*)::integer
    INTO v_count
    FROM public.lens_product
    WHERE organization_id = v_organization_id
      AND seed_batch = v_seed_batch;

    RETURN v_count;
END;
$$
;
REVOKE ALL ON FUNCTION private.seed_eccelenza_lome_inventory() FROM PUBLIC, anon, authenticated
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
              AND lp.side_of_eye IN (v_side_of_eye, 'UNIVERSAL')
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
CREATE OR REPLACE FUNCTION public.create_lens_product(
    p_organization_id uuid,
    p_type_of_lens text,
    p_refraction_index numeric,
    p_side_of_eye text,
    p_quantity integer,
    p_sphere numeric,
    p_cylinder numeric,
    p_treatment_ids integer[],
    p_lens_design text,
    p_axis numeric,
    p_addition numeric
) RETURNS uuid
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path = ''
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_lens_product_id uuid;
BEGIN
    IF v_user_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.members AS member
        WHERE member.user_id = v_user_id
          AND member.organization_id = p_organization_id
    ) THEN
        RAISE EXCEPTION 'Accès refusé à cette organisation.' USING ERRCODE = '42501';
    END IF;

    IF p_quantity IS NULL OR p_quantity < 0
        OR p_sphere IS NULL OR p_cylinder IS NULL
        OR (p_addition IS NOT NULL AND p_addition < 0)
        OR p_refraction_index IS NULL
        OR p_refraction_index NOT IN (1.500, 1.560, 1.600, 1.670, 1.740)
        OR p_type_of_lens IS NULL
        OR p_type_of_lens NOT IN ('UNIFOCAL', 'BIFOCAUX', 'PROGRESSIF', 'EYEZEN', 'MYOPIX')
        OR p_side_of_eye IS NULL
        OR p_side_of_eye NOT IN ('RIGHT', 'LEFT', 'UNIVERSAL')
        OR p_treatment_ids IS NULL OR cardinality(p_treatment_ids) = 0 THEN
        RAISE EXCEPTION 'La spécification du verre est invalide.';
    END IF;

    IF p_cylinder = 0 AND p_axis IS NOT NULL THEN
        RAISE EXCEPTION 'Un cylindre nul ne doit pas avoir d’axe.';
    END IF;

    IF p_cylinder <> 0 AND (
        p_axis IS NULL OR p_axis < 0 OR p_axis > 180 OR p_axis <> trunc(p_axis)
    ) THEN
        RAISE EXCEPTION 'Un cylindre non nul exige un axe entier entre 0 et 180.';
    END IF;

    IF p_type_of_lens = 'PROGRESSIF' THEN
        IF p_lens_design IS NULL
            OR p_lens_design NOT IN ('PREMIERE_GAMME', 'DEUXIEME_GAMME', 'TROISIEME_GAMME')
            OR p_cylinder <> 0 OR p_axis IS NOT NULL
            OR p_addition IS NULL OR p_addition <= 0 THEN
            RAISE EXCEPTION 'La spécification progressive est invalide.';
        END IF;
    ELSIF p_lens_design IS NOT NULL THEN
        RAISE EXCEPTION 'Les verres non progressifs ne possèdent pas de design.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM unnest(p_treatment_ids) AS requested(treatment_id)
        WHERE NOT EXISTS (
            SELECT 1 FROM public.treatment AS treatment
            WHERE treatment.treatment_id = requested.treatment_id
        )
    ) THEN
        RAISE EXCEPTION 'Un ou plusieurs traitements sont inconnus.';
    END IF;

    INSERT INTO public.lens_product (
        organization_id,
        type_of_lens,
        lens_design,
        refraction_index,
        side_of_eye,
        quantity,
        sphere,
        cylinder,
        axis,
        addition
    )
    VALUES (
        p_organization_id,
        p_type_of_lens,
        p_lens_design,
        p_refraction_index,
        p_side_of_eye,
        p_quantity,
        p_sphere,
        p_cylinder,
        p_axis,
        p_addition
    )
    RETURNING id INTO v_lens_product_id;

    INSERT INTO public.lens_product_treatment (lens_id, treatment_id)
    SELECT v_lens_product_id, requested.treatment_id
    FROM (SELECT DISTINCT unnest(p_treatment_ids) AS treatment_id) AS requested;

    IF p_quantity > 0 THEN
        INSERT INTO public.stock_movements (
            organization_id,
            lens_product_id,
            created_by,
            movement_type,
            quantity
        )
        VALUES (
            p_organization_id,
            v_lens_product_id,
            (SELECT profile.id FROM public.profiles AS profile WHERE profile.id = v_user_id),
            'IN',
            p_quantity
        );
    END IF;

    RETURN v_lens_product_id;
END;
$$
;
DROP FUNCTION IF EXISTS public.create_lens_product(
    uuid, text, numeric, text, integer, numeric, numeric, integer[]
)
;
REVOKE ALL ON FUNCTION public.create_lens_product(
    uuid, text, numeric, text, integer, numeric, numeric, integer[], text, numeric, numeric
) FROM PUBLIC
;
GRANT EXECUTE ON FUNCTION public.create_lens_product(
    uuid, text, numeric, text, integer, numeric, numeric, integer[], text, numeric, numeric
) TO authenticated, service_role
;
NOTIFY pgrst, 'reload schema'
;
COMMIT
