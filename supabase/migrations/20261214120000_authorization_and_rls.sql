CREATE OR REPLACE FUNCTION private.business_access_allowed()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, auth, private
AS $$
    SELECT auth.uid() IS NOT NULL
       AND NOT EXISTS (
            SELECT 1
            FROM private.user_security_state AS state
            WHERE state.user_id = auth.uid()
              AND state.password_change_required
       );
$$;

CREATE OR REPLACE FUNCTION private.password_change_required()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, auth, private
AS $$
    SELECT auth.uid() IS NOT NULL
       AND EXISTS (
            SELECT 1
            FROM private.user_security_state AS state
            WHERE state.user_id = auth.uid()
              AND state.password_change_required
       );
$$;

CREATE OR REPLACE FUNCTION private.has_org_role(
    p_organization_id uuid,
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
            FROM public.memberships AS membership
            WHERE membership.user_id = auth.uid()
              AND membership.organization_id = p_organization_id
              AND membership.status = 'active'
              AND (p_roles IS NULL OR membership.role = ANY (p_roles))
       );
$$;

CREATE OR REPLACE FUNCTION private.is_company_admin(p_company_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.organizations AS company
        WHERE company.id = p_company_id
          AND company.type = 'company'
          AND company.is_active
    ) AND private.has_org_role(p_company_id, ARRAY['company_admin']::text[]);
$$;

CREATE OR REPLACE FUNCTION private.has_branch_role(
    p_branch_id uuid,
    p_roles text[] DEFAULT NULL
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.branches AS branch
        JOIN public.organizations AS branch_org
          ON branch_org.id = branch.organization_id
        JOIN public.organizations AS company_org
          ON company_org.id = branch.parent_company_id
        WHERE branch.organization_id = p_branch_id
          AND branch_org.is_active
          AND company_org.is_active
    ) AND private.has_org_role(p_branch_id, p_roles);
$$;

CREATE OR REPLACE FUNCTION private.is_client_owner(p_client_organization_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.client_organizations AS client
        WHERE client.organization_id = p_client_organization_id
          AND EXISTS (
              SELECT 1
              FROM public.organizations AS client_org
              JOIN public.organizations AS company_org
                ON company_org.id = client.company_id
              WHERE client_org.id = client.organization_id
                AND client_org.is_active
                AND company_org.is_active
          )
    ) AND private.has_org_role(
        p_client_organization_id,
        ARRAY['owner']::text[]
    );
$$;

CREATE OR REPLACE FUNCTION private.can_view_client(p_client_organization_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.is_client_owner(p_client_organization_id)
        OR EXISTS (
            SELECT 1
            FROM public.client_organizations AS client
            WHERE client.organization_id = p_client_organization_id
              AND private.is_company_admin(client.company_id)
        )
        OR EXISTS (
            SELECT 1
            FROM public.client_branch_assignments AS assignment
            WHERE assignment.client_organization_id = p_client_organization_id
              AND assignment.ended_at IS NULL
              AND private.has_branch_role(
                    assignment.branch_organization_id,
                    ARRAY['branch_admin', 'order_manager']::text[]
              )
        );
$$;

CREATE OR REPLACE FUNCTION private.can_manage_client(p_client_organization_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.client_organizations AS client
        WHERE client.organization_id = p_client_organization_id
          AND private.is_company_admin(client.company_id)
    )
    OR EXISTS (
        SELECT 1
        FROM public.client_branch_assignments AS assignment
        WHERE assignment.client_organization_id = p_client_organization_id
          AND assignment.ended_at IS NULL
          AND private.has_branch_role(
                assignment.branch_organization_id,
                ARRAY['branch_admin']::text[]
          )
    );
$$;

CREATE OR REPLACE FUNCTION private.can_view_organization(p_organization_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_type text;
    v_parent_id uuid;
BEGIN
    IF NOT private.business_access_allowed() THEN
        RETURN false;
    END IF;

    SELECT organization.type
    INTO v_type
    FROM public.organizations AS organization
    WHERE organization.id = p_organization_id;

    IF NOT FOUND THEN
        RETURN false;
    END IF;

    IF v_type = 'company' THEN
        RETURN private.is_company_admin(p_organization_id);
    ELSIF v_type = 'branch' THEN
        SELECT branch.parent_company_id
        INTO v_parent_id
        FROM public.branches AS branch
        WHERE branch.organization_id = p_organization_id;
        RETURN private.has_branch_role(p_organization_id)
            OR private.is_company_admin(v_parent_id);
    ELSIF v_type = 'client' THEN
        RETURN private.can_view_client(p_organization_id);
    END IF;

    RETURN false;
END;
$$;

CREATE OR REPLACE FUNCTION private.can_view_membership(
    p_organization_id uuid,
    p_member_user_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_type text;
    v_parent_id uuid;
BEGIN
    IF NOT private.business_access_allowed() THEN
        RETURN false;
    END IF;

    IF p_member_user_id = auth.uid() THEN
        RETURN true;
    END IF;

    SELECT organization.type
    INTO v_type
    FROM public.organizations AS organization
    WHERE organization.id = p_organization_id;

    IF v_type = 'company' THEN
        RETURN private.is_company_admin(p_organization_id);
    ELSIF v_type = 'branch' THEN
        SELECT branch.parent_company_id
        INTO v_parent_id
        FROM public.branches AS branch
        WHERE branch.organization_id = p_organization_id;
        RETURN private.has_branch_role(
                p_organization_id,
                ARRAY['branch_admin']::text[]
            )
            OR private.is_company_admin(v_parent_id);
    ELSIF v_type = 'client' THEN
        SELECT client.company_id
        INTO v_parent_id
        FROM public.client_organizations AS client
        WHERE client.organization_id = p_organization_id;
        RETURN private.is_company_admin(v_parent_id);
    END IF;

    RETURN false;
END;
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
                FROM public.memberships AS target_membership
                JOIN public.organizations AS organization
                  ON organization.id = target_membership.organization_id
                LEFT JOIN public.branches AS branch
                  ON branch.organization_id = organization.id
                LEFT JOIN public.client_organizations AS client
                  ON client.organization_id = organization.id
                WHERE target_membership.user_id = p_profile_user_id
                  AND target_membership.status = 'active'
                  AND (
                      private.has_org_role(organization.id)
                      OR (
                          organization.type = 'branch'
                          AND private.is_company_admin(branch.parent_company_id)
                      )
                      OR (
                          organization.type = 'client'
                          AND private.is_company_admin(client.company_id)
                      )
                  )
            )
       );
$$;

CREATE OR REPLACE FUNCTION private.can_view_order(
    p_client_organization_id uuid,
    p_branch_organization_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.is_client_owner(p_client_organization_id)
        OR private.has_branch_role(
            p_branch_organization_id,
            ARRAY['branch_admin', 'order_manager']::text[]
        );
$$;

CREATE OR REPLACE FUNCTION private.can_view_invitation(p_branch_organization_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
    SELECT private.has_branch_role(
            p_branch_organization_id,
            ARRAY['branch_admin']::text[]
        )
        OR EXISTS (
            SELECT 1
            FROM public.branches AS branch
            WHERE branch.organization_id = p_branch_organization_id
              AND private.is_company_admin(branch.parent_company_id)
        );
$$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.business_access_allowed() TO authenticated;
GRANT EXECUTE ON FUNCTION private.password_change_required() TO authenticated;
GRANT EXECUTE ON FUNCTION private.has_org_role(uuid, text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_company_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.has_branch_role(uuid, text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_client_owner(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_manage_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_organization(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_membership(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_profile(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_order(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_view_invitation(uuid) TO authenticated;

ALTER TABLE public.organizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.branches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.client_organizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.client_branch_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.branch_invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.treatments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lens_products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lens_product_treatments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.branch_stock ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_prescriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_item_treatments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.company_signup_provisioning ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.user_security_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.client_provisioning ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT UPDATE (full_name) ON public.profiles TO authenticated;
GRANT UPDATE (name, is_active) ON public.organizations TO authenticated;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;
GRANT ALL ON ALL TABLES IN SCHEMA private TO service_role;

CREATE POLICY organizations_read_authorized
    ON public.organizations FOR SELECT TO authenticated
    USING (private.can_view_organization(id));
CREATE POLICY organizations_update_authorized
    ON public.organizations FOR UPDATE TO authenticated
    USING (
        (type = 'company' AND private.is_company_admin(id))
        OR (
            type = 'branch'
            AND (
                private.has_branch_role(id, ARRAY['branch_admin']::text[])
                OR EXISTS (
                    SELECT 1 FROM public.branches AS branch
                    WHERE branch.organization_id = id
                      AND private.is_company_admin(branch.parent_company_id)
                )
            )
        )
        OR (type = 'client' AND private.can_manage_client(id))
    )
    WITH CHECK (
        (type = 'company' AND private.is_company_admin(id))
        OR (
            type = 'branch'
            AND (
                private.has_branch_role(id, ARRAY['branch_admin']::text[])
                OR EXISTS (
                    SELECT 1 FROM public.branches AS branch
                    WHERE branch.organization_id = id
                      AND private.is_company_admin(branch.parent_company_id)
                )
            )
        )
        OR (type = 'client' AND private.can_manage_client(id))
    );

CREATE POLICY profiles_read_authorized
    ON public.profiles FOR SELECT TO authenticated
    USING (private.can_view_profile(id));
CREATE POLICY profiles_update_self
    ON public.profiles FOR UPDATE TO authenticated
    USING (id = auth.uid())
    WITH CHECK (id = auth.uid());

CREATE POLICY memberships_read_authorized
    ON public.memberships FOR SELECT TO authenticated
    USING (private.can_view_membership(organization_id, user_id));

CREATE POLICY branches_read_authorized
    ON public.branches FOR SELECT TO authenticated
    USING (
        private.is_company_admin(parent_company_id)
        OR private.has_branch_role(organization_id)
    );

CREATE POLICY client_organizations_read_authorized
    ON public.client_organizations FOR SELECT TO authenticated
    USING (private.can_view_client(organization_id));

CREATE POLICY client_branch_assignments_read_authorized
    ON public.client_branch_assignments FOR SELECT TO authenticated
    USING (private.can_view_client(client_organization_id));

CREATE POLICY branch_invitations_read_authorized
    ON public.branch_invitations FOR SELECT TO authenticated
    USING (private.can_view_invitation(branch_organization_id));

CREATE POLICY treatments_read_authenticated
    ON public.treatments FOR SELECT TO authenticated
    USING (private.business_access_allowed());
CREATE POLICY lens_products_read_authenticated
    ON public.lens_products FOR SELECT TO authenticated
    USING (private.business_access_allowed());
CREATE POLICY lens_product_treatments_read_authenticated
    ON public.lens_product_treatments FOR SELECT TO authenticated
    USING (private.business_access_allowed());

CREATE POLICY branch_stock_read_authorized
    ON public.branch_stock FOR SELECT TO authenticated
    USING (
        private.has_branch_role(
            branch_organization_id,
            ARRAY['branch_admin', 'stock_manager']::text[]
        )
    );

CREATE POLICY stock_movements_read_authorized
    ON public.stock_movements FOR SELECT TO authenticated
    USING (
        private.has_branch_role(
            branch_organization_id,
            ARRAY['branch_admin', 'stock_manager']::text[]
        )
    );

CREATE POLICY orders_read_authorized
    ON public.orders FOR SELECT TO authenticated
    USING (private.can_view_order(client_organization_id, responsible_branch_id));

CREATE POLICY order_items_read_authorized
    ON public.order_items FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.orders AS order_row
            WHERE order_row.id = order_id
              AND private.can_view_order(
                    order_row.client_organization_id,
                    order_row.responsible_branch_id
              )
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
              AND private.can_view_order(
                    order_row.client_organization_id,
                    order_row.responsible_branch_id
              )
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
              AND private.can_view_order(
                    order_row.client_organization_id,
                    order_row.responsible_branch_id
              )
        )
    );

COMMENT ON FUNCTION private.business_access_allowed() IS
    'RLS gate that blocks all business data access while a server-managed password change is required.';
