-- New CSV lens stock import format:
-- type_of_lens,side_of_eye,treatments,SPH,CYL,ADD,QTE
--
-- The new format has no refraction index and no axis column, so
-- lens_products.refraction_index becomes nullable for CSV products.
-- Each valid row creates an IN movement with its source (import, file name);
-- the movement date is created_at. All rows are still written in one
-- transaction: one invalid row rolls back the whole import.

-- 1. Stock lenses imported from CSV have no refraction index.
ALTER TABLE public.lens_products
    ALTER COLUMN refraction_index DROP NOT NULL;

ALTER TABLE public.lens_products
    DROP CONSTRAINT IF EXISTS lens_products_refraction_index_check;

ALTER TABLE public.lens_products
    ADD CONSTRAINT lens_products_refraction_index_check
    CHECK (refraction_index IS NULL OR refraction_index > 0);

-- 2. Movement source: 'import' with the file name (date = created_at).
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS source text,
    ADD COLUMN IF NOT EXISTS source_file text;

-- 3. Batch import RPC for the new format.
DROP FUNCTION IF EXISTS public.add_store_lens_products_batch(uuid, jsonb);

CREATE FUNCTION public.add_store_lens_products_batch(
    p_store_id uuid,
    p_rows jsonb,
    p_source_file text DEFAULT NULL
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
    v_source_file text := NULLIF(btrim(COALESCE(p_source_file, '')), '');
    v_reason text;

    v_lens_type text;
    v_side_of_eye text;
    v_text text;
    v_sphere numeric;
    v_cylinder numeric;
    v_cylinder_input numeric;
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

    v_reason := 'Import CSV';
    IF v_source_file IS NOT NULL THEN
        v_reason := left('Import CSV — ' || v_source_file, 500);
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
        IF v_text NOT IN ('UNIFOCAL', 'PROGRESSIF') THEN
            RAISE EXCEPTION 'Ligne % : le type de verre est obligatoire et doit être UNIFOCAUX ou PROGRESSIF.', v_line
                USING ERRCODE = '22023';
        END IF;
        v_lens_type := v_text;

        v_text := upper(btrim(COALESCE(v_row ->> 'side_of_eye', '')));
        IF v_text NOT IN ('UNIVERSAL', 'LEFT', 'RIGHT') THEN
            RAISE EXCEPTION 'Ligne % : le côté de l''œil est obligatoire et doit être UNIVERSAL, LEFT ou RIGHT.', v_line
                USING ERRCODE = '22023';
        END IF;
        IF v_lens_type = 'UNIFOCAL' AND v_text <> 'UNIVERSAL' THEN
            RAISE EXCEPTION 'Ligne % : un verre UNIFOCAUX doit avoir UNIVERSAL comme côté de l''œil.', v_line
                USING ERRCODE = '22023';
        END IF;
        IF v_lens_type = 'PROGRESSIF' AND v_text = 'UNIVERSAL' THEN
            RAISE EXCEPTION 'Ligne % : un verre PROGRESSIF doit avoir LEFT ou RIGHT comme côté de l''œil.', v_line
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
        v_cylinder_input := NULL;
        IF v_text <> '' THEN
            IF v_text !~ '^[+-]?[0-9]+(\.[0-9]+)?$' THEN
                RAISE EXCEPTION 'Ligne % : le cylindre doit être un nombre entre -20 et +20.', v_line
                    USING ERRCODE = '22023';
            END IF;
            v_cylinder_input := v_text::numeric;
            IF v_cylinder_input NOT BETWEEN -20 AND 20 THEN
                RAISE EXCEPTION 'Ligne % : le cylindre doit être compris entre -20 et +20.', v_line
                    USING ERRCODE = '22023';
            END IF;
        END IF;
        IF v_lens_type = 'PROGRESSIF' AND v_cylinder_input IS NOT NULL THEN
            RAISE EXCEPTION 'Ligne % : le cylindre doit être vide pour un verre progressif.', v_line
                USING ERRCODE = '22023';
        END IF;
        -- Stock lenses are spherical: an empty CYL cell is stored as 0.
        v_cylinder := COALESCE(v_cylinder_input, 0);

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
            'refraction_index', NULL,
            'side_of_eye', v_side_of_eye,
            'sphere', v_sphere,
            'cylinder', v_cylinder,
            'axis', NULL,
            'addition', v_addition,
            'treatment_ids', v_treatment_ids
        )::text);
        PERFORM pg_advisory_xact_lock(hashtext(v_fingerprint));

        v_product_id := NULL;
        SELECT product.id
        INTO v_product_id
        FROM public.lens_products AS product
        WHERE product.lens_type = v_lens_type
          AND product.refraction_index IS NULL
          AND product.side_of_eye = v_side_of_eye
          AND product.sphere = v_sphere
          AND product.cylinder = v_cylinder
          AND product.axis IS NULL
          AND product.addition IS NOT DISTINCT FROM v_addition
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
                v_lens_type,
                NULL,
                v_side_of_eye,
                v_sphere,
                v_cylinder,
                NULL,
                v_addition
            )
            RETURNING id INTO v_product_id;

            INSERT INTO public.lens_product_treatments (lens_product_id, treatment_id)
            SELECT v_product_id, treatment_id
            FROM unnest(v_treatment_ids) AS selected(treatment_id);

            INSERT INTO public.store_stock (
                store_id,
                lens_product_id,
                quantity_on_hand
            )
            VALUES (p_store_id, v_product_id, v_quantity);

            IF v_quantity > 0 THEN
                INSERT INTO public.stock_movements (
                    store_id,
                    lens_product_id,
                    created_by,
                    movement_type,
                    quantity_change,
                    quantity_after,
                    reason,
                    source,
                    source_file
                )
                VALUES (
                    p_store_id,
                    v_product_id,
                    auth.uid(),
                    'IN',
                    v_quantity,
                    v_quantity,
                    v_reason,
                    'import',
                    v_source_file
                );
            END IF;
            v_created := v_created + 1;
        ELSE
            SELECT stock.id, stock.quantity_on_hand
            INTO v_stock_id, v_current_quantity
            FROM public.store_stock AS stock
            WHERE stock.store_id = p_store_id
              AND stock.lens_product_id = v_product_id;

            IF v_stock_id IS NULL THEN
                INSERT INTO public.store_stock (
                    store_id,
                    lens_product_id,
                    quantity_on_hand
                )
                VALUES (p_store_id, v_product_id, v_quantity);
                v_new_quantity := v_quantity;
            ELSE
                v_new_quantity := v_current_quantity + v_quantity;
                UPDATE public.store_stock
                SET quantity_on_hand = v_new_quantity,
                    updated_at = now()
                WHERE id = v_stock_id;
            END IF;

            IF v_quantity > 0 THEN
                INSERT INTO public.stock_movements (
                    store_id,
                    lens_product_id,
                    created_by,
                    movement_type,
                    quantity_change,
                    quantity_after,
                    reason,
                    source,
                    source_file
                )
                VALUES (
                    p_store_id,
                    v_product_id,
                    auth.uid(),
                    'IN',
                    v_quantity,
                    v_new_quantity,
                    v_reason,
                    'import',
                    v_source_file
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

REVOKE ALL ON FUNCTION public.add_store_lens_products_batch(uuid, jsonb, text)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_store_lens_products_batch(uuid, jsonb, text)
    TO authenticated;
