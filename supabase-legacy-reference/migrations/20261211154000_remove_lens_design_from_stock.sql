BEGIN
;
DO $$
DECLARE
    v_submit_definition text;
    v_product_definition text;
    v_old_stock_design_filter constant text :=
        '              AND lp.lens_design IS NOT DISTINCT FROM p_lens_design';
    v_new_stock_design_filter constant text :=
        '              -- Order design is retained on orders but stock has no design dimension.';
    v_old_product_validation constant text := $old_validation$
    IF p_type_of_lens = 'PROGRESSIF' THEN
        IF p_lens_design IS NULL
            OR p_lens_design NOT IN ('OPTOCALC 4.0', 'D SERIES 2ème GAMME', 'M SERIES MO 13')
            OR p_cylinder <> 0 OR p_axis IS NOT NULL
            OR p_addition IS NULL OR p_addition <= 0 THEN
            RAISE EXCEPTION 'La spécification progressive est invalide.';
        END IF;
    ELSIF p_lens_design IS NOT NULL THEN
        RAISE EXCEPTION 'Les verres non progressifs ne possèdent pas de design.';
    END IF;
$old_validation$;
    v_new_product_validation constant text := $new_validation$
    IF p_lens_design IS NOT NULL
        AND p_lens_design NOT IN ('OPTOCALC 4.0', 'D SERIES 2ème GAMME', 'M SERIES MO 13') THEN
        RAISE EXCEPTION 'Le design progressif fourni est invalide.';
    END IF;

    IF p_type_of_lens = 'PROGRESSIF' THEN
        IF p_cylinder <> 0 OR p_axis IS NOT NULL
            OR p_addition IS NULL OR p_addition <= 0 THEN
            RAISE EXCEPTION 'La spécification progressive est invalide.';
        END IF;
    ELSIF p_type_of_lens = 'BIFOCAUX' THEN
        IF p_addition IS NULL THEN
            RAISE EXCEPTION 'La spécification bifocale exige une addition.';
        END IF;
    ELSIF p_addition IS NOT NULL THEN
        RAISE EXCEPTION 'Seuls les verres progressifs ou bifocaux ont une addition.';
    END IF;
$new_validation$;
    v_old_product_columns constant text := $old_columns$
        type_of_lens,
        lens_design,
        refraction_index,
$old_columns$;
    v_new_product_columns constant text := $new_columns$
        type_of_lens,
        refraction_index,
$new_columns$;
    v_old_product_values constant text := $old_values$
        p_type_of_lens,
        p_lens_design,
        p_refraction_index,
$old_values$;
    v_new_product_values constant text := $new_values$
        p_type_of_lens,
        p_refraction_index,
$new_values$;
    v_has_lens_design_values boolean;
BEGIN
    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'lens_product'
          AND column_name = 'lens_design'
    ) THEN
        EXECUTE
            'SELECT EXISTS (SELECT 1 FROM public.lens_product WHERE lens_design IS NOT NULL)'
        INTO v_has_lens_design_values;

        IF v_has_lens_design_values THEN
            RAISE EXCEPTION
                'Cannot drop public.lens_product.lens_design while stock rows still contain design values.';
        END IF;
    END IF;

    SELECT pg_catalog.pg_get_functiondef(
        'private._submit_order(text,text,text,numeric,jsonb,text,text,numeric,text[],integer,boolean)'::regprocedure
    )
    INTO v_submit_definition;

    IF v_submit_definition IS NULL THEN
        RAISE EXCEPTION 'private._submit_order was not found.';
    END IF;

    IF pg_catalog.strpos(v_submit_definition, v_old_stock_design_filter) > 0 THEN
        v_submit_definition := pg_catalog.replace(
            v_submit_definition,
            v_old_stock_design_filter,
            v_new_stock_design_filter
        );
    ELSIF pg_catalog.strpos(v_submit_definition, v_new_stock_design_filter) = 0 THEN
        RAISE EXCEPTION 'Expected stock design filter in private._submit_order was not found.';
    END IF;
    EXECUTE v_submit_definition;

    SELECT pg_catalog.pg_get_functiondef(
        'public.create_lens_product(uuid,text,numeric,text,integer,numeric,numeric,integer[],text,numeric,numeric)'::regprocedure
    )
    INTO v_product_definition;

    IF v_product_definition IS NULL THEN
        RAISE EXCEPTION 'public.create_lens_product was not found.';
    END IF;

    IF pg_catalog.strpos(v_product_definition, v_old_product_validation) > 0 THEN
        v_product_definition := pg_catalog.replace(
            v_product_definition,
            v_old_product_validation,
            v_new_product_validation
        );
    ELSIF pg_catalog.strpos(v_product_definition, v_new_product_validation) = 0 THEN
        RAISE EXCEPTION 'Expected product design validation in public.create_lens_product was not found.';
    END IF;

    IF pg_catalog.strpos(v_product_definition, v_old_product_columns) > 0 THEN
        v_product_definition := pg_catalog.replace(
            v_product_definition,
            v_old_product_columns,
            v_new_product_columns
        );
    ELSIF pg_catalog.strpos(v_product_definition, v_new_product_columns) = 0 THEN
        RAISE EXCEPTION 'Expected product design column in public.create_lens_product was not found.';
    END IF;

    IF pg_catalog.strpos(v_product_definition, v_old_product_values) > 0 THEN
        v_product_definition := pg_catalog.replace(
            v_product_definition,
            v_old_product_values,
            v_new_product_values
        );
    ELSIF pg_catalog.strpos(v_product_definition, v_new_product_values) = 0 THEN
        RAISE EXCEPTION 'Expected product design value in public.create_lens_product was not found.';
    END IF;

    EXECUTE v_product_definition;
END;
$$
;
COMMENT ON FUNCTION public.create_lens_product(
    uuid, text, numeric, text, integer, numeric, numeric, integer[], text, numeric, numeric
) IS
    'Creates stock without a lens-design dimension. p_lens_design is accepted for compatibility and, when supplied, validated but not stored.'
;
DROP INDEX IF EXISTS public.idx_lens_product_stock_lookup
;
ALTER TABLE public.lens_product
    DROP CONSTRAINT IF EXISTS lens_product_type_design_addition_check,
    DROP CONSTRAINT IF EXISTS lens_product_type_addition_check,
    DROP CONSTRAINT IF EXISTS lens_product_design_value_check,
    DROP COLUMN IF EXISTS lens_design
;
ALTER TABLE public.lens_product
    ADD CONSTRAINT lens_product_type_addition_check
        CHECK (
            CASE type_of_lens
                WHEN 'PROGRESSIF' THEN
                    (cylinder IS NULL OR cylinder = 0)
                    AND axis IS NULL
                    AND addition IS NOT NULL
                    AND addition > 0
                WHEN 'BIFOCAUX' THEN addition IS NOT NULL
                ELSE addition IS NULL
            END
        )
;
CREATE INDEX idx_lens_product_stock_lookup
    ON public.lens_product (
        organization_id,
        type_of_lens,
        refraction_index,
        side_of_eye,
        sphere,
        cylinder,
        axis,
        addition
    )
    WHERE quantity > 0
;
COMMENT ON CONSTRAINT lens_product_type_addition_check ON public.lens_product IS
    'Progressive stock requires a positive addition, no non-zero cylinder, and no stock axis; bifocal stock retains its addition.'
;
INSERT INTO public.stock_treatment_import_map (source_label, source_row_count, notes)
VALUES
    ('PHOTOGRAY BLUE CUT HMC', 653, 'Exact raw label found in the supplied CSV; three normalized components.'),
    ('PHOTOGRAY HMC GREEN', 622, 'Exact raw label found in the supplied CSV; three normalized components.')
ON CONFLICT (source_label) DO UPDATE
SET source_row_count = EXCLUDED.source_row_count,
    notes = EXCLUDED.notes
;
INSERT INTO public.stock_treatment_import_map_components (source_label, treatment_id)
SELECT mapping.source_label, treatment.treatment_id
FROM (
    VALUES
        ('PHOTOGRAY BLUE CUT HMC', 'PHOTOGRAY'),
        ('PHOTOGRAY BLUE CUT HMC', 'BLUE_CUT'),
        ('PHOTOGRAY BLUE CUT HMC', 'HMC'),
        ('PHOTOGRAY HMC GREEN', 'PHOTOGRAY'),
        ('PHOTOGRAY HMC GREEN', 'HMC'),
        ('PHOTOGRAY HMC GREEN', 'HMC_GREEN')
) AS mapping(source_label, treatment_code)
JOIN public.treatment AS treatment
  ON treatment.code = mapping.treatment_code
ON CONFLICT (source_label, treatment_id) DO NOTHING
;
CREATE TABLE IF NOT EXISTS public.stock_import_product_source (
    organization_id uuid NOT NULL
        REFERENCES public.organizations (id) ON DELETE CASCADE,
    lens_product_id uuid NOT NULL
        REFERENCES public.lens_product (id) ON DELETE CASCADE,
    source_label text NOT NULL
        REFERENCES public.stock_treatment_import_map (source_label) ON DELETE RESTRICT,
    source_row_count integer NOT NULL CHECK (source_row_count > 0),
    source_quantity integer NOT NULL CHECK (source_quantity >= 0),
    imported_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (lens_product_id, source_label)
)
;
ALTER TABLE public.stock_import_product_source ENABLE ROW LEVEL SECURITY
;
COMMENT ON TABLE public.stock_import_product_source IS
    'Raw CSV treatment labels and source quantities retained per imported stock product for audit and idempotent re-imports.'
;
DO $$
BEGIN
    IF EXISTS (
        SELECT source.source_label
        FROM public.stock_treatment_import_map AS source
        LEFT JOIN public.stock_treatment_import_map_components AS component
          ON component.source_label = source.source_label
        WHERE source.source_label IN (
            'PHOTOGRAY BLUE CUT HMC',
            'PHOTOGRAY HMC GREEN'
        )
        GROUP BY source.source_label
        HAVING count(component.treatment_id) <> 3
    ) THEN
        RAISE EXCEPTION 'A supplied raw photochromic treatment has incomplete component mapping.';
    END IF;
END;
$$
;
COMMIT
