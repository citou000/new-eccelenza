BEGIN
;
ALTER TABLE public.lens_product
    ADD COLUMN IF NOT EXISTS refraction_index_label text
;
ALTER TABLE public.orders
    ADD COLUMN IF NOT EXISTS refraction_index_label text
;
ALTER TABLE public.lens_product
    DROP CONSTRAINT IF EXISTS lens_product_design_value_check,
    DROP CONSTRAINT IF EXISTS lens_product_type_design_addition_check,
    DROP CONSTRAINT IF EXISTS lens_product_refraction_index_check
;
ALTER TABLE public.orders
    DROP CONSTRAINT IF EXISTS orders_lens_design_check
;
UPDATE public.lens_product
SET lens_design = CASE lens_design
    WHEN 'PREMIERE_GAMME' THEN 'OPTOCALC 4.0'
    WHEN 'DEUXIEME_GAMME' THEN 'D SERIES 2ème GAMME'
    WHEN 'TROISIEME_GAMME' THEN 'M SERIES MO 13'
    ELSE lens_design
END
WHERE lens_design IN ('PREMIERE_GAMME', 'DEUXIEME_GAMME', 'TROISIEME_GAMME')
;
UPDATE public.orders
SET lens_design = CASE lens_design
    WHEN 'PREMIERE_GAMME' THEN 'OPTOCALC 4.0'
    WHEN 'DEUXIEME_GAMME' THEN 'D SERIES 2ème GAMME'
    WHEN 'TROISIEME_GAMME' THEN 'M SERIES MO 13'
    ELSE lens_design
END
WHERE lens_design IN ('PREMIERE_GAMME', 'DEUXIEME_GAMME', 'TROISIEME_GAMME')
;
UPDATE public.lens_product
SET refraction_index_label = CASE refraction_index
    WHEN 1.500 THEN '1.50'
    WHEN 1.560 THEN '1.56'
    WHEN 1.590 THEN 'Polycarbonate 1.59'
    WHEN 1.600 THEN '1.60'
    WHEN 1.670 THEN '1.67'
    WHEN 1.740 THEN '1.74'
END
WHERE refraction_index_label IS NULL
;
UPDATE public.orders
SET refraction_index_label = CASE refraction_index
    WHEN 1.500 THEN '1.50'
    WHEN 1.560 THEN '1.56'
    WHEN 1.590 THEN 'Polycarbonate 1.59'
    WHEN 1.600 THEN '1.60'
    WHEN 1.670 THEN '1.67'
    WHEN 1.740 THEN '1.74'
END
WHERE refraction_index IS NOT NULL
  AND refraction_index_label IS NULL
;
ALTER TABLE public.lens_product
    ADD CONSTRAINT lens_product_design_value_check
        CHECK (
            lens_design IS NULL
            OR lens_design IN (
                'OPTOCALC 4.0',
                'D SERIES 2ème GAMME',
                'M SERIES MO 13'
            )
        ),
    ADD CONSTRAINT lens_product_refraction_index_check
        CHECK (refraction_index IN (1.500, 1.560, 1.590, 1.600, 1.670, 1.740)),
    ADD CONSTRAINT lens_product_refraction_index_label_check
        CHECK (
            refraction_index_label IS NULL
            OR CASE refraction_index_label
                WHEN '1.50' THEN refraction_index = 1.500
                WHEN '1.56' THEN refraction_index = 1.560
                WHEN '1.60' THEN refraction_index = 1.600
                WHEN '1.60 MR8' THEN refraction_index = 1.600
                WHEN '1.67' THEN refraction_index = 1.670
                WHEN '1.67 MR8' THEN refraction_index = 1.670
                WHEN '1.74' THEN refraction_index = 1.740
                WHEN '1.74 MR8' THEN refraction_index = 1.740
                WHEN 'Polycarbonate 1.59' THEN refraction_index = 1.590
                ELSE false
            END
        ),
    ADD CONSTRAINT lens_product_type_design_addition_check
        CHECK (
            CASE type_of_lens
                WHEN 'PROGRESSIF' THEN (
                    lens_design IN (
                        'OPTOCALC 4.0',
                        'D SERIES 2ème GAMME',
                        'M SERIES MO 13'
                    )
                    AND cylinder = 0
                    AND axis IS NULL
                    AND addition IS NOT NULL
                    AND addition > 0
                )
                ELSE lens_design IS NULL
            END
        )
;
ALTER TABLE public.orders
    ADD CONSTRAINT orders_lens_design_check
        CHECK (
            lens_type IS NOT NULL
            AND lens_type IN ('UNIFOCAL', 'BIFOCAUX', 'PROGRESSIF', 'EYEZEN', 'MYOPIX')
            AND (
                (
                    lens_type = 'PROGRESSIF'
                    AND lens_design IN (
                        'OPTOCALC 4.0',
                        'D SERIES 2ème GAMME',
                        'M SERIES MO 13'
                    )
                )
                OR (
                    lens_type <> 'PROGRESSIF'
                    AND lens_design IS NULL
                )
            )
        ),
    ADD CONSTRAINT orders_refraction_index_label_check
        CHECK (
            refraction_index_label IS NULL
            OR (
                refraction_index IS NOT NULL
                AND CASE refraction_index_label
                    WHEN '1.50' THEN refraction_index = 1.500
                    WHEN '1.56' THEN refraction_index = 1.560
                    WHEN '1.60' THEN refraction_index = 1.600
                    WHEN '1.60 MR8' THEN refraction_index = 1.600
                    WHEN '1.67' THEN refraction_index = 1.670
                    WHEN '1.67 MR8' THEN refraction_index = 1.670
                    WHEN '1.74' THEN refraction_index = 1.740
                    WHEN '1.74 MR8' THEN refraction_index = 1.740
                    WHEN 'Polycarbonate 1.59' THEN refraction_index = 1.590
                    ELSE false
                END
            )
        )
;
DO $$
DECLARE
    v_submit_order_definition text;
    v_create_product_definition text;
    v_old_pair_validation constant text := $old$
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
$old$;
    v_single_pair_validation constant text := $single_pair$
    IF jsonb_array_length(p_prescriptions) NOT IN (1, 2)
        OR (
            SELECT count(DISTINCT upper(btrim(COALESCE(p.value->>'side_of_eye', ''))))
            FROM jsonb_array_elements(p_prescriptions) AS p(value)
        ) <> jsonb_array_length(p_prescriptions) THEN
        RAISE EXCEPTION 'Une ou deux prescriptions avec des côtés distincts sont obligatoires.';
    END IF;
$single_pair$;
    v_index_label_resolution constant text := $index_label$

    SELECT min(p.value->>'refraction_index_label')
    INTO v_refraction_index_label
    FROM jsonb_array_elements(p_prescriptions) AS p(value)
    WHERE p.value ? 'refraction_index_label';

    v_refraction_index_label := COALESCE(
        v_refraction_index_label,
        CASE p_refraction_index
            WHEN 1.500 THEN '1.50'
            WHEN 1.560 THEN '1.56'
            WHEN 1.590 THEN 'Polycarbonate 1.59'
            WHEN 1.600 THEN '1.60'
            WHEN 1.670 THEN '1.67'
            WHEN 1.740 THEN '1.74'
        END
    );

    IF (
        EXISTS (
        SELECT 1
        FROM jsonb_array_elements(p_prescriptions) AS p(value)
        WHERE p.value ? 'refraction_index_label'
          AND p.value->>'refraction_index_label' IS DISTINCT FROM v_refraction_index_label
        )
        OR (
            CASE v_refraction_index_label
                WHEN '1.50' THEN p_refraction_index = 1.500
                WHEN '1.56' THEN p_refraction_index = 1.560
                WHEN '1.60' THEN p_refraction_index = 1.600
                WHEN '1.60 MR8' THEN p_refraction_index = 1.600
                WHEN '1.67' THEN p_refraction_index = 1.670
                WHEN '1.67 MR8' THEN p_refraction_index = 1.670
                WHEN '1.74' THEN p_refraction_index = 1.740
                WHEN '1.74 MR8' THEN p_refraction_index = 1.740
                WHEN 'Polycarbonate 1.59' THEN p_refraction_index = 1.590
                ELSE false
            END
        ) IS NOT TRUE
    ) THEN
        RAISE EXCEPTION 'Le libellé et la valeur numérique de l’indice sont incohérents.';
    END IF;
$index_label$;
    v_old_design_values constant text :=
        '''PREMIERE_GAMME'', ''DEUXIEME_GAMME'', ''TROISIEME_GAMME''';
    v_new_design_values constant text :=
        '''OPTOCALC 4.0'', ''D SERIES 2ème GAMME'', ''M SERIES MO 13''';
    v_old_index_values constant text := '1.500, 1.560, 1.600, 1.670, 1.740';
    v_new_index_values constant text := '1.500, 1.560, 1.590, 1.600, 1.670, 1.740';
    v_old_product_columns constant text :=
        '        refraction_index,' || chr(10) || '        side_of_eye,';
    v_new_product_columns constant text :=
        '        refraction_index,' || chr(10)
        || '        refraction_index_label,' || chr(10)
        || '        side_of_eye,';
    v_old_product_values constant text :=
        '        p_refraction_index,' || chr(10) || '        p_side_of_eye,';
    v_new_product_values constant text :=
        '        p_refraction_index,' || chr(10)
        || '        CASE p_refraction_index' || chr(10)
        || '            WHEN 1.500 THEN ''1.50''' || chr(10)
        || '            WHEN 1.560 THEN ''1.56''' || chr(10)
        || '            WHEN 1.590 THEN ''Polycarbonate 1.59''' || chr(10)
        || '            WHEN 1.600 THEN ''1.60''' || chr(10)
        || '            WHEN 1.670 THEN ''1.67''' || chr(10)
        || '            WHEN 1.740 THEN ''1.74''' || chr(10)
        || '        END,' || chr(10)
        || '        p_side_of_eye,';
BEGIN
    SELECT pg_get_functiondef(
        'private._submit_order(text,text,text,numeric,jsonb,text,text,numeric,text[],integer,boolean)'::regprocedure
    )
    INTO v_submit_order_definition;

    IF v_submit_order_definition IS NULL
        OR position('v_side_of_eye text;' IN v_submit_order_definition) = 0
        OR position(v_old_design_values IN v_submit_order_definition) = 0
        OR position(v_old_index_values IN v_submit_order_definition) = 0
        OR position('AND lp.refraction_index = p_refraction_index' IN v_submit_order_definition) = 0
        OR position('        refraction_index,' || chr(10) || '        mount_height,' IN v_submit_order_definition) = 0
        OR position('        p_refraction_index,' || chr(10) || '        p_mount_height,' IN v_submit_order_definition) = 0 THEN
        RAISE EXCEPTION 'La définition attendue de private._submit_order est introuvable; migration annulée.';
    END IF;

    v_submit_order_definition := replace(
        v_submit_order_definition,
        '    v_side_of_eye text;',
        '    v_side_of_eye text;' || chr(10) || '    v_refraction_index_label text;'
    );
    v_submit_order_definition := replace(
        v_submit_order_definition,
        v_old_design_values,
        v_new_design_values
    );
    v_submit_order_definition := replace(
        v_submit_order_definition,
        v_old_index_values,
        v_new_index_values
    );

    IF position(v_old_pair_validation IN v_submit_order_definition) > 0 THEN
        v_submit_order_definition := replace(
            v_submit_order_definition,
            v_old_pair_validation,
            v_single_pair_validation
        );
    ELSIF position(v_single_pair_validation IN v_submit_order_definition) = 0 THEN
        RAISE EXCEPTION 'La validation des prescriptions de private._submit_order est inconnue.';
    END IF;

    IF position(v_index_label_resolution IN v_submit_order_definition) > 0 THEN
        RAISE EXCEPTION 'La résolution du libellé d’indice existe déjà dans private._submit_order.';
    END IF;
    v_submit_order_definition := replace(
        v_submit_order_definition,
        v_single_pair_validation,
        v_single_pair_validation || v_index_label_resolution
    );

    v_submit_order_definition := replace(
        v_submit_order_definition,
        'AND lp.refraction_index = p_refraction_index',
        'AND lp.refraction_index = p_refraction_index' || chr(10)
        || '              AND COALESCE(lp.refraction_index_label, CASE lp.refraction_index' || chr(10)
        || '                    WHEN 1.500 THEN ''1.50''' || chr(10)
        || '                    WHEN 1.560 THEN ''1.56''' || chr(10)
        || '                    WHEN 1.590 THEN ''Polycarbonate 1.59''' || chr(10)
        || '                    WHEN 1.600 THEN ''1.60''' || chr(10)
        || '                    WHEN 1.670 THEN ''1.67''' || chr(10)
        || '                    WHEN 1.740 THEN ''1.74''' || chr(10)
        || '                  END) = v_refraction_index_label'
    );
    v_submit_order_definition := replace(
        v_submit_order_definition,
        '        refraction_index,' || chr(10) || '        mount_height,',
        '        refraction_index,' || chr(10)
        || '        refraction_index_label,' || chr(10)
        || '        mount_height,'
    );
    v_submit_order_definition := replace(
        v_submit_order_definition,
        '        p_refraction_index,' || chr(10) || '        p_mount_height,',
        '        p_refraction_index,' || chr(10)
        || '        v_refraction_index_label,' || chr(10)
        || '        p_mount_height,'
    );

    IF position('v_refraction_index_label text;' IN v_submit_order_definition) = 0
        OR position('v_refraction_index_label = p_refraction_index' IN v_submit_order_definition) > 0
        OR position('AND COALESCE(lp.refraction_index_label' IN v_submit_order_definition) = 0
        OR position('        refraction_index_label,' IN v_submit_order_definition) = 0
        OR position('        v_refraction_index_label,' IN v_submit_order_definition) = 0 THEN
        RAISE EXCEPTION 'La mise à jour de la disponibilité par indice a échoué; migration annulée.';
    END IF;

    EXECUTE v_submit_order_definition;

    SELECT pg_get_functiondef(
        'public.create_lens_product(uuid,text,numeric,text,integer,numeric,numeric,integer[],text,numeric,numeric)'::regprocedure
    )
    INTO v_create_product_definition;

    IF v_create_product_definition IS NULL
        OR position(v_old_design_values IN v_create_product_definition) = 0
        OR position(v_old_index_values IN v_create_product_definition) = 0
        OR position(v_old_product_columns IN v_create_product_definition) = 0
        OR position(v_old_product_values IN v_create_product_definition) = 0 THEN
        RAISE EXCEPTION 'La définition attendue de public.create_lens_product est introuvable; migration annulée.';
    END IF;

    v_create_product_definition := replace(
        v_create_product_definition,
        v_old_design_values,
        v_new_design_values
    );
    v_create_product_definition := replace(
        v_create_product_definition,
        v_old_index_values,
        v_new_index_values
    );
    v_create_product_definition := replace(
        v_create_product_definition,
        v_old_product_columns,
        v_new_product_columns
    );
    v_create_product_definition := replace(
        v_create_product_definition,
        v_old_product_values,
        v_new_product_values
    );

    EXECUTE v_create_product_definition;
END;
$$
;
CREATE OR REPLACE FUNCTION public.create_lens_product_with_refraction_index_label(
    p_organization_id uuid,
    p_type_of_lens text,
    p_refraction_index numeric,
    p_refraction_index_label text,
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
    v_lens_product_id uuid;
    v_expected_index numeric;
BEGIN
    v_expected_index := CASE p_refraction_index_label
        WHEN '1.50' THEN 1.500
        WHEN '1.56' THEN 1.560
        WHEN '1.60' THEN 1.600
        WHEN '1.60 MR8' THEN 1.600
        WHEN '1.67' THEN 1.670
        WHEN '1.67 MR8' THEN 1.670
        WHEN '1.74' THEN 1.740
        WHEN '1.74 MR8' THEN 1.740
        WHEN 'Polycarbonate 1.59' THEN 1.590
    END;

    IF v_expected_index IS NULL OR v_expected_index IS DISTINCT FROM p_refraction_index THEN
        RAISE EXCEPTION 'Le libellé et la valeur numérique de l’indice sont incohérents.';
    END IF;

    v_lens_product_id := public.create_lens_product(
        p_organization_id => p_organization_id,
        p_type_of_lens => p_type_of_lens,
        p_refraction_index => p_refraction_index,
        p_side_of_eye => p_side_of_eye,
        p_quantity => p_quantity,
        p_sphere => p_sphere,
        p_cylinder => p_cylinder,
        p_treatment_ids => p_treatment_ids,
        p_lens_design => p_lens_design,
        p_axis => p_axis,
        p_addition => p_addition
    );

    UPDATE public.lens_product
    SET refraction_index_label = p_refraction_index_label
    WHERE id = v_lens_product_id
      AND organization_id = p_organization_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Impossible d’associer le libellé d’indice au verre créé.';
    END IF;

    RETURN v_lens_product_id;
END;
$$
;
ALTER FUNCTION public.create_lens_product_with_refraction_index_label(
    uuid, text, numeric, text, text, integer, numeric, numeric, integer[], text, numeric, numeric
) OWNER TO postgres
;
REVOKE ALL ON FUNCTION public.create_lens_product_with_refraction_index_label(
    uuid, text, numeric, text, text, integer, numeric, numeric, integer[], text, numeric, numeric
) FROM PUBLIC, anon
;
GRANT EXECUTE ON FUNCTION public.create_lens_product_with_refraction_index_label(
    uuid, text, numeric, text, text, integer, numeric, numeric, integer[], text, numeric, numeric
) TO authenticated, service_role
;
CREATE OR REPLACE FUNCTION private._submit_order_with_refraction_index_label(
    p_customer_name text,
    p_lens_type text,
    p_lens_design text,
    p_refraction_index numeric,
    p_refraction_index_label text,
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
    v_expected_index numeric;
    v_prescriptions jsonb;
BEGIN
    v_expected_index := CASE p_refraction_index_label
        WHEN '1.50' THEN 1.500
        WHEN '1.56' THEN 1.560
        WHEN '1.60' THEN 1.600
        WHEN '1.60 MR8' THEN 1.600
        WHEN '1.67' THEN 1.670
        WHEN '1.67 MR8' THEN 1.670
        WHEN '1.74' THEN 1.740
        WHEN '1.74 MR8' THEN 1.740
        WHEN 'Polycarbonate 1.59' THEN 1.590
    END;

    IF v_expected_index IS NULL OR v_expected_index IS DISTINCT FROM p_refraction_index THEN
        RAISE EXCEPTION 'Le libellé et la valeur numérique de l’indice sont incohérents.';
    END IF;

    IF jsonb_typeof(p_prescriptions) = 'array' THEN
        SELECT jsonb_agg(
            prescription.value || jsonb_build_object(
                'refraction_index_label',
                p_refraction_index_label
            )
            ORDER BY prescription.ordinality
        )
        INTO v_prescriptions
        FROM jsonb_array_elements(p_prescriptions) WITH ORDINALITY AS prescription(value, ordinality);
    ELSE
        v_prescriptions := p_prescriptions;
    END IF;

    RETURN private._submit_order(
        p_customer_name,
        p_lens_type,
        p_lens_design,
        p_refraction_index,
        v_prescriptions,
        p_customer_phone,
        p_reference,
        p_mount_height,
        p_treatments,
        p_quantity,
        p_is_backorder
    );
END;
$$
;
REVOKE ALL ON FUNCTION private._submit_order_with_refraction_index_label(
    text, text, text, numeric, text, jsonb, text, text, numeric, text[], integer, boolean
) FROM PUBLIC, anon, authenticated
;
CREATE OR REPLACE FUNCTION public.place_order_if_available_v2(
    p_customer_name text,
    p_lens_type text,
    p_lens_design text,
    p_refraction_index numeric,
    p_refraction_index_label text,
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
    SELECT private._submit_order_with_refraction_index_label(
        p_customer_name,
        p_lens_type,
        p_lens_design,
        p_refraction_index,
        p_refraction_index_label,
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
CREATE OR REPLACE FUNCTION public.place_backorder_v2(
    p_customer_name text,
    p_lens_type text,
    p_lens_design text,
    p_refraction_index numeric,
    p_refraction_index_label text,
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
    SELECT private._submit_order_with_refraction_index_label(
        p_customer_name,
        p_lens_type,
        p_lens_design,
        p_refraction_index,
        p_refraction_index_label,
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
ALTER FUNCTION public.place_order_if_available_v2(
    text, text, text, numeric, text, jsonb, text, text, numeric, text[], integer
) OWNER TO postgres
;
ALTER FUNCTION public.place_backorder_v2(
    text, text, text, numeric, text, jsonb, text, text, numeric, text[], integer
) OWNER TO postgres
;
REVOKE ALL ON FUNCTION public.place_order_if_available_v2(
    text, text, text, numeric, text, jsonb, text, text, numeric, text[], integer
) FROM PUBLIC, anon
;
REVOKE ALL ON FUNCTION public.place_backorder_v2(
    text, text, text, numeric, text, jsonb, text, text, numeric, text[], integer
) FROM PUBLIC, anon
;
GRANT EXECUTE ON FUNCTION public.place_order_if_available_v2(
    text, text, text, numeric, text, jsonb, text, text, numeric, text[], integer
) TO authenticated, service_role
;
GRANT EXECUTE ON FUNCTION public.place_backorder_v2(
    text, text, text, numeric, text, jsonb, text, text, numeric, text[], integer
) TO authenticated, service_role
;
COMMIT
