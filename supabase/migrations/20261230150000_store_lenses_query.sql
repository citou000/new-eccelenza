-- Reads all lenses of a store (stock, product and treatment labels) in ONE request.
--
-- Why: the inventory page used to load products with PostgREST "in.(uuid,...)"
-- filters. With more than ~600 lenses the request URL exceeds the server header
-- limit and the API answers "Warp: Request headers too large". A single RPC keeps
-- the request URL short whatever the number of lenses.

CREATE OR REPLACE FUNCTION public.get_store_lenses(p_store_id uuid)
RETURNS TABLE (
    id uuid,
    lens_type text,
    refraction_index numeric,
    sphere numeric,
    cylinder numeric,
    axis smallint,
    addition numeric,
    side_of_eye text,
    quantity_on_hand integer,
    treatment_labels text[]
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT
        product.id,
        product.lens_type,
        product.refraction_index,
        product.sphere,
        product.cylinder,
        product.axis,
        product.addition,
        product.side_of_eye,
        stock.quantity_on_hand,
        COALESCE(
            (
                SELECT array_agg(treatment.label ORDER BY treatment.label)
                FROM public.lens_product_treatments AS mapping
                JOIN public.treatments AS treatment
                  ON treatment.id = mapping.treatment_id
                 AND treatment.is_selectable
                WHERE mapping.lens_product_id = product.id
            ),
            ARRAY[]::text[]
        ) AS treatment_labels
    FROM public.store_stock AS stock
    JOIN public.lens_products AS product
      ON product.id = stock.lens_product_id
    WHERE stock.store_id = p_store_id
      -- Same rule as the store_stock read policy: only store staff with stock access.
      AND private.can_manage_store_stock(p_store_id)
    ORDER BY product.id;
$$;

REVOKE ALL ON FUNCTION public.get_store_lenses(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_store_lenses(uuid) TO authenticated;
