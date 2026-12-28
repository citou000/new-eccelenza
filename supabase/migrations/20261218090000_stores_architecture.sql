-- Transition from company/branch organizations to independent stores.
-- Users keep one profile (profiles) and can belong to several stores via store_memberships.
-- Clients, stock, and orders are attached to a store; products stay in the shared lens catalogue.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. New store-centric tables
-- ---------------------------------------------------------------------------

CREATE TABLE public.stores (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 1 AND 160),
    is_active boolean NOT NULL DEFAULT true,
    address text,
    locality text,
    postal_code text,
    country_code text CHECK (country_code IS NULL OR country_code ~ '^[A-Z]{2}$'),
    contact_email text,
    contact_phone text,
    currency_code text CHECK (currency_code IS NULL OR currency_code ~ '^[A-Z]{3}$'),
    timezone text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.store_memberships (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
    store_id uuid NOT NULL REFERENCES public.stores (id) ON DELETE CASCADE,
    role text NOT NULL CHECK (
        role IN ('store_owner', 'store_admin', 'stock_manager', 'order_manager')
    ),
    status text NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'suspended', 'revoked')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, store_id)
);

CREATE INDEX store_memberships_user_status_idx
    ON public.store_memberships (user_id, status);
CREATE INDEX store_memberships_store_role_status_idx
    ON public.store_memberships (store_id, role, status);

CREATE TABLE public.clients (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 1 AND 160),
    business_contact_email text NOT NULL CHECK (
        business_contact_email = lower(btrim(business_contact_email))
        AND business_contact_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    ),
    address text,
    locality text,
    postal_code text,
    country_code text CHECK (country_code IS NULL OR country_code ~ '^[A-Z]{2}$'),
    contact_phone text,
    business_information jsonb NOT NULL DEFAULT '{}'::jsonb,
    owner_user_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.client_store_assignments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    client_id uuid NOT NULL REFERENCES public.clients (id) ON DELETE RESTRICT,
    store_id uuid NOT NULL REFERENCES public.stores (id) ON DELETE RESTRICT,
    assigned_by uuid REFERENCES auth.users (id) ON DELETE SET NULL,
    assigned_at timestamptz NOT NULL DEFAULT now(),
    ended_at timestamptz,
    CHECK (ended_at IS NULL OR ended_at > assigned_at)
);

CREATE UNIQUE INDEX client_store_assignments_one_current_idx
    ON public.client_store_assignments (client_id)
    WHERE ended_at IS NULL;
CREATE INDEX client_store_assignments_history_idx
    ON public.client_store_assignments (client_id, assigned_at DESC);
CREATE INDEX client_store_assignments_store_current_idx
    ON public.client_store_assignments (store_id)
    WHERE ended_at IS NULL;

CREATE TABLE public.store_invitations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    request_key uuid NOT NULL UNIQUE,
    store_id uuid NOT NULL REFERENCES public.stores (id) ON DELETE CASCADE,
    invited_email text NOT NULL CHECK (
        invited_email = lower(btrim(invited_email))
        AND invited_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    ),
    role text NOT NULL CHECK (role IN ('store_admin', 'stock_manager', 'order_manager')),
    invited_by uuid NOT NULL REFERENCES auth.users (id) ON DELETE RESTRICT,
    auth_user_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'accepted', 'expired', 'revoked')),
    delivery_state text NOT NULL DEFAULT 'pending'
        CHECK (delivery_state IN ('pending', 'sent', 'failed')),
    created_at timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL,
    accepted_at timestamptz,
    revoked_at timestamptz,
    CHECK (expires_at > created_at),
    CHECK (
        (status = 'accepted' AND accepted_at IS NOT NULL AND auth_user_id IS NOT NULL)
        OR status <> 'accepted'
    ),
    CHECK ((status = 'revoked') = (revoked_at IS NOT NULL))
);

CREATE UNIQUE INDEX store_invitations_one_pending_idx
    ON public.store_invitations (store_id, invited_email)
    WHERE status = 'pending';
CREATE INDEX store_invitations_status_expiry_idx
    ON public.store_invitations (status, expires_at);

CREATE TABLE public.store_stock (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    store_id uuid NOT NULL REFERENCES public.stores (id) ON DELETE RESTRICT,
    lens_product_id uuid NOT NULL REFERENCES public.lens_products (id) ON DELETE RESTRICT,
    quantity_on_hand integer NOT NULL DEFAULT 0 CHECK (quantity_on_hand >= 0),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (store_id, lens_product_id)
);

CREATE INDEX store_stock_store_idx ON public.store_stock (store_id);

-- ---------------------------------------------------------------------------
-- 2. Data migration: company/branch -> stores
--    Each existing branch becomes one store. A company with no branch also
--    becomes one store so that no existing account or data is lost.
-- ---------------------------------------------------------------------------

INSERT INTO public.stores (
    id, name, is_active, address, locality, postal_code, country_code,
    contact_email, contact_phone, currency_code, timezone, created_at, updated_at
)
SELECT
    branch.organization_id,
    organization.name,
    organization.is_active,
    branch.address,
    branch.locality,
    branch.postal_code,
    branch.country_code,
    branch.contact_email,
    branch.contact_phone,
    branch.currency_code,
    branch.timezone,
    organization.created_at,
    organization.updated_at
FROM public.branches AS branch
JOIN public.organizations AS organization ON organization.id = branch.organization_id;

INSERT INTO public.stores (id, name, is_active, created_at, updated_at)
SELECT organization.id, organization.name, organization.is_active,
       organization.created_at, organization.updated_at
FROM public.organizations AS organization
WHERE organization.type = 'company'
  AND NOT EXISTS (
      SELECT 1 FROM public.branches AS branch
      WHERE branch.parent_company_id = organization.id
  );

-- Branch memberships become store memberships.
INSERT INTO public.store_memberships (user_id, store_id, role, status, created_at, updated_at)
SELECT
    membership.user_id,
    membership.organization_id,
    CASE membership.role
        WHEN 'branch_admin' THEN 'store_admin'
        ELSE membership.role
    END,
    membership.status,
    membership.created_at,
    membership.updated_at
FROM public.memberships AS membership
JOIN public.branches AS branch ON branch.organization_id = membership.organization_id
WHERE membership.role IN ('branch_admin', 'stock_manager', 'order_manager')
ON CONFLICT (user_id, store_id) DO NOTHING;

-- Company administrators become store owners of every store derived from their company.
WITH company_stores AS (
    SELECT branch.parent_company_id AS company_id, branch.organization_id AS store_id
    FROM public.branches AS branch
    UNION ALL
    SELECT organization.id AS company_id, organization.id AS store_id
    FROM public.organizations AS organization
    WHERE organization.type = 'company'
      AND NOT EXISTS (
          SELECT 1 FROM public.branches AS branch
          WHERE branch.parent_company_id = organization.id
      )
)
INSERT INTO public.store_memberships (user_id, store_id, role, status, created_at, updated_at)
SELECT
    membership.user_id,
    company_stores.store_id,
    'store_owner',
    membership.status,
    membership.created_at,
    membership.updated_at
FROM public.memberships AS membership
JOIN company_stores ON company_stores.company_id = membership.organization_id
WHERE membership.role = 'company_admin'
ON CONFLICT (user_id, store_id) DO UPDATE
SET role = CASE
        WHEN EXCLUDED.status = 'active' THEN 'store_owner'
        ELSE public.store_memberships.role
    END,
    status = CASE
        WHEN EXCLUDED.status = 'active' THEN 'active'
        ELSE public.store_memberships.status
    END,
    updated_at = now();

-- Client organizations become clients; the client owner account is recorded directly.
INSERT INTO public.clients (
    id, name, business_contact_email, address, locality, postal_code,
    country_code, contact_phone, business_information, owner_user_id,
    created_at, updated_at
)
SELECT
    client.organization_id,
    organization.name,
    client.business_contact_email,
    client.address,
    client.locality,
    client.postal_code,
    client.country_code,
    client.contact_phone,
    client.business_information,
    (
        SELECT membership.user_id
        FROM public.memberships AS membership
        WHERE membership.organization_id = client.organization_id
          AND membership.role = 'owner'
          AND membership.status = 'active'
        LIMIT 1
    ),
    organization.created_at,
    organization.updated_at
FROM public.client_organizations AS client
JOIN public.organizations AS organization ON organization.id = client.organization_id;

INSERT INTO public.client_store_assignments (
    id, client_id, store_id, assigned_by, assigned_at, ended_at
)
SELECT
    assignment.id,
    assignment.client_organization_id,
    assignment.branch_organization_id,
    assignment.assigned_by,
    assignment.assigned_at,
    assignment.ended_at
FROM public.client_branch_assignments AS assignment;

INSERT INTO public.store_invitations (
    id, request_key, store_id, invited_email, role, invited_by, auth_user_id,
    status, delivery_state, created_at, expires_at, accepted_at, revoked_at
)
SELECT
    invitation.id,
    invitation.request_key,
    invitation.branch_organization_id,
    invitation.invited_email,
    CASE invitation.role
        WHEN 'branch_admin' THEN 'store_admin'
        ELSE invitation.role
    END,
    invitation.invited_by,
    invitation.auth_user_id,
    invitation.status,
    invitation.delivery_state,
    invitation.created_at,
    invitation.expires_at,
    invitation.accepted_at,
    invitation.revoked_at
FROM public.branch_invitations AS invitation;

INSERT INTO public.store_stock (id, store_id, lens_product_id, quantity_on_hand, updated_at)
SELECT id, branch_organization_id, lens_product_id, quantity_on_hand, updated_at
FROM public.branch_stock;

-- ---------------------------------------------------------------------------
-- 3. Adapt existing store-scoped tables: orders, stock_movements, provisioning
-- ---------------------------------------------------------------------------

DROP POLICY IF EXISTS orders_read_authorized ON public.orders;
DROP POLICY IF EXISTS order_items_read_authorized ON public.order_items;
DROP POLICY IF EXISTS order_prescriptions_read_authorized ON public.order_prescriptions;
DROP POLICY IF EXISTS order_item_treatments_read_authorized ON public.order_item_treatments;
DROP POLICY IF EXISTS profiles_read_authorized ON public.profiles;
DROP POLICY IF EXISTS profiles_update_self ON public.profiles;
DROP POLICY IF EXISTS treatments_read_authenticated ON public.treatments;
DROP POLICY IF EXISTS lens_products_read_authenticated ON public.lens_products;
DROP POLICY IF EXISTS lens_product_treatments_read_authenticated ON public.lens_product_treatments;
DROP POLICY IF EXISTS stock_movements_read_authorized ON public.stock_movements;
DROP TRIGGER IF EXISTS orders_validate_scope ON public.orders;
DROP TRIGGER IF EXISTS orders_set_updated_at ON public.orders;

ALTER TABLE public.orders
    ADD COLUMN client_id uuid REFERENCES public.clients (id) ON DELETE RESTRICT,
    ADD COLUMN store_id uuid REFERENCES public.stores (id) ON DELETE RESTRICT;

UPDATE public.orders
SET client_id = client_organization_id,
    store_id = responsible_branch_id;

ALTER TABLE public.orders
    ALTER COLUMN client_id SET NOT NULL,
    ALTER COLUMN store_id SET NOT NULL;

ALTER TABLE public.orders
    DROP COLUMN client_organization_id,
    DROP COLUMN responsible_branch_id;

CREATE INDEX orders_client_created_idx
    ON public.orders (client_id, created_at DESC);
CREATE INDEX orders_store_status_created_idx
    ON public.orders (store_id, status, created_at DESC);

CREATE TRIGGER orders_set_updated_at
    BEFORE UPDATE ON public.orders
    FOR EACH ROW EXECUTE FUNCTION private.set_order_updated_at();

DROP TRIGGER IF EXISTS stock_movements_append_only ON public.stock_movements;

ALTER TABLE public.stock_movements
    ADD COLUMN store_id uuid REFERENCES public.stores (id) ON DELETE RESTRICT;

UPDATE public.stock_movements
SET store_id = branch_organization_id;

ALTER TABLE public.stock_movements
    ALTER COLUMN store_id SET NOT NULL;

ALTER TABLE public.stock_movements
    DROP COLUMN branch_organization_id;

CREATE INDEX stock_movements_store_created_idx
    ON public.stock_movements (store_id, created_at DESC);

CREATE TRIGGER stock_movements_append_only
    BEFORE UPDATE OR DELETE ON public.stock_movements
    FOR EACH ROW EXECUTE FUNCTION private.prevent_stock_movement_mutation();

ALTER TABLE private.client_provisioning
    DROP CONSTRAINT IF EXISTS client_provisioning_client_organization_id_fkey;
ALTER TABLE private.client_provisioning
    RENAME COLUMN client_organization_id TO client_id;
ALTER TABLE private.client_provisioning
    ADD CONSTRAINT client_provisioning_client_id_fkey
    FOREIGN KEY (client_id) REFERENCES public.clients (id) ON DELETE CASCADE;

UPDATE private.client_provisioning
SET initial_request = (
    initial_request
    - 'company_id'
    - 'branch_id'
) || jsonb_build_object('store_id', initial_request -> 'branch_id')
WHERE initial_request ? 'branch_id';

-- ---------------------------------------------------------------------------
-- 4. Remove old company/branch schema and functions
-- ---------------------------------------------------------------------------

DROP TABLE private.company_signup_provisioning;
DROP TABLE public.branch_stock;
DROP TABLE public.branch_invitations;
DROP TABLE public.client_branch_assignments;
DROP TABLE public.client_organizations;
DROP TABLE public.branches;
DROP TABLE public.memberships;
DROP TABLE public.organizations;

CREATE TABLE private.store_signup_provisioning (
    auth_user_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
    store_id uuid NOT NULL UNIQUE REFERENCES public.stores (id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now()
);

DROP FUNCTION IF EXISTS public.create_branch(uuid, text, text, text, text, text, text, text, text, text);
DROP FUNCTION IF EXISTS public.assign_client_to_branch(uuid, uuid);
DROP FUNCTION IF EXISTS public.update_branch_details(uuid, text, text, text, text, text, text, text, text, text);
DROP FUNCTION IF EXISTS public.update_client_organization_details(uuid, text, text, text, text, text, text, text, jsonb);
DROP FUNCTION IF EXISTS public.create_client_organization(uuid, uuid, uuid, text, text, text, text, text, text, text, text, jsonb);
DROP FUNCTION IF EXISTS public.create_branch_invitation(uuid, uuid, text, text, timestamptz);
DROP FUNCTION IF EXISTS public.revoke_branch_invitation(uuid);
DROP FUNCTION IF EXISTS public.expire_branch_invitations(uuid);
DROP FUNCTION IF EXISTS public.accept_branch_invitation(uuid);
DROP FUNCTION IF EXISTS public.adjust_branch_stock(uuid, uuid, text, integer, text);
DROP FUNCTION IF EXISTS public.add_branch_lens_product(uuid, text, numeric, text, numeric, numeric, smallint, numeric, integer[], integer);
DROP FUNCTION IF EXISTS public.place_client_order(uuid, text, text, text, jsonb);
DROP FUNCTION IF EXISTS public.start_order_processing(uuid);
DROP FUNCTION IF EXISTS public.complete_order_delivery(uuid);
DROP FUNCTION IF EXISTS public.create_client_organization_from_branch(uuid, uuid, text, text);
DROP FUNCTION IF EXISTS public.update_pending_client_provisioning(uuid, uuid, text, text);
DROP FUNCTION IF EXISTS public.service_get_client_provisioning_key(uuid);
DROP FUNCTION IF EXISTS public.service_claim_client_provisioning(uuid, uuid);
DROP FUNCTION IF EXISTS public.service_find_client_provisioning_auth_user(uuid);
DROP FUNCTION IF EXISTS public.service_complete_client_provisioning(uuid, uuid, uuid);
DROP FUNCTION IF EXISTS public.service_release_client_provisioning_claim(uuid, uuid);
DROP FUNCTION IF EXISTS public.service_start_client_credential_reissue(uuid, uuid);
DROP FUNCTION IF EXISTS public.service_mark_client_credential_issued(uuid, integer, uuid);
DROP FUNCTION IF EXISTS public.service_release_client_credential_claim(uuid, uuid);
DROP FUNCTION IF EXISTS public.service_record_invitation_delivery(uuid, text);

DROP FUNCTION IF EXISTS private.validate_membership_role();
DROP FUNCTION IF EXISTS private.validate_branch_parent();
DROP FUNCTION IF EXISTS private.validate_client_company();
DROP FUNCTION IF EXISTS private.has_org_role(uuid, text[]);
DROP FUNCTION IF EXISTS private.is_company_admin(uuid);
DROP FUNCTION IF EXISTS private.has_branch_role(uuid, text[]);
DROP FUNCTION IF EXISTS private.is_branch_company_admin(uuid);
DROP FUNCTION IF EXISTS private.can_manage_branch_stock(uuid);
DROP FUNCTION IF EXISTS private.can_manage_branch_orders(uuid);
DROP FUNCTION IF EXISTS private.can_view_organization(uuid);
DROP FUNCTION IF EXISTS private.can_view_membership(uuid, uuid);
DROP FUNCTION IF EXISTS private.guard_organization_type();
DROP FUNCTION IF EXISTS private.assert_organization_subtype(uuid);
DROP FUNCTION IF EXISTS private.validate_organization_subtype_link();
DROP FUNCTION IF EXISTS private.validate_order_scope();
DROP FUNCTION IF EXISTS private.record_invitation_delivery(uuid, text);
DROP FUNCTION IF EXISTS private.claim_client_provisioning(uuid, uuid);
DROP FUNCTION IF EXISTS private.find_client_provisioning_auth_user(uuid);
DROP FUNCTION IF EXISTS private.release_client_provisioning_claim(uuid, uuid);
DROP FUNCTION IF EXISTS private.complete_client_provisioning(uuid, uuid, uuid);
DROP FUNCTION IF EXISTS private.start_client_credential_reissue(uuid, uuid);
DROP FUNCTION IF EXISTS private.mark_client_credential_issued(uuid, integer, uuid);
DROP FUNCTION IF EXISTS private.release_client_credential_claim(uuid, uuid);
DROP FUNCTION IF EXISTS private.can_view_client(uuid);
DROP FUNCTION IF EXISTS private.can_manage_client(uuid);
DROP FUNCTION IF EXISTS private.is_client_owner(uuid);
DROP FUNCTION IF EXISTS private.can_view_profile(uuid);
DROP FUNCTION IF EXISTS private.can_view_order(uuid, uuid);
DROP FUNCTION IF EXISTS private.can_view_invitation(uuid);
DROP FUNCTION IF EXISTS private.assert_client_current_assignment(uuid);
DROP FUNCTION IF EXISTS private.validate_client_current_assignment();
DROP FUNCTION IF EXISTS private.guard_client_assignment_history();

-- ---------------------------------------------------------------------------
-- 5. New authorization helpers and RLS
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION private.has_store_role(
    p_store_id uuid,
    p_roles text[] DEFAULT NULL
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.business_access_allowed()
       AND EXISTS (
            SELECT 1
            FROM public.stores AS store_row
            WHERE store_row.id = p_store_id
              AND store_row.is_active
       )
       AND EXISTS (
            SELECT 1
            FROM public.store_memberships AS membership
            WHERE membership.user_id = auth.uid()
              AND membership.store_id = p_store_id
              AND membership.status = 'active'
              AND (p_roles IS NULL OR membership.role = ANY (p_roles))
       );
$$;

CREATE OR REPLACE FUNCTION private.can_manage_store(p_store_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.has_store_role(
        p_store_id,
        ARRAY['store_owner', 'store_admin']::text[]
    );
$$;

CREATE OR REPLACE FUNCTION private.can_manage_store_stock(p_store_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.has_store_role(
        p_store_id,
        ARRAY['store_owner', 'store_admin', 'stock_manager']::text[]
    );
$$;

CREATE OR REPLACE FUNCTION private.can_manage_store_orders(p_store_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.has_store_role(
        p_store_id,
        ARRAY['store_owner', 'store_admin', 'order_manager']::text[]
    );
$$;

CREATE OR REPLACE FUNCTION private.is_client_owner(p_client_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.business_access_allowed()
       AND EXISTS (
            SELECT 1
            FROM public.clients AS client
            WHERE client.id = p_client_id
              AND client.owner_user_id = auth.uid()
       );
$$;

CREATE OR REPLACE FUNCTION private.can_manage_client(p_client_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.business_access_allowed()
       AND EXISTS (
            SELECT 1
            FROM public.clients AS client
            JOIN public.client_store_assignments AS assignment
              ON assignment.client_id = client.id
             AND assignment.ended_at IS NULL
            WHERE client.id = p_client_id
              AND private.can_manage_store(assignment.store_id)
       );
$$;

CREATE OR REPLACE FUNCTION private.can_view_client(p_client_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.business_access_allowed()
       AND (
            private.is_client_owner(p_client_id)
            OR private.can_manage_client(p_client_id)
            OR EXISTS (
                SELECT 1
                FROM public.orders AS order_row
                WHERE order_row.client_id = p_client_id
                  AND private.can_manage_store_orders(order_row.store_id)
            )
            OR EXISTS (
                SELECT 1
                FROM public.client_store_assignments AS assignment
                WHERE assignment.client_id = p_client_id
                  AND private.can_manage_store_orders(assignment.store_id)
            )
       );
$$;

CREATE OR REPLACE FUNCTION private.can_view_profile(p_profile_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.business_access_allowed()
       AND (
            p_profile_user_id = auth.uid()
            OR EXISTS (
                SELECT 1
                FROM public.store_memberships AS target_membership
                JOIN public.store_memberships AS viewer_membership
                  ON viewer_membership.store_id = target_membership.store_id
                 AND viewer_membership.user_id = auth.uid()
                 AND viewer_membership.status = 'active'
                WHERE target_membership.user_id = p_profile_user_id
                  AND target_membership.status = 'active'
            )
            OR EXISTS (
                SELECT 1
                FROM public.store_memberships AS target_membership
                WHERE target_membership.user_id = p_profile_user_id
                  AND target_membership.status = 'active'
                  AND private.can_manage_store(target_membership.store_id)
            )
       );
$$;

CREATE OR REPLACE FUNCTION private.can_view_order(
    p_client_id uuid,
    p_store_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.is_client_owner(p_client_id)
        OR private.can_manage_store_orders(p_store_id);
$$;

CREATE OR REPLACE FUNCTION private.can_view_invitation(p_store_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.can_manage_store(p_store_id);
$$;

REVOKE ALL ON FUNCTION private.has_store_role(uuid, text[]) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_manage_store(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_manage_store_stock(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_manage_store_orders(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.is_client_owner(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_manage_client(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_view_client(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_view_profile(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_view_order(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.can_view_invitation(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.has_store_role(uuid, text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_manage_store(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_manage_store_stock(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_manage_store_orders(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_client_owner(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_manage_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_profile(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_order(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_invitation(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.business_access_allowed() TO authenticated;

ALTER TABLE public.stores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.client_store_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_stock ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.store_signup_provisioning ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT UPDATE (full_name) ON public.profiles TO authenticated;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;
GRANT ALL ON ALL TABLES IN SCHEMA private TO service_role;

CREATE POLICY stores_read_authorized
    ON public.stores FOR SELECT TO authenticated
    USING (
        private.has_store_role(id)
        OR EXISTS (
            SELECT 1
            FROM public.client_store_assignments AS assignment
            JOIN public.clients AS client ON client.id = assignment.client_id
            WHERE assignment.store_id = stores.id
              AND assignment.ended_at IS NULL
              AND client.owner_user_id = auth.uid()
        )
        OR EXISTS (
            SELECT 1
            FROM public.orders AS order_row
            JOIN public.clients AS client ON client.id = order_row.client_id
            WHERE order_row.store_id = stores.id
              AND client.owner_user_id = auth.uid()
        )
    );

CREATE POLICY profiles_read_authorized
    ON public.profiles FOR SELECT TO authenticated
    USING (private.can_view_profile(id));
CREATE POLICY profiles_update_self
    ON public.profiles FOR UPDATE TO authenticated
    USING (id = auth.uid())
    WITH CHECK (id = auth.uid());

CREATE POLICY store_memberships_read_authorized
    ON public.store_memberships FOR SELECT TO authenticated
    USING (user_id = auth.uid() OR private.can_manage_store(store_id));

CREATE POLICY clients_read_authorized
    ON public.clients FOR SELECT TO authenticated
    USING (private.can_view_client(id));

CREATE POLICY client_store_assignments_read_authorized
    ON public.client_store_assignments FOR SELECT TO authenticated
    USING (private.can_view_client(client_id));

CREATE POLICY store_invitations_read_authorized
    ON public.store_invitations FOR SELECT TO authenticated
    USING (private.can_manage_store(store_id));

CREATE POLICY store_stock_read_authorized
    ON public.store_stock FOR SELECT TO authenticated
    USING (private.can_manage_store_stock(store_id));

CREATE POLICY stock_movements_read_authorized
    ON public.stock_movements FOR SELECT TO authenticated
    USING (private.can_manage_store_stock(store_id));

CREATE POLICY orders_read_authorized
    ON public.orders FOR SELECT TO authenticated
    USING (private.can_view_order(client_id, store_id));

CREATE POLICY order_items_read_authorized
    ON public.order_items FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.orders AS order_row
            WHERE order_row.id = order_id
              AND private.can_view_order(order_row.client_id, order_row.store_id)
        )
    );

CREATE POLICY order_prescriptions_read_authorized
    ON public.order_prescriptions FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.order_items AS item
            JOIN public.orders AS order_row ON order_row.id = item.order_id
            WHERE item.id = order_item_id
              AND private.can_view_order(order_row.client_id, order_row.store_id)
        )
    );

CREATE POLICY order_item_treatments_read_authorized
    ON public.order_item_treatments FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.order_items AS item
            JOIN public.orders AS order_row ON order_row.id = item.order_id
            WHERE item.id = order_item_id
              AND private.can_view_order(order_row.client_id, order_row.store_id)
        )
    );

CREATE POLICY treatments_read_authenticated
    ON public.treatments FOR SELECT TO authenticated
    USING (private.business_access_allowed());
CREATE POLICY lens_products_read_authenticated
    ON public.lens_products FOR SELECT TO authenticated
    USING (private.business_access_allowed());
CREATE POLICY lens_product_treatments_read_authenticated
    ON public.lens_product_treatments FOR SELECT TO authenticated
    USING (private.business_access_allowed());

-- ---------------------------------------------------------------------------
-- 6. Triggers for stores, clients assignments, and order scope
-- ---------------------------------------------------------------------------

CREATE TRIGGER stores_set_updated_at
    BEFORE UPDATE ON public.stores
    FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();
CREATE TRIGGER store_memberships_set_updated_at
    BEFORE UPDATE ON public.store_memberships
    FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();
CREATE TRIGGER clients_set_updated_at
    BEFORE UPDATE ON public.clients
    FOR EACH ROW EXECUTE FUNCTION private.set_updated_at();
CREATE TRIGGER store_stock_set_updated_at
    BEFORE UPDATE ON public.store_stock
    FOR EACH ROW EXECUTE FUNCTION private.set_order_updated_at();

CREATE OR REPLACE FUNCTION private.assert_client_current_assignment(p_client_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_count integer;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.clients AS client
        WHERE client.id = p_client_id
    ) THEN
        RETURN;
    END IF;
    SELECT count(*)::integer
    INTO v_count
    FROM public.client_store_assignments AS assignment
    WHERE assignment.client_id = p_client_id
      AND assignment.ended_at IS NULL;
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'Each client must have exactly one current store assignment'
            USING ERRCODE = '23514';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.validate_client_current_assignment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
DECLARE
    v_new_client_id uuid;
    v_old_client_id uuid;
BEGIN
    IF TG_TABLE_NAME = 'clients' THEN
        v_new_client_id := (to_jsonb(NEW) ->> 'id')::uuid;
        v_old_client_id := (to_jsonb(OLD) ->> 'id')::uuid;
    ELSE
        v_new_client_id := (to_jsonb(NEW) ->> 'client_id')::uuid;
        v_old_client_id := (to_jsonb(OLD) ->> 'client_id')::uuid;
    END IF;
    IF v_new_client_id IS NOT NULL THEN
        PERFORM private.assert_client_current_assignment(v_new_client_id);
    END IF;
    IF v_old_client_id IS NOT NULL
        AND v_old_client_id IS DISTINCT FROM v_new_client_id THEN
        PERFORM private.assert_client_current_assignment(v_old_client_id);
    END IF;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER clients_require_assignment
    AFTER INSERT OR UPDATE ON public.clients
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION private.validate_client_current_assignment();
CREATE CONSTRAINT TRIGGER client_store_assignments_require_current
    AFTER INSERT OR UPDATE OR DELETE ON public.client_store_assignments
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION private.validate_client_current_assignment();
REVOKE ALL ON FUNCTION private.assert_client_current_assignment(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.validate_client_current_assignment() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.guard_client_assignment_history()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Client store assignment history cannot be deleted'
            USING ERRCODE = '55000';
    END IF;
    IF OLD.ended_at IS NOT NULL
        OR NEW.id IS DISTINCT FROM OLD.id
        OR NEW.client_id IS DISTINCT FROM OLD.client_id
        OR NEW.store_id IS DISTINCT FROM OLD.store_id
        OR NEW.assigned_by IS DISTINCT FROM OLD.assigned_by
        OR NEW.assigned_at IS DISTINCT FROM OLD.assigned_at
        OR NEW.ended_at IS NULL THEN
        RAISE EXCEPTION 'Only the current assignment may be closed; assignment history is immutable'
            USING ERRCODE = '55000';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER client_store_assignments_preserve_history
    BEFORE UPDATE OR DELETE ON public.client_store_assignments
    FOR EACH ROW EXECUTE FUNCTION private.guard_client_assignment_history();
REVOKE ALL ON FUNCTION private.guard_client_assignment_history() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.validate_order_scope()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND (
        NEW.client_id IS DISTINCT FROM OLD.client_id
        OR NEW.store_id IS DISTINCT FROM OLD.store_id
        OR NEW.created_by IS DISTINCT FROM OLD.created_by
    ) THEN
        RAISE EXCEPTION 'Order ownership and store are immutable'
            USING ERRCODE = '23514';
    END IF;

    -- Historical orders keep their original store even after a client transfer.
    IF TG_OP = 'UPDATE' THEN
        RETURN NEW;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.clients AS client
        JOIN public.stores AS store_row ON store_row.id = NEW.store_id AND store_row.is_active
        JOIN public.client_store_assignments AS assignment
          ON assignment.client_id = client.id
         AND assignment.store_id = NEW.store_id
         AND assignment.ended_at IS NULL
        WHERE client.id = NEW.client_id
    ) THEN
        RAISE EXCEPTION 'The order store must be the client current active store'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER orders_validate_scope
    BEFORE INSERT OR UPDATE ON public.orders
    FOR EACH ROW EXECUTE FUNCTION private.validate_order_scope();
REVOKE ALL ON FUNCTION private.validate_order_scope() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 7. Account creation: create a personal profile and a store only on store signup
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
DECLARE
    v_full_name text;
    v_store_name text;
    v_store_id uuid;
BEGIN
    v_full_name := NULLIF(btrim(NEW.raw_user_meta_data ->> 'full_name'), '');

    INSERT INTO public.profiles (id, full_name)
    VALUES (NEW.id, COALESCE(v_full_name, ''))
    ON CONFLICT (id) DO UPDATE
    SET full_name = CASE
        WHEN EXCLUDED.full_name <> '' THEN EXCLUDED.full_name
        ELSE public.profiles.full_name
    END;

    IF NEW.raw_user_meta_data ->> 'signup_kind' IS NULL
        OR NEW.raw_user_meta_data ->> 'signup_kind' NOT IN ('store', 'company') THEN
        RETURN NEW;
    END IF;

    v_store_name := btrim(COALESCE(
        NEW.raw_user_meta_data ->> 'store_name',
        NEW.raw_user_meta_data ->> 'company_name',
        ''
    ));
    IF char_length(v_store_name) NOT BETWEEN 1 AND 160
        OR v_store_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid store name is required'
            USING ERRCODE = '22023';
    END IF;

    SELECT signup.store_id
    INTO v_store_id
    FROM private.store_signup_provisioning AS signup
    WHERE signup.auth_user_id = NEW.id
    FOR UPDATE;

    IF v_store_id IS NULL THEN
        INSERT INTO public.stores (name)
        VALUES (v_store_name)
        RETURNING id INTO v_store_id;

        INSERT INTO private.store_signup_provisioning (auth_user_id, store_id)
        VALUES (NEW.id, v_store_id);
    END IF;

    INSERT INTO public.store_memberships (user_id, store_id, role, status)
    VALUES (NEW.id, v_store_id, 'store_owner', 'active')
    ON CONFLICT (user_id, store_id) DO NOTHING;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_auth_user() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 8. Store administration RPCs
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.update_store_details(
    p_store_id uuid,
    p_name text,
    p_address text,
    p_locality text,
    p_postal_code text,
    p_country_code text,
    p_contact_email text,
    p_contact_phone text,
    p_currency_code text,
    p_timezone text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_name text := btrim(COALESCE(p_name, ''));
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.can_manage_store(p_store_id) THEN
        RAISE EXCEPTION 'Store administration permission is required'
            USING ERRCODE = '42501';
    END IF;
    IF char_length(v_name) NOT BETWEEN 1 AND 160 OR v_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid store name is required'
            USING ERRCODE = '22023';
    END IF;
    IF p_country_code IS NOT NULL AND p_country_code !~ '^[A-Z]{2}$' THEN
        RAISE EXCEPTION 'Country code must be a two-letter uppercase code'
            USING ERRCODE = '22023';
    END IF;
    IF p_currency_code IS NOT NULL AND p_currency_code !~ '^[A-Z]{3}$' THEN
        RAISE EXCEPTION 'Currency code must be a three-letter uppercase code'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.stores
    SET name = v_name,
        address = NULLIF(btrim(p_address), ''),
        locality = NULLIF(btrim(p_locality), ''),
        postal_code = NULLIF(btrim(p_postal_code), ''),
        country_code = p_country_code,
        contact_email = NULLIF(lower(btrim(p_contact_email)), ''),
        contact_phone = NULLIF(btrim(p_contact_phone), ''),
        currency_code = p_currency_code,
        timezone = NULLIF(btrim(p_timezone), '')
    WHERE id = p_store_id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_store_details(
    uuid, text, text, text, text, text, text, text, text, text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_store_details(
    uuid, text, text, text, text, text, text, text, text, text
) TO authenticated;

CREATE OR REPLACE FUNCTION public.update_client_details(
    p_client_id uuid,
    p_name text,
    p_business_contact_email text,
    p_address text,
    p_locality text,
    p_postal_code text,
    p_country_code text,
    p_contact_phone text,
    p_business_information jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_name text := btrim(COALESCE(p_name, ''));
    v_email text := lower(btrim(COALESCE(p_business_contact_email, '')));
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.can_manage_client(p_client_id) THEN
        RAISE EXCEPTION 'Store administration is required'
            USING ERRCODE = '42501';
    END IF;
    IF char_length(v_name) NOT BETWEEN 1 AND 160 OR v_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid client name is required'
            USING ERRCODE = '22023';
    END IF;
    IF char_length(v_email) > 254
        OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' THEN
        RAISE EXCEPTION 'A valid business contact email is required'
            USING ERRCODE = '22023';
    END IF;
    IF p_country_code IS NOT NULL AND p_country_code !~ '^[A-Z]{2}$' THEN
        RAISE EXCEPTION 'Country code must be a two-letter uppercase code'
            USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(COALESCE(p_business_information, '{}'::jsonb)) <> 'object' THEN
        RAISE EXCEPTION 'Business information must be a JSON object'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.clients
    SET name = v_name,
        business_contact_email = v_email,
        address = NULLIF(btrim(p_address), ''),
        locality = NULLIF(btrim(p_locality), ''),
        postal_code = NULLIF(btrim(p_postal_code), ''),
        country_code = p_country_code,
        contact_phone = NULLIF(btrim(p_contact_phone), ''),
        business_information = COALESCE(p_business_information, '{}'::jsonb)
    WHERE id = p_client_id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_client_details(
    uuid, text, text, text, text, text, text, text, jsonb
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_client_details(
    uuid, text, text, text, text, text, text, text, jsonb
) TO authenticated;

CREATE OR REPLACE FUNCTION public.assign_client_to_store(
    p_client_id uuid,
    p_store_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_current_assignment_id uuid;
    v_current_assigned_at timestamptz;
    v_current_store_id uuid;
    v_assignment_id uuid;
    v_assigned_at timestamptz := clock_timestamp();
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;

    SELECT assignment.id, assignment.assigned_at, assignment.store_id
    INTO v_current_assignment_id, v_current_assigned_at, v_current_store_id
    FROM public.client_store_assignments AS assignment
    WHERE assignment.client_id = p_client_id
      AND assignment.ended_at IS NULL
    FOR UPDATE;

    IF NOT FOUND OR NOT private.can_manage_store(v_current_store_id) THEN
        RAISE EXCEPTION 'Only a store administrator of the current store can transfer a client'
            USING ERRCODE = '42501';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.stores AS store_row
        WHERE store_row.id = p_store_id
          AND store_row.is_active
    ) THEN
        RAISE EXCEPTION 'The target store must be active'
            USING ERRCODE = '23514';
    END IF;
    IF NOT private.can_manage_store(p_store_id) THEN
        RAISE EXCEPTION 'Store administration permission is required on the target store'
            USING ERRCODE = '42501';
    END IF;

    IF v_current_store_id = p_store_id THEN
        RETURN v_current_assignment_id;
    END IF;

    v_assigned_at := GREATEST(
        v_assigned_at,
        v_current_assigned_at + interval '1 microsecond'
    );
    UPDATE public.client_store_assignments
    SET ended_at = v_assigned_at
    WHERE id = v_current_assignment_id;

    INSERT INTO public.client_store_assignments (
        client_id,
        store_id,
        assigned_by,
        assigned_at
    )
    VALUES (
        p_client_id,
        p_store_id,
        auth.uid(),
        v_assigned_at
    )
    RETURNING id INTO v_assignment_id;

    RETURN v_assignment_id;
END;
$$;

REVOKE ALL ON FUNCTION public.assign_client_to_store(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_client_to_store(uuid, uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 9. Store invitations
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.create_store_invitation(
    p_request_key uuid,
    p_store_id uuid,
    p_invited_email text,
    p_role text,
    p_expires_at timestamptz
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_email text := lower(btrim(COALESCE(p_invited_email, '')));
    v_invitation_id uuid;
    v_existing public.store_invitations%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.can_manage_store(p_store_id) THEN
        RAISE EXCEPTION 'Only a store owner or store administrator can invite teammates'
            USING ERRCODE = '42501';
    END IF;
    IF p_role NOT IN ('store_admin', 'stock_manager', 'order_manager') THEN
        RAISE EXCEPTION 'Invalid store invitation role'
            USING ERRCODE = '22023';
    END IF;
    IF char_length(v_email) > 254
        OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' THEN
        RAISE EXCEPTION 'A valid invitee email is required'
            USING ERRCODE = '22023';
    END IF;
    IF p_expires_at <= now() OR p_expires_at > now() + interval '30 days' THEN
        RAISE EXCEPTION 'Invitation expiration must be within 30 days'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.store_invitations
    SET status = 'expired'
    WHERE store_id = p_store_id
      AND status = 'pending'
      AND expires_at <= now();

    SELECT invitation.*
    INTO v_existing
    FROM public.store_invitations AS invitation
    WHERE invitation.request_key = p_request_key
    FOR UPDATE;
    IF FOUND THEN
        IF v_existing.store_id <> p_store_id
            OR v_existing.invited_email <> v_email
            OR v_existing.role <> p_role
            OR v_existing.invited_by <> auth.uid() THEN
            RAISE EXCEPTION 'Invitation request key was reused with different details'
                USING ERRCODE = '22023';
        END IF;
        RETURN v_existing.id;
    END IF;

    INSERT INTO public.store_invitations (
        request_key,
        store_id,
        invited_email,
        role,
        invited_by,
        expires_at
    )
    VALUES (
        p_request_key,
        p_store_id,
        v_email,
        p_role,
        auth.uid(),
        p_expires_at
    )
    RETURNING id INTO v_invitation_id;

    RETURN v_invitation_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_store_invitation(uuid, uuid, text, text, timestamptz)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_store_invitation(uuid, uuid, text, text, timestamptz)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.revoke_store_invitation(p_invitation_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_store_id uuid;
    v_status text;
BEGIN
    SELECT invitation.store_id, invitation.status
    INTO v_store_id, v_status
    FROM public.store_invitations AS invitation
    WHERE invitation.id = p_invitation_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation not found'
            USING ERRCODE = 'P0002';
    END IF;
    IF NOT private.can_view_invitation(v_store_id) THEN
        RAISE EXCEPTION 'Store administration permission is required'
            USING ERRCODE = '42501';
    END IF;
    IF v_status = 'revoked' THEN
        RETURN;
    END IF;
    IF v_status <> 'pending' THEN
        RAISE EXCEPTION 'Only a pending invitation can be revoked'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.store_invitations
    SET status = 'revoked',
        revoked_at = now()
    WHERE id = p_invitation_id;
END;
$$;

REVOKE ALL ON FUNCTION public.revoke_store_invitation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_store_invitation(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.expire_store_invitations(p_store_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_expired_count integer;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed()
        OR NOT private.can_view_invitation(p_store_id) THEN
        RAISE EXCEPTION 'Store administration permission is required'
            USING ERRCODE = '42501';
    END IF;

    UPDATE public.store_invitations
    SET status = 'expired'
    WHERE store_id = p_store_id
      AND status = 'pending'
      AND expires_at <= now();
    GET DIAGNOSTICS v_expired_count = ROW_COUNT;
    RETURN v_expired_count;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_store_invitations(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.expire_store_invitations(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.record_invitation_delivery(
    p_invitation_id uuid,
    p_delivery_state text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private
AS $$
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    IF p_delivery_state NOT IN ('sent', 'failed') THEN
        RAISE EXCEPTION 'Invalid invitation delivery state'
            USING ERRCODE = '22023';
    END IF;
    UPDATE public.store_invitations
    SET delivery_state = p_delivery_state
    WHERE id = p_invitation_id
      AND status = 'pending';
END;
$$;

CREATE OR REPLACE FUNCTION public.accept_store_invitation(p_invitation_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_invitation public.store_invitations%ROWTYPE;
    v_user auth.users%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;

    SELECT auth_user.*
    INTO v_user
    FROM auth.users AS auth_user
    WHERE auth_user.id = auth.uid();

    IF v_user.email IS NULL OR v_user.email_confirmed_at IS NULL THEN
        RAISE EXCEPTION 'The invited email identity must be verified'
            USING ERRCODE = '42501';
    END IF;

    SELECT invitation.*
    INTO v_invitation
    FROM public.store_invitations AS invitation
    WHERE invitation.id = p_invitation_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF lower(v_user.email) <> v_invitation.invited_email THEN
        RAISE EXCEPTION 'Authenticated email does not match the invitation'
            USING ERRCODE = '42501';
    END IF;

    IF v_invitation.status = 'accepted' THEN
        RAISE EXCEPTION 'This invitation has already been used'
            USING ERRCODE = '22023';
    END IF;
    IF v_invitation.expires_at <= now() AND v_invitation.status = 'pending' THEN
        UPDATE public.store_invitations
        SET status = 'expired'
        WHERE id = v_invitation.id;
        RETURN NULL;
    END IF;
    IF v_invitation.status <> 'pending' OR v_invitation.delivery_state <> 'sent' THEN
        RAISE EXCEPTION 'Invitation is expired, revoked, or no longer pending'
            USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM public.store_memberships AS inviter_membership
        JOIN public.stores AS store_row
          ON store_row.id = inviter_membership.store_id
         AND store_row.is_active
        WHERE inviter_membership.user_id = v_invitation.invited_by
          AND inviter_membership.store_id = v_invitation.store_id
          AND inviter_membership.role IN ('store_owner', 'store_admin')
          AND inviter_membership.status = 'active'
    ) THEN
        RAISE EXCEPTION 'The inviting administrator is no longer authorized'
            USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.store_memberships AS current_membership (user_id, store_id, role, status)
    VALUES (
        auth.uid(),
        v_invitation.store_id,
        v_invitation.role,
        'active'
    )
    ON CONFLICT (user_id, store_id) DO UPDATE
    SET role = EXCLUDED.role,
        status = 'active',
        updated_at = now()
    WHERE current_membership.status = 'revoked';

    IF NOT EXISTS (
        SELECT 1
        FROM public.store_memberships AS membership
        WHERE membership.user_id = auth.uid()
          AND membership.store_id = v_invitation.store_id
          AND membership.role = v_invitation.role
          AND membership.status = 'active'
    ) THEN
        RAISE EXCEPTION 'An active membership already exists with a different role'
            USING ERRCODE = '23505';
    END IF;

    UPDATE public.store_invitations
    SET status = 'accepted',
        auth_user_id = auth.uid(),
        accepted_at = now()
    WHERE id = v_invitation.id;

    RETURN v_invitation.store_id;
END;
$$;

REVOKE ALL ON FUNCTION public.accept_store_invitation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_store_invitation(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 10. Client provisioning RPCs and private service functions
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.create_client_from_store(
    p_provisioning_key uuid,
    p_store_id uuid,
    p_name text,
    p_business_contact_email text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_name text := btrim(COALESCE(p_name, ''));
    v_email text := lower(btrim(COALESCE(p_business_contact_email, '')));
    v_existing private.client_provisioning%ROWTYPE;
    v_client_id uuid;
    v_request jsonb;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.can_manage_store(p_store_id) THEN
        RAISE EXCEPTION 'An active store administered by the current user is required'
            USING ERRCODE = '42501';
    END IF;
    IF char_length(v_name) NOT BETWEEN 1 AND 160 OR v_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid client name is required'
            USING ERRCODE = '22023';
    END IF;
    IF char_length(v_email) > 254
        OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' THEN
        RAISE EXCEPTION 'A valid business contact email is required'
            USING ERRCODE = '22023';
    END IF;

    v_request := jsonb_build_object(
        'store_id', p_store_id,
        'name', v_name,
        'business_contact_email', v_email
    );

    SELECT provisioning.*
    INTO v_existing
    FROM private.client_provisioning AS provisioning
    WHERE provisioning.provisioning_key = p_provisioning_key
    FOR UPDATE;
    IF FOUND THEN
        IF v_existing.initial_request ->> 'store_id' IS DISTINCT FROM p_store_id::text THEN
            RAISE EXCEPTION 'Provisioning request is not available for this store'
                USING ERRCODE = '42501';
        END IF;
        IF v_existing.initial_request IS DISTINCT FROM v_request THEN
            RAISE EXCEPTION 'Idempotency key was already used with different client details'
                USING ERRCODE = '22023';
        END IF;
        RETURN v_existing.client_id;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended(v_email, 0));
    IF EXISTS (
        SELECT 1
        FROM private.client_provisioning AS provisioning
        WHERE provisioning.login_email = v_email
    ) OR EXISTS (
        SELECT 1
        FROM auth.users AS auth_user
        WHERE lower(auth_user.email) = v_email
    ) THEN
        RAISE EXCEPTION 'This email address is already associated with an account'
            USING ERRCODE = '23505';
    END IF;

    INSERT INTO public.clients (name, business_contact_email)
    VALUES (v_name, v_email)
    RETURNING id INTO v_client_id;

    INSERT INTO public.client_store_assignments (
        client_id,
        store_id,
        assigned_by
    )
    VALUES (v_client_id, p_store_id, auth.uid());

    INSERT INTO private.client_provisioning (
        client_id,
        provisioning_key,
        initial_request,
        login_email,
        owner_full_name,
        provisioned_by,
        status
    )
    VALUES (
        v_client_id,
        p_provisioning_key,
        v_request,
        v_email,
        v_name,
        auth.uid(),
        'pending'
    );

    RETURN v_client_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_client_from_store(uuid, uuid, text, text)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_client_from_store(uuid, uuid, text, text)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.update_pending_client_provisioning(
    p_provisioning_key uuid,
    p_store_id uuid,
    p_name text,
    p_business_contact_email text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_name text := btrim(COALESCE(p_name, ''));
    v_email text := lower(btrim(COALESCE(p_business_contact_email, '')));
    v_existing private.client_provisioning%ROWTYPE;
    v_request jsonb;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.can_manage_store(p_store_id) THEN
        RAISE EXCEPTION 'An active store administered by the current user is required'
            USING ERRCODE = '42501';
    END IF;
    IF char_length(v_name) NOT BETWEEN 1 AND 160 OR v_name ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'A valid client name is required'
            USING ERRCODE = '22023';
    END IF;
    IF char_length(v_email) > 254
        OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' THEN
        RAISE EXCEPTION 'A valid business contact email is required'
            USING ERRCODE = '22023';
    END IF;

    SELECT provisioning.*
    INTO v_existing
    FROM private.client_provisioning AS provisioning
    WHERE provisioning.provisioning_key = p_provisioning_key
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF v_existing.initial_request ->> 'store_id' IS DISTINCT FROM p_store_id::text THEN
        RAISE EXCEPTION 'Provisioning request is not available for this store'
            USING ERRCODE = '42501';
    END IF;

    v_request := jsonb_build_object(
        'store_id', p_store_id,
        'name', v_name,
        'business_contact_email', v_email
    );
    IF v_existing.initial_request IS DISTINCT FROM v_request THEN
        IF v_existing.status <> 'pending'
            OR v_existing.auth_user_id IS NOT NULL
            OR EXISTS (
                SELECT 1
                FROM auth.users AS auth_user
                WHERE auth_user.raw_app_meta_data ->> 'eccelenza_client_provisioning_key'
                    = p_provisioning_key::text
            ) THEN
            RAISE EXCEPTION 'This provisioning request cannot be changed after account creation started'
                USING ERRCODE = '22023';
        END IF;

        PERFORM pg_advisory_xact_lock(hashtextextended(v_email, 0));
        IF EXISTS (
            SELECT 1
            FROM private.client_provisioning AS provisioning
            WHERE provisioning.login_email = v_email
              AND provisioning.provisioning_key <> p_provisioning_key
        ) OR EXISTS (
            SELECT 1
            FROM auth.users AS auth_user
            WHERE lower(auth_user.email) = v_email
        ) THEN
            RAISE EXCEPTION 'This email address is already associated with an account'
                USING ERRCODE = '23505';
        END IF;

        UPDATE public.clients
        SET name = v_name,
            business_contact_email = v_email
        WHERE id = v_existing.client_id;
        UPDATE private.client_provisioning
        SET initial_request = v_request,
            login_email = v_email,
            owner_full_name = v_name
        WHERE client_id = v_existing.client_id;
    END IF;

    RETURN v_existing.client_id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_pending_client_provisioning(uuid, uuid, text, text)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_pending_client_provisioning(uuid, uuid, text, text)
    TO authenticated;

CREATE OR REPLACE FUNCTION private.claim_client_provisioning(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS TABLE (
    client_id uuid,
    login_email text,
    owner_full_name text,
    auth_user_id uuid,
    status text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
DECLARE
    v_provisioning private.client_provisioning%ROWTYPE;
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    SELECT provisioning.*
    INTO v_provisioning
    FROM private.client_provisioning AS provisioning
    WHERE provisioning.provisioning_key = p_provisioning_key
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Client provisioning request not found'
            USING ERRCODE = 'P0002';
    END IF;
    IF v_provisioning.status = 'active' THEN
        RETURN QUERY SELECT
            v_provisioning.client_id,
            v_provisioning.login_email,
            v_provisioning.owner_full_name,
            v_provisioning.auth_user_id,
            v_provisioning.status;
        RETURN;
    END IF;
    IF v_provisioning.provisioning_claim_token IS NOT NULL
        AND v_provisioning.provisioning_claimed_at > now() - interval '10 minutes' THEN
        RAISE EXCEPTION 'Client provisioning is already in progress'
            USING ERRCODE = '55P03';
    END IF;

    UPDATE private.client_provisioning AS target
    SET provisioning_claim_token = p_claim_token,
        provisioning_claimed_at = now(),
        updated_at = now()
    WHERE target.client_id = v_provisioning.client_id;

    RETURN QUERY SELECT
        v_provisioning.client_id,
        v_provisioning.login_email,
        v_provisioning.owner_full_name,
        v_provisioning.auth_user_id,
        v_provisioning.status;
END;
$$;

CREATE OR REPLACE FUNCTION private.find_client_provisioning_auth_user(
    p_provisioning_key uuid
)
RETURNS TABLE (auth_user_id uuid, email text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, auth
AS $$
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT auth_user.id, auth_user.email::text
    FROM auth.users AS auth_user
    WHERE auth_user.raw_app_meta_data ->> 'eccelenza_client_provisioning_key'
        = p_provisioning_key::text
    LIMIT 2;
END;
$$;

CREATE OR REPLACE FUNCTION private.release_client_provisioning_claim(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    UPDATE private.client_provisioning
    SET provisioning_claim_token = NULL,
        provisioning_claimed_at = NULL,
        updated_at = now()
    WHERE provisioning_key = p_provisioning_key
      AND provisioning_claim_token = p_claim_token;
END;
$$;

CREATE OR REPLACE FUNCTION private.complete_client_provisioning(
    p_provisioning_key uuid,
    p_auth_user_id uuid,
    p_claim_token uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_provisioning private.client_provisioning%ROWTYPE;
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    SELECT provisioning.*
    INTO v_provisioning
    FROM private.client_provisioning AS provisioning
    WHERE provisioning.provisioning_key = p_provisioning_key
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Client provisioning request not found'
            USING ERRCODE = 'P0002';
    END IF;
    IF v_provisioning.status = 'active'
        AND v_provisioning.auth_user_id = p_auth_user_id THEN
        RETURN v_provisioning.client_id;
    END IF;
    IF v_provisioning.provisioning_claim_token IS DISTINCT FROM p_claim_token THEN
        RAISE EXCEPTION 'Provisioning claim is no longer valid'
            USING ERRCODE = '40001';
    END IF;
    IF v_provisioning.auth_user_id IS NOT NULL
        AND v_provisioning.auth_user_id <> p_auth_user_id THEN
        RAISE EXCEPTION 'Provisioning request is already linked to another Auth account'
            USING ERRCODE = '23505';
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM auth.users AS auth_user
        WHERE auth_user.id = p_auth_user_id
          AND auth_user.raw_app_meta_data ->> 'eccelenza_client_provisioning_key'
              = p_provisioning_key::text
          AND lower(auth_user.email) = v_provisioning.login_email
    ) THEN
        RAISE EXCEPTION 'Auth account does not match this server provisioning request'
            USING ERRCODE = '42501';
    END IF;

    UPDATE public.clients
    SET owner_user_id = p_auth_user_id
    WHERE id = v_provisioning.client_id
      AND (owner_user_id IS NULL OR owner_user_id = p_auth_user_id);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Client account could not be linked to this Auth owner'
            USING ERRCODE = '23505';
    END IF;

    UPDATE private.client_provisioning
    SET auth_user_id = p_auth_user_id,
        status = 'active',
        last_credential_issued_at = now(),
        provisioning_claim_token = NULL,
        provisioning_claimed_at = NULL,
        updated_at = now()
    WHERE client_id = v_provisioning.client_id;
    RETURN v_provisioning.client_id;
END;
$$;

CREATE OR REPLACE FUNCTION private.start_client_credential_reissue(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS TABLE (
    auth_user_id uuid,
    login_email text,
    owner_full_name text,
    credential_generation integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
DECLARE
    v_provisioning private.client_provisioning%ROWTYPE;
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    SELECT provisioning.*
    INTO v_provisioning
    FROM private.client_provisioning AS provisioning
    WHERE provisioning.provisioning_key = p_provisioning_key
    FOR UPDATE;
    IF NOT FOUND OR v_provisioning.status <> 'active'
        OR v_provisioning.auth_user_id IS NULL THEN
        RAISE EXCEPTION 'Active client provisioning was not found'
            USING ERRCODE = 'P0002';
    END IF;
    IF v_provisioning.credential_claim_token IS NOT NULL
        AND v_provisioning.credential_claimed_at > now() - interval '10 minutes' THEN
        RAISE EXCEPTION 'Credential reissue is already in progress'
            USING ERRCODE = '55P03';
    END IF;

    UPDATE private.client_provisioning AS target
    SET credential_generation = target.credential_generation + 1,
        credential_claim_token = p_claim_token,
        credential_claimed_at = now(),
        updated_at = now()
    WHERE target.client_id = v_provisioning.client_id
    RETURNING
        target.auth_user_id,
        target.login_email,
        target.owner_full_name,
        target.credential_generation
    INTO auth_user_id, login_email, owner_full_name, credential_generation;
    RETURN NEXT;
END;
$$;

CREATE OR REPLACE FUNCTION private.mark_client_credential_issued(
    p_provisioning_key uuid,
    p_credential_generation integer,
    p_claim_token uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    UPDATE private.client_provisioning AS target
    SET last_credential_issued_at = now(),
        credential_claim_token = NULL,
        credential_claimed_at = NULL,
        updated_at = now()
    WHERE target.provisioning_key = p_provisioning_key
      AND target.credential_generation = p_credential_generation
      AND target.credential_claim_token = p_claim_token
      AND target.status = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Credential generation is no longer current'
            USING ERRCODE = '40001';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.release_client_credential_claim(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Service role required'
            USING ERRCODE = '42501';
    END IF;
    UPDATE private.client_provisioning
    SET credential_claim_token = NULL,
        credential_claimed_at = NULL,
        updated_at = now()
    WHERE provisioning_key = p_provisioning_key
      AND credential_claim_token = p_claim_token;
END;
$$;

REVOKE ALL ON FUNCTION private.record_invitation_delivery(uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.claim_client_provisioning(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.find_client_provisioning_auth_user(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.release_client_provisioning_claim(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.complete_client_provisioning(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.start_client_credential_reissue(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.mark_client_credential_issued(uuid, integer, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.release_client_credential_claim(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.record_invitation_delivery(uuid, text) TO service_role;
GRANT EXECUTE ON FUNCTION private.claim_client_provisioning(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.find_client_provisioning_auth_user(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.release_client_provisioning_claim(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.complete_client_provisioning(uuid, uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.start_client_credential_reissue(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.mark_client_credential_issued(uuid, integer, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.release_client_credential_claim(uuid, uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.service_get_client_provisioning_key(p_client_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN (
        SELECT provisioning.provisioning_key
        FROM private.client_provisioning AS provisioning
        WHERE provisioning.client_id = p_client_id
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.service_claim_client_provisioning(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS TABLE (
    client_id uuid,
    login_email text,
    owner_full_name text,
    auth_user_id uuid,
    status text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT *
    FROM private.claim_client_provisioning(p_provisioning_key, p_claim_token);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_find_client_provisioning_auth_user(
    p_provisioning_key uuid
)
RETURNS TABLE (auth_user_id uuid, email text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT *
    FROM private.find_client_provisioning_auth_user(p_provisioning_key);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_complete_client_provisioning(
    p_provisioning_key uuid,
    p_auth_user_id uuid,
    p_claim_token uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN private.complete_client_provisioning(
        p_provisioning_key,
        p_auth_user_id,
        p_claim_token
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.service_release_client_provisioning_claim(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    PERFORM private.release_client_provisioning_claim(p_provisioning_key, p_claim_token);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_start_client_credential_reissue(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS TABLE (
    auth_user_id uuid,
    login_email text,
    owner_full_name text,
    credential_generation integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT *
    FROM private.start_client_credential_reissue(p_provisioning_key, p_claim_token);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_mark_client_credential_issued(
    p_provisioning_key uuid,
    p_credential_generation integer,
    p_claim_token uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    PERFORM private.mark_client_credential_issued(
        p_provisioning_key,
        p_credential_generation,
        p_claim_token
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.service_release_client_credential_claim(
    p_provisioning_key uuid,
    p_claim_token uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    PERFORM private.release_client_credential_claim(p_provisioning_key, p_claim_token);
END;
$$;

CREATE OR REPLACE FUNCTION public.service_record_invitation_delivery(
    p_invitation_id uuid,
    p_delivery_state text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, private
AS $$
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'Service role required' USING ERRCODE = '42501';
    END IF;
    PERFORM private.record_invitation_delivery(p_invitation_id, p_delivery_state);
END;
$$;

REVOKE ALL ON FUNCTION public.service_get_client_provisioning_key(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_claim_client_provisioning(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_find_client_provisioning_auth_user(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_complete_client_provisioning(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_release_client_provisioning_claim(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_start_client_credential_reissue(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_mark_client_credential_issued(uuid, integer, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_release_client_credential_claim(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.service_record_invitation_delivery(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.service_get_client_provisioning_key(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_claim_client_provisioning(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_find_client_provisioning_auth_user(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_complete_client_provisioning(uuid, uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_release_client_provisioning_claim(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_start_client_credential_reissue(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_mark_client_credential_issued(uuid, integer, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_release_client_credential_claim(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.service_record_invitation_delivery(uuid, text) TO service_role;

-- ---------------------------------------------------------------------------
-- 11. Stock RPCs scoped to stores (product catalogue remains shared)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.adjust_store_stock(
    p_store_id uuid,
    p_lens_product_id uuid,
    p_movement_type text,
    p_quantity integer,
    p_reason text
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_stock public.store_stock%ROWTYPE;
    v_delta integer;
    v_new_quantity integer;
    v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.can_manage_store_stock(p_store_id) THEN
        RAISE EXCEPTION 'Stock manager or store administrator permission is required'
            USING ERRCODE = '42501';
    END IF;
    IF p_movement_type NOT IN ('IN', 'OUT', 'ADJUSTMENT') OR p_quantity = 0 THEN
        RAISE EXCEPTION 'Invalid stock movement'
            USING ERRCODE = '22023';
    END IF;
    IF p_movement_type IN ('IN', 'OUT') AND p_quantity < 0 THEN
        RAISE EXCEPTION 'IN and OUT quantities must be positive'
            USING ERRCODE = '22023';
    END IF;
    IF char_length(v_reason) NOT BETWEEN 1 AND 500 THEN
        RAISE EXCEPTION 'A stock movement reason is required'
            USING ERRCODE = '22023';
    END IF;

    SELECT stock.*
    INTO v_stock
    FROM public.store_stock AS stock
    WHERE stock.store_id = p_store_id
      AND stock.lens_product_id = p_lens_product_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lens reference is not stocked at this store'
            USING ERRCODE = 'P0002';
    END IF;

    v_delta := CASE
        WHEN p_movement_type = 'IN' THEN p_quantity
        WHEN p_movement_type = 'OUT' THEN -p_quantity
        ELSE p_quantity
    END;
    v_new_quantity := v_stock.quantity_on_hand + v_delta;
    IF v_new_quantity < 0 THEN
        RAISE EXCEPTION 'Stock cannot become negative'
            USING ERRCODE = '23514';
    END IF;

    UPDATE public.store_stock
    SET quantity_on_hand = v_new_quantity,
        updated_at = now()
    WHERE id = v_stock.id;

    INSERT INTO public.stock_movements (
        store_id,
        lens_product_id,
        created_by,
        movement_type,
        quantity_change,
        quantity_after,
        reason
    )
    VALUES (
        p_store_id,
        p_lens_product_id,
        auth.uid(),
        p_movement_type,
        v_delta,
        v_new_quantity,
        v_reason
    );

    RETURN v_new_quantity;
END;
$$;

REVOKE ALL ON FUNCTION public.adjust_store_stock(uuid, uuid, text, integer, text)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adjust_store_stock(uuid, uuid, text, integer, text)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.add_store_lens_product(
    p_store_id uuid,
    p_lens_type text,
    p_refraction_index numeric,
    p_side_of_eye text,
    p_sphere numeric,
    p_cylinder numeric,
    p_axis smallint,
    p_addition numeric,
    p_treatment_ids integer[],
    p_opening_quantity integer
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_treatment_ids integer[] := ARRAY(
        SELECT DISTINCT treatment_id
        FROM unnest(COALESCE(p_treatment_ids, ARRAY[]::integer[])) AS selected(treatment_id)
        ORDER BY treatment_id
    );
    v_product_id uuid;
    v_fingerprint text;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.can_manage_store_stock(p_store_id) THEN
        RAISE EXCEPTION 'Stock manager or store administrator permission is required'
            USING ERRCODE = '42501';
    END IF;
    IF p_lens_type IS NULL
        OR p_lens_type NOT IN ('UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX')
        OR p_side_of_eye IS NULL
        OR p_side_of_eye NOT IN ('UNIVERSAL', 'LEFT', 'RIGHT')
        OR p_refraction_index IS NULL OR p_refraction_index <= 0
        OR p_sphere IS NULL OR p_sphere NOT BETWEEN -40 AND 40
        OR p_cylinder IS NULL OR p_cylinder NOT BETWEEN -20 AND 20
        OR p_opening_quantity IS NULL OR p_opening_quantity < 0 THEN
        RAISE EXCEPTION 'Invalid optical reference or opening stock quantity'
            USING ERRCODE = '22023';
    END IF;
    IF p_axis IS NOT NULL AND p_axis NOT BETWEEN 0 AND 180 THEN
        RAISE EXCEPTION 'Axis must be between 0 and 180'
            USING ERRCODE = '22023';
    END IF;
    IF p_lens_type = 'PROGRESSIF' AND (p_addition IS NULL OR p_addition <= 0) THEN
        RAISE EXCEPTION 'Progressive lenses require a positive addition'
            USING ERRCODE = '22023';
    END IF;
    IF p_lens_type <> 'PROGRESSIF' AND p_addition IS NOT NULL AND p_addition <= 0 THEN
        RAISE EXCEPTION 'Addition must be positive when supplied'
            USING ERRCODE = '22023';
    END IF;
    IF cardinality(v_treatment_ids) <> (
        SELECT count(*)::integer
        FROM public.treatments AS treatment
        WHERE treatment.id = ANY (v_treatment_ids)
          AND treatment.is_selectable
    ) THEN
        RAISE EXCEPTION 'An unknown or unavailable treatment was selected'
            USING ERRCODE = '22023';
    END IF;

    v_fingerprint := md5(jsonb_build_object(
        'lens_type', p_lens_type,
        'refraction_index', p_refraction_index,
        'side_of_eye', p_side_of_eye,
        'sphere', p_sphere,
        'cylinder', p_cylinder,
        'axis', p_axis,
        'addition', p_addition,
        'treatment_ids', v_treatment_ids
    )::text);
    PERFORM pg_advisory_xact_lock(hashtext(v_fingerprint));

    SELECT product.id
    INTO v_product_id
    FROM public.lens_products AS product
    WHERE product.lens_type = p_lens_type
      AND product.refraction_index = p_refraction_index
      AND product.side_of_eye = p_side_of_eye
      AND product.sphere = p_sphere
      AND product.cylinder = p_cylinder
      AND product.axis IS NOT DISTINCT FROM p_axis
      AND product.addition IS NOT DISTINCT FROM p_addition
      AND COALESCE((
          SELECT array_agg(mapping.treatment_id ORDER BY mapping.treatment_id)
          FROM public.lens_product_treatments AS mapping
          WHERE mapping.lens_product_id = product.id
      ), ARRAY[]::integer[]) = v_treatment_ids
    LIMIT 1;

    IF v_product_id IS NULL THEN
        INSERT INTO public.lens_products (
            lens_type,
            refraction_index,
            side_of_eye,
            sphere,
            cylinder,
            axis,
            addition
        )
        VALUES (
            p_lens_type,
            p_refraction_index,
            p_side_of_eye,
            p_sphere,
            p_cylinder,
            p_axis,
            p_addition
        )
        RETURNING id INTO v_product_id;

        INSERT INTO public.lens_product_treatments (lens_product_id, treatment_id)
        SELECT v_product_id, treatment_id
        FROM unnest(v_treatment_ids) AS selected(treatment_id);
    END IF;

    INSERT INTO public.store_stock (
        store_id,
        lens_product_id,
        quantity_on_hand
    )
    VALUES (p_store_id, v_product_id, p_opening_quantity);

    IF p_opening_quantity > 0 THEN
        INSERT INTO public.stock_movements (
            store_id,
            lens_product_id,
            created_by,
            movement_type,
            quantity_change,
            quantity_after,
            reason
        )
        VALUES (
            p_store_id,
            v_product_id,
            auth.uid(),
            'IN',
            p_opening_quantity,
            p_opening_quantity,
            'Opening stock'
        );
    END IF;

    RETURN v_product_id;
END;
$$;

REVOKE ALL ON FUNCTION public.add_store_lens_product(
    uuid, text, numeric, text, numeric, numeric, smallint, numeric, integer[], integer
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_store_lens_product(
    uuid, text, numeric, text, numeric, numeric, smallint, numeric, integer[], integer
) TO authenticated;

-- ---------------------------------------------------------------------------
-- 12. Client orders and order processing
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.place_client_order(
    p_client_id uuid,
    p_reference text,
    p_customer_name text,
    p_customer_phone text,
    p_items jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_store_id uuid;
    v_order_id uuid;
    v_item jsonb;
    v_rx jsonb;
    v_item_id uuid;
    v_lens_type text;
    v_lens_design text;
    v_refraction_index numeric;
    v_mount_height numeric;
    v_quantity integer;
    v_allow_backorder boolean;
    v_is_backorder boolean;
    v_treatment_ids integer[];
    v_product_id uuid;
    v_requested integer;
    v_available integer;
    v_rx_ordinality integer;
    v_rx_count integer;
    v_distinct_eyes integer;
    v_stock_request record;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    IF NOT private.is_client_owner(p_client_id) THEN
        RAISE EXCEPTION 'An active client owner account is required to place this order'
            USING ERRCODE = '42501';
    END IF;
    IF jsonb_typeof(p_items) <> 'array'
        OR jsonb_array_length(p_items) NOT BETWEEN 1 AND 20 THEN
        RAISE EXCEPTION 'An order must contain between one and twenty lens items'
            USING ERRCODE = '22023';
    END IF;

    SELECT assignment.store_id
    INTO v_store_id
    FROM public.client_store_assignments AS assignment
    JOIN public.stores AS store_row
      ON store_row.id = assignment.store_id
     AND store_row.is_active
    WHERE assignment.client_id = p_client_id
      AND assignment.ended_at IS NULL
    FOR SHARE OF assignment;

    IF v_store_id IS NULL THEN
        RAISE EXCEPTION 'The client has no active store assignment'
            USING ERRCODE = '23514';
    END IF;

    PERFORM stock.id
    FROM public.store_stock AS stock
    WHERE stock.store_id = v_store_id
    ORDER BY stock.lens_product_id
    FOR UPDATE OF stock;

    INSERT INTO public.orders (
        client_id,
        store_id,
        created_by,
        reference,
        customer_name,
        customer_phone
    )
    VALUES (
        p_client_id,
        v_store_id,
        auth.uid(),
        NULLIF(btrim(p_reference), ''),
        NULLIF(btrim(p_customer_name), ''),
        NULLIF(btrim(p_customer_phone), '')
    )
    RETURNING id INTO v_order_id;

    FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
    LOOP
        v_lens_type := upper(btrim(COALESCE(v_item ->> 'lens_type', '')));
        v_lens_design := NULLIF(btrim(v_item ->> 'lens_design'), '');
        v_refraction_index := NULLIF(v_item ->> 'refraction_index', '')::numeric;
        v_mount_height := NULLIF(v_item ->> 'mount_height', '')::numeric;
        v_quantity := NULLIF(v_item ->> 'quantity', '')::integer;
        v_allow_backorder := COALESCE((v_item ->> 'allow_backorder')::boolean, false);

        IF v_lens_type NOT IN ('UNIFOCAL', 'PROGRESSIF', 'BIFOCAUX', 'EYEZEN', 'MYOPIX')
            OR v_refraction_index IS NULL
            OR v_refraction_index <= 0
            OR v_quantity IS NULL
            OR v_quantity <= 0 THEN
            RAISE EXCEPTION 'Invalid lens type, refractive index, or quantity'
                USING ERRCODE = '22023';
        END IF;
        IF v_mount_height IS NOT NULL AND v_mount_height <= 0 THEN
            RAISE EXCEPTION 'Mount height must be positive'
                USING ERRCODE = '22023';
        END IF;
        IF v_lens_type = 'PROGRESSIF' AND v_mount_height IS NULL THEN
            RAISE EXCEPTION 'Progressive orders require mount height'
                USING ERRCODE = '22023';
        END IF;
        IF jsonb_typeof(v_item -> 'prescriptions') <> 'array'
            OR jsonb_array_length(v_item -> 'prescriptions') NOT BETWEEN 1 AND 2 THEN
            RAISE EXCEPTION 'Each lens item requires one or two eye prescriptions'
                USING ERRCODE = '22023';
        END IF;

        SELECT count(*), count(DISTINCT upper(btrim(value ->> 'side_of_eye')))
        INTO v_rx_count, v_distinct_eyes
        FROM jsonb_array_elements(v_item -> 'prescriptions');
        IF v_rx_count <> v_distinct_eyes OR EXISTS (
            SELECT 1
            FROM jsonb_array_elements(v_item -> 'prescriptions') AS rx(value)
            WHERE upper(btrim(COALESCE(rx.value ->> 'side_of_eye', ''))) NOT IN ('RIGHT', 'LEFT')
                OR NULLIF(rx.value ->> 'sphere', '') IS NULL
        ) THEN
            RAISE EXCEPTION 'Prescription eye sides must be unique RIGHT/LEFT values with sphere'
                USING ERRCODE = '22023';
        END IF;
        IF v_lens_type = 'PROGRESSIF' AND EXISTS (
            SELECT 1
            FROM jsonb_array_elements(v_item -> 'prescriptions') AS rx(value)
            WHERE NULLIF(rx.value ->> 'addition', '')::numeric IS NULL
               OR NULLIF(rx.value ->> 'addition', '')::numeric <= 0
        ) THEN
            RAISE EXCEPTION 'Progressive prescriptions require a positive addition'
                USING ERRCODE = '22023';
        END IF;

        v_treatment_ids := ARRAY(
            SELECT DISTINCT value::integer
            FROM jsonb_array_elements_text(
                COALESCE(v_item -> 'treatment_ids', '[]'::jsonb)
            )
        );
        IF cardinality(v_treatment_ids) <> (
            SELECT count(DISTINCT treatment.id)
            FROM public.treatments AS treatment
            WHERE treatment.id = ANY (v_treatment_ids)
        ) THEN
            RAISE EXCEPTION 'An order contains an unknown treatment'
                USING ERRCODE = '22023';
        END IF;

        v_is_backorder := false;
        FOR v_rx, v_rx_ordinality IN
            SELECT value, ordinality::integer
            FROM jsonb_array_elements(v_item -> 'prescriptions')
                WITH ORDINALITY AS prescription(value, ordinality)
        LOOP
            v_product_id := NULLIF(v_rx ->> 'stock_lens_product_id', '')::uuid;
            SELECT product.id, stock.quantity_on_hand
            INTO v_product_id, v_available
            FROM public.lens_products AS product
            JOIN public.store_stock AS stock
              ON stock.lens_product_id = product.id
             AND stock.store_id = v_store_id
            WHERE (v_product_id IS NULL OR product.id = v_product_id)
              AND product.lens_type = v_lens_type
              AND product.refraction_index = v_refraction_index
              AND product.sphere = (v_rx ->> 'sphere')::numeric
              AND product.cylinder = COALESCE(NULLIF(v_rx ->> 'cylinder', '')::numeric, 0)
              AND product.side_of_eye IN (
                  upper(btrim(v_rx ->> 'side_of_eye')),
                  'UNIVERSAL'
              )
              AND product.addition IS NOT DISTINCT FROM
                  NULLIF(v_rx ->> 'addition', '')::numeric
              AND (
                  product.axis IS NULL
                  OR product.axis = NULLIF(v_rx ->> 'axis', '')::smallint
              )
              AND (
                  SELECT count(*)
                  FROM public.lens_product_treatments AS mapping
                  WHERE mapping.lens_product_id = product.id
              ) = cardinality(v_treatment_ids)
              AND NOT EXISTS (
                  SELECT 1
                  FROM public.lens_product_treatments AS mapping
                  WHERE mapping.lens_product_id = product.id
                    AND NOT (mapping.treatment_id = ANY (v_treatment_ids))
              )
            ORDER BY (stock.quantity_on_hand >= v_quantity) DESC,
                     (product.side_of_eye = upper(btrim(v_rx ->> 'side_of_eye'))) DESC,
                     stock.quantity_on_hand DESC,
                     product.id
            LIMIT 1;

            IF NOT FOUND THEN
                v_is_backorder := true;
                CONTINUE;
            END IF;

            v_item := jsonb_set(
                v_item,
                ARRAY['prescriptions', (v_rx_ordinality - 1)::text, 'stock_lens_product_id'],
                to_jsonb(v_product_id::text),
                true
            );
            v_requested := v_quantity;
            IF v_available < v_requested THEN
                v_is_backorder := true;
            END IF;
        END LOOP;

        FOR v_stock_request IN
            SELECT
                NULLIF(prescription.value ->> 'stock_lens_product_id', '')::uuid AS product_id,
                count(*)::integer * v_quantity AS requested_quantity
            FROM jsonb_array_elements(v_item -> 'prescriptions') AS prescription(value)
            WHERE NULLIF(prescription.value ->> 'stock_lens_product_id', '') IS NOT NULL
            GROUP BY 1
        LOOP
            SELECT stock.quantity_on_hand
            INTO v_available
            FROM public.store_stock AS stock
            WHERE stock.store_id = v_store_id
              AND stock.lens_product_id = v_stock_request.product_id;

            IF v_available < v_stock_request.requested_quantity THEN
                v_is_backorder := true;
            END IF;
        END LOOP;

        IF v_is_backorder AND NOT v_allow_backorder THEN
            RAISE EXCEPTION 'Insufficient or incompatible store stock'
                USING ERRCODE = '23514';
        END IF;

        INSERT INTO public.order_items (
            order_id,
            lens_type,
            lens_design,
            refraction_index,
            mount_height,
            quantity,
            is_backorder
        )
        VALUES (
            v_order_id,
            v_lens_type,
            v_lens_design,
            v_refraction_index,
            v_mount_height,
            v_quantity,
            v_is_backorder
        )
        RETURNING id INTO v_item_id;

        FOR v_rx IN SELECT value FROM jsonb_array_elements(v_item -> 'prescriptions')
        LOOP
            INSERT INTO public.order_prescriptions (
                order_item_id,
                side_of_eye,
                sphere,
                cylinder,
                axis,
                addition,
                stock_lens_product_id
            )
            VALUES (
                v_item_id,
                upper(btrim(v_rx ->> 'side_of_eye')),
                (v_rx ->> 'sphere')::numeric,
                COALESCE(NULLIF(v_rx ->> 'cylinder', '')::numeric, 0),
                NULLIF(v_rx ->> 'axis', '')::smallint,
                NULLIF(v_rx ->> 'addition', '')::numeric,
                NULLIF(v_rx ->> 'stock_lens_product_id', '')::uuid
            );
        END LOOP;

        INSERT INTO public.order_item_treatments (order_item_id, treatment_id)
        SELECT v_item_id, treatment_id
        FROM unnest(v_treatment_ids) AS treatment_id
        ON CONFLICT DO NOTHING;

        FOR v_stock_request IN
            SELECT
                NULLIF(rx.value ->> 'stock_lens_product_id', '')::uuid AS product_id,
                count(*)::integer * v_quantity AS requested_quantity
            FROM jsonb_array_elements(v_item -> 'prescriptions') AS rx(value)
            WHERE NULLIF(rx.value ->> 'stock_lens_product_id', '') IS NOT NULL
            GROUP BY 1
            ORDER BY 1
        LOOP
            SELECT stock.quantity_on_hand
            INTO v_available
            FROM public.store_stock AS stock
            WHERE stock.store_id = v_store_id
              AND stock.lens_product_id = v_stock_request.product_id
            FOR UPDATE;

            IF v_available IS NOT NULL
                AND NOT v_is_backorder
                AND v_available >= v_stock_request.requested_quantity THEN
                v_available := v_available - v_stock_request.requested_quantity;
                UPDATE public.store_stock
                SET quantity_on_hand = v_available,
                    updated_at = now()
                WHERE store_id = v_store_id
                  AND lens_product_id = v_stock_request.product_id;

                INSERT INTO public.stock_movements (
                    store_id,
                    lens_product_id,
                    created_by,
                    movement_type,
                    quantity_change,
                    requested_quantity,
                    quantity_after,
                    reason,
                    order_id
                )
                VALUES (
                    v_store_id,
                    v_stock_request.product_id,
                    auth.uid(),
                    'ORDER',
                    -v_stock_request.requested_quantity,
                    0,
                    v_available,
                    'Order stock deduction',
                    v_order_id
                );
            ELSIF v_is_backorder AND v_available IS NOT NULL THEN
                INSERT INTO public.stock_movements (
                    store_id,
                    lens_product_id,
                    created_by,
                    movement_type,
                    quantity_change,
                    requested_quantity,
                    quantity_after,
                    reason,
                    order_id
                )
                VALUES (
                    v_store_id,
                    v_stock_request.product_id,
                    auth.uid(),
                    'BACKORDER',
                    0,
                    v_stock_request.requested_quantity,
                    v_available,
                    'Order backorder',
                    v_order_id
                );
            END IF;
        END LOOP;
    END LOOP;

    RETURN v_order_id;
END;
$$;

REVOKE ALL ON FUNCTION public.place_client_order(uuid, text, text, text, jsonb)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.place_client_order(uuid, text, text, text, jsonb)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.start_order_processing(p_order_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_store_id uuid;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    SELECT order_row.store_id
    INTO v_store_id
    FROM public.orders AS order_row
    WHERE order_row.id = p_order_id
      AND order_row.status = 'pending'
    FOR UPDATE;
    IF NOT FOUND OR NOT private.can_manage_store_orders(v_store_id) THEN
        RAISE EXCEPTION 'Order is unavailable or store order permission is missing'
            USING ERRCODE = '42501';
    END IF;

    UPDATE public.orders
    SET status = 'processing',
        processing_started_at = now(),
        processing_started_by = auth.uid()
    WHERE id = p_order_id;
    RETURN p_order_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_order_delivery(p_order_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_store_id uuid;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication is required'
            USING ERRCODE = '42501';
    END IF;
    SELECT order_row.store_id
    INTO v_store_id
    FROM public.orders AS order_row
    WHERE order_row.id = p_order_id
      AND order_row.status = 'processing'
    FOR UPDATE;
    IF NOT FOUND OR NOT private.can_manage_store_orders(v_store_id) THEN
        RAISE EXCEPTION 'Order is unavailable or store order permission is missing'
            USING ERRCODE = '42501';
    END IF;

    UPDATE public.orders
    SET status = 'delivered',
        delivered_at = now()
    WHERE id = p_order_id;
    RETURN p_order_id;
END;
$$;

REVOKE ALL ON FUNCTION public.start_order_processing(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_order_delivery(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.start_order_processing(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_order_delivery(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 13. Documentation
-- ---------------------------------------------------------------------------

COMMENT ON TABLE public.stores IS
    'Independent stores; each store has its own members, clients, stock and orders.';
COMMENT ON TABLE public.profiles IS
    'One account profile per Supabase Auth user; store roles live in store_memberships.';
COMMENT ON TABLE public.store_memberships IS
    'User-to-store membership; a user may belong to several stores with one role per store.';
COMMENT ON TABLE public.clients IS
    'Client attached to a store through client_store_assignments; owner_user_id links the client login account.';
COMMENT ON TABLE public.client_store_assignments IS
    'Append-only client transfer history with at most one current store per client.';
COMMENT ON TABLE public.store_invitations IS
    'Server-managed invitation lifecycle targeting a store; creates a membership only after acceptance.';
COMMENT ON TABLE public.store_stock IS
    'Independent quantity balance for one lens catalogue product at one store.';
COMMENT ON TABLE public.stock_movements IS
    'Append-only stock history; balance changes and movement rows are committed together.';
COMMENT ON TABLE public.orders IS
    'Client order with store_id snapshotted at creation, independent of later client transfer.';
COMMENT ON FUNCTION public.place_client_order(uuid, text, text, text, jsonb) IS
    'Resolves the client current store server-side, snapshots store_id, and commits order plus stock changes atomically.';
COMMENT ON FUNCTION public.assign_client_to_store(uuid, uuid) IS
    'Closes the current client store assignment and appends a new history row; orders keep their original store_id.';
COMMENT ON FUNCTION public.create_store_invitation(uuid, uuid, text, text, timestamptz) IS
    'Creates a pending store invitation; no membership exists until acceptance.';
COMMENT ON FUNCTION public.accept_store_invitation(uuid) IS
    'Accepts a single-use store invitation and creates the store membership.';

COMMIT;
