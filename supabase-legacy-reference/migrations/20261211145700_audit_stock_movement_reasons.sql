BEGIN
;
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS reason text,
    ADD COLUMN IF NOT EXISTS quantity_change integer
;
UPDATE public.stock_movements
SET reason = CASE
        WHEN movement_type = 'OUT' AND order_id IS NOT NULL THEN 'mobile_app_order'
        WHEN movement_type = 'IN' THEN 'legacy_stock_in'
        WHEN movement_type = 'OUT' THEN 'legacy_stock_out'
        WHEN movement_type = 'ADJUSTMENT' THEN 'legacy_manual_adjustment'
        ELSE 'legacy_reason_unspecified'
    END
WHERE reason IS NULL OR btrim(reason) = ''
;
UPDATE public.stock_movements
SET quantity_change = CASE movement_type
        WHEN 'IN' THEN abs(quantity)
        WHEN 'OUT' THEN -abs(quantity)
        WHEN 'ADJUSTMENT' THEN quantity
        ELSE quantity
    END
WHERE quantity_change IS NULL
;
ALTER TABLE public.stock_movements
    ALTER COLUMN reason SET NOT NULL,
    ALTER COLUMN quantity_change SET NOT NULL,
    DROP CONSTRAINT IF EXISTS stock_movements_reason_not_blank_check,
    DROP CONSTRAINT IF EXISTS stock_movements_quantity_change_direction_check
;
ALTER TABLE public.stock_movements
    ADD CONSTRAINT stock_movements_reason_not_blank_check
        CHECK (btrim(reason) <> ''),
    ADD CONSTRAINT stock_movements_quantity_change_direction_check
        CHECK (
            (movement_type = 'IN' AND quantity_change >= 0)
            OR (movement_type = 'OUT' AND quantity_change <= 0)
            OR movement_type = 'ADJUSTMENT'
        )
;
COMMENT ON COLUMN public.stock_movements.reason IS
    'Required audit reason; manual stock RPC calls must supply a non-empty reason.'
;
COMMENT ON COLUMN public.stock_movements.quantity_change IS
    'Signed stock delta: positive for IN, negative for OUT, and signed delta for ADJUSTMENT.'
;
CREATE OR REPLACE FUNCTION private.fill_legacy_stock_movement_metadata()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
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
$$
;
DROP TRIGGER IF EXISTS stock_movements_fill_legacy_metadata ON public.stock_movements
;
CREATE TRIGGER stock_movements_fill_legacy_metadata
BEFORE INSERT ON public.stock_movements
FOR EACH ROW
EXECUTE FUNCTION private.fill_legacy_stock_movement_metadata()
;
DO $$
DECLARE
    v_submit_definition text;
    v_old_order_insert constant text := $old_order$
            INSERT INTO public.stock_movements (
                organization_id,
                lens_product_id,
                created_by,
                movement_type,
                quantity
            )
            VALUES (
                v_organization_id,
                v_allocation.lens_product_id,
                (SELECT profile.id FROM public.profiles AS profile WHERE profile.id = v_user_id),
                'OUT',
                v_allocation.quantity
            )
$old_order$;
    v_new_order_insert constant text := $new_order$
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
$new_order$;
BEGIN
    SELECT pg_catalog.pg_get_functiondef(
        'private._submit_order(text,text,text,numeric,jsonb,text,text,numeric,text[],integer,boolean)'::regprocedure
    )
    INTO v_submit_definition;

    IF v_submit_definition IS NULL THEN
        RAISE EXCEPTION 'private._submit_order was not found.';
    END IF;

    IF pg_catalog.strpos(v_submit_definition, v_old_order_insert) > 0 THEN
        v_submit_definition := pg_catalog.replace(
            v_submit_definition,
            v_old_order_insert,
            v_new_order_insert
        );
    ELSIF pg_catalog.strpos(v_submit_definition, v_new_order_insert) = 0 THEN
        RAISE EXCEPTION 'Expected stock deduction insert in private._submit_order was not found.';
    END IF;
    EXECUTE v_submit_definition;

END;
$$
;
CREATE OR REPLACE FUNCTION public.process_stock_movement_with_reason(
    p_organization_id uuid,
    p_lens_product_id uuid,
    p_movement_type text,
    p_quantity integer,
    p_reason text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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
$$
;
ALTER FUNCTION public.process_stock_movement_with_reason(uuid, uuid, text, integer, text)
    OWNER TO postgres
;
REVOKE ALL ON FUNCTION public.process_stock_movement_with_reason(uuid, uuid, text, integer, text)
    FROM PUBLIC, anon
;
GRANT EXECUTE ON FUNCTION public.process_stock_movement_with_reason(uuid, uuid, text, integer, text)
    TO authenticated, service_role
;
CREATE OR REPLACE FUNCTION public.process_stock_movement(
    p_organization_id uuid,
    p_lens_product_id uuid,
    p_movement_type text,
    p_quantity integer
) RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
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
$$
;
ALTER FUNCTION public.process_stock_movement(uuid, uuid, text, integer)
    OWNER TO postgres
;
REVOKE ALL ON FUNCTION public.process_stock_movement(uuid, uuid, text, integer)
    FROM PUBLIC, anon
;
GRANT EXECUTE ON FUNCTION public.process_stock_movement(uuid, uuid, text, integer)
    TO authenticated, service_role
;
DROP POLICY IF EXISTS "Enable insert for authenticated users only" ON public.stock_movements
;
REVOKE INSERT ON public.stock_movements FROM PUBLIC, anon, authenticated
;
COMMIT
