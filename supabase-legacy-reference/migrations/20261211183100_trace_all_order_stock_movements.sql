BEGIN;

ALTER TABLE public.stock_movements
    ALTER COLUMN lens_product_id DROP NOT NULL;

ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS is_backorder boolean;

ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS quantity_change integer;

ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS reason text;

UPDATE public.stock_movements AS movement
SET
    quantity_change = COALESCE(
        movement.quantity_change,
        CASE movement.movement_type
            WHEN 'IN' THEN abs(movement.quantity)
            WHEN 'OUT' THEN -abs(movement.quantity)
            ELSE movement.quantity
        END
    ),
    reason = COALESCE(
        NULLIF(btrim(movement.reason), ''),
        'legacy_reason_unspecified'
    ),
    is_backorder = COALESCE(movement.is_backorder, false);

UPDATE public.stock_movements AS movement
SET
    is_backorder = order_row.is_backorder,
    reason = 'commande via l''application mobile'
FROM public.orders AS order_row
WHERE movement.order_id = order_row.id;

ALTER TABLE public.stock_movements
    ALTER COLUMN is_backorder SET DEFAULT false,
    ALTER COLUMN is_backorder SET NOT NULL,
    ALTER COLUMN quantity_change SET NOT NULL,
    ALTER COLUMN reason SET NOT NULL;

ALTER TABLE public.stock_movements
    DROP CONSTRAINT IF EXISTS stock_movements_order_id_fkey;
ALTER TABLE public.stock_movements
    ADD CONSTRAINT stock_movements_order_id_fkey
        FOREIGN KEY (order_id)
        REFERENCES public.orders(id)
        ON DELETE RESTRICT;

ALTER TABLE public.stock_movements
    DROP CONSTRAINT IF EXISTS stock_movement_type_check,
    DROP CONSTRAINT IF EXISTS stock_movements_movement_type_check,
    DROP CONSTRAINT IF EXISTS stock_movements_quantity_change_direction_check,
    DROP CONSTRAINT IF EXISTS stock_movements_order_trace_check,
    DROP CONSTRAINT IF EXISTS stock_movements_reason_not_blank_check;

ALTER TABLE public.stock_movements
    ADD CONSTRAINT stock_movements_movement_type_check
        CHECK (movement_type IN ('IN', 'OUT', 'ADJUSTMENT', 'ORDER', 'BACKORDER')),
    ADD CONSTRAINT stock_movements_quantity_change_direction_check
        CHECK (
            (movement_type = 'IN' AND quantity_change >= 0)
            OR (movement_type = 'OUT' AND quantity_change <= 0)
            OR movement_type = 'ADJUSTMENT'
            OR (
                movement_type IN ('ORDER', 'BACKORDER')
                AND quantity_change = 0
            )
        ),
    ADD CONSTRAINT stock_movements_reason_not_blank_check
        CHECK (btrim(reason) <> ''),
    ADD CONSTRAINT stock_movements_order_trace_check
        CHECK (
            (
                movement_type IN ('ORDER', 'BACKORDER')
                AND order_id IS NOT NULL
                AND lens_product_id IS NULL
                AND quantity_change = 0
                AND is_backorder = (movement_type = 'BACKORDER')
            )
            OR (
                movement_type NOT IN ('ORDER', 'BACKORDER')
                AND lens_product_id IS NOT NULL
            )
        );

CREATE INDEX IF NOT EXISTS stock_movements_organization_created_at_idx
    ON public.stock_movements (organization_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS stock_movements_one_nonstock_trace_per_order_idx
    ON public.stock_movements (order_id)
    WHERE movement_type IN ('ORDER', 'BACKORDER');

UPDATE public.stock_movements AS movement
SET reason = 'commande via l''application mobile'
FROM public.orders AS order_row
WHERE movement.order_id = order_row.id
  AND movement.reason IS DISTINCT FROM 'commande via l''application mobile';

INSERT INTO public.stock_movements (
    organization_id,
    lens_product_id,
    movement_type,
    quantity,
    created_at,
    order_id,
    reason,
    quantity_change,
    is_backorder
)
SELECT
    order_row.organization_id,
    NULL,
    CASE WHEN order_row.is_backorder THEN 'BACKORDER' ELSE 'ORDER' END,
    GREATEST(COALESCE(order_row.quantity, 1), 1),
    COALESCE(order_row.created_at, pg_catalog.now()),
    order_row.id,
    'commande via l''application mobile',
    0,
    order_row.is_backorder
FROM public.orders AS order_row
WHERE NOT EXISTS (
    SELECT 1
    FROM public.stock_movements AS movement
    WHERE movement.order_id = order_row.id
);

CREATE OR REPLACE FUNCTION private.normalize_order_stock_movement()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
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

DROP TRIGGER IF EXISTS stock_movements_normalize_order_insert ON public.stock_movements;
CREATE TRIGGER stock_movements_normalize_order_insert
    BEFORE INSERT ON public.stock_movements
    FOR EACH ROW
    EXECUTE FUNCTION private.normalize_order_stock_movement();

DROP TRIGGER IF EXISTS stock_movements_normalize_order_link ON public.stock_movements;
CREATE TRIGGER stock_movements_normalize_order_link
    BEFORE UPDATE OF order_id, organization_id ON public.stock_movements
    FOR EACH ROW
    EXECUTE FUNCTION private.normalize_order_stock_movement();

CREATE OR REPLACE FUNCTION private.ensure_order_stock_movement_trace()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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

REVOKE ALL ON FUNCTION private.ensure_order_stock_movement_trace() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS orders_ensure_stock_movement_trace ON public.orders;
CREATE CONSTRAINT TRIGGER orders_ensure_stock_movement_trace
    AFTER INSERT ON public.orders
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW
    EXECUTE FUNCTION private.ensure_order_stock_movement_trace();

COMMENT ON COLUMN public.stock_movements.organization_id IS
    'The tenant/receiving organization whose inventory or order is being traced; joins to organizations.name for display.';
COMMENT ON COLUMN public.stock_movements.is_backorder IS
    'True when the linked order is special-order/backorder; backorder traces do not decrement catalog stock.';
COMMENT ON COLUMN public.stock_movements.quantity_change IS
    'Signed catalog-stock delta. ORDER and BACKORDER trace rows use zero because no catalog stock was decremented.';
COMMENT ON COLUMN public.stock_movements.reason IS
    'Mandatory audit reason. Movements linked to mobile-app orders use the exact reason commande via l''application mobile.';

DROP POLICY IF EXISTS "Enable read access for all users" ON public.stock_movements;
DROP POLICY IF EXISTS "Organization members read stock movements" ON public.stock_movements;
CREATE POLICY "Organization members read stock movements"
    ON public.stock_movements
    FOR SELECT
    TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.members AS member
            WHERE member.organization_id = stock_movements.organization_id
              AND member.user_id = (SELECT auth.uid())
        )
    );

COMMIT;
