CREATE OR REPLACE FUNCTION public.accept_branch_invitation(p_invitation_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, private
AS $$
DECLARE
    v_invitation public.branch_invitations%ROWTYPE;
    v_user auth.users%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL OR NOT private.business_access_allowed() THEN
        RAISE EXCEPTION 'Authentication and completed account setup are required'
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
    FROM public.branch_invitations AS invitation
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
        UPDATE public.branch_invitations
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
        FROM public.memberships AS inviter_membership
        WHERE inviter_membership.user_id = v_invitation.invited_by
          AND inviter_membership.organization_id = v_invitation.branch_organization_id
          AND inviter_membership.role = 'branch_admin'
          AND inviter_membership.status = 'active'
        UNION ALL
        SELECT 1
        FROM public.branches AS branch
        JOIN public.memberships AS inviter_membership
          ON inviter_membership.organization_id = branch.parent_company_id
        WHERE branch.organization_id = v_invitation.branch_organization_id
          AND inviter_membership.user_id = v_invitation.invited_by
          AND inviter_membership.role = 'company_admin'
          AND inviter_membership.status = 'active'
    ) THEN
        RAISE EXCEPTION 'The inviting administrator is no longer authorized'
            USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM public.organizations AS branch_org
        JOIN public.branches AS branch
          ON branch.organization_id = branch_org.id
        JOIN public.organizations AS company_org
          ON company_org.id = branch.parent_company_id
        WHERE branch_org.id = v_invitation.branch_organization_id
          AND branch_org.type = 'branch'
          AND branch_org.is_active
          AND company_org.is_active
    ) THEN
        RAISE EXCEPTION 'The invited branch is no longer active'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.memberships AS current_membership (user_id, organization_id, role, status)
    VALUES (
        auth.uid(),
        v_invitation.branch_organization_id,
        v_invitation.role,
        'active'
    )
    ON CONFLICT (user_id, organization_id) DO UPDATE
    SET role = EXCLUDED.role,
        status = 'active',
        updated_at = now()
    WHERE current_membership.status = 'revoked';

    IF NOT EXISTS (
        SELECT 1
        FROM public.memberships AS membership
        WHERE membership.user_id = auth.uid()
          AND membership.organization_id = v_invitation.branch_organization_id
          AND membership.role = v_invitation.role
          AND membership.status = 'active'
    ) THEN
        RAISE EXCEPTION 'An active membership already exists with a different role'
            USING ERRCODE = '23505';
    END IF;

    UPDATE public.branch_invitations
    SET status = 'accepted',
        auth_user_id = auth.uid(),
        accepted_at = now()
    WHERE id = v_invitation.id;

    RETURN v_invitation.branch_organization_id;
END;
$$;

REVOKE ALL ON FUNCTION public.accept_branch_invitation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_branch_invitation(uuid) TO authenticated;
