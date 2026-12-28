BEGIN
;
DROP FUNCTION IF EXISTS private.seed_eccelenza_lome_inventory()
;
DROP INDEX IF EXISTS public.idx_lens_product_seed_key
;
ALTER TABLE public.lens_product
    DROP COLUMN IF EXISTS seed_key,
    DROP COLUMN IF EXISTS seed_batch
;
NOTIFY pgrst, 'reload schema'
;
COMMIT
