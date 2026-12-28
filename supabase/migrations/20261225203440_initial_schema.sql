SET local check_function_bodies = off;

ALTER TABLE "public"."stores"
  DROP CONSTRAINT "stores_country_code_check";

ALTER TABLE "public"."stores"
  DROP CONSTRAINT "stores_currency_code_check";

ALTER TABLE "public"."stores"
  DROP CONSTRAINT "stores_name_check";

ALTER TABLE "public"."stores"
  DROP COLUMN "address";

ALTER TABLE "public"."stores"
  DROP COLUMN "contact_email";

ALTER TABLE "public"."stores"
  DROP COLUMN "contact_phone";

ALTER TABLE "public"."stores"
  DROP COLUMN "country_code";

ALTER TABLE "public"."stores"
  DROP COLUMN "currency_code";

ALTER TABLE "public"."stores"
  DROP COLUMN "locality";

ALTER TABLE "public"."stores"
  DROP COLUMN "postal_code";

ALTER TABLE "public"."stores"
  DROP COLUMN "timezone";

ALTER TABLE "public"."stores"
  ADD COLUMN "created_by" uuid;

CREATE OR REPLACE FUNCTION public.create_store (
  p_name text
)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog', 'public'
  AS $function$
DECLARE
    v_user_id uuid;
    v_name text;
    v_store_id uuid;
BEGIN
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    v_name := btrim(COALESCE(p_name, ''));
    IF char_length(v_name) NOT BETWEEN 1 AND 160
        OR v_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid store name is required'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.stores (name, created_by)
    VALUES (v_name, v_user_id)
    RETURNING id INTO v_store_id;

    INSERT INTO public.store_memberships (user_id, store_id, role, status)
    VALUES (v_user_id, v_store_id, 'store_owner', 'active')
    ON CONFLICT (user_id, store_id) DO NOTHING;

    RETURN v_store_id;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."create_store"(text) FROM PUBLIC, "anon";

CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog', 'public', 'private'
  AS $function$DECLARE
    v_full_name text;
BEGIN
    v_full_name := NULLIF(btrim(NEW.raw_user_meta_data ->> 'full_name'), '');

    INSERT INTO public.profiles (id, full_name)
    VALUES (NEW.id, COALESCE(v_full_name, ''))
    ON CONFLICT (id) DO UPDATE
    SET full_name = CASE
        WHEN EXCLUDED.full_name <> '' THEN EXCLUDED.full_name
        ELSE public.profiles.full_name
    END;

    RETURN NEW;

    INSERT INTO public.store_memberships (user_id, store_id, role, status)
    VALUES (NEW.id, v_store_id, 'store_owner', 'active')
    ON CONFLICT (user_id, store_id) DO NOTHING;

    RETURN NEW;
END;$function$;

ALTER TABLE "public"."stores"
  ADD CONSTRAINT "stores_created_by_fkey" FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE "public"."stores"
  ADD CONSTRAINT "stores_name_check" CHECK ((((char_length(btrim(name)) >= 1) AND (char_length(btrim(name)) <= 160)) AND (name !~ '[[:cntrl:]]'::text)));

CREATE INDEX stores_created_by_idx ON public.stores USING btree (created_by);

CREATE POLICY "store_memberships_select_own" ON "public"."store_memberships"
  FOR SELECT
  TO "authenticated"
  USING ((user_id = auth.uid()));

CREATE POLICY "stores_select_member" ON "public"."stores"
  FOR SELECT
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM public.store_memberships sm
  WHERE ((sm.store_id = stores.id) AND (sm.user_id = auth.uid()) AND (sm.status = 'active'::text)))));

GRANT EXECUTE ON FUNCTION "public"."create_store"(text) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."create_store"(text) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."create_store"(text) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."create_store"(text) TO "service_role";
