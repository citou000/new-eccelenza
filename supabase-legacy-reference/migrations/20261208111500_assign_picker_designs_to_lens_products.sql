DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.lens_design IS NULL
          AND lp.type_of_lens NOT IN (
              'UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX'
          )
    ) THEN
        RAISE EXCEPTION 'Cannot assign a Picker design to an unsupported lens type.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.lens_design IS NULL
          AND lp.type_of_lens = 'UNIFOCAL'
          AND lp.refraction_index NOT IN (1.500, 1.560, 1.600, 1.670, 1.740)
    ) THEN
        RAISE EXCEPTION 'Cannot assign an Ancor design for an unsupported refraction index.';
    END IF;
END;
$$
;
UPDATE public.lens_product AS lp
SET lens_design = CASE lp.type_of_lens
    WHEN 'PROGRESSIF' THEN
        (ARRAY[
            'NUCLEO_5D_NEAR',
            'NUCLEO_5D_FAR',
            'NUCLEO_5D_INT',
            'NUCLEO_5D_BALANCED',
            'NUCLEO_5D_DRIVE',
            'NUCLEO_5D_SPORT',
            'NUCLEO_5D_PILOT',
            'NEXUS_4D_NEAR',
            'NEXUS_4D_INT',
            'NEXUS_4D_BALANCED',
            'NEXUS_4D_FAR',
            'DRIVE_ON',
            'TRION_3D_II',
            'SPORTIVE',
            'MATRIX_HD',
            'GENIUS',
            'VENTRO',
            'NOVUM_NG',
            'ECOVIEW'
        ])[1 + floor(random() * 19)::integer]
    WHEN 'UNIFOCAL' THEN
        CASE lp.refraction_index
            WHEN 1.500 THEN 'ANCOR_1_50'
            WHEN 1.560 THEN 'ANCOR_1_56'
            WHEN 1.600 THEN 'ANCOR_1_60'
            WHEN 1.670 THEN 'ANCOR_1_67'
            WHEN 1.740 THEN 'ANCOR_1_74'
        END
    WHEN 'BIFOCAUX' THEN
        (ARRAY['DUONOVA_17', 'CLARIDUO_42'])[1 + floor(random() * 2)::integer]
    WHEN 'EYEZEN' THEN
        (ARRAY['LUMAZEN_08', 'VELAZEN_23'])[1 + floor(random() * 2)::integer]
    WHEN 'MYOPIX' THEN
        (ARRAY['MYONEX_31', 'ARCAMYO_06'])[1 + floor(random() * 2)::integer]
END
WHERE lp.lens_design IS NULL
;
DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.lens_design IS NULL
          AND lp.type_of_lens IN (
              'UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX'
          )
    ) THEN
        RAISE EXCEPTION 'A canonical lens product is still missing its Picker design.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.type_of_lens = 'UNIFOCAL'
          AND lp.lens_design IS DISTINCT FROM CASE lp.refraction_index
              WHEN 1.500 THEN 'ANCOR_1_50'
              WHEN 1.560 THEN 'ANCOR_1_56'
              WHEN 1.600 THEN 'ANCOR_1_60'
              WHEN 1.670 THEN 'ANCOR_1_67'
              WHEN 1.740 THEN 'ANCOR_1_74'
          END
    ) THEN
        RAISE EXCEPTION 'A unifocal product design does not match its refraction index.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.type_of_lens = 'PROGRESSIF'
          AND lp.lens_design NOT IN (
              'NUCLEO_5D_NEAR', 'NUCLEO_5D_FAR', 'NUCLEO_5D_INT',
              'NUCLEO_5D_BALANCED', 'NUCLEO_5D_DRIVE', 'NUCLEO_5D_SPORT',
              'NUCLEO_5D_PILOT', 'NEXUS_4D_NEAR', 'NEXUS_4D_INT',
              'NEXUS_4D_BALANCED', 'NEXUS_4D_FAR', 'DRIVE_ON',
              'TRION_3D_II', 'SPORTIVE', 'MATRIX_HD', 'GENIUS',
              'VENTRO', 'NOVUM_NG', 'ECOVIEW'
          )
    ) THEN
        RAISE EXCEPTION 'A progressive product has a design not present in the Picker.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.type_of_lens = 'BIFOCAUX'
          AND lp.lens_design NOT IN ('DUONOVA_17', 'CLARIDUO_42')
    ) THEN
        RAISE EXCEPTION 'A bifocal product has a design not present in the Picker.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.type_of_lens = 'EYEZEN'
          AND lp.lens_design NOT IN ('LUMAZEN_08', 'VELAZEN_23')
    ) THEN
        RAISE EXCEPTION 'An EYEZEN product has a design not present in the Picker.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.lens_product AS lp
        WHERE lp.type_of_lens = 'MYOPIX'
          AND lp.lens_design NOT IN ('MYONEX_31', 'ARCAMYO_06')
    ) THEN
        RAISE EXCEPTION 'A MYOPIX product has a design not present in the Picker.';
    END IF;
END;
$$
;
SELECT
    lp.type_of_lens,
    lp.lens_design,
    count(*) AS product_count
FROM public.lens_product AS lp
GROUP BY lp.type_of_lens, lp.lens_design
ORDER BY lp.type_of_lens, lp.lens_design
;
-- Manual rollback is only safe before catalog designs are edited or new rows are inserted.
-- UPDATE public.lens_product
-- SET lens_design = NULL
-- WHERE type_of_lens = 'PROGRESSIF'
--   AND lens_design IN (
--       'NUCLEO_5D_NEAR', 'NUCLEO_5D_FAR', 'NUCLEO_5D_INT',
--       'NUCLEO_5D_BALANCED', 'NUCLEO_5D_DRIVE', 'NUCLEO_5D_SPORT',
--       'NUCLEO_5D_PILOT', 'NEXUS_4D_NEAR', 'NEXUS_4D_INT',
--       'NEXUS_4D_BALANCED', 'NEXUS_4D_FAR', 'DRIVE_ON',
--       'TRION_3D_II', 'SPORTIVE', 'MATRIX_HD', 'GENIUS',
--       'VENTRO', 'NOVUM_NG', 'ECOVIEW'
--   );
-- UPDATE public.lens_product
-- SET lens_design = CASE refraction_index
--     WHEN 1.500 THEN NULL
--     WHEN 1.560 THEN NULL
--     WHEN 1.600 THEN NULL
--     WHEN 1.670 THEN NULL
--     WHEN 1.740 THEN NULL
-- END
-- WHERE type_of_lens = 'UNIFOCAL'
--   AND lens_design IN (
--       'ANCOR_1_50', 'ANCOR_1_56', 'ANCOR_1_60', 'ANCOR_1_67', 'ANCOR_1_74'
--   );
