BEGIN
;
ALTER TABLE public.orders
  ADD COLUMN updated_at timestamptz,
  ADD COLUMN processing_started_at timestamptz,
  ADD COLUMN processing_started_by uuid
;
UPDATE public.orders
SET
  status = COALESCE(status, 'pending'),
  updated_at = COALESCE(created_at, pg_catalog.clock_timestamp())
;
ALTER TABLE public.orders
  ALTER COLUMN status SET NOT NULL,
  ALTER COLUMN updated_at SET DEFAULT pg_catalog.clock_timestamp(),
  ALTER COLUMN updated_at SET NOT NULL,
  DROP CONSTRAINT orders_status_check,
  ADD CONSTRAINT orders_status_check
    CHECK (status = ANY (ARRAY['pending', 'processing', 'delivered', 'cancelled']))
;
CREATE OR REPLACE FUNCTION private.guard_order_processing_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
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
$$
;
DROP TRIGGER IF EXISTS orders_guard_processing_update ON public.orders
;
CREATE TRIGGER orders_guard_processing_update
BEFORE INSERT OR UPDATE ON public.orders
FOR EACH ROW
EXECUTE FUNCTION private.guard_order_processing_update()
;
CREATE OR REPLACE FUNCTION public.start_order_processing(p_order_id uuid)
RETURNS TABLE (
  result text,
  order_id uuid,
  status text,
  processing_started_at timestamptz,
  processing_started_by uuid,
  updated_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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
$$
;
REVOKE ALL ON FUNCTION public.start_order_processing(uuid) FROM PUBLIC
;
GRANT EXECUTE ON FUNCTION public.start_order_processing(uuid) TO authenticated
;
CREATE OR REPLACE FUNCTION public.complete_order_delivery(p_order_id uuid)
RETURNS TABLE (
  result text,
  order_id uuid,
  status text,
  updated_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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
$$
;
REVOKE ALL ON FUNCTION public.complete_order_delivery(uuid) FROM PUBLIC
;
GRANT EXECUTE ON FUNCTION public.complete_order_delivery(uuid) TO authenticated
;
REVOKE UPDATE ON public.orders FROM PUBLIC, anon, authenticated
;
DROP POLICY IF EXISTS "Enable read access for all users" ON public.order_prescriptions
;
CREATE POLICY "Members can read prescriptions for their organization orders"
ON public.order_prescriptions
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.orders AS o
    WHERE o.id = public.order_prescriptions.order_id
  )
)
;
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_publication
    WHERE pubname = 'supabase_realtime'
  ) THEN
    RAISE EXCEPTION 'Required Supabase publication supabase_realtime does not exist.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'orders'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.orders;
  END IF;
END;
$$
;
COMMIT
