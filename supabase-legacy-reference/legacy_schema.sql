


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "private";


ALTER SCHEMA "private" OWNER TO "postgres";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE EXTENSION IF NOT EXISTS "hypopg" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "index_advisor" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "pg_stat_statements" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "pgcrypto" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "supabase_vault" WITH SCHEMA "vault";






CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA "extensions";






CREATE OR REPLACE FUNCTION "private"."_submit_order"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer, "p_is_backorder" boolean) RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_organization_id uuid;
    v_membership_count integer;
    v_order public.orders%ROWTYPE;
    v_item jsonb;
    v_side_of_eye text;
    v_refraction_index_label text;
    v_sphere numeric;
    v_cylinder numeric;
    v_axis numeric;
    v_addition numeric;
    v_lens_product_id uuid;
    v_available_quantity integer;
    v_allocations jsonb := '[]'::jsonb;
    v_missing_eyes text[] := ARRAY[]::text[];
    v_allocation record;
    v_movement_id uuid;
    v_movement_ids uuid[] := ARRAY[]::uuid[];
    v_linked_movement_count integer;
    v_is_backorder boolean := p_is_backorder;
    v_is_cylindrical_progressive boolean := false;
    v_created_at timestamptz;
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

    IF p_lens_type = 'PROGRESSIF' THEN
        IF p_lens_design IS NULL
            OR p_lens_design NOT IN ('OPTOCALC 4.0', 'D SERIES 2ème GAMME', 'M SERIES MO 13') THEN
            RAISE EXCEPTION 'Le design du verre progressif est invalide.';
        END IF;
    ELSIF p_lens_design IS NOT NULL THEN
        RAISE EXCEPTION 'Les verres non progressifs ne possèdent pas de design.';
    END IF;

    IF p_refraction_index IS NULL
        OR p_refraction_index NOT IN (1.500, 1.560, 1.590, 1.600, 1.670, 1.740) THEN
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

    IF p_treatments IS NULL
        OR cardinality(p_treatments) = 0
        OR cardinality(p_treatments) <> cardinality(ARRAY(
            SELECT DISTINCT requested.value
            FROM unnest(p_treatments) AS requested(value)
        )) THEN
        RAISE EXCEPTION 'Sélectionnez des traitements valides sans doublon.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM unnest(p_treatments) AS requested(value)
        WHERE NOT EXISTS (
            SELECT 1
            FROM public.treatment AS treatment
            WHERE treatment.code = requested.value
        )
    ) THEN
        RAISE EXCEPTION 'Un ou plusieurs codes de traitement sont inconnus.';
    END IF;

    IF p_prescriptions IS NULL OR jsonb_typeof(p_prescriptions) <> 'array' THEN
        RAISE EXCEPTION 'Les prescriptions doivent être fournies sous forme de tableau.';
    END IF;

    IF jsonb_array_length(p_prescriptions) NOT IN (1, 2)
        OR (
            SELECT count(DISTINCT upper(btrim(COALESCE(p.value->>'side_of_eye', ''))))
            FROM jsonb_array_elements(p_prescriptions) AS p(value)
        ) <> jsonb_array_length(p_prescriptions) THEN
        RAISE EXCEPTION 'Une ou deux prescriptions avec des côtés distincts sont obligatoires.';
    END IF;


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

    FOR v_item IN SELECT p.value FROM jsonb_array_elements(p_prescriptions) AS p(value)
    LOOP
        v_side_of_eye := upper(btrim(COALESCE(v_item->>'side_of_eye', '')));
        v_sphere := NULLIF(replace(btrim(COALESCE(v_item->>'sphere', '')), ',', '.'), '')::numeric;
        v_cylinder := NULLIF(replace(btrim(COALESCE(v_item->>'cylinder', '')), ',', '.'), '')::numeric;
        v_axis := NULLIF(replace(btrim(COALESCE(v_item->>'axis', '')), ',', '.'), '')::numeric;
        v_addition := COALESCE(
            NULLIF(replace(btrim(COALESCE(v_item->>'addition', '')), ',', '.'), '')::numeric,
            0
        );

        IF v_side_of_eye NOT IN ('RIGHT', 'LEFT')
            OR v_sphere IS NULL
            OR v_cylinder IS NULL
            OR v_addition < 0 THEN
            RAISE EXCEPTION 'Sphère, cylindre, addition ou côté invalide.';
        END IF;

        IF v_cylinder = 0 AND v_axis IS NOT NULL THEN
            RAISE EXCEPTION 'Un cylindre nul ne doit pas avoir d’axe.';
        END IF;

        IF v_cylinder <> 0 AND (
            v_axis IS NULL OR v_axis < 0 OR v_axis > 180 OR v_axis <> trunc(v_axis)
        ) THEN
            RAISE EXCEPTION 'Un cylindre non nul exige un axe entier entre 0 et 180.';
        END IF;

        IF p_lens_type = 'PROGRESSIF' AND v_addition <= 0 THEN
            RAISE EXCEPTION 'L’addition d’une prescription progressive doit être positive.';
        END IF;

        IF p_lens_type = 'PROGRESSIF' AND v_cylinder <> 0 THEN
            v_is_backorder := true;
            v_is_cylindrical_progressive := true;
        END IF;
    END LOOP;

    IF NOT v_is_backorder THEN
        FOR v_item IN
            SELECT p.value
            FROM jsonb_array_elements(p_prescriptions) AS p(value)
            ORDER BY upper(p.value->>'side_of_eye')
        LOOP
            v_side_of_eye := upper(btrim(v_item->>'side_of_eye'));
            v_sphere := replace(btrim(v_item->>'sphere'), ',', '.')::numeric;
            v_cylinder := replace(btrim(v_item->>'cylinder'), ',', '.')::numeric;
            v_axis := NULLIF(replace(btrim(COALESCE(v_item->>'axis', '')), ',', '.'), '')::numeric;
            v_addition := COALESCE(
                NULLIF(replace(btrim(COALESCE(v_item->>'addition', '')), ',', '.'), '')::numeric,
                0
            );

            SELECT lp.id, lp.quantity
            INTO v_lens_product_id, v_available_quantity
            FROM public.lens_product AS lp
            WHERE lp.organization_id = v_organization_id
              AND lp.type_of_lens = p_lens_type
              -- Order design is retained on orders but stock has no design dimension.
              AND lp.refraction_index = p_refraction_index
              AND COALESCE(lp.refraction_index_label, CASE lp.refraction_index
                    WHEN 1.500 THEN '1.50'
                    WHEN 1.560 THEN '1.56'
                    WHEN 1.590 THEN 'Polycarbonate 1.59'
                    WHEN 1.600 THEN '1.60'
                    WHEN 1.670 THEN '1.67'
                    WHEN 1.740 THEN '1.74'
                  END) = v_refraction_index_label
              AND lp.side_of_eye = CASE
                    WHEN p_lens_type IN ('UNIFOCAL', 'EYEZEN', 'MYOPIX') THEN 'UNIVERSAL'
                    ELSE v_side_of_eye
                  END
              AND lp.sphere = v_sphere
              AND lp.cylinder = v_cylinder
              AND (lp.axis IS NULL OR lp.axis = v_axis)
              AND lp.addition IS NOT DISTINCT FROM CASE
                    WHEN p_lens_type IN ('PROGRESSIF', 'BIFOCAUX') THEN v_addition
                    ELSE NULL
                  END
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
                          AND treatment.code = requested.value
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
                            WHERE treatment.code = requested.value
                      )
                  )
            ORDER BY (lp.side_of_eye = v_side_of_eye) DESC, (lp.axis = v_axis) DESC, lp.quantity DESC, lp.id
            LIMIT 1
            FOR UPDATE OF lp;

            IF NOT FOUND THEN
                v_missing_eyes := array_append(v_missing_eyes, v_side_of_eye);
            ELSE
                v_allocations := v_allocations || jsonb_build_array(
                    jsonb_build_object('lens_product_id', v_lens_product_id, 'quantity', p_quantity)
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
                quantity,
                reason
            )
            VALUES (
                v_organization_id,
                v_allocation.lens_product_id,
                (SELECT profile.id FROM public.profiles AS profile WHERE profile.id = v_user_id),
                'OUT',
                v_allocation.quantity,
                'mobile_app_order'
            )
            RETURNING id INTO v_movement_id;

            v_movement_ids := array_append(v_movement_ids, v_movement_id);
        END LOOP;
    END IF;

    v_created_at := clock_timestamp();
    INSERT INTO public.orders (
        organization_id,
        customer_name,
        customer_phone,
        reference,
        lens_type,
        lens_design,
        refraction_index,
        refraction_index_label,
        mount_height,
        treatments,
        quantity,
        status,
        is_backorder,
        created_at,
        expected_delivery_at
    )
    VALUES (
        v_organization_id,
        btrim(p_customer_name),
        NULLIF(btrim(COALESCE(p_customer_phone, '')), ''),
        NULLIF(btrim(COALESCE(p_reference, '')), ''),
        p_lens_type,
        p_lens_design,
        p_refraction_index,
        v_refraction_index_label,
        p_mount_height,
        p_treatments,
        p_quantity,
        'pending',
        v_is_backorder,
        v_created_at,
        CASE
            WHEN NOT v_is_backorder THEN NULL
            WHEN v_is_cylindrical_progressive THEN v_created_at + interval '12 days'
            ELSE v_created_at + interval '14 days'
        END
    )
    RETURNING * INTO v_order;

    IF cardinality(v_movement_ids) > 0 THEN
        UPDATE public.stock_movements
        SET order_id = v_order.id
        WHERE id = ANY(v_movement_ids);

        GET DIAGNOSTICS v_linked_movement_count = ROW_COUNT;
        IF v_linked_movement_count <> cardinality(v_movement_ids) THEN
            RAISE EXCEPTION 'Impossible de rattacher les mouvements à la commande.';
        END IF;
    END IF;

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
        NULLIF(replace(btrim(COALESCE(prescription.value->>'axis', '')), ',', '.'), '')::numeric,
        COALESCE(
            NULLIF(replace(btrim(COALESCE(prescription.value->>'addition', '')), ',', '.'), '')::numeric,
            0
        )
    FROM jsonb_array_elements(p_prescriptions) AS prescription(value)
    ORDER BY upper(prescription.value->>'side_of_eye');

    RETURN jsonb_build_object(
        'success', true,
        'available', NOT v_is_backorder,
        'is_backorder', v_is_backorder,
        'expected_delivery_at', v_order.expected_delivery_at,
        'expected_wait_days_min', CASE
            WHEN v_is_cylindrical_progressive THEN 10
            WHEN v_is_backorder THEN 14
            ELSE NULL
        END,
        'expected_wait_days_max', CASE
            WHEN v_is_cylindrical_progressive THEN 12
            WHEN v_is_backorder THEN 14
            ELSE NULL
        END,
        'expected_wait_days', CASE
            WHEN v_is_cylindrical_progressive THEN 12
            WHEN v_is_backorder THEN 14
            ELSE NULL
        END,
        'order_id', v_order.id
    );
END;
$$;


ALTER FUNCTION "private"."_submit_order"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer, "p_is_backorder" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."_submit_order_with_refraction_index_label"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer, "p_is_backorder" boolean) RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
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
$$;


ALTER FUNCTION "private"."_submit_order_with_refraction_index_label"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer, "p_is_backorder" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."ensure_order_stock_movement_trace"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.stock_movements AS movement
        WHERE movement.order_id = NEW.id
    ) THEN
        INSERT INTO public.stock_movements (
            organization_id,
            lens_product_id,
            movement_type,
            quantity,
            created_by,
            created_at,
            order_id,
            reason,
            quantity_change,
            is_backorder
        )
        VALUES (
            NEW.organization_id,
            NULL,
            CASE WHEN NEW.is_backorder THEN 'BACKORDER' ELSE 'ORDER' END,
            GREATEST(COALESCE(NEW.quantity, 1), 1),
            (
                SELECT profile.id
                FROM public.profiles AS profile
                WHERE profile.id = (SELECT auth.uid())
            ),
            COALESCE(NEW.created_at, pg_catalog.now()),
            NEW.id,
            'commande via l''application mobile',
            0,
            NEW.is_backorder
        );
    END IF;

    RETURN NULL;
END;
$$;


ALTER FUNCTION "private"."ensure_order_stock_movement_trace"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."fill_legacy_stock_movement_metadata"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
BEGIN
    IF NEW.reason IS NULL OR btrim(NEW.reason) = '' THEN
        NEW.reason := CASE
            WHEN NEW.movement_type = 'OUT' AND NEW.order_id IS NOT NULL
                THEN 'mobile_app_order'
            WHEN NEW.movement_type = 'IN' THEN 'initial_stock_entry'
            WHEN NEW.movement_type = 'OUT' THEN 'legacy_stock_out'
            WHEN NEW.movement_type = 'ADJUSTMENT' THEN 'legacy_manual_adjustment'
            ELSE 'legacy_reason_unspecified'
        END;
    END IF;

    IF NEW.quantity_change IS NULL THEN
        NEW.quantity_change := CASE NEW.movement_type
            WHEN 'IN' THEN abs(NEW.quantity)
            WHEN 'OUT' THEN -abs(NEW.quantity)
            WHEN 'ADJUSTMENT' THEN NEW.quantity
            ELSE NEW.quantity
        END;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION "private"."fill_legacy_stock_movement_metadata"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."guard_order_processing_update"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
BEGIN
  NEW.updated_at := pg_catalog.clock_timestamp();

  IF TG_OP = 'INSERT' THEN
    IF NEW.status IS DISTINCT FROM 'pending'
      OR NEW.processing_started_at IS NOT NULL
      OR NEW.processing_started_by IS NOT NULL THEN
      RAISE EXCEPTION 'Orders must be created in the pending state.'
        USING ERRCODE = '42501';
    END IF;

    RETURN NEW;
  END IF;

  IF NEW.processing_started_at IS DISTINCT FROM OLD.processing_started_at
    OR NEW.processing_started_by IS DISTINCT FROM OLD.processing_started_by THEN
    IF pg_catalog.current_setting('eccelenza.start_order_processing', true) IS DISTINCT FROM 'on' THEN
      RAISE EXCEPTION 'Processing audit fields may only be set through the authorized RPC.'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF OLD.status = 'pending' AND NEW.status = 'processing' THEN
      IF pg_catalog.current_setting('eccelenza.start_order_processing', true) IS DISTINCT FROM 'on'
        OR NEW.processing_started_at IS NULL
        OR NEW.processing_started_by IS DISTINCT FROM auth.uid() THEN
        RAISE EXCEPTION 'Order processing must be started through the authorized RPC.'
          USING ERRCODE = '42501';
      END IF;
    ELSIF OLD.status = 'pending' AND NEW.status = 'cancelled' THEN
      NULL;
    ELSIF OLD.status = 'processing' AND NEW.status IN ('delivered', 'cancelled') THEN
      NULL;
    ELSE
      RAISE EXCEPTION 'Invalid order status transition: % to %.', OLD.status, NEW.status
        USING ERRCODE = '23514';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;


ALTER FUNCTION "private"."guard_order_processing_update"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."normalize_order_stock_movement"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
DECLARE
    v_order_organization_id uuid;
    v_order_is_backorder boolean;
BEGIN
    IF NEW.order_id IS NULL THEN
        NEW.is_backorder := false;
        RETURN NEW;
    END IF;

    SELECT order_row.organization_id, order_row.is_backorder
    INTO v_order_organization_id, v_order_is_backorder
    FROM public.orders AS order_row
    WHERE order_row.id = NEW.order_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La commande liée au mouvement est introuvable.';
    END IF;

    IF NEW.organization_id IS DISTINCT FROM v_order_organization_id THEN
        RAISE EXCEPTION 'Le mouvement et la commande doivent appartenir à la même organisation.';
    END IF;

    NEW.is_backorder := v_order_is_backorder;
    NEW.reason := 'commande via l''application mobile';
    RETURN NEW;
END;
$$;


ALTER FUNCTION "private"."normalize_order_stock_movement"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."set_clients_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
BEGIN
    NEW.updated_at := pg_catalog.now();
    RETURN NEW;
END;
$$;


ALTER FUNCTION "private"."set_clients_updated_at"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."complete_order_delivery"("p_order_id" "uuid") RETURNS TABLE("result" "text", "order_id" "uuid", "status" "text", "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_organization_id uuid;
  v_current_status text;
  v_member_role text;
  v_updated_at timestamptz;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN QUERY
    SELECT 'unauthenticated'::text, p_order_id, NULL::text, NULL::timestamptz;
    RETURN;
  END IF;

  SELECT o.organization_id, o.status
  INTO v_organization_id, v_current_status
  FROM public.orders AS o
  WHERE o.id = p_order_id;

  IF NOT FOUND THEN
    RETURN QUERY
    SELECT 'not_found'::text, p_order_id, NULL::text, NULL::timestamptz;
    RETURN;
  END IF;

  SELECT m.role
  INTO v_member_role
  FROM public.members AS m
  WHERE m.user_id = v_user_id
    AND m.organization_id = v_organization_id;

  IF NOT FOUND THEN
    RETURN QUERY
    SELECT 'not_found'::text, p_order_id, NULL::text, NULL::timestamptz;
    RETURN;
  END IF;

  IF v_member_role NOT IN ('owner', 'manager', 'employee') THEN
    RETURN QUERY
    SELECT 'unauthorized'::text, p_order_id, v_current_status, NULL::timestamptz;
    RETURN;
  END IF;

  IF v_current_status IS DISTINCT FROM 'processing' THEN
    RETURN QUERY
    SELECT 'invalid_status'::text, p_order_id, v_current_status, NULL::timestamptz;
    RETURN;
  END IF;

  UPDATE public.orders AS o
  SET status = 'delivered'
  WHERE o.id = p_order_id
    AND o.organization_id = v_organization_id
    AND o.status = 'processing'
  RETURNING o.updated_at
  INTO v_updated_at;

  IF FOUND THEN
    RETURN QUERY
    SELECT 'success'::text, p_order_id, 'delivered'::text, v_updated_at;
    RETURN;
  END IF;

  RETURN QUERY
  SELECT 'invalid_status'::text, p_order_id, NULL::text, NULL::timestamptz;
END;
$$;


ALTER FUNCTION "public"."complete_order_delivery"("p_order_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_lens_product"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_lens_product_id uuid;
BEGIN
    IF v_user_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.members AS member
        WHERE member.user_id = v_user_id
          AND member.organization_id = p_organization_id
    ) THEN
        RAISE EXCEPTION 'Accès refusé à cette organisation.' USING ERRCODE = '42501';
    END IF;

    IF p_quantity IS NULL OR p_quantity < 0
        OR p_sphere IS NULL OR p_cylinder IS NULL
        OR (p_addition IS NOT NULL AND p_addition < 0)
        OR p_refraction_index IS NULL
        OR p_refraction_index NOT IN (1.500, 1.560, 1.590, 1.600, 1.670, 1.740)
        OR p_type_of_lens IS NULL
        OR p_type_of_lens NOT IN ('UNIFOCAL', 'BIFOCAUX', 'PROGRESSIF', 'EYEZEN', 'MYOPIX')
        OR p_side_of_eye IS NULL
        OR p_side_of_eye NOT IN ('RIGHT', 'LEFT', 'UNIVERSAL')
        OR p_treatment_ids IS NULL OR cardinality(p_treatment_ids) = 0 THEN
        RAISE EXCEPTION 'La spécification du verre est invalide.';
    END IF;

    IF p_cylinder = 0 AND p_axis IS NOT NULL THEN
        RAISE EXCEPTION 'Un cylindre nul ne doit pas avoir d’axe.';
    END IF;

    IF p_axis IS NOT NULL AND (
        p_axis < 0 OR p_axis > 180 OR p_axis <> trunc(p_axis)
    ) THEN
        RAISE EXCEPTION 'L’axe fourni doit être un entier entre 0 et 180.';
    END IF;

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

    IF EXISTS (
        SELECT 1 FROM unnest(p_treatment_ids) AS requested(treatment_id)
        WHERE NOT EXISTS (
            SELECT 1 FROM public.treatment AS treatment
            WHERE treatment.treatment_id = requested.treatment_id
        )
    ) THEN
        RAISE EXCEPTION 'Un ou plusieurs traitements sont inconnus.';
    END IF;

    INSERT INTO public.lens_product (
        organization_id,
        type_of_lens,
        refraction_index,
        refraction_index_label,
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
        p_refraction_index,
        CASE p_refraction_index
            WHEN 1.500 THEN '1.50'
            WHEN 1.560 THEN '1.56'
            WHEN 1.590 THEN 'Polycarbonate 1.59'
            WHEN 1.600 THEN '1.60'
            WHEN 1.670 THEN '1.67'
            WHEN 1.740 THEN '1.74'
        END,
        p_side_of_eye,
        p_quantity,
        p_sphere,
        p_cylinder,
        p_axis,
        p_addition
    )
    RETURNING id INTO v_lens_product_id;

    INSERT INTO public.lens_product_treatment (lens_id, treatment_id)
    SELECT v_lens_product_id, requested.treatment_id
    FROM (SELECT DISTINCT unnest(p_treatment_ids) AS treatment_id) AS requested;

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
            (SELECT profile.id FROM public.profiles AS profile WHERE profile.id = v_user_id),
            'IN',
            p_quantity
        );
    END IF;

    RETURN v_lens_product_id;
END;
$$;


ALTER FUNCTION "public"."create_lens_product"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) OWNER TO "postgres";


COMMENT ON FUNCTION "public"."create_lens_product"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) IS 'Creates stock without a lens-design dimension. p_lens_design is accepted for compatibility and, when supplied, validated but not stored.';



CREATE OR REPLACE FUNCTION "public"."create_lens_product_with_refraction_index_label"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) RETURNS "uuid"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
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
$$;


ALTER FUNCTION "public"."create_lens_product_with_refraction_index_label"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_organization"("org_name" "text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    AS $$
DECLARE
  new_org_id uuid;
  current_user_id uuid;
  user_full_name text;
  result json;
BEGIN
  -- 1. Récupérer l'ID de l'utilisateur actuellement connecté
  current_user_id := auth.uid();
  
  IF current_user_id IS NULL THEN
    RAISE EXCEPTION 'Utilisateur non authentifié.';
  END IF;

  -- 2. Récupérer le nom complet de l'utilisateur depuis auth.users
  SELECT 
    COALESCE(
      raw_user_meta_data->>'full_name', 
      raw_user_meta_data->>'name', 
      email, 
      'Owner'
    )
  INTO user_full_name
  FROM auth.users
  WHERE id = current_user_id;

  -- 3. Création de l'organisation
  INSERT INTO public.organizations (name)
  VALUES (org_name)
  RETURNING id INTO new_org_id;

  -- 4. Ajout dans la table "members" avec le rôle 'owner'
  INSERT INTO public.members (organization_id, user_id, role, full_name)
  VALUES (new_org_id, current_user_id, 'owner', user_full_name);

  -- 5. Construction du résultat
  SELECT json_build_object(
    'id', new_org_id,
    'name', org_name,
    'role', 'owner'
  ) INTO result;

  RETURN result;
END;
$$;


ALTER FUNCTION "public"."create_organization"("org_name" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_organization"("org_name" "text", "p_org_type" "text" DEFAULT 'client'::"text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_clean_name text := btrim(org_name);
  v_full_name text;
  v_org public.organizations%ROWTYPE;
BEGIN
  -- 1. Vérifier que l'appelant est authentifié
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Utilisateur non authentifié';
  END IF;

  -- 2. Valider le nom de l'organisation
  IF v_clean_name IS NULL OR char_length(v_clean_name) = 0 THEN
    RAISE EXCEPTION 'Le nom de l''organisation est obligatoire';
  END IF;

  -- 3. Valider le type d'organisation ('client' par défaut ou 'management')
  IF p_org_type NOT IN ('client', 'management') THEN
    RAISE EXCEPTION 'Type d''organisation invalide : %', p_org_type;
  END IF;

  -- 4. Récupérer le nom complet du profil s'il existe
  SELECT p.full_name
  INTO v_full_name
  FROM public.profiles p
  WHERE p.id = v_user_id;

  -- 5. Insérer l'organisation
  INSERT INTO public.organizations (name, org_type)
  VALUES (v_clean_name, p_org_type)
  RETURNING * INTO v_org;

  -- 6. Ajouter le créateur automatiquement en tant que propriétaire ('owner')
  INSERT INTO public.members (user_id, organization_id, role, full_name)
  VALUES (
    v_user_id,
    v_org.id,
    'owner',
    COALESCE(NULLIF(btrim(v_full_name), ''), 'Propriétaire')
  );

  RETURN row_to_json(v_org);
END;
$$;


ALTER FUNCTION "public"."create_organization"("org_name" "text", "p_org_type" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."handle_new_user"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_username text;
    v_full_name text;
    v_email_name text;
    v_organization_name text;
    v_organization_id uuid;
BEGIN
    v_username := NULLIF(btrim(NEW.raw_user_meta_data->>'username'), '');
    v_full_name := COALESCE(
        NULLIF(btrim(NEW.raw_user_meta_data->>'full_name'), ''),
        NULLIF(btrim(NEW.raw_user_meta_data->>'name'), ''),
        'Utilisateur'
    );
    v_email_name := NULLIF(split_part(COALESCE(NEW.email, ''), '@', 1), '');

    INSERT INTO public.profiles AS current_profile (id, full_name, username)
    VALUES (NEW.id, v_full_name, v_username)
    ON CONFLICT (id) DO UPDATE
    SET full_name = EXCLUDED.full_name,
        username = COALESCE(EXCLUDED.username, current_profile.username),
        updated_at = pg_catalog.clock_timestamp();

    BEGIN
        IF NOT EXISTS (
            SELECT 1
            FROM public.members AS member
            WHERE member.user_id = NEW.id
        ) THEN
            SELECT COALESCE(
                v_username,
                NULLIF(btrim(profile.username), ''),
                NULLIF(btrim(NEW.raw_user_meta_data->>'full_name'), ''),
                NULLIF(btrim(NEW.raw_user_meta_data->>'name'), ''),
                v_email_name,
                'Nouvelle organisation'
            )
            INTO v_organization_name
            FROM public.profiles AS profile
            WHERE profile.id = NEW.id;

            INSERT INTO public.organizations (name, org_type)
            VALUES (v_organization_name, 'client')
            RETURNING id INTO v_organization_id;

            INSERT INTO public.members (user_id, organization_id, role, full_name)
            VALUES (NEW.id, v_organization_id, 'owner', v_full_name)
            ON CONFLICT (user_id, organization_id) DO NOTHING;
        END IF;
    EXCEPTION
        WHEN OTHERS THEN
            RAISE WARNING 'Automatic organization setup failed for user %: %',
                NEW.id, SQLERRM;
    END;

    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."handle_new_user"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."join_organization_with_code"("invite_code" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
DECLARE
  v_invite RECORD;
  v_user_id UUID;
BEGIN
  -- Récupérer l'ID de l'utilisateur connecté
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Utilisateur non authentifié.';
  END IF;

  -- FOR UPDATE : Verrouille la ligne de l'invitation pour éviter que deux utilisateurs 
  -- n'utilisent le dernier jeton simultanément (Race Condition)
  SELECT * INTO v_invite
  FROM public.invitations
  WHERE code = UPPER(TRIM(invite_code))
  FOR UPDATE;

  -- 1. Vérifier si le code existe
  IF v_invite.id IS NULL THEN
    RAISE EXCEPTION 'Code d''invitation invalide.';
  END IF;

  -- 2. Vérifier l'expiration
  IF v_invite.expires_at < NOW() THEN
    RAISE EXCEPTION 'Ce code d''invitation a expiré.';
  END IF;

  -- 3. Vérifier le quota d'utilisations
  IF v_invite.uses_count >= v_invite.max_uses THEN
    RAISE EXCEPTION 'Ce code d''invitation a atteint sa limite d''utilisation.';
  END IF;

  -- 4. Vérifier l'appartenance existante
  IF EXISTS (
    SELECT 1 FROM public.members 
    WHERE user_id = v_user_id AND organization_id = v_invite.organization_id
  ) THEN
    RAISE EXCEPTION 'Vous êtes déjà membre de cette organisation.';
  END IF;

  -- Insérer dans la table members
  INSERT INTO public.members (user_id, organization_id, role, full_name)
  VALUES (
    v_user_id, 
    v_invite.organization_id, 
    v_invite.role, 
    COALESCE((SELECT raw_user_meta_data->>'full_name' FROM auth.users WHERE id = v_user_id), 'Membre')
  );

  -- Incrémenter le compteur
  UPDATE public.invitations
  SET uses_count = uses_count + 1
  WHERE id = v_invite.id;

  RETURN jsonb_build_object('success', true, 'organization_id', v_invite.organization_id);
END;
$$;


ALTER FUNCTION "public"."join_organization_with_code"("invite_code" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."place_backorder"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text" DEFAULT NULL::"text", "p_reference" "text" DEFAULT NULL::"text", "p_mount_height" numeric DEFAULT NULL::numeric, "p_treatments" "text"[] DEFAULT '{}'::"text"[], "p_quantity" integer DEFAULT 1) RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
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
$$;


ALTER FUNCTION "public"."place_backorder"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."place_backorder_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text" DEFAULT NULL::"text", "p_reference" "text" DEFAULT NULL::"text", "p_mount_height" numeric DEFAULT NULL::numeric, "p_treatments" "text"[] DEFAULT '{}'::"text"[], "p_quantity" integer DEFAULT 1) RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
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
$$;


ALTER FUNCTION "public"."place_backorder_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."place_order_if_available"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text" DEFAULT NULL::"text", "p_reference" "text" DEFAULT NULL::"text", "p_mount_height" numeric DEFAULT NULL::numeric, "p_treatments" "text"[] DEFAULT '{}'::"text"[], "p_quantity" integer DEFAULT 1) RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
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
$$;


ALTER FUNCTION "public"."place_order_if_available"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."place_order_if_available_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text" DEFAULT NULL::"text", "p_reference" "text" DEFAULT NULL::"text", "p_mount_height" numeric DEFAULT NULL::numeric, "p_treatments" "text"[] DEFAULT '{}'::"text"[], "p_quantity" integer DEFAULT 1) RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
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
$$;


ALTER FUNCTION "public"."place_order_if_available_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."process_stock_movement"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer) RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
    SELECT public.process_stock_movement_with_reason(
        p_organization_id,
        p_lens_product_id,
        p_movement_type,
        p_quantity,
        CASE p_movement_type
            WHEN 'IN' THEN 'legacy_manual_stock_in'
            WHEN 'OUT' THEN 'legacy_manual_destock'
            WHEN 'ADJUSTMENT' THEN 'legacy_manual_adjustment'
        END
    );
$$;


ALTER FUNCTION "public"."process_stock_movement"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."process_stock_movement_with_reason"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer, "p_reason" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_current_qty integer;
    v_new_qty integer;
    v_movement_quantity integer;
    v_quantity_change integer;
    v_clean_reason text := NULLIF(btrim(p_reason), '');
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Utilisateur non authentifié.' USING ERRCODE = '42501';
    END IF;

    IF p_organization_id IS NULL OR p_lens_product_id IS NULL THEN
        RAISE EXCEPTION 'Organisation et verre obligatoires.';
    END IF;

    IF p_movement_type IS NULL OR p_movement_type NOT IN ('IN', 'OUT', 'ADJUSTMENT') THEN
        RAISE EXCEPTION 'Type de mouvement invalide.';
    END IF;

    IF v_clean_reason IS NULL THEN
        RAISE EXCEPTION 'Le motif du mouvement est obligatoire.';
    END IF;

    IF p_quantity IS NULL THEN
        RAISE EXCEPTION 'La quantité est obligatoire.';
    END IF;

    IF p_movement_type IN ('IN', 'OUT') AND p_quantity <= 0 THEN
        RAISE EXCEPTION 'La quantité doit être supérieure à zéro.';
    END IF;

    IF p_movement_type = 'ADJUSTMENT' AND p_quantity < 0 THEN
        RAISE EXCEPTION 'Le stock constaté ne peut pas être négatif.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.members AS member
        WHERE member.user_id = v_user_id
          AND member.organization_id = p_organization_id
          AND member.role IN ('owner', 'manager')
    ) THEN
        RAISE EXCEPTION 'Accès refusé : rôle insuffisant ou appartenance inexistante.'
            USING ERRCODE = '42501';
    END IF;

    SELECT product.quantity
    INTO v_current_qty
    FROM public.lens_product AS product
    WHERE product.id = p_lens_product_id
      AND product.organization_id = p_organization_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Verre introuvable dans cette organisation.';
    END IF;

    CASE p_movement_type
        WHEN 'IN' THEN
            v_new_qty := v_current_qty + p_quantity;
            v_movement_quantity := p_quantity;
            v_quantity_change := p_quantity;
        WHEN 'OUT' THEN
            IF p_quantity > v_current_qty THEN
                RAISE EXCEPTION 'Stock insuffisant. Quantité disponible : %.', v_current_qty;
            END IF;
            v_new_qty := v_current_qty - p_quantity;
            v_movement_quantity := p_quantity;
            v_quantity_change := -p_quantity;
        WHEN 'ADJUSTMENT' THEN
            v_new_qty := p_quantity;
            v_movement_quantity := v_new_qty - v_current_qty;
            v_quantity_change := v_movement_quantity;
    END CASE;

    UPDATE public.lens_product AS product
    SET quantity = v_new_qty
    WHERE product.id = p_lens_product_id
      AND product.organization_id = p_organization_id;

    INSERT INTO public.stock_movements (
        organization_id,
        lens_product_id,
        created_by,
        movement_type,
        quantity,
        reason,
        quantity_change
    )
    VALUES (
        p_organization_id,
        p_lens_product_id,
        v_user_id,
        p_movement_type,
        v_movement_quantity,
        v_clean_reason,
        v_quantity_change
    );

    RETURN jsonb_build_object(
        'success', true,
        'movement_type', p_movement_type,
        'reason', v_clean_reason,
        'quantity_change', v_quantity_change,
        'previous_quantity', v_current_qty,
        'new_quantity', v_new_qty
    );
END;
$$;


ALTER FUNCTION "public"."process_stock_movement_with_reason"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer, "p_reason" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."rls_auto_enable"() RETURNS "event_trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'pg_catalog'
    AS $$
DECLARE
  cmd record;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        EXECUTE format('alter table if exists %s enable row level security', cmd.object_identity);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$$;


ALTER FUNCTION "public"."rls_auto_enable"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."start_order_processing"("p_order_id" "uuid") RETURNS TABLE("result" "text", "order_id" "uuid", "status" "text", "processing_started_at" timestamp with time zone, "processing_started_by" "uuid", "updated_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_organization_id uuid;
  v_current_status text;
  v_member_role text;
  v_updated_order_id uuid;
  v_updated_status text;
  v_started_at timestamptz;
  v_started_by uuid;
  v_updated_at timestamptz;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN QUERY
    SELECT 'unauthenticated'::text, p_order_id, NULL::text, NULL::timestamptz, NULL::uuid, NULL::timestamptz;
    RETURN;
  END IF;

  SELECT o.organization_id, o.status
  INTO v_organization_id, v_current_status
  FROM public.orders AS o
  WHERE o.id = p_order_id;

  IF NOT FOUND THEN
    RETURN QUERY
    SELECT 'not_found'::text, p_order_id, NULL::text, NULL::timestamptz, NULL::uuid, NULL::timestamptz;
    RETURN;
  END IF;

  SELECT m.role
  INTO v_member_role
  FROM public.members AS m
  WHERE m.user_id = v_user_id
    AND m.organization_id = v_organization_id;

  IF NOT FOUND THEN
    RETURN QUERY
    SELECT 'not_found'::text, p_order_id, NULL::text, NULL::timestamptz, NULL::uuid, NULL::timestamptz;
    RETURN;
  END IF;

  IF v_member_role NOT IN ('owner', 'manager', 'employee') THEN
    RETURN QUERY
    SELECT 'unauthorized'::text, p_order_id, v_current_status, NULL::timestamptz, NULL::uuid, NULL::timestamptz;
    RETURN;
  END IF;

  IF v_current_status = 'processing' THEN
    RETURN QUERY
    SELECT 'already_processing'::text, p_order_id, v_current_status, NULL::timestamptz, NULL::uuid, NULL::timestamptz;
    RETURN;
  END IF;

  IF v_current_status IS DISTINCT FROM 'pending' THEN
    RETURN QUERY
    SELECT 'invalid_status'::text, p_order_id, v_current_status, NULL::timestamptz, NULL::uuid, NULL::timestamptz;
    RETURN;
  END IF;

  PERFORM pg_catalog.set_config('eccelenza.start_order_processing', 'on', true);

  UPDATE public.orders AS o
  SET
    status = 'processing',
    processing_started_at = pg_catalog.clock_timestamp(),
    processing_started_by = v_user_id
  WHERE o.id = p_order_id
    AND o.organization_id = v_organization_id
    AND o.status = 'pending'
  RETURNING o.id, o.status, o.processing_started_at, o.processing_started_by, o.updated_at
  INTO v_updated_order_id, v_updated_status, v_started_at, v_started_by, v_updated_at;

  IF FOUND THEN
    RETURN QUERY
    SELECT 'success'::text, v_updated_order_id, v_updated_status, v_started_at, v_started_by, v_updated_at;
    RETURN;
  END IF;

  SELECT o.status
  INTO v_current_status
  FROM public.orders AS o
  WHERE o.id = p_order_id
    AND o.organization_id = v_organization_id;

  IF NOT FOUND THEN
    RETURN QUERY
    SELECT 'not_found'::text, p_order_id, NULL::text, NULL::timestamptz, NULL::uuid, NULL::timestamptz;
    RETURN;
  END IF;

  IF v_current_status = 'processing' THEN
    RETURN QUERY
    SELECT 'already_processing'::text, p_order_id, v_current_status, NULL::timestamptz, NULL::uuid, NULL::timestamptz;
    RETURN;
  END IF;

  RETURN QUERY
  SELECT 'invalid_status'::text, p_order_id, v_current_status, NULL::timestamptz, NULL::uuid, NULL::timestamptz;
END;
$$;


ALTER FUNCTION "public"."start_order_processing"("p_order_id" "uuid") OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."clients" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "organization_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "phone" "text",
    "email" "text",
    "locality" "text",
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "clients_name_check" CHECK (("btrim"("name") <> ''::"text"))
);


ALTER TABLE "public"."clients" OWNER TO "postgres";


COMMENT ON TABLE "public"."clients" IS 'Customer contacts managed by a tenant organization. organization_id identifies the managing/receiving shop, not the client contact or a supplier.';



COMMENT ON COLUMN "public"."clients"."organization_id" IS 'Tenant organization responsible for managing this client record; clients are contacts, not organizations or suppliers.';



CREATE TABLE IF NOT EXISTS "public"."invitations" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "organization_id" "uuid" NOT NULL,
    "code" "text" NOT NULL,
    "role" "text" DEFAULT 'employee'::"text" NOT NULL,
    "max_uses" integer DEFAULT 1,
    "uses_count" integer DEFAULT 0,
    "expires_at" timestamp with time zone NOT NULL,
    "create_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "invitations_role_check" CHECK (("role" = ANY (ARRAY['owner'::"text", 'manager'::"text", 'employee'::"text"])))
);


ALTER TABLE "public"."invitations" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."lens_product" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "type_of_lens" "text" NOT NULL,
    "refraction_index" numeric(4,3) NOT NULL,
    "side_of_eye" "text" NOT NULL,
    "quantity" integer DEFAULT 0 NOT NULL,
    "sphere" numeric(5,2),
    "cylinder" numeric(5,2),
    "organization_id" "uuid",
    "axis" numeric(5,2),
    "addition" numeric(4,2),
    "refraction_index_label" "text",
    CONSTRAINT "lens_product_addition_consistency_check" CHECK (((("type_of_lens" = 'PROGRESSIF'::"text") AND ("addition" IS NOT NULL)) OR (("type_of_lens" = 'BIFOCAUX'::"text") AND ("addition" IS NOT NULL)) OR (("type_of_lens" <> ALL (ARRAY['PROGRESSIF'::"text", 'BIFOCAUX'::"text"])) AND ("addition" IS NULL)))),
    CONSTRAINT "lens_product_axis_range_check" CHECK ((("axis" IS NULL) OR ((("axis" >= (0)::numeric) AND ("axis" <= (180)::numeric)) AND ("axis" = "trunc"("axis"))))),
    CONSTRAINT "lens_product_optical_fields_check" CHECK (("sphere" IS NOT NULL)),
    CONSTRAINT "lens_product_organization_required_check" CHECK (("organization_id" IS NOT NULL)),
    CONSTRAINT "lens_product_quantity_check" CHECK (("quantity" >= 0)),
    CONSTRAINT "lens_product_refraction_index_check" CHECK (("refraction_index" = ANY (ARRAY[1.500, 1.560, 1.590, 1.600, 1.670, 1.740]))),
    CONSTRAINT "lens_product_refraction_index_label_check" CHECK ((("refraction_index_label" IS NULL) OR
CASE "refraction_index_label"
    WHEN '1.50'::"text" THEN ("refraction_index" = 1.500)
    WHEN '1.56'::"text" THEN ("refraction_index" = 1.560)
    WHEN '1.60'::"text" THEN ("refraction_index" = 1.600)
    WHEN '1.60 MR8'::"text" THEN ("refraction_index" = 1.600)
    WHEN '1.67'::"text" THEN ("refraction_index" = 1.670)
    WHEN '1.67 MR8'::"text" THEN ("refraction_index" = 1.670)
    WHEN '1.74'::"text" THEN ("refraction_index" = 1.740)
    WHEN '1.74 MR8'::"text" THEN ("refraction_index" = 1.740)
    WHEN 'Polycarbonate 1.59'::"text" THEN ("refraction_index" = 1.590)
    ELSE false
END)),
    CONSTRAINT "lens_product_side_of_eye_check" CHECK (("side_of_eye" = ANY (ARRAY['UNIVERSAL'::"text", 'RIGHT'::"text", 'LEFT'::"text"]))),
    CONSTRAINT "lens_product_supported_type_check" CHECK ((("type_of_lens" IS NOT NULL) AND ("type_of_lens" = ANY (ARRAY['UNIFOCAL'::"text", 'BIFOCAUX'::"text", 'PROGRESSIF'::"text", 'EYEZEN'::"text", 'MYOPIX'::"text"])))),
    CONSTRAINT "lens_product_type_addition_check" CHECK (
CASE "type_of_lens"
    WHEN 'PROGRESSIF'::"text" THEN ((("cylinder" IS NULL) OR ("cylinder" = (0)::numeric)) AND ("axis" IS NULL) AND ("addition" IS NOT NULL) AND ("addition" > (0)::numeric))
    WHEN 'BIFOCAUX'::"text" THEN ("addition" IS NOT NULL)
    ELSE ("addition" IS NULL)
END)
);


ALTER TABLE "public"."lens_product" OWNER TO "postgres";


COMMENT ON CONSTRAINT "lens_product_addition_consistency_check" ON "public"."lens_product" IS 'Enforces the realdata unifocal/progressive ADD rule while retaining existing bifocal catalog entries.';



COMMENT ON CONSTRAINT "lens_product_axis_range_check" ON "public"."lens_product" IS 'When stock axis is supplied it is an integer from 0 through 180; axis is not implied by cylinder.';



COMMENT ON CONSTRAINT "lens_product_optical_fields_check" ON "public"."lens_product" IS 'Stock sphere is required; cylinder and axis may be NULL because warehouse stock does not include prescription axis.';



COMMENT ON CONSTRAINT "lens_product_type_addition_check" ON "public"."lens_product" IS 'Progressive stock requires a positive addition, no non-zero cylinder, and no stock axis; bifocal stock retains its addition.';



CREATE TABLE IF NOT EXISTS "public"."lens_product_treatment" (
    "lens_id" "uuid" NOT NULL,
    "treatment_id" integer NOT NULL
);


ALTER TABLE "public"."lens_product_treatment" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."members" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "organization_id" "uuid" NOT NULL,
    "role" "text" NOT NULL,
    "full_name" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "members_role_check" CHECK (("role" = ANY (ARRAY['owner'::"text", 'manager'::"text", 'employee'::"text"])))
);


ALTER TABLE "public"."members" OWNER TO "postgres";


COMMENT ON TABLE "public"."members" IS 'Organization membership junction; role=owner records ownership while allowing multiple organization memberships per user.';



CREATE TABLE IF NOT EXISTS "public"."order_prescriptions" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "order_id" "uuid" NOT NULL,
    "sphere" numeric(4,2) DEFAULT 0.00,
    "cylinder" numeric(4,2) DEFAULT 0.00,
    "side_of_eye" "text" DEFAULT 'UNIVERSAL'::"text",
    "axis" numeric(5,2),
    "addition" numeric(4,2) DEFAULT 0 NOT NULL,
    CONSTRAINT "order_prescriptions_axis_consistency_check" CHECK (((("cylinder" IS NULL) AND ("axis" IS NULL)) OR (("cylinder" = (0)::numeric) AND ("axis" IS NULL)) OR (("cylinder" <> (0)::numeric) AND ("axis" IS NOT NULL) AND (("axis" >= (0)::numeric) AND ("axis" <= (180)::numeric)) AND ("axis" = "trunc"("axis")))))
);


ALTER TABLE "public"."order_prescriptions" OWNER TO "postgres";


COMMENT ON CONSTRAINT "order_prescriptions_axis_consistency_check" ON "public"."order_prescriptions" IS 'Orders require an axis for a non-zero cylinder; stock products intentionally allow axis to be absent.';



CREATE TABLE IF NOT EXISTS "public"."orders" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "organization_id" "uuid" NOT NULL,
    "customer_name" "text" NOT NULL,
    "customer_phone" "text",
    "quantity" integer DEFAULT 1,
    "status" "text" DEFAULT 'pending'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "lens_type" "text" DEFAULT 'UNIFOCAL'::"text",
    "reference" "text",
    "lens_design" "text",
    "refraction_index" numeric(4,3),
    "mount_height" numeric(5,2),
    "treatments" "text"[] DEFAULT '{}'::"text"[] NOT NULL,
    "is_backorder" boolean DEFAULT false NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "clock_timestamp"() NOT NULL,
    "processing_started_at" timestamp with time zone,
    "processing_started_by" "uuid",
    "expected_delivery_at" timestamp with time zone,
    "refraction_index_label" "text",
    CONSTRAINT "orders_delivery_deadline_check" CHECK ((("is_backorder" IS NOT NULL) AND (("is_backorder" AND ("created_at" IS NOT NULL) AND ("expected_delivery_at" IS NOT NULL) AND (("expected_delivery_at" = ("created_at" + '12 days'::interval)) OR ("expected_delivery_at" = ("created_at" + '14 days'::interval)))) OR ((NOT "is_backorder") AND ("expected_delivery_at" IS NULL))))),
    CONSTRAINT "orders_lens_design_check" CHECK ((("lens_type" IS NOT NULL) AND ("lens_type" = ANY (ARRAY['UNIFOCAL'::"text", 'BIFOCAUX'::"text", 'PROGRESSIF'::"text", 'EYEZEN'::"text", 'MYOPIX'::"text"])) AND ((("lens_type" = 'PROGRESSIF'::"text") AND ("lens_design" = ANY (ARRAY['OPTOCALC 4.0'::"text", 'D SERIES 2ème GAMME'::"text", 'M SERIES MO 13'::"text"]))) OR (("lens_type" <> 'PROGRESSIF'::"text") AND ("lens_design" IS NULL))))),
    CONSTRAINT "orders_refraction_index_label_check" CHECK ((("refraction_index_label" IS NULL) OR (("refraction_index" IS NOT NULL) AND
CASE "refraction_index_label"
    WHEN '1.50'::"text" THEN ("refraction_index" = 1.500)
    WHEN '1.56'::"text" THEN ("refraction_index" = 1.560)
    WHEN '1.60'::"text" THEN ("refraction_index" = 1.600)
    WHEN '1.60 MR8'::"text" THEN ("refraction_index" = 1.600)
    WHEN '1.67'::"text" THEN ("refraction_index" = 1.670)
    WHEN '1.67 MR8'::"text" THEN ("refraction_index" = 1.670)
    WHEN '1.74'::"text" THEN ("refraction_index" = 1.740)
    WHEN '1.74 MR8'::"text" THEN ("refraction_index" = 1.740)
    WHEN 'Polycarbonate 1.59'::"text" THEN ("refraction_index" = 1.590)
    ELSE false
END))),
    CONSTRAINT "orders_status_check" CHECK (("status" = ANY (ARRAY['pending'::"text", 'processing'::"text", 'delivered'::"text", 'cancelled'::"text"])))
);


ALTER TABLE "public"."orders" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."organizations" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "name" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "org_type" "text" DEFAULT 'client'::"text" NOT NULL,
    CONSTRAINT "organizations_org_type_check" CHECK (("org_type" = ANY (ARRAY['client'::"text", 'management'::"text"])))
);


ALTER TABLE "public"."organizations" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."profiles" (
    "id" "uuid" NOT NULL,
    "full_name" "text",
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "username" "text"
);


ALTER TABLE "public"."profiles" OWNER TO "postgres";


COMMENT ON COLUMN "public"."profiles"."username" IS 'Signup username, used as the default name for the account''s first organization.';



CREATE TABLE IF NOT EXISTS "public"."stock_import_product_source" (
    "organization_id" "uuid" NOT NULL,
    "lens_product_id" "uuid" NOT NULL,
    "source_label" "text" NOT NULL,
    "source_row_count" integer NOT NULL,
    "source_quantity" integer NOT NULL,
    "imported_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "stock_import_product_source_source_quantity_check" CHECK (("source_quantity" >= 0)),
    CONSTRAINT "stock_import_product_source_source_row_count_check" CHECK (("source_row_count" > 0))
);


ALTER TABLE "public"."stock_import_product_source" OWNER TO "postgres";


COMMENT ON TABLE "public"."stock_import_product_source" IS 'Raw CSV treatment labels and source quantities retained per imported stock product for audit and idempotent re-imports.';



CREATE TABLE IF NOT EXISTS "public"."stock_movements" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "organization_id" "uuid" NOT NULL,
    "lens_product_id" "uuid",
    "created_by" "uuid",
    "movement_type" "text" NOT NULL,
    "quantity" integer NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "order_id" "uuid",
    "reason" "text" NOT NULL,
    "quantity_change" integer NOT NULL,
    "is_backorder" boolean DEFAULT false NOT NULL,
    CONSTRAINT "stock_movements_movement_type_check" CHECK (("movement_type" = ANY (ARRAY['IN'::"text", 'OUT'::"text", 'ADJUSTMENT'::"text", 'ORDER'::"text", 'BACKORDER'::"text"]))),
    CONSTRAINT "stock_movements_order_trace_check" CHECK (((("movement_type" = ANY (ARRAY['ORDER'::"text", 'BACKORDER'::"text"])) AND ("order_id" IS NOT NULL) AND ("lens_product_id" IS NULL) AND ("quantity_change" = 0) AND ("is_backorder" = ("movement_type" = 'BACKORDER'::"text"))) OR (("movement_type" <> ALL (ARRAY['ORDER'::"text", 'BACKORDER'::"text"])) AND ("lens_product_id" IS NOT NULL)))),
    CONSTRAINT "stock_movements_quantity_change_direction_check" CHECK (((("movement_type" = 'IN'::"text") AND ("quantity_change" >= 0)) OR (("movement_type" = 'OUT'::"text") AND ("quantity_change" <= 0)) OR ("movement_type" = 'ADJUSTMENT'::"text") OR (("movement_type" = ANY (ARRAY['ORDER'::"text", 'BACKORDER'::"text"])) AND ("quantity_change" = 0)))),
    CONSTRAINT "stock_movements_reason_not_blank_check" CHECK (("btrim"("reason") <> ''::"text"))
);


ALTER TABLE "public"."stock_movements" OWNER TO "postgres";


COMMENT ON COLUMN "public"."stock_movements"."organization_id" IS 'The tenant/receiving organization whose inventory or order is being traced; joins to organizations.name for display.';



COMMENT ON COLUMN "public"."stock_movements"."reason" IS 'Mandatory audit reason. Movements linked to mobile-app orders use the exact reason commande via l''application mobile.';



COMMENT ON COLUMN "public"."stock_movements"."quantity_change" IS 'Signed catalog-stock delta. ORDER and BACKORDER trace rows use zero because no catalog stock was decremented.';



COMMENT ON COLUMN "public"."stock_movements"."is_backorder" IS 'True when the linked order is special-order/backorder; backorder traces do not decrement catalog stock.';



CREATE TABLE IF NOT EXISTS "public"."stock_treatment_import_map" (
    "source_label" "text" NOT NULL,
    "source_row_count" integer NOT NULL,
    "notes" "text",
    CONSTRAINT "stock_treatment_import_map_source_row_count_check" CHECK (("source_row_count" >= 0))
);


ALTER TABLE "public"."stock_treatment_import_map" OWNER TO "postgres";


COMMENT ON TABLE "public"."stock_treatment_import_map" IS 'Exact raw treatment strings and known row counts from realdata.csv; raw labels remain intact for audit.';



CREATE TABLE IF NOT EXISTS "public"."stock_treatment_import_map_components" (
    "source_label" "text" NOT NULL,
    "treatment_id" integer NOT NULL
);


ALTER TABLE "public"."stock_treatment_import_map_components" OWNER TO "postgres";


COMMENT ON TABLE "public"."stock_treatment_import_map_components" IS 'Normalized component treatments for each raw imported treatment combination.';



CREATE TABLE IF NOT EXISTS "public"."treatment" (
    "treatment_id" integer NOT NULL,
    "code" "text" NOT NULL,
    "label" "text" NOT NULL,
    "category" "text" DEFAULT 'coating'::"text" NOT NULL,
    "is_selectable" boolean DEFAULT true NOT NULL,
    CONSTRAINT "treatment_category_check" CHECK (("category" = ANY (ARRAY['photochromic'::"text", 'tint'::"text", 'coating'::"text", 'filter'::"text", 'other'::"text"])))
);


ALTER TABLE "public"."treatment" OWNER TO "postgres";


COMMENT ON COLUMN "public"."treatment"."category" IS 'Dispatchable UI/filter category; combination names are represented by multiple treatment rows.';



COMMENT ON COLUMN "public"."treatment"."is_selectable" IS 'False for internal stock-import components that are mapped from source data but not offered as standalone order options.';



ALTER TABLE "public"."treatment" ALTER COLUMN "treatment_id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."treatment_treatment_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



ALTER TABLE ONLY "public"."clients"
    ADD CONSTRAINT "clients_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."invitations"
    ADD CONSTRAINT "invitations_code_key" UNIQUE ("code");



ALTER TABLE ONLY "public"."invitations"
    ADD CONSTRAINT "invitations_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."lens_product"
    ADD CONSTRAINT "lens_product_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."members"
    ADD CONSTRAINT "members_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."members"
    ADD CONSTRAINT "members_user_id_organization_id_key" UNIQUE ("user_id", "organization_id");



ALTER TABLE ONLY "public"."order_prescriptions"
    ADD CONSTRAINT "order_prescriptions_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."orders"
    ADD CONSTRAINT "orders_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."organizations"
    ADD CONSTRAINT "organizations_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."stock_import_product_source"
    ADD CONSTRAINT "stock_import_product_source_pkey" PRIMARY KEY ("lens_product_id", "source_label");



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "stock_movements_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."stock_treatment_import_map_components"
    ADD CONSTRAINT "stock_treatment_import_map_components_pkey" PRIMARY KEY ("source_label", "treatment_id");



ALTER TABLE ONLY "public"."stock_treatment_import_map"
    ADD CONSTRAINT "stock_treatment_import_map_pkey" PRIMARY KEY ("source_label");



ALTER TABLE ONLY "public"."treatment"
    ADD CONSTRAINT "treatment_code_key" UNIQUE ("code");



ALTER TABLE ONLY "public"."treatment"
    ADD CONSTRAINT "treatment_pkey" PRIMARY KEY ("treatment_id");



CREATE INDEX "clients_organization_id_name_idx" ON "public"."clients" USING "btree" ("organization_id", "name");



CREATE INDEX "idx_lens_product_stock_lookup" ON "public"."lens_product" USING "btree" ("organization_id", "type_of_lens", "refraction_index", "side_of_eye", "sphere", "cylinder", "axis", "addition") WHERE ("quantity" > 0);



CREATE INDEX "idx_organizations_org_type" ON "public"."organizations" USING "btree" ("org_type");



CREATE INDEX "idx_stock_movements_order_id" ON "public"."stock_movements" USING "btree" ("order_id") WHERE ("order_id" IS NOT NULL);



CREATE UNIQUE INDEX "idx_treatment_code_unique" ON "public"."treatment" USING "btree" ("code");



CREATE UNIQUE INDEX "stock_movements_one_nonstock_trace_per_order_idx" ON "public"."stock_movements" USING "btree" ("order_id") WHERE ("movement_type" = ANY (ARRAY['ORDER'::"text", 'BACKORDER'::"text"]));



CREATE INDEX "stock_movements_organization_created_at_idx" ON "public"."stock_movements" USING "btree" ("organization_id", "created_at" DESC);



CREATE OR REPLACE TRIGGER "clients_set_updated_at" BEFORE UPDATE ON "public"."clients" FOR EACH ROW EXECUTE FUNCTION "private"."set_clients_updated_at"();



CREATE CONSTRAINT TRIGGER "orders_ensure_stock_movement_trace" AFTER INSERT ON "public"."orders" DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION "private"."ensure_order_stock_movement_trace"();



CREATE OR REPLACE TRIGGER "orders_guard_processing_update" BEFORE INSERT OR UPDATE ON "public"."orders" FOR EACH ROW EXECUTE FUNCTION "private"."guard_order_processing_update"();



CREATE OR REPLACE TRIGGER "stock_movements_fill_legacy_metadata" BEFORE INSERT ON "public"."stock_movements" FOR EACH ROW EXECUTE FUNCTION "private"."fill_legacy_stock_movement_metadata"();



CREATE OR REPLACE TRIGGER "stock_movements_normalize_order_insert" BEFORE INSERT ON "public"."stock_movements" FOR EACH ROW EXECUTE FUNCTION "private"."normalize_order_stock_movement"();



CREATE OR REPLACE TRIGGER "stock_movements_normalize_order_link" BEFORE UPDATE OF "order_id", "organization_id" ON "public"."stock_movements" FOR EACH ROW EXECUTE FUNCTION "private"."normalize_order_stock_movement"();



ALTER TABLE ONLY "public"."clients"
    ADD CONSTRAINT "clients_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."invitations"
    ADD CONSTRAINT "invitations_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."lens_product"
    ADD CONSTRAINT "lens_product_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."lens_product_treatment"
    ADD CONSTRAINT "lens_product_treatment_lens_id_fkey" FOREIGN KEY ("lens_id") REFERENCES "public"."lens_product"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."lens_product_treatment"
    ADD CONSTRAINT "lens_product_treatment_treatment_id_fkey" FOREIGN KEY ("treatment_id") REFERENCES "public"."treatment"("treatment_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."members"
    ADD CONSTRAINT "members_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."members"
    ADD CONSTRAINT "members_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."order_prescriptions"
    ADD CONSTRAINT "order_prescriptions_order_id_fkey" FOREIGN KEY ("order_id") REFERENCES "public"."orders"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."orders"
    ADD CONSTRAINT "orders_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_id_fkey" FOREIGN KEY ("id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."stock_import_product_source"
    ADD CONSTRAINT "stock_import_product_source_lens_product_id_fkey" FOREIGN KEY ("lens_product_id") REFERENCES "public"."lens_product"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."stock_import_product_source"
    ADD CONSTRAINT "stock_import_product_source_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."stock_import_product_source"
    ADD CONSTRAINT "stock_import_product_source_source_label_fkey" FOREIGN KEY ("source_label") REFERENCES "public"."stock_treatment_import_map"("source_label") ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "stock_movements_created_by_fkey" FOREIGN KEY ("created_by") REFERENCES "public"."profiles"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "stock_movements_lens_product_id_fkey" FOREIGN KEY ("lens_product_id") REFERENCES "public"."lens_product"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "stock_movements_order_id_fkey" FOREIGN KEY ("order_id") REFERENCES "public"."orders"("id") ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."stock_movements"
    ADD CONSTRAINT "stock_movements_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."stock_treatment_import_map_components"
    ADD CONSTRAINT "stock_treatment_import_map_components_source_label_fkey" FOREIGN KEY ("source_label") REFERENCES "public"."stock_treatment_import_map"("source_label") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."stock_treatment_import_map_components"
    ADD CONSTRAINT "stock_treatment_import_map_components_treatment_id_fkey" FOREIGN KEY ("treatment_id") REFERENCES "public"."treatment"("treatment_id") ON DELETE RESTRICT;



CREATE POLICY "Enable read access for all users" ON "public"."lens_product" FOR SELECT USING (true);



CREATE POLICY "Enable read access for all users" ON "public"."lens_product_treatment" FOR SELECT USING (true);



CREATE POLICY "Enable read access for all users" ON "public"."treatment" FOR SELECT USING (true);



CREATE POLICY "Les membres peuvent lire et modifier les commandes de leur orga" ON "public"."orders" USING (("organization_id" IN ( SELECT "members"."organization_id"
   FROM "public"."members"
  WHERE ("members"."user_id" = "auth"."uid"()))));



CREATE POLICY "Les utilisateurs peuvent voir leurs appartenances" ON "public"."members" FOR SELECT TO "authenticated" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Members can read prescriptions for their organization orders" ON "public"."order_prescriptions" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."orders" "o"
  WHERE ("o"."id" = "order_prescriptions"."order_id"))));



CREATE POLICY "Organization members manage their clients" ON "public"."clients" TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."members" "member"
  WHERE (("member"."organization_id" = "clients"."organization_id") AND ("member"."user_id" = ( SELECT "auth"."uid"() AS "uid")))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."members" "member"
  WHERE (("member"."organization_id" = "clients"."organization_id") AND ("member"."user_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "Organization members read client-scoped orders" ON "public"."orders" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM ("public"."clients" "client"
     JOIN "public"."members" "member" ON (("member"."organization_id" = "client"."organization_id")))
  WHERE (("client"."id" = "orders"."organization_id") AND ("member"."user_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "Organization members read stock movements" ON "public"."stock_movements" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."members" "member"
  WHERE (("member"."organization_id" = "stock_movements"."organization_id") AND ("member"."user_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "Permettre la lecture des profils aux authentifiés" ON "public"."profiles" FOR SELECT TO "authenticated" USING (true);



CREATE POLICY "Utilisateurs gèrent leur propre profil" ON "public"."profiles" USING (("auth"."uid"() = "id"));



CREATE POLICY "Voir les organisations dont on est membre" ON "public"."organizations" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."members"
  WHERE (("members"."organization_id" = "organizations"."id") AND ("members"."user_id" = "auth"."uid"())))));



ALTER TABLE "public"."clients" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."invitations" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."lens_product" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."lens_product_treatment" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."members" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."order_prescriptions" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."orders" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."organizations" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."profiles" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."stock_import_product_source" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."stock_movements" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."stock_treatment_import_map" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."stock_treatment_import_map_components" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."treatment" ENABLE ROW LEVEL SECURITY;




ALTER PUBLICATION "supabase_realtime" OWNER TO "postgres";






ALTER PUBLICATION "supabase_realtime" ADD TABLE ONLY "public"."orders";



GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";


























































































































































































REVOKE ALL ON FUNCTION "private"."_submit_order"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer, "p_is_backorder" boolean) FROM PUBLIC;



REVOKE ALL ON FUNCTION "private"."_submit_order_with_refraction_index_label"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer, "p_is_backorder" boolean) FROM PUBLIC;



REVOKE ALL ON FUNCTION "private"."ensure_order_stock_movement_trace"() FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."complete_order_delivery"("p_order_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."complete_order_delivery"("p_order_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."complete_order_delivery"("p_order_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."complete_order_delivery"("p_order_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_lens_product"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_lens_product"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_lens_product"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_lens_product_with_refraction_index_label"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_lens_product_with_refraction_index_label"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_lens_product_with_refraction_index_label"("p_organization_id" "uuid", "p_type_of_lens" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_side_of_eye" "text", "p_quantity" integer, "p_sphere" numeric, "p_cylinder" numeric, "p_treatment_ids" integer[], "p_lens_design" "text", "p_axis" numeric, "p_addition" numeric) TO "service_role";



GRANT ALL ON FUNCTION "public"."create_organization"("org_name" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."create_organization"("org_name" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_organization"("org_name" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_organization"("org_name" "text", "p_org_type" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_organization"("org_name" "text", "p_org_type" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."create_organization"("org_name" "text", "p_org_type" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_organization"("org_name" "text", "p_org_type" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."handle_new_user"() TO "anon";
GRANT ALL ON FUNCTION "public"."handle_new_user"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."handle_new_user"() TO "service_role";



GRANT ALL ON FUNCTION "public"."join_organization_with_code"("invite_code" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."join_organization_with_code"("invite_code" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."join_organization_with_code"("invite_code" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."place_backorder"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."place_backorder"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."place_backorder"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."place_backorder_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."place_backorder_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."place_backorder_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."place_order_if_available"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."place_order_if_available"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."place_order_if_available"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."place_order_if_available_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."place_order_if_available_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."place_order_if_available_v2"("p_customer_name" "text", "p_lens_type" "text", "p_lens_design" "text", "p_refraction_index" numeric, "p_refraction_index_label" "text", "p_prescriptions" "jsonb", "p_customer_phone" "text", "p_reference" "text", "p_mount_height" numeric, "p_treatments" "text"[], "p_quantity" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."process_stock_movement"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."process_stock_movement"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer) TO "service_role";
GRANT ALL ON FUNCTION "public"."process_stock_movement"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."process_stock_movement_with_reason"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer, "p_reason" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."process_stock_movement_with_reason"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer, "p_reason" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."process_stock_movement_with_reason"("p_organization_id" "uuid", "p_lens_product_id" "uuid", "p_movement_type" "text", "p_quantity" integer, "p_reason" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."rls_auto_enable"() TO "anon";
GRANT ALL ON FUNCTION "public"."rls_auto_enable"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."rls_auto_enable"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."start_order_processing"("p_order_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."start_order_processing"("p_order_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."start_order_processing"("p_order_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."start_order_processing"("p_order_id" "uuid") TO "service_role";
























GRANT ALL ON TABLE "public"."clients" TO "anon";
GRANT ALL ON TABLE "public"."clients" TO "authenticated";
GRANT ALL ON TABLE "public"."clients" TO "service_role";



GRANT ALL ON TABLE "public"."invitations" TO "anon";
GRANT ALL ON TABLE "public"."invitations" TO "authenticated";
GRANT ALL ON TABLE "public"."invitations" TO "service_role";



GRANT ALL ON TABLE "public"."lens_product" TO "anon";
GRANT ALL ON TABLE "public"."lens_product" TO "authenticated";
GRANT ALL ON TABLE "public"."lens_product" TO "service_role";



GRANT ALL ON TABLE "public"."lens_product_treatment" TO "anon";
GRANT ALL ON TABLE "public"."lens_product_treatment" TO "authenticated";
GRANT ALL ON TABLE "public"."lens_product_treatment" TO "service_role";



GRANT ALL ON TABLE "public"."members" TO "anon";
GRANT ALL ON TABLE "public"."members" TO "authenticated";
GRANT ALL ON TABLE "public"."members" TO "service_role";



GRANT SELECT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN,UPDATE ON TABLE "public"."order_prescriptions" TO "anon";
GRANT SELECT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN,UPDATE ON TABLE "public"."order_prescriptions" TO "authenticated";
GRANT ALL ON TABLE "public"."order_prescriptions" TO "service_role";



GRANT SELECT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."orders" TO "anon";
GRANT SELECT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."orders" TO "authenticated";
GRANT ALL ON TABLE "public"."orders" TO "service_role";



GRANT ALL ON TABLE "public"."organizations" TO "anon";
GRANT ALL ON TABLE "public"."organizations" TO "authenticated";
GRANT ALL ON TABLE "public"."organizations" TO "service_role";



GRANT ALL ON TABLE "public"."profiles" TO "anon";
GRANT ALL ON TABLE "public"."profiles" TO "authenticated";
GRANT ALL ON TABLE "public"."profiles" TO "service_role";



GRANT ALL ON TABLE "public"."stock_import_product_source" TO "anon";
GRANT ALL ON TABLE "public"."stock_import_product_source" TO "authenticated";
GRANT ALL ON TABLE "public"."stock_import_product_source" TO "service_role";



GRANT SELECT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN,UPDATE ON TABLE "public"."stock_movements" TO "anon";
GRANT SELECT,REFERENCES,DELETE,TRIGGER,TRUNCATE,MAINTAIN,UPDATE ON TABLE "public"."stock_movements" TO "authenticated";
GRANT ALL ON TABLE "public"."stock_movements" TO "service_role";



GRANT ALL ON TABLE "public"."stock_treatment_import_map" TO "anon";
GRANT ALL ON TABLE "public"."stock_treatment_import_map" TO "authenticated";
GRANT ALL ON TABLE "public"."stock_treatment_import_map" TO "service_role";



GRANT ALL ON TABLE "public"."stock_treatment_import_map_components" TO "anon";
GRANT ALL ON TABLE "public"."stock_treatment_import_map_components" TO "authenticated";
GRANT ALL ON TABLE "public"."stock_treatment_import_map_components" TO "service_role";



GRANT ALL ON TABLE "public"."treatment" TO "anon";
GRANT ALL ON TABLE "public"."treatment" TO "authenticated";
GRANT ALL ON TABLE "public"."treatment" TO "service_role";



GRANT ALL ON SEQUENCE "public"."treatment_treatment_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."treatment_treatment_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."treatment_treatment_id_seq" TO "service_role";









ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";



































