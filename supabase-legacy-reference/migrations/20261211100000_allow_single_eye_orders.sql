BEGIN
;
DO $$
DECLARE
    v_function_definition text;
    v_old_validation constant text := $old$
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
    v_new_validation constant text := $new$
    IF jsonb_array_length(p_prescriptions) NOT IN (1, 2)
        OR (
            SELECT count(DISTINCT upper(btrim(COALESCE(p.value->>'side_of_eye', ''))))
            FROM jsonb_array_elements(p_prescriptions) AS p(value)
        ) <> jsonb_array_length(p_prescriptions) THEN
        RAISE EXCEPTION 'Une ou deux prescriptions avec des côtés distincts sont obligatoires.';
    END IF;
$new$;
BEGIN
    SELECT pg_get_functiondef(
        'private._submit_order(text,text,text,numeric,jsonb,text,text,numeric,text[],integer,boolean)'::regprocedure
    )
    INTO v_function_definition;

    IF v_function_definition IS NULL
        OR position(v_old_validation IN v_function_definition) = 0 THEN
        RAISE EXCEPTION 'La validation attendue de private._submit_order est introuvable; migration annulée.';
    END IF;

    EXECUTE replace(v_function_definition, v_old_validation, v_new_validation);
END;
$$
;
COMMIT
