-- When a lens is added to a store stock, the opening stock movement must be
-- recorded with a clear French reason and the user who added it as responsible.
-- The body is unchanged except for the movement reason ('Opening stock' ->
-- 'Ajout de verre'); created_by is already auth.uid().

CREATE OR REPLACE FUNCTION public.add_store_lens_product(
    p_store_id uuid,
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
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.can_manage_store_stock(p_store_id) THEN
        RAISE EXCEPTION 'Stock manager or store administrator permission is required'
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

    INSERT INTO public.store_stock (
        store_id,
        lens_product_id,
        quantity_on_hand
    )
    VALUES (p_store_id, v_product_id, p_opening_quantity);

    IF p_opening_quantity > 0 THEN
        INSERT INTO public.stock_movements (
            store_id,
            lens_product_id,
            created_by,
            movement_type,
            quantity_change,
            quantity_after,
            reason
        )
        VALUES (
            p_store_id,
            v_product_id,
            auth.uid(),
            'IN',
            p_opening_quantity,
            p_opening_quantity,
            'Ajout de verre'
        );
    END IF;

    RETURN v_product_id;
END;
$$;

REVOKE ALL ON FUNCTION public.add_store_lens_product(
    uuid, text, numeric, text, numeric, numeric, smallint, numeric, integer[], integer
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_store_lens_product(
    uuid, text, numeric, text, numeric, numeric, smallint, numeric, integer[], integer
) TO authenticated;
