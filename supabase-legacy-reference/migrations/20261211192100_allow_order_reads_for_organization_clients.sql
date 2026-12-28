BEGIN;

DROP POLICY IF EXISTS "Organization members read client-scoped orders" ON public.orders;
CREATE POLICY "Organization members read client-scoped orders"
    ON public.orders
    FOR SELECT
    TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.clients AS client
            JOIN public.members AS member
              ON member.organization_id = client.organization_id
            WHERE client.id = orders.organization_id
              AND member.user_id = (SELECT auth.uid())
        )
    );

COMMIT;
