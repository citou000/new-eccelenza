ALTER TABLE public.orders
    ADD COLUMN IF NOT EXISTS reference text,
    ADD COLUMN IF NOT EXISTS lens_design text,
    ADD COLUMN IF NOT EXISTS refraction_index numeric(4, 3),
    ADD COLUMN IF NOT EXISTS mount_height numeric(5, 2),
    ADD COLUMN IF NOT EXISTS treatments text[] NOT NULL DEFAULT '{}',
    ADD COLUMN IF NOT EXISTS is_backorder boolean NOT NULL DEFAULT false
;
ALTER TABLE public.order_prescriptions
    ADD COLUMN IF NOT EXISTS axis numeric(5, 2),
    ADD COLUMN IF NOT EXISTS addition numeric(4, 2) NOT NULL DEFAULT 0
;
ALTER TABLE public.lens_product
    ADD COLUMN IF NOT EXISTS lens_design text,
    ADD COLUMN IF NOT EXISTS axis numeric(5, 2),
    ADD COLUMN IF NOT EXISTS addition numeric(4, 2)
;
ALTER TABLE public.lens_product
    DROP CONSTRAINT IF EXISTS unique_lens_specification
;
CREATE INDEX IF NOT EXISTS idx_lens_product_stock_lookup
    ON public.lens_product (
        organization_id,
        type_of_lens,
        lens_design,
        refraction_index,
        side_of_eye,
        sphere,
        cylinder,
        axis,
        addition
    )
    WHERE quantity > 0
;
WITH desired_treatments(code, label) AS (
    VALUES
        ('BLUE_CUT', 'Blue-Cut'),
        ('PHOTO_GRAY', 'PhotoGray'),
        ('BLANC', 'Blanc'),
        ('HMC', 'HMC'),
        ('BRUN', 'Brun'),
        ('GREEN', 'Green')
),
missing_treatments AS (
    SELECT desired.code, desired.label
    FROM desired_treatments AS desired
    WHERE NOT EXISTS (
        SELECT 1
        FROM public.treatment AS existing
        WHERE lower(regexp_replace(existing.label, '[^[:alnum:]]', '', 'g'))
                = lower(regexp_replace(desired.label, '[^[:alnum:]]', '', 'g'))
           OR lower(regexp_replace(existing.code, '[^[:alnum:]]', '', 'g'))
                = lower(regexp_replace(desired.code, '[^[:alnum:]]', '', 'g'))
    )
)
INSERT INTO public.treatment (code, label)
SELECT missing.code, missing.label
FROM missing_treatments AS missing
;
CREATE SCHEMA IF NOT EXISTS private
;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated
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

    IF NULLIF(btrim(COALESCE(p_lens_design, '')), '') IS NULL THEN
        RAISE EXCEPTION 'Le design du verre est obligatoire.';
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

    IF p_treatments IS NULL OR cardinality(p_treatments) = 0 THEN
        RAISE EXCEPTION 'Au moins un traitement doit être sélectionné.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM unnest(p_treatments) AS requested(value)
        WHERE NOT EXISTS (
            SELECT 1
            FROM public.treatment AS treatment
            WHERE lower(regexp_replace(treatment.label, '[^[:alnum:]]', '', 'g'))
                    = lower(regexp_replace(requested.value, '[^[:alnum:]]', '', 'g'))
               OR lower(regexp_replace(treatment.code, '[^[:alnum:]]', '', 'g'))
                    = lower(regexp_replace(requested.value, '[^[:alnum:]]', '', 'g'))
        )
    ) THEN
        RAISE EXCEPTION 'Un ou plusieurs traitements sélectionnés sont inconnus.';
    END IF;

    IF p_prescriptions IS NULL
        OR jsonb_typeof(p_prescriptions) <> 'array'
        OR jsonb_array_length(p_prescriptions) <> 2
        OR NOT EXISTS (
            SELECT 1
            FROM jsonb_array_elements(p_prescriptions) AS prescription(value)
            WHERE upper(btrim(COALESCE(prescription.value->>'side_of_eye', ''))) = 'RIGHT'
        )
        OR NOT EXISTS (
            SELECT 1
            FROM jsonb_array_elements(p_prescriptions) AS prescription(value)
            WHERE upper(btrim(COALESCE(prescription.value->>'side_of_eye', ''))) = 'LEFT'
        ) THEN
        RAISE EXCEPTION 'Les prescriptions des deux yeux sont obligatoires.';
    END IF;

    FOR v_item IN
        SELECT prescription.value
        FROM jsonb_array_elements(p_prescriptions) AS prescription(value)
    LOOP
        v_side_of_eye := upper(btrim(COALESCE(v_item->>'side_of_eye', '')));
        IF v_side_of_eye NOT IN ('RIGHT', 'LEFT') THEN
            RAISE EXCEPTION 'Côté de prescription invalide.';
        END IF;

        v_sphere := NULLIF(replace(btrim(COALESCE(v_item->>'sphere', '')), ',', '.'), '')::numeric;
        v_cylinder := NULLIF(replace(btrim(COALESCE(v_item->>'cylinder', '')), ',', '.'), '')::numeric;
        v_axis := NULLIF(replace(btrim(COALESCE(v_item->>'axis', '')), ',', '.'), '')::numeric;
        v_addition := COALESCE(
            NULLIF(replace(btrim(COALESCE(v_item->>'addition', '')), ',', '.'), '')::numeric,
            0
        );

        IF v_sphere IS NULL OR v_cylinder IS NULL OR v_axis IS NULL
            OR v_axis < 0 OR v_axis > 180 OR v_addition < 0 THEN
            RAISE EXCEPTION 'Sphère, cylindre, axe ou addition invalide.';
        END IF;
    END LOOP;

    IF NOT p_is_backorder THEN
        FOR v_item IN
            SELECT prescription.value
            FROM jsonb_array_elements(p_prescriptions) AS prescription(value)
            ORDER BY upper(prescription.value->>'side_of_eye')
        LOOP
            v_side_of_eye := upper(btrim(v_item->>'side_of_eye'));
            v_sphere := replace(btrim(v_item->>'sphere'), ',', '.')::numeric;
            v_cylinder := replace(btrim(v_item->>'cylinder'), ',', '.')::numeric;
            v_axis := replace(btrim(v_item->>'axis'), ',', '.')::numeric;
            v_addition := COALESCE(
                NULLIF(replace(btrim(COALESCE(v_item->>'addition', '')), ',', '.'), '')::numeric,
                0
            );

            IF v_axis < 0 OR v_axis > 180 OR v_addition < 0 THEN
                RAISE EXCEPTION 'Axe ou addition invalide pour la prescription.';
            END IF;

            SELECT lp.id, lp.quantity
            INTO v_lens_product_id, v_available_quantity
            FROM public.lens_product AS lp
            WHERE lp.organization_id = v_organization_id
              AND lp.type_of_lens = p_lens_type
              AND lp.lens_design = p_lens_design
              AND lp.refraction_index = p_refraction_index
              AND lp.side_of_eye IN (v_side_of_eye, 'UNIVERSAL')
              AND lp.sphere = v_sphere
              AND lp.cylinder = v_cylinder
              AND lp.axis = v_axis
              AND lp.addition = v_addition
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
                          AND (
                                lower(regexp_replace(treatment.label, '[^[:alnum:]]', '', 'g'))
                                    = lower(regexp_replace(requested.value, '[^[:alnum:]]', '', 'g'))
                                OR lower(regexp_replace(treatment.code, '[^[:alnum:]]', '', 'g'))
                                    = lower(regexp_replace(requested.value, '[^[:alnum:]]', '', 'g'))
                          )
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
                            WHERE lower(regexp_replace(treatment.label, '[^[:alnum:]]', '', 'g'))
                                    = lower(regexp_replace(requested.value, '[^[:alnum:]]', '', 'g'))
                               OR lower(regexp_replace(treatment.code, '[^[:alnum:]]', '', 'g'))
                                    = lower(regexp_replace(requested.value, '[^[:alnum:]]', '', 'g'))
                      )
                  )
            ORDER BY (lp.side_of_eye = v_side_of_eye) DESC, lp.quantity DESC, lp.id
            LIMIT 1
            FOR UPDATE OF lp;

            IF NOT FOUND THEN
                v_missing_eyes := array_append(v_missing_eyes, v_side_of_eye);
            ELSE
                v_allocations := v_allocations || jsonb_build_array(
                    jsonb_build_object(
                        'lens_product_id', v_lens_product_id,
                        'quantity', p_quantity
                    )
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
                (
                    SELECT profile.id
                    FROM public.profiles AS profile
                    WHERE profile.id = v_user_id
                ),
                'OUT',
                v_allocation.quantity
            );
        END LOOP;
    END IF;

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
        is_backorder
    )
    VALUES (
        v_organization_id,
        btrim(p_customer_name),
        NULLIF(btrim(COALESCE(p_customer_phone, '')), ''),
        NULLIF(btrim(COALESCE(p_reference, '')), ''),
        p_lens_type,
        btrim(p_lens_design),
        p_refraction_index,
        p_mount_height,
        p_treatments,
        p_quantity,
        'pending',
        p_is_backorder
    )
    RETURNING * INTO v_order;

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
        replace(btrim(prescription.value->>'axis'), ',', '.')::numeric,
        COALESCE(
            NULLIF(replace(btrim(COALESCE(prescription.value->>'addition', '')), ',', '.'), '')::numeric,
            0
        )
        FROM jsonb_array_elements(p_prescriptions) AS prescription(value)
        ORDER BY upper(prescription.value->>'side_of_eye');

    RETURN jsonb_build_object(
        'success', true,
        'available', NOT p_is_backorder,
        'is_backorder', p_is_backorder,
        'expected_wait_days', CASE WHEN p_is_backorder THEN 14 ELSE NULL END,
        'order_id', v_order.id
    );
END;
$$
;
REVOKE ALL ON FUNCTION private._submit_order(
    text, text, text, numeric, jsonb, text, text, numeric, text[], integer, boolean
) FROM PUBLIC, anon, authenticated
;
CREATE OR REPLACE FUNCTION public.place_order_if_available(
    p_customer_name text,
    p_lens_type text,
    p_lens_design text,
    p_refraction_index numeric,
    p_prescriptions jsonb,
    p_customer_phone text DEFAULT NULL,
    p_reference text DEFAULT NULL,
    p_mount_height numeric DEFAULT NULL,
    p_treatments text[] DEFAULT '{}'::text[],
    p_quantity integer DEFAULT 1
) RETURNS jsonb
    LANGUAGE sql
    SECURITY DEFINER
    SET search_path = ''
AS $$
    SELECT private._submit_order(
        p_customer_name,
        p_lens_type,
        p_lens_design,
        p_refraction_index,
        p_prescriptions,
        p_customer_phone,
        p_reference,
        p_mount_height,
        p_treatments,
        p_quantity,
        false
    );
$$
;
CREATE OR REPLACE FUNCTION public.place_backorder(
    p_customer_name text,
    p_lens_type text,
    p_lens_design text,
    p_refraction_index numeric,
    p_prescriptions jsonb,
    p_customer_phone text DEFAULT NULL,
    p_reference text DEFAULT NULL,
    p_mount_height numeric DEFAULT NULL,
    p_treatments text[] DEFAULT '{}'::text[],
    p_quantity integer DEFAULT 1
) RETURNS jsonb
    LANGUAGE sql
    SECURITY DEFINER
    SET search_path = ''
AS $$
    SELECT private._submit_order(
        p_customer_name,
        p_lens_type,
        p_lens_design,
        p_refraction_index,
        p_prescriptions,
        p_customer_phone,
        p_reference,
        p_mount_height,
        p_treatments,
        p_quantity,
        true
    );
$$
;
REVOKE ALL ON FUNCTION public.place_order_if_available(
    text, text, text, numeric, jsonb, text, text, numeric, text[], integer
) FROM PUBLIC, anon
;
GRANT EXECUTE ON FUNCTION public.place_order_if_available(
    text, text, text, numeric, jsonb, text, text, numeric, text[], integer
) TO authenticated
;
REVOKE ALL ON FUNCTION public.place_backorder(
    text, text, text, numeric, jsonb, text, text, numeric, text[], integer
) FROM PUBLIC, anon
;
GRANT EXECUTE ON FUNCTION public.place_backorder(
    text, text, text, numeric, jsonb, text, text, numeric, text[], integer
) TO authenticated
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
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Utilisateur non authentifié.' USING ERRCODE = '42501';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.members AS member
        WHERE member.user_id = v_user_id
          AND member.organization_id = p_organization_id
    ) THEN
        RAISE EXCEPTION 'Accès refusé à cette organisation.' USING ERRCODE = '42501';
    END IF;

    IF p_quantity IS NULL OR p_quantity < 0
        OR p_sphere IS NULL OR p_cylinder IS NULL OR p_axis IS NULL
        OR p_addition IS NULL OR p_refraction_index IS NULL
        OR NULLIF(btrim(COALESCE(p_lens_design, '')), '') IS NULL
        OR p_treatment_ids IS NULL OR cardinality(p_treatment_ids) = 0 THEN
        RAISE EXCEPTION 'La spécification complète du verre et au moins un traitement sont obligatoires.';
    END IF;

    IF p_type_of_lens IS NULL OR p_side_of_eye IS NULL
        OR p_refraction_index NOT IN (1.500, 1.560, 1.600, 1.670, 1.740)
        OR p_axis < 0 OR p_axis > 180 OR p_addition < 0
        OR p_type_of_lens NOT IN ('UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX') THEN
        RAISE EXCEPTION 'La spécification du verre est invalide.';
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
        btrim(p_lens_design),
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
    SELECT v_lens_product_id, treatment_id
    FROM unnest(p_treatment_ids) AS treatment_id;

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
            (
                SELECT profile.id
                FROM public.profiles AS profile
                WHERE profile.id = v_user_id
            ),
            'IN',
            p_quantity
        );
    END IF;

    RETURN v_lens_product_id;
END;
$$
;
REVOKE ALL ON FUNCTION public.create_lens_product(
    uuid, text, numeric, text, integer, numeric, numeric, integer[], text, numeric, numeric
) FROM PUBLIC, anon
;
GRANT EXECUTE ON FUNCTION public.create_lens_product(
    uuid, text, numeric, text, integer, numeric, numeric, integer[], text, numeric, numeric
) TO authenticated, service_role
;
DROP FUNCTION IF EXISTS public.create_order_with_prescriptions(
    uuid, text, text, text, integer, text, jsonb
)
;
NOTIFY pgrst, 'reload schema'
