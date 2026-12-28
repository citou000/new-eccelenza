BEGIN
;
ALTER TABLE public.treatment
    ADD COLUMN IF NOT EXISTS category text,
    ADD COLUMN IF NOT EXISTS is_selectable boolean NOT NULL DEFAULT true
;
ALTER TABLE public.treatment
    DROP CONSTRAINT IF EXISTS treatment_allowed_code_label_check
;
UPDATE public.treatment
SET label = CASE code
        WHEN 'PHOTOGRAY' THEN 'Photogray'
        WHEN 'PHOTOBRUN' THEN 'Photobrun'
        WHEN 'WHITE' THEN 'Blanc'
        WHEN 'BLUE_CUT' THEN 'Blue Cut'
        ELSE label
    END,
    category = CASE code
        WHEN 'PHOTOGRAY' THEN 'photochromic'
        WHEN 'PHOTOBRUN' THEN 'photochromic'
        WHEN 'WHITE' THEN 'tint'
        WHEN 'BLUE_CUT' THEN 'filter'
        ELSE 'coating'
    END,
    is_selectable = true
WHERE code IN ('PHOTOGRAY', 'PHOTOBRUN', 'WHITE', 'BLUE_CUT', 'HMC_BLUE', 'HMC_GREEN')
;
INSERT INTO public.treatment (code, label, category, is_selectable)
VALUES
    ('HMC', 'HMC', 'coating', false),
    ('ASP', 'ASP', 'coating', false),
    ('SHMC', 'SHMC', 'coating', false)
ON CONFLICT (code) DO UPDATE
SET label = EXCLUDED.label,
    category = EXCLUDED.category,
    is_selectable = EXCLUDED.is_selectable
;
ALTER TABLE public.treatment
    ALTER COLUMN category SET DEFAULT 'coating',
    ALTER COLUMN category SET NOT NULL
;
ALTER TABLE public.treatment
    ADD CONSTRAINT treatment_category_check
        CHECK (category IN ('photochromic', 'tint', 'coating', 'filter', 'other'))
;
COMMENT ON COLUMN public.treatment.category IS
    'Dispatchable UI/filter category; combination names are represented by multiple treatment rows.'
;
COMMENT ON COLUMN public.treatment.is_selectable IS
    'False for internal stock-import components that are mapped from source data but not offered as standalone order options.'
;
CREATE TABLE IF NOT EXISTS public.stock_treatment_import_map (
    source_label text PRIMARY KEY,
    source_row_count integer NOT NULL CHECK (source_row_count >= 0),
    notes text
)
;
CREATE TABLE IF NOT EXISTS public.stock_treatment_import_map_components (
    source_label text NOT NULL
        REFERENCES public.stock_treatment_import_map (source_label) ON DELETE CASCADE,
    treatment_id integer NOT NULL
        REFERENCES public.treatment (treatment_id) ON DELETE RESTRICT,
    PRIMARY KEY (source_label, treatment_id)
)
;
ALTER TABLE public.stock_treatment_import_map ENABLE ROW LEVEL SECURITY
;
ALTER TABLE public.stock_treatment_import_map_components ENABLE ROW LEVEL SECURITY
;
COMMENT ON TABLE public.stock_treatment_import_map IS
    'Exact raw treatment strings and known row counts from realdata.csv; raw labels remain intact for audit.'
;
COMMENT ON TABLE public.stock_treatment_import_map_components IS
    'Normalized component treatments for each raw imported treatment combination.'
;
INSERT INTO public.stock_treatment_import_map (source_label, source_row_count, notes)
VALUES
    ('PHOTOGRAYS BLUE CUT HMC', 653, 'Three dispatched components.'),
    ('PHOTOGRAYS HMC GREEN', 622, 'Three dispatched components.'),
    ('BLANC BLUECUT HMC', 39, 'Three dispatched components.'),
    ('BLUE CUT ASP SHMC LENS', 34, 'LENS is retained in source_label as a raw descriptor, not a catalog treatment.'),
    ('BLANC HMC GREEN', 2, 'Three dispatched components.')
ON CONFLICT (source_label) DO UPDATE
SET source_row_count = EXCLUDED.source_row_count,
    notes = EXCLUDED.notes
;
INSERT INTO public.stock_treatment_import_map_components (source_label, treatment_id)
SELECT mapping.source_label, treatment.treatment_id
FROM (
    VALUES
        ('PHOTOGRAYS BLUE CUT HMC', 'PHOTOGRAY'),
        ('PHOTOGRAYS BLUE CUT HMC', 'BLUE_CUT'),
        ('PHOTOGRAYS BLUE CUT HMC', 'HMC'),
        ('PHOTOGRAYS HMC GREEN', 'PHOTOGRAY'),
        ('PHOTOGRAYS HMC GREEN', 'HMC'),
        ('PHOTOGRAYS HMC GREEN', 'HMC_GREEN'),
        ('BLANC BLUECUT HMC', 'WHITE'),
        ('BLANC BLUECUT HMC', 'BLUE_CUT'),
        ('BLANC BLUECUT HMC', 'HMC'),
        ('BLUE CUT ASP SHMC LENS', 'BLUE_CUT'),
        ('BLUE CUT ASP SHMC LENS', 'ASP'),
        ('BLUE CUT ASP SHMC LENS', 'SHMC'),
        ('BLANC HMC GREEN', 'WHITE'),
        ('BLANC HMC GREEN', 'HMC'),
        ('BLANC HMC GREEN', 'HMC_GREEN')
) AS mapping(source_label, treatment_code)
JOIN public.treatment AS treatment
  ON treatment.code = mapping.treatment_code
ON CONFLICT (source_label, treatment_id) DO NOTHING
;
DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.stock_treatment_import_map AS source
        LEFT JOIN public.stock_treatment_import_map_components AS component
          ON component.source_label = source.source_label
        GROUP BY source.source_label
        HAVING count(component.treatment_id) <> 3
    ) THEN
        RAISE EXCEPTION 'A known raw stock treatment has no normalized components.';
    END IF;
END;
$$
;
ALTER TABLE public.lens_product
    ALTER COLUMN quantity SET DEFAULT 0,
    ALTER COLUMN sphere TYPE numeric(5, 2),
    ALTER COLUMN cylinder TYPE numeric(5, 2),
    DROP CONSTRAINT IF EXISTS lens_product_optical_fields_check,
    DROP CONSTRAINT IF EXISTS lens_product_axis_range_check,
    DROP CONSTRAINT IF EXISTS lens_product_type_design_addition_check,
    DROP CONSTRAINT IF EXISTS lens_product_addition_consistency_check
;
ALTER TABLE public.lens_product
    ADD CONSTRAINT lens_product_axis_range_check
        CHECK (
            axis IS NULL
            OR (axis BETWEEN 0 AND 180 AND axis = trunc(axis))
        ),
    ADD CONSTRAINT lens_product_optical_fields_check
        CHECK (sphere IS NOT NULL),
    ADD CONSTRAINT lens_product_type_design_addition_check
        CHECK (
            CASE type_of_lens
                WHEN 'PROGRESSIF' THEN
                    lens_design IN (
                        'OPTOCALC 4.0',
                        'D SERIES 2ème GAMME',
                        'M SERIES MO 13'
                    )
                    AND (cylinder IS NULL OR cylinder = 0)
                    AND axis IS NULL
                    AND addition IS NOT NULL
                    AND addition > 0
                ELSE lens_design IS NULL
            END
        ),
    ADD CONSTRAINT lens_product_addition_consistency_check
        CHECK (
            (type_of_lens = 'PROGRESSIF' AND addition IS NOT NULL)
            OR (type_of_lens = 'BIFOCAUX' AND addition IS NOT NULL)
            OR (
                type_of_lens NOT IN ('PROGRESSIF', 'BIFOCAUX')
                AND addition IS NULL
            )
        )
;
COMMENT ON CONSTRAINT lens_product_optical_fields_check ON public.lens_product IS
    'Stock sphere is required; cylinder and axis may be NULL because warehouse stock does not include prescription axis.'
;
COMMENT ON CONSTRAINT lens_product_axis_range_check ON public.lens_product IS
    'When stock axis is supplied it is an integer from 0 through 180; axis is not implied by cylinder.'
;
COMMENT ON CONSTRAINT lens_product_addition_consistency_check ON public.lens_product IS
    'Enforces the realdata unifocal/progressive ADD rule while retaining existing bifocal catalog entries.'
;
COMMENT ON CONSTRAINT order_prescriptions_axis_consistency_check ON public.order_prescriptions IS
    'Orders require an axis for a non-zero cylinder; stock products intentionally allow axis to be absent.'
;
DO $$
DECLARE
    v_create_product_definition text;
    v_submit_order_definition text;
    v_old_axis_validation constant text := $old_axis$
    IF p_cylinder = 0 AND p_axis IS NOT NULL THEN
        RAISE EXCEPTION 'Un cylindre nul ne doit pas avoir d’axe.';
    END IF;

    IF p_cylinder <> 0 AND (
        p_axis IS NULL OR p_axis < 0 OR p_axis > 180 OR p_axis <> trunc(p_axis)
    ) THEN
        RAISE EXCEPTION 'Un cylindre non nul exige un axe entier entre 0 et 180.';
    END IF;
$old_axis$;
    v_new_axis_validation constant text := $new_axis$
    IF p_cylinder = 0 AND p_axis IS NOT NULL THEN
        RAISE EXCEPTION 'Un cylindre nul ne doit pas avoir d’axe.';
    END IF;

    IF p_axis IS NOT NULL AND (
        p_axis < 0 OR p_axis > 180 OR p_axis <> trunc(p_axis)
    ) THEN
        RAISE EXCEPTION 'L’axe fourni doit être un entier entre 0 et 180.';
    END IF;
$new_axis$;
BEGIN
    SELECT pg_catalog.pg_get_functiondef(
        'public.create_lens_product(uuid,text,numeric,text,integer,numeric,numeric,integer[],text,numeric,numeric)'::regprocedure
    )
    INTO v_create_product_definition;

    IF v_create_product_definition IS NULL THEN
        RAISE EXCEPTION 'public.create_lens_product was not found.';
    END IF;

    IF pg_catalog.strpos(v_create_product_definition, v_old_axis_validation) > 0 THEN
        v_create_product_definition := pg_catalog.replace(
            v_create_product_definition,
            v_old_axis_validation,
            v_new_axis_validation
        );
    ELSIF pg_catalog.strpos(v_create_product_definition, v_new_axis_validation) = 0 THEN
        RAISE EXCEPTION 'Expected stock axis validation in public.create_lens_product was not found.';
    END IF;
    EXECUTE v_create_product_definition;

    SELECT pg_catalog.pg_get_functiondef(
        'private._submit_order(text,text,text,numeric,jsonb,text,text,numeric,text[],integer,boolean)'::regprocedure
    )
    INTO v_submit_order_definition;

    IF v_submit_order_definition IS NULL THEN
        RAISE EXCEPTION 'private._submit_order was not found.';
    END IF;

    IF pg_catalog.strpos(v_submit_order_definition, 'AND lp.axis = v_axis') > 0 THEN
        v_submit_order_definition := pg_catalog.replace(
            v_submit_order_definition,
            'AND lp.axis = v_axis',
            'AND (lp.axis IS NULL OR lp.axis = v_axis)'
        );
    ELSIF pg_catalog.strpos(
        v_submit_order_definition,
        'AND lp.axis IS NOT DISTINCT FROM v_axis'
    ) > 0 THEN
        v_submit_order_definition := pg_catalog.replace(
            v_submit_order_definition,
            'AND lp.axis IS NOT DISTINCT FROM v_axis',
            'AND (lp.axis IS NULL OR lp.axis = v_axis)'
        );
    ELSIF pg_catalog.strpos(
        v_submit_order_definition,
        'AND (lp.axis IS NULL OR lp.axis = v_axis)'
    ) = 0 THEN
        RAISE EXCEPTION 'Expected stock axis lookup in private._submit_order was not found.';
    END IF;

    IF pg_catalog.strpos(
        v_submit_order_definition,
        'ORDER BY (lp.side_of_eye = v_side_of_eye) DESC, lp.quantity DESC, lp.id'
    ) > 0 THEN
        v_submit_order_definition := pg_catalog.replace(
            v_submit_order_definition,
            'ORDER BY (lp.side_of_eye = v_side_of_eye) DESC, lp.quantity DESC, lp.id',
            'ORDER BY (lp.side_of_eye = v_side_of_eye) DESC, (lp.axis = v_axis) DESC, lp.quantity DESC, lp.id'
        );
    ELSIF pg_catalog.strpos(
        v_submit_order_definition,
        'ORDER BY (lp.side_of_eye = v_side_of_eye) DESC, (lp.axis = v_axis) DESC, lp.quantity DESC, lp.id'
    ) = 0 THEN
        RAISE EXCEPTION 'Expected stock axis priority in private._submit_order was not found.';
    END IF;

    EXECUTE v_submit_order_definition;
END;
$$
;
COMMIT
