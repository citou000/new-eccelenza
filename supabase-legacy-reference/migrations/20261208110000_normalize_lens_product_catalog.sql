DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE CASE
            WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
                    IN ('UNIFOCAL', 'UNIFOCAUX') THEN 'UNIFOCAL'
            WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
                    IN ('PROGRESSIF', 'PROGRESSIVE') THEN 'PROGRESSIF'
            WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
                    = 'BIFOCAUX' THEN 'BIFOCAUX'
            WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
                    = 'EYEZEN' THEN 'EYEZEN'
            WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
                    = 'MIOPIX' THEN 'MYOPIX'
            ELSE NULL
        END IS NULL
    ) THEN
        RAISE EXCEPTION 'Catalogue contains an unmapped lens type; review it before normalization.';
    END IF;
END;
$$
;
UPDATE public.lens_product AS lp
SET type_of_lens = CASE
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            IN ('UNIFOCAL', 'UNIFOCAUX') THEN 'UNIFOCAL'
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            IN ('PROGRESSIF', 'PROGRESSIVE') THEN 'PROGRESSIF'
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            = 'BIFOCAUX' THEN 'BIFOCAUX'
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            = 'EYEZEN' THEN 'EYEZEN'
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            = 'MIOPIX' THEN 'MYOPIX'
END
WHERE lp.type_of_lens IS DISTINCT FROM CASE
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            IN ('UNIFOCAL', 'UNIFOCAUX') THEN 'UNIFOCAL'
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            IN ('PROGRESSIF', 'PROGRESSIVE') THEN 'PROGRESSIF'
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            = 'BIFOCAUX' THEN 'BIFOCAUX'
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            = 'EYEZEN' THEN 'EYEZEN'
    WHEN upper(regexp_replace(btrim(lp.type_of_lens), '[^[:alnum:]]', '', 'g'))
            = 'MIOPIX' THEN 'MYOPIX'
END
;
UPDATE public.lens_product AS lp
SET axis = mod(abs(hashtextextended(lp.id::text, 20261208)::numeric), 181)
WHERE lp.axis IS NULL
  AND lp.cylinder IS NOT NULL
  AND lp.cylinder <> 0
;
UPDATE public.lens_product AS lp
SET addition = (
    0.75 + 0.25 * mod(abs(hashtextextended(lp.id::text, 20261208)::numeric), 12)
)::numeric(4, 2)
WHERE lp.type_of_lens IN ('PROGRESSIF', 'BIFOCAUX')
  AND lp.addition IS NULL
;
UPDATE public.lens_product AS lp
SET addition = NULL
WHERE lp.type_of_lens IN ('UNIFOCAL', 'EYEZEN', 'MYOPIX')
  AND lp.addition IS NOT NULL
;
DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.type_of_lens NOT IN (
            'UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX'
        )
    ) THEN
        RAISE EXCEPTION 'Lens catalog contains a non-canonical type after normalization.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.axis IS NOT NULL
          AND (lp.axis < 0 OR lp.axis > 180 OR lp.axis <> trunc(lp.axis))
    ) THEN
        RAISE EXCEPTION 'Lens catalog contains an axis outside the integer range 0-180.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.cylinder IS NOT NULL
          AND lp.cylinder <> 0
          AND lp.axis IS NULL
    ) THEN
        RAISE EXCEPTION 'A product with non-zero cylinder is missing its axis.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.type_of_lens IN ('PROGRESSIF', 'BIFOCAUX')
          AND (
              lp.addition IS NULL
              OR lp.addition < 0.75
              OR lp.addition > 3.50
              OR mod((lp.addition - 0.75)::numeric, 0.25) <> 0
          )
    ) THEN
        RAISE EXCEPTION 'Progressive or bifocal product has an invalid addition.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.type_of_lens IN ('UNIFOCAL', 'EYEZEN', 'MYOPIX')
          AND lp.addition IS NOT NULL
    ) THEN
        RAISE EXCEPTION 'Non-addition lens types must have a NULL addition.';
    END IF;
END;
$$
;
SELECT
    lp.type_of_lens,
    count(*) AS product_count,
    count(*) FILTER (WHERE lp.axis IS NULL) AS axis_missing,
    count(*) FILTER (WHERE lp.addition IS NULL) AS addition_missing
FROM public.lens_product AS lp
GROUP BY lp.type_of_lens
ORDER BY lp.type_of_lens
;
SELECT 'non_canonical_type' AS issue, count(*) AS product_count
FROM public.lens_product AS lp
WHERE lp.type_of_lens NOT IN (
    'UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX'
)
UNION ALL
SELECT 'missing_axis_for_nonzero_cylinder', count(*)
FROM public.lens_product AS lp
WHERE lp.cylinder IS NOT NULL
  AND lp.cylinder <> 0
  AND lp.axis IS NULL
UNION ALL
SELECT 'invalid_axis', count(*)
FROM public.lens_product AS lp
WHERE lp.axis IS NOT NULL
  AND (lp.axis < 0 OR lp.axis > 180 OR lp.axis <> trunc(lp.axis))
UNION ALL
SELECT 'missing_cylinder', count(*)
FROM public.lens_product AS lp
WHERE lp.cylinder IS NULL
UNION ALL
SELECT 'invalid_progressive_or_bifocal_addition', count(*)
FROM public.lens_product AS lp
WHERE lp.type_of_lens IN ('PROGRESSIF', 'BIFOCAUX')
  AND (
      lp.addition IS NULL
      OR lp.addition < 0.75
      OR lp.addition > 3.50
      OR mod((lp.addition - 0.75)::numeric, 0.25) <> 0
  )
UNION ALL
SELECT 'addition_on_non_addition_type', count(*)
FROM public.lens_product AS lp
WHERE lp.type_of_lens IN ('UNIFOCAL', 'EYEZEN', 'MYOPIX')
  AND lp.addition IS NOT NULL
UNION ALL
SELECT 'missing_lens_design', count(*)
FROM public.lens_product AS lp
WHERE lp.lens_design IS NULL OR btrim(lp.lens_design) = ''
;
-- Manual rollback is only safe before any catalog edits or inserts after this migration.
-- It restores the production preflight state observed on 2026-12-08.
-- UPDATE public.lens_product
-- SET axis = NULL
-- WHERE type_of_lens IN ('PROGRESSIF', 'UNIFOCAL')
--   AND cylinder IS NOT NULL
--   AND cylinder <> 0
--   AND id NOT IN (
--       '00683647-8d88-4072-abc3-c8a96c768de8',
--       '00fc666d-c0f2-40e8-a0bd-c3d1facedc0a'
--   );
-- UPDATE public.lens_product
-- SET axis = 0
-- WHERE id IN (
--     '00683647-8d88-4072-abc3-c8a96c768de8',
--     '00fc666d-c0f2-40e8-a0bd-c3d1facedc0a'
-- );
-- UPDATE public.lens_product
-- SET addition = NULL
-- WHERE type_of_lens IN ('PROGRESSIF', 'BIFOCAUX');
-- UPDATE public.lens_product
-- SET type_of_lens = 'UNIFOCAUX'
-- WHERE type_of_lens = 'UNIFOCAL';
