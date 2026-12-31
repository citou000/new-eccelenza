-- Batch import of lens stock lines (CSV import from the inventory page).
--
-- All rows are validated and written in one transaction: when one row fails,
-- nothing is written. The single-row rules stay in public.add_store_lens_product;
-- the batch only adds its own stricter CSV rules (axis empty when cylinder = 0,
-- addition only for PROGRESSIF) and the "add to existing stock" behaviour.
--
-- Note: public.add_store_lens_product always inserts a new store_stock row, and
-- store_stock is UNIQUE (store_id, lens_product_id). The batch therefore calls it
-- only when the store has no stock row yet, and adds the quantity itself otherwise.

CREATE OR REPLACE FUNCTION public.add_store_lens_products_batch(
    p_store_id uuid,
    p_rows jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    c_max_rows CONSTANT integer := 500;
    v_row jsonb;
    v_position integer := 0;
    v_total integer;
    v_line integer;
    v_created integer := 0;
    v_updated integer := 0;

    v_lens_type text;
    v_side_of_eye text;
    v_text text;
    v_refraction_index numeric;
    v_sphere numeric;
    v_cylinder numeric;
    v_axis numeric;
    v_axis_smallint smallint;
    v_addition numeric;
    v_quantity_big bigint;
    v_quantity integer;

    v_treatment_codes text[];
    v_treatment_ids integer[];
    v_fingerprint text;
    v_product_id uuid;
    v_stock_id uuid;
    v_current_quantity integer;
    v_new_quantity integer;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.can_manage_store_stock(p_store_id) THEN
        RAISE EXCEPTION 'Stock manager or store administrator permission is required'
            USING ERRCODE = '42501';
    END IF;

    IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN
        RAISE EXCEPTION 'Les lignes à importer sont absentes.'
            USING ERRCODE = '22023';
    END IF;

    v_total := jsonb_array_length(p_rows);
    IF v_total = 0 THEN
        RAISE EXCEPTION 'Le fichier ne contient aucune ligne à importer.'
            USING ERRCODE = '22023';
    END IF;
    IF v_total > c_max_rows THEN
        RAISE EXCEPTION 'Un import est limité à % lignes (reçu : %).', c_max_rows, v_total
            USING ERRCODE = '22023';
    END IF;

    FOR v_row IN SELECT element FROM jsonb_array_elements(p_rows) AS rows(element)
    LOOP
        v_position := v_position + 1;
        v_line := v_position;
        IF jsonb_typeof(v_row) <> 'object' THEN
            RAISE EXCEPTION 'Ligne % : la ligne importée est invalide.', v_line
                USING ERRCODE = '22023';
        END IF;
        IF (v_row ->> 'line') ~ '^[0-9]+$' THEN
            v_line := (v_row ->> 'line')::integer;
        END IF;

        v_text := upper(btrim(COALESCE(v_row ->> 'lens_type', '')));
        IF v_text = 'UNIFOCAUX' THEN
            v_text := 'UNIFOCAL';
        END IF;
        IF v_text NOT IN ('UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX') THEN
            RAISE EXCEPTION 'Ligne % : le type de verre est obligatoire et doit être UNIFOCAUX, PROGRESSIF, BIFOCAUX, EYEZEN ou MYOPIX.', v_line
                USING ERRCODE = '22023';
        END IF;
        v_lens_type := v_text;

        v_text := btrim(COALESCE(v_row ->> 'refraction_index', ''));
        IF v_text !~ '^[+-]?[0-9]+(\.[0-9]+)?$' THEN
            RAISE EXCEPTION 'Ligne % : l''indice de réfraction est obligatoire et doit être un nombre supérieur à zéro.', v_line
                USING ERRCODE = '22023';
        END IF;
        v_refraction_index := v_text::numeric;
        IF v_refraction_index <= 0 THEN
            RAISE EXCEPTION 'Ligne % : l''indice de réfraction doit être un nombre supérieur à zéro.', v_line
                USING ERRCODE = '22023';
        END IF;

        v_text := upper(btrim(COALESCE(v_row ->> 'side_of_eye', '')));
        IF v_text NOT IN ('UNIVERSAL', 'LEFT', 'RIGHT') THEN
            RAISE EXCEPTION 'Ligne % : le côté de l''œil est obligatoire et doit être UNIVERSAL, LEFT ou RIGHT.', v_line
                USING ERRCODE = '22023';
        END IF;
        v_side_of_eye := v_text;

        v_text := btrim(COALESCE(v_row ->> 'sphere', ''));
        IF v_text !~ '^[+-]?[0-9]+(\.[0-9]+)?$' THEN
            RAISE EXCEPTION 'Ligne % : la sphère est obligatoire et doit être un nombre entre -40 et +40.', v_line
                USING ERRCODE = '22023';
        END IF;
        v_sphere := v_text::numeric;
        IF v_sphere NOT BETWEEN -40 AND 40 THEN
            RAISE EXCEPTION 'Ligne % : la sphère doit être comprise entre -40 et +40.', v_line
                USING ERRCODE = '22023';
        END IF;

        v_text := btrim(COALESCE(v_row ->> 'cylinder', ''));
        IF v_text !~ '^[+-]?[0-9]+(\.[0-9]+)?$' THEN
            RAISE EXCEPTION 'Ligne % : le cylindre est obligatoire (mettez 0 si le verre est sphérique).', v_line
                USING ERRCODE = '22023';
        END IF;
        v_cylinder := v_text::numeric;
        IF v_cylinder NOT BETWEEN -20 AND 20 THEN
            RAISE EXCEPTION 'Ligne % : le cylindre doit être compris entre -20 et +20.', v_line
                USING ERRCODE = '22023';
        END IF;

        v_axis_smallint := NULL;
        v_text := btrim(COALESCE(v_row ->> 'axis', ''));
        IF v_cylinder <> 0 THEN
            IF v_text !~ '^[+-]?[0-9]+$' THEN
                RAISE EXCEPTION 'Ligne % : l''axe est obligatoire lorsque le cylindre est différent de zéro.', v_line
                    USING ERRCODE = '22023';
            END IF;
            v_axis := v_text::numeric;
            IF v_axis < 0 OR v_axis > 180 THEN
                RAISE EXCEPTION 'Ligne % : l''axe doit être un nombre entier entre 0 et 180.', v_line
                    USING ERRCODE = '22023';
            END IF;
            v_axis_smallint := v_axis::smallint;
        ELSIF v_text <> '' THEN
            RAISE EXCEPTION 'Ligne % : l''axe doit être vide lorsque le cylindre est égal à zéro.', v_line
                USING ERRCODE = '22023';
        END IF;

        v_addition := NULL;
        v_text := btrim(COALESCE(v_row ->> 'addition', ''));
        IF v_lens_type = 'PROGRESSIF' THEN
            IF v_text !~ '^[+-]?[0-9]+(\.[0-9]+)?$' THEN
                RAISE EXCEPTION 'Ligne % : une addition positive est obligatoire pour un verre progressif.', v_line
                    USING ERRCODE = '22023';
            END IF;
            v_addition := v_text::numeric;
            IF v_addition <= 0 THEN
                RAISE EXCEPTION 'Ligne % : l''addition doit être un nombre supérieur à zéro.', v_line
                    USING ERRCODE = '22023';
            END IF;
        ELSIF v_text <> '' THEN
            RAISE EXCEPTION 'Ligne % : l''addition doit être vide pour un verre non progressif.', v_line
                USING ERRCODE = '22023';
        END IF;

        v_text := btrim(COALESCE(v_row ->> 'quantity', ''));
        IF v_text !~ '^[+-]?[0-9]+$' THEN
            RAISE EXCEPTION 'Ligne % : la quantité doit être un nombre entier positif ou nul.', v_line
                USING ERRCODE = '22023';
        END IF;
        v_quantity_big := v_text::bigint;
        IF v_quantity_big < 0 OR v_quantity_big > 2147483647 THEN
            RAISE EXCEPTION 'Ligne % : la quantité doit être un nombre entier positif ou nul.', v_line
                USING ERRCODE = '22023';
        END IF;
        v_quantity := v_quantity_big::integer;

        IF jsonb_typeof(v_row -> 'treatment_codes') NOT IN ('array', 'null') THEN
            RAISE EXCEPTION 'Ligne % : la liste des traitements est invalide.', v_line
                USING ERRCODE = '22023';
        END IF;

        SELECT array_agg(DISTINCT upper(btrim(codes.code_value)) ORDER BY upper(btrim(codes.code_value)))
        INTO v_treatment_codes
        FROM jsonb_array_elements_text(
            CASE
                WHEN jsonb_typeof(v_row -> 'treatment_codes') = 'array'
                    THEN v_row -> 'treatment_codes'
                ELSE '[]'::jsonb
            END
        ) AS codes(code_value)
        WHERE btrim(codes.code_value) <> '';

        v_treatment_ids := ARRAY[]::integer[];
        IF v_treatment_codes IS NOT NULL AND cardinality(v_treatment_codes) > 0 THEN
            SELECT array_agg(treatment.id ORDER BY treatment.id)
            INTO v_treatment_ids
            FROM public.treatments AS treatment
            WHERE treatment.code = ANY (v_treatment_codes)
              AND treatment.is_selectable;

            v_treatment_ids := COALESCE(v_treatment_ids, ARRAY[]::integer[]);
            IF cardinality(v_treatment_ids) <> cardinality(v_treatment_codes) THEN
                RAISE EXCEPTION 'Ligne % : un ou plusieurs codes de traitement sont inconnus ou indisponibles.', v_line
                    USING ERRCODE = '22023';
            END IF;
        END IF;

        v_fingerprint := md5(jsonb_build_object(
            'lens_type', v_lens_type,
            'refraction_index', v_refraction_index,
            'side_of_eye', v_side_of_eye,
            'sphere', v_sphere,
            'cylinder', v_cylinder,
            'axis', v_axis_smallint,
            'addition', v_addition,
            'treatment_ids', v_treatment_ids
        )::text);
        PERFORM pg_advisory_xact_lock(hashtext(v_fingerprint));

        v_product_id := NULL;
        SELECT product.id
        INTO v_product_id
        FROM public.lens_products AS product
        WHERE product.lens_type = v_lens_type
          AND product.refraction_index = v_refraction_index
          AND product.side_of_eye = v_side_of_eye
          AND product.sphere = v_sphere
          AND product.cylinder = v_cylinder
          AND product.axis IS NOT DISTINCT FROM v_axis_smallint
          AND product.addition IS NOT DISTINCT FROM v_addition
          AND COALESCE((
              SELECT array_agg(mapping.treatment_id ORDER BY mapping.treatment_id)
              FROM public.lens_product_treatments AS mapping
              WHERE mapping.lens_product_id = product.id
          ), ARRAY[]::integer[]) = v_treatment_ids
        LIMIT 1;

        v_stock_id := NULL;
        IF v_product_id IS NOT NULL THEN
            SELECT stock.id, stock.quantity_on_hand
            INTO v_stock_id, v_current_quantity
            FROM public.store_stock AS stock
            WHERE stock.store_id = p_store_id
              AND stock.lens_product_id = v_product_id;
        END IF;

        IF v_stock_id IS NULL THEN
            -- The single-row RPC creates the product, its treatments, the stock
            -- row and the opening movement.
            PERFORM public.add_store_lens_product(
                p_store_id,
                v_lens_type,
                v_refraction_index,
                v_side_of_eye,
                v_sphere,
                v_cylinder,
                v_axis_smallint,
                v_addition,
                v_treatment_ids,
                v_quantity
            );
            v_created := v_created + 1;
        ELSE
            v_new_quantity := v_current_quantity + v_quantity;
            UPDATE public.store_stock
            SET quantity_on_hand = v_new_quantity,
                updated_at = now()
            WHERE id = v_stock_id;

            IF v_quantity > 0 THEN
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
                    v_quantity,
                    v_new_quantity,
                    'Import CSV'
                );
            END IF;
            v_updated := v_updated + 1;
        END IF;
    END LOOP;

    RETURN jsonb_build_object(
        'created_products', v_created,
        'updated_products', v_updated,
        'processed_rows', v_total
    );
END;
$$;

REVOKE ALL ON FUNCTION public.add_store_lens_products_batch(uuid, jsonb)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_store_lens_products_batch(uuid, jsonb)
    TO authenticated;
