SET local check_function_bodies = off
;
CREATE EXTENSION "hypopg" SCHEMA "extensions"
;
CREATE EXTENSION "index_advisor" SCHEMA "extensions"
;
CREATE TABLE "public"."invitations" (
  "id"              uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "organization_id" uuid                     NOT NULL,
  "code"            text                     NOT NULL,
  "role"            text                     NOT NULL DEFAULT 'employee'::text,
  "max_uses"        integer                  DEFAULT 1,
  "uses_count"      integer                  DEFAULT 0,
  "expires_at"      timestamp with time zone NOT NULL,
  "create_at"       timestamp with time zone DEFAULT now(),
  CONSTRAINT "invitations_code_key" UNIQUE (code),
  CONSTRAINT "invitations_pkey" PRIMARY KEY (id),
  CONSTRAINT "invitations_role_check" CHECK ((role = ANY (ARRAY['owner'::text, 'manager'::text, 'employee'::text])))
)
;
ALTER TABLE "public"."invitations"
  ENABLE ROW LEVEL SECURITY
;
CREATE TABLE "public"."lens_product_treatment" (
  "lens_id"      uuid    NOT NULL,
  "treatment_id" integer NOT NULL
)
;
ALTER TABLE "public"."lens_product_treatment"
  ENABLE ROW LEVEL SECURITY
;
CREATE TABLE "public"."lens_product" (
  "id"               uuid         NOT NULL DEFAULT gen_random_uuid(),
  "type_of_lens"     text         NOT NULL,
  "refraction_index" numeric(4,3) NOT NULL,
  "side_of_eye"      text         NOT NULL,
  "quantity"         integer      NOT NULL,
  "sphere"           numeric(4,2),
  "cylinder"         numeric(4,2),
  "organization_id"  uuid,
  CONSTRAINT "lens_product_pkey" PRIMARY KEY (id),
  CONSTRAINT "lens_product_quantity_check" CHECK ((quantity >= 0)),
  CONSTRAINT "lens_product_side_of_eye_check" CHECK ((side_of_eye = ANY (ARRAY['UNIVERSAL'::text, 'RIGHT'::text, 'LEFT'::text]))),
  CONSTRAINT "unique_lens_specification" UNIQUE (organization_id, type_of_lens, side_of_eye, sphere, cylinder)
)
;
ALTER TABLE "public"."lens_product"
  ENABLE ROW LEVEL SECURITY
;
CREATE TABLE "public"."members" (
  "id"              uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "user_id"         uuid                     NOT NULL,
  "organization_id" uuid                     NOT NULL,
  "role"            text                     NOT NULL,
  "full_name"       text                     NOT NULL,
  "created_at"      timestamp with time zone DEFAULT now(),
  CONSTRAINT "members_pkey" PRIMARY KEY (id),
  CONSTRAINT "members_role_check" CHECK ((role = ANY (ARRAY['owner'::text, 'manager'::text, 'employee'::text]))),
  CONSTRAINT "members_user_id_organization_id_key" UNIQUE (user_id, organization_id)
)
;
ALTER TABLE "public"."members"
  ENABLE ROW LEVEL SECURITY
;
CREATE TABLE "public"."order_prescriptions" (
  "id"          uuid         NOT NULL DEFAULT gen_random_uuid(),
  "order_id"    uuid         NOT NULL,
  "sphere"      numeric(4,2) DEFAULT 0.00,
  "cylinder"    numeric(4,2) DEFAULT 0.00,
  "side_of_eye" text         DEFAULT 'UNIVERSAL'::text,
  CONSTRAINT "order_prescriptions_pkey" PRIMARY KEY (id)
)
;
ALTER TABLE "public"."order_prescriptions"
  ENABLE ROW LEVEL SECURITY
;
CREATE TABLE "public"."orders" (
  "id"              uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "organization_id" uuid                     NOT NULL,
  "customer_name"   text                     NOT NULL,
  "customer_phone"  text,
  "quantity"        integer                  DEFAULT 1,
  "status"          text                     DEFAULT 'pending'::text,
  "created_at"      timestamp with time zone DEFAULT now(),
  "lens_type"       text                     DEFAULT 'UNIFOCAL'::text,
  CONSTRAINT "orders_pkey" PRIMARY KEY (id),
  CONSTRAINT "orders_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'delivered'::text, 'cancelled'::text])))
)
;
ALTER TABLE "public"."orders"
  ENABLE ROW LEVEL SECURITY
;
CREATE TABLE "public"."organizations" (
  "id"         uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "name"       text                     NOT NULL,
  "created_at" timestamp with time zone DEFAULT now(),
  "org_type"   text                     NOT NULL DEFAULT 'client'::text,
  CONSTRAINT "organizations_org_type_check" CHECK ((org_type = ANY (ARRAY['client'::text, 'management'::text]))),
  CONSTRAINT "organizations_pkey" PRIMARY KEY (id)
)
;
ALTER TABLE "public"."organizations"
  ENABLE ROW LEVEL SECURITY
;
CREATE TABLE "public"."profiles" (
  "id"         uuid                     NOT NULL,
  "full_name"  text,
  "updated_at" timestamp with time zone DEFAULT now(),
  CONSTRAINT "profiles_pkey" PRIMARY KEY (id)
)
;
ALTER TABLE "public"."profiles"
  ENABLE ROW LEVEL SECURITY
;
CREATE TABLE "public"."stock_movements" (
  "id"              uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "organization_id" uuid                     NOT NULL,
  "lens_product_id" uuid                     NOT NULL,
  "created_by"      uuid,
  "movement_type"   text                     NOT NULL,
  "quantity"        integer                  NOT NULL,
  "created_at"      timestamp with time zone DEFAULT now(),
  CONSTRAINT "stock_movement_type_check" CHECK ((movement_type = ANY (ARRAY['IN'::text, 'OUT'::text, 'ADJUSTMENT'::text]))),
  CONSTRAINT "stock_movements_movement_type_check" CHECK ((movement_type = ANY (ARRAY['IN'::text, 'OUT'::text, 'ADJUSTMENT'::text]))),
  CONSTRAINT "stock_movements_pkey" PRIMARY KEY (id)
)
;
ALTER TABLE "public"."stock_movements"
  ENABLE ROW LEVEL SECURITY
;
CREATE TABLE "public"."treatment" (
  "treatment_id" integer GENERATED ALWAYS AS IDENTITY NOT NULL,
  "code"         text    NOT NULL,
  "label"        text    NOT NULL,
  CONSTRAINT "treatment_code_key" UNIQUE (code),
  CONSTRAINT "treatment_pkey" PRIMARY KEY (treatment_id)
)
;
ALTER TABLE "public"."treatment"
  ENABLE ROW LEVEL SECURITY
;
CREATE OR REPLACE FUNCTION public.create_lens_product (
  p_organization_id  uuid,
  p_type_of_lens     text,
  p_refraction_index numeric,
  p_side_of_eye      text,
  p_quantity         integer,
  p_sphere           numeric,
  p_cylinder         numeric,
  p_treatment_ids    integer[]
)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
  AS $function$
declare
  v_id uuid;
begin
  -- who may add lenses? Tighten to owner/manager if employees shouldn't.
  if not exists (
    select 1 from public.members m
    where m.user_id = auth.uid()
      and m.organization_id = p_organization_id
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  insert into public.lens_product
    (organization_id, type_of_lens, refraction_index, side_of_eye, quantity, sphere, cylinder)
  values
    (p_organization_id, p_type_of_lens, p_refraction_index, p_side_of_eye, p_quantity, p_sphere, p_cylinder)
  returning id into v_id;

  insert into public.lens_product_treatment (lens_id, treatment_id)
  select v_id, unnest(p_treatment_ids);

  -- Optional: record the initial stock in the audit trail.
  -- Remove if a profiles row isn't guaranteed (stock_movements.created_by → profiles).
  if p_quantity > 0 then
    insert into public.stock_movements
      (organization_id, lens_product_id, created_by, movement_type, quantity)
    values
      (p_organization_id, v_id, auth.uid(), 'IN', p_quantity);
  end if;

  return v_id;
end $function$
;
REVOKE ALL ON FUNCTION "public"."create_lens_product"(uuid, text, numeric, text, integer, numeric, numeric, integer[]) FROM PUBLIC, "anon"
;
CREATE OR REPLACE FUNCTION public.create_order_with_prescriptions (
  p_organization_id uuid,
  p_customer_name   text,
  p_customer_phone  text    DEFAULT NULL::text,
  p_lens_type       text    DEFAULT NULL::text,
  p_quantity        integer DEFAULT 1,
  p_status          text    DEFAULT 'pending'::text,
  p_prescriptions   jsonb   DEFAULT '[]'::jsonb
)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_clean_customer_name text := btrim(p_customer_name);
  v_order public.orders%ROWTYPE;
  v_item jsonb;
  v_side_of_eye text;
  v_sphere double precision;
  v_cylinder double precision;
BEGIN
  -- 1. Vérifier que l'utilisateur est authentifié
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Utilisateur non authentifié';
  END IF;

  -- 2. Vérifier que l'utilisateur appartient bien à l'organisation cible
  IF NOT EXISTS (
    SELECT 1
    FROM public.members m
    WHERE m.organization_id = p_organization_id
      AND m.user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'Accès refusé à cette organisation';
  END IF;

  -- 3. Valider les champs essentiels de la commande
  IF v_clean_customer_name IS NULL OR char_length(v_clean_customer_name) = 0 THEN
    RAISE EXCEPTION 'Le nom du client est obligatoire';
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'La quantité doit être supérieure à zéro';
  END IF;

  -- 4. Insérer dans public.orders
  INSERT INTO public.orders (
    organization_id,
    customer_name,
    customer_phone,
    lens_type,
    quantity,
    status
  )
  VALUES (
    p_organization_id,
    v_clean_customer_name,
    NULLIF(btrim(COALESCE(p_customer_phone, '')), ''),
    NULLIF(btrim(COALESCE(p_lens_type, '')), ''),
    p_quantity,
    COALESCE(NULLIF(btrim(COALESCE(p_status, '')), ''), 'pending')
  )
  RETURNING * INTO v_order;

  -- 5. Insérer chaque prescription dans public.order_prescriptions
  IF p_prescriptions IS NOT NULL AND jsonb_typeof(p_prescriptions) = 'array' THEN
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_prescriptions)
    LOOP
      v_side_of_eye := NULLIF(btrim(COALESCE(v_item->>'side_of_eye', '')), '');

      v_sphere := CASE
        WHEN v_item ? 'sphere' AND NULLIF(v_item->>'sphere', '') IS NOT NULL
          THEN (v_item->>'sphere')::double precision
        ELSE NULL
      END;

      v_cylinder := CASE
        WHEN v_item ? 'cylinder' AND NULLIF(v_item->>'cylinder', '') IS NOT NULL
          THEN (v_item->>'cylinder')::double precision
        ELSE NULL
      END;

      -- N'insérer que si au moins une donnée de prescription est présente
      IF v_side_of_eye IS NOT NULL OR v_sphere IS NOT NULL OR v_cylinder IS NOT NULL THEN
        INSERT INTO public.order_prescriptions (
          order_id,
          side_of_eye,
          sphere,
          cylinder
        )
        VALUES (
          v_order.id,
          v_side_of_eye,
          v_sphere,
          v_cylinder
        );
      END IF;
    END LOOP;
  END IF;

  -- 6. Retourner la commande créée ainsi que ses prescriptions insérées
  RETURN jsonb_build_object(
    'order', to_jsonb(v_order),
    'prescriptions', COALESCE(
      (
        SELECT jsonb_agg(to_jsonb(op))
        FROM public.order_prescriptions op
        WHERE op.order_id = v_order.id
      ),
      '[]'::jsonb
    )
  );
END;
$function$
;
CREATE OR REPLACE FUNCTION public.create_organization (
  org_name text
)
  RETURNS json
  LANGUAGE plpgsql
  SECURITY DEFINER
  AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.create_organization (
  org_name   text,
  p_org_type text DEFAULT 'client'::text
)
  RETURNS json
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.handle_new_user()
  RETURNS TRIGGER
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
  AS $function$
BEGIN
    INSERT INTO public.profiles (id, full_name)
    VALUES (
        NEW.id,
        COALESCE(NEW.raw_user_meta_data ->> 'full_name', 'Utilisateur')
    )
    ON CONFLICT (id) DO UPDATE
    SET full_name = EXCLUDED.full_name,
        updated_at = timezone('utc'::text, now());
        
    RETURN NEW;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.join_organization_with_code (
  invite_code text
)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'pg_temp'
  AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.process_stock_movement (
  p_organization_id uuid,
  p_lens_product_id uuid,
  p_movement_type   text,
  p_quantity        integer
)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
  AS $function$
DECLARE
    v_user_id uuid;
    v_current_qty integer;
    v_new_qty integer;
    v_movement_quantity integer;
BEGIN
    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Utilisateur non authentifié.';
    END IF;

    IF p_organization_id IS NULL OR p_lens_product_id IS NULL THEN
        RAISE EXCEPTION 'Organisation et verre obligatoires.';
    END IF;

    IF p_movement_type IS NULL OR p_movement_type NOT IN ('IN', 'OUT', 'ADJUSTMENT') THEN
        RAISE EXCEPTION 'Type de mouvement invalide.';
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
        FROM public.members AS m
        WHERE m.user_id = v_user_id
          AND m.organization_id = p_organization_id
          AND m.role IN ('owner', 'manager')
    ) THEN
        RAISE EXCEPTION 'Accès refusé : rôle insuffisant ou appartenance inexistante.';
    END IF;

    SELECT lp.quantity
    INTO v_current_qty
    FROM public.lens_product AS lp
    WHERE lp.id = p_lens_product_id
      AND lp.organization_id = p_organization_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Verre introuvable dans cette organisation.';
    END IF;

    CASE p_movement_type
        WHEN 'IN' THEN
            v_new_qty := v_current_qty + p_quantity;
            v_movement_quantity := p_quantity;

        WHEN 'OUT' THEN
            IF p_quantity > v_current_qty THEN
                RAISE EXCEPTION 'Stock insuffisant. Quantité disponible : %.', v_current_qty;
            END IF;
            v_new_qty := v_current_qty - p_quantity;
            v_movement_quantity := p_quantity;

        WHEN 'ADJUSTMENT' THEN
            v_new_qty := p_quantity;
            v_movement_quantity := v_new_qty - v_current_qty;
    END CASE;

    UPDATE public.lens_product AS lp
    SET quantity = v_new_qty
    WHERE lp.id = p_lens_product_id
      AND lp.organization_id = p_organization_id;

    INSERT INTO public.stock_movements (
        organization_id,
        lens_product_id,
        created_by,
        movement_type,
        quantity
    )
    VALUES (
        p_organization_id,
        p_lens_product_id,
        v_user_id,
        p_movement_type,
        v_movement_quantity
    );

    RETURN jsonb_build_object(
        'success', true,
        'movement_type', p_movement_type,
        'previous_quantity', v_current_qty,
        'new_quantity', v_new_qty,
        'movement_quantity', v_movement_quantity
    );
END;
$function$
;
REVOKE ALL ON FUNCTION "public"."process_stock_movement"(uuid, uuid, text, integer) FROM PUBLIC, "anon"
;
CREATE OR REPLACE FUNCTION public.rls_auto_enable()
  RETURNS event_trigger
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'pg_catalog'
  AS $function$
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
$function$
;
ALTER TABLE "public"."lens_product_treatment"
  ADD CONSTRAINT "lens_product_treatment_lens_id_fkey" FOREIGN KEY (lens_id) REFERENCES public.lens_product(id) ON DELETE CASCADE
;
ALTER TABLE "public"."members"
  ADD CONSTRAINT "members_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE
;
ALTER TABLE "public"."order_prescriptions"
  ADD CONSTRAINT "order_prescriptions_order_id_fkey" FOREIGN KEY (order_id) REFERENCES public.orders(id) ON DELETE CASCADE
;
ALTER TABLE "public"."invitations"
  ADD CONSTRAINT "invitations_organization_id_fkey" FOREIGN KEY (organization_id) REFERENCES public.organizations(id) ON DELETE CASCADE
;
ALTER TABLE "public"."lens_product"
  ADD CONSTRAINT "lens_product_organization_id_fkey" FOREIGN KEY (organization_id) REFERENCES public.organizations(id) ON DELETE CASCADE
;
ALTER TABLE "public"."members"
  ADD CONSTRAINT "members_organization_id_fkey" FOREIGN KEY (organization_id) REFERENCES public.organizations(id) ON DELETE CASCADE
;
ALTER TABLE "public"."orders"
  ADD CONSTRAINT "orders_organization_id_fkey" FOREIGN KEY (organization_id) REFERENCES public.organizations(id) ON DELETE CASCADE
;
ALTER TABLE "public"."profiles"
  ADD CONSTRAINT "profiles_id_fkey" FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE
;
ALTER TABLE "public"."stock_movements"
  ADD CONSTRAINT "stock_movements_created_by_fkey" FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL
;
ALTER TABLE "public"."stock_movements"
  ADD CONSTRAINT "stock_movements_lens_product_id_fkey" FOREIGN KEY (lens_product_id) REFERENCES public.lens_product(id) ON DELETE CASCADE
;
ALTER TABLE "public"."stock_movements"
  ADD CONSTRAINT "stock_movements_organization_id_fkey" FOREIGN KEY (organization_id) REFERENCES public.organizations(id) ON DELETE CASCADE
;
ALTER TABLE "public"."lens_product_treatment"
  ADD CONSTRAINT "lens_product_treatment_treatment_id_fkey" FOREIGN KEY (treatment_id) REFERENCES public.treatment(treatment_id) ON DELETE CASCADE
;
CREATE INDEX idx_organizations_org_type ON public.organizations USING btree (org_type)
;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT OR UPDATE ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user()
;
CREATE POLICY "Enable read access for all users" ON "public"."lens_product"
  FOR SELECT
  TO PUBLIC
  USING (true)
;
CREATE POLICY "Enable read access for all users" ON "public"."lens_product_treatment"
  FOR SELECT
  TO PUBLIC
  USING (true)
;
CREATE POLICY "Les utilisateurs peuvent voir leurs appartenances" ON "public"."members"
  FOR SELECT
  TO "authenticated"
  USING ((auth.uid() = user_id))
;
CREATE POLICY "Enable read access for all users" ON "public"."order_prescriptions"
  FOR SELECT
  TO PUBLIC
  USING (true)
;
CREATE POLICY "Les membres peuvent lire et modifier les commandes de leur orga" ON "public"."orders"
  FOR ALL
  TO PUBLIC
  USING ((organization_id IN ( SELECT members.organization_id
   FROM public.members
  WHERE (members.user_id = auth.uid()))))
;
CREATE POLICY "Voir les organisations dont on est membre" ON "public"."organizations"
  FOR SELECT
  TO "authenticated"
  USING ((EXISTS ( SELECT 1
   FROM public.members
  WHERE ((members.organization_id = organizations.id) AND (members.user_id = auth.uid())))))
;
CREATE POLICY "Permettre la lecture des profils aux authentifiés" ON "public"."profiles"
  FOR SELECT
  TO "authenticated"
  USING (true)
;
CREATE POLICY "Utilisateurs gèrent leur propre profil" ON "public"."profiles"
  FOR ALL
  TO PUBLIC
  USING ((auth.uid() = id))
;
CREATE POLICY "Enable insert for authenticated users only" ON "public"."stock_movements"
  FOR INSERT
  TO "authenticated"
  WITH CHECK (true)
;
CREATE POLICY "Enable read access for all users" ON "public"."stock_movements"
  FOR SELECT
  TO PUBLIC
  USING (true)
;
CREATE POLICY "Enable read access for all users" ON "public"."treatment"
  FOR SELECT
  TO PUBLIC
  USING (true)
;
CREATE EVENT TRIGGER "ensure_rls"
  ON ddl_command_end
  WHEN TAG IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
  EXECUTE FUNCTION "public"."rls_auto_enable"()
;
COMMENT ON EXTENSION "hypopg" IS 'Hypothetical indexes for PostgreSQL'
;
COMMENT ON EXTENSION "index_advisor" IS 'Query index advisor'
;
GRANT EXECUTE ON FUNCTION "public"."create_lens_product"(uuid, text, numeric, text, integer, numeric, numeric, integer[]) TO "authenticated"
;
REVOKE ALL ON FUNCTION "public"."create_lens_product"(uuid, text, numeric, text, integer, numeric, numeric, integer[]) FROM "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."create_lens_product"(uuid, text, numeric, text, integer, numeric, numeric, integer[]) TO "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."create_lens_product"(uuid, text, numeric, text, integer, numeric, numeric, integer[]) TO "service_role"
;
REVOKE ALL ON FUNCTION "public"."create_order_with_prescriptions"(uuid, text, text, text, integer, text, jsonb) FROM PUBLIC
;
GRANT EXECUTE ON FUNCTION "public"."create_order_with_prescriptions"(uuid, text, text, text, integer, text, jsonb) TO "anon", "authenticated"
;
REVOKE ALL ON FUNCTION "public"."create_order_with_prescriptions"(uuid, text, text, text, integer, text, jsonb) FROM "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."create_order_with_prescriptions"(uuid, text, text, text, integer, text, jsonb) TO "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."create_order_with_prescriptions"(uuid, text, text, text, integer, text, jsonb) TO "service_role"
;
GRANT EXECUTE ON FUNCTION "public"."create_organization"(text) TO PUBLIC, "anon", "authenticated"
;
REVOKE ALL ON FUNCTION "public"."create_organization"(text) FROM "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."create_organization"(text) TO "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."create_organization"(text) TO "service_role"
;
REVOKE ALL ON FUNCTION "public"."create_organization"(text, text) FROM PUBLIC
;
GRANT EXECUTE ON FUNCTION "public"."create_organization"(text, text) TO "anon", "authenticated"
;
REVOKE ALL ON FUNCTION "public"."create_organization"(text, text) FROM "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."create_organization"(text, text) TO "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."create_organization"(text, text) TO "service_role"
;
GRANT EXECUTE ON FUNCTION "public"."handle_new_user"() TO PUBLIC, "anon", "authenticated"
;
REVOKE ALL ON FUNCTION "public"."handle_new_user"() FROM "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."handle_new_user"() TO "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."handle_new_user"() TO "service_role"
;
GRANT EXECUTE ON FUNCTION "public"."join_organization_with_code"(text) TO PUBLIC, "anon", "authenticated"
;
REVOKE ALL ON FUNCTION "public"."join_organization_with_code"(text) FROM "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."join_organization_with_code"(text) TO "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."join_organization_with_code"(text) TO "service_role"
;
GRANT EXECUTE ON FUNCTION "public"."process_stock_movement"(uuid, uuid, text, integer) TO "authenticated"
;
REVOKE ALL ON FUNCTION "public"."process_stock_movement"(uuid, uuid, text, integer) FROM "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."process_stock_movement"(uuid, uuid, text, integer) TO "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."process_stock_movement"(uuid, uuid, text, integer) TO "service_role"
;
GRANT EXECUTE ON FUNCTION "public"."rls_auto_enable"() TO PUBLIC, "anon", "authenticated"
;
REVOKE ALL ON FUNCTION "public"."rls_auto_enable"() FROM "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."rls_auto_enable"() TO "postgres"
;
GRANT EXECUTE ON FUNCTION "public"."rls_auto_enable"() TO "service_role"
;
REVOKE ALL ON SEQUENCE "public"."treatment_treatment_id_seq" FROM "anon"
;
GRANT SELECT, UPDATE, USAGE ON SEQUENCE "public"."treatment_treatment_id_seq" TO "anon"
;
REVOKE ALL ON SEQUENCE "public"."treatment_treatment_id_seq" FROM "authenticated"
;
GRANT SELECT, UPDATE, USAGE ON SEQUENCE "public"."treatment_treatment_id_seq" TO "authenticated"
;
REVOKE ALL ON SEQUENCE "public"."treatment_treatment_id_seq" FROM "postgres"
;
GRANT SELECT, UPDATE, USAGE ON SEQUENCE "public"."treatment_treatment_id_seq" TO "postgres"
;
REVOKE ALL ON SEQUENCE "public"."treatment_treatment_id_seq" FROM "service_role"
;
GRANT SELECT, UPDATE, USAGE ON SEQUENCE "public"."treatment_treatment_id_seq" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."invitations" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."invitations" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."invitations" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."invitations" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."lens_product" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."lens_product" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."lens_product" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."lens_product" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."lens_product_treatment" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."lens_product_treatment" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."lens_product_treatment" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."lens_product_treatment" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."members" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."members" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."members" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."members" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."order_prescriptions" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."order_prescriptions" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."order_prescriptions" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."order_prescriptions" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."orders" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."orders" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."orders" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."orders" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."organizations" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."organizations" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."organizations" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."organizations" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."profiles" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."profiles" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."profiles" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."profiles" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."stock_movements" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."stock_movements" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."stock_movements" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."stock_movements" TO "service_role"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."treatment" TO "anon", "authenticated"
;
REVOKE ALL ON TABLE "public"."treatment" FROM "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."treatment" TO "postgres"
;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."treatment" TO "service_role"
