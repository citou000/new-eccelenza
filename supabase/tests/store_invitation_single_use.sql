BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(9);

INSERT INTO auth.users (
    id,
    aud,
    role,
    email,
    encrypted_password,
    email_confirmed_at,
    raw_app_meta_data,
    raw_user_meta_data,
    created_at,
    updated_at
)
VALUES
    ('00000000-0000-0000-0000-000000000901', 'authenticated', 'authenticated', 'inviter@test.local', '', now(), '{}', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000902', 'authenticated', 'authenticated', 'invitee@test.local', '', now(), '{}', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000903', 'authenticated', 'authenticated', 'revoked@test.local', '', now(), '{}', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000904', 'authenticated', 'authenticated', 'expired@test.local', '', now(), '{}', '{}', now(), now());

INSERT INTO public.stores (id, name)
VALUES ('00000000-0000-0000-0000-000000000911', 'Invitation test store');

INSERT INTO public.store_memberships (user_id, store_id, role, status)
VALUES (
    '00000000-0000-0000-0000-000000000901',
    '00000000-0000-0000-0000-000000000911',
    'store_owner',
    'active'
);

INSERT INTO public.store_invitations (
    id,
    request_key,
    store_id,
    invited_email,
    role,
    invited_by,
    delivery_state,
    expires_at
)
VALUES (
    '00000000-0000-0000-0000-000000000921',
    '00000000-0000-0000-0000-000000000922',
    '00000000-0000-0000-0000-000000000911',
    'invitee@test.local',
    'order_manager',
    '00000000-0000-0000-0000-000000000901',
    'sent',
    now() + interval '7 days'
);
INSERT INTO public.store_invitations (
    id,
    request_key,
    store_id,
    invited_email,
    role,
    invited_by,
    status,
    delivery_state,
    expires_at,
    revoked_at
)
VALUES (
    '00000000-0000-0000-0000-000000000923',
    '00000000-0000-0000-0000-000000000924',
    '00000000-0000-0000-0000-000000000911',
    'revoked@test.local',
    'stock_manager',
    '00000000-0000-0000-0000-000000000901',
    'revoked',
    'sent',
    now() + interval '7 days',
    now()
);
INSERT INTO public.store_invitations (
    id,
    request_key,
    store_id,
    invited_email,
    role,
    invited_by,
    delivery_state,
    created_at,
    expires_at
)
VALUES (
    '00000000-0000-0000-0000-000000000925',
    '00000000-0000-0000-0000-000000000926',
    '00000000-0000-0000-0000-000000000911',
    'expired@test.local',
    'stock_manager',
    '00000000-0000-0000-0000-000000000901',
    'sent',
    now() - interval '8 days',
    now() - interval '1 day'
);

SELECT extensions.is(
    (
        SELECT count(*)::integer
        FROM public.store_memberships
        WHERE user_id = '00000000-0000-0000-0000-000000000902'
    ),
    0,
    'a pending invitation does not create a membership'
);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000901', true);
SELECT extensions.throws_ok(
    $$ SELECT public.accept_store_invitation('00000000-0000-0000-0000-000000000921') $$,
    '42501',
    'Authenticated email does not match the invitation',
    'a different authenticated email cannot accept the invitation'
);
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000902', true);
SELECT extensions.is(
    public.accept_store_invitation('00000000-0000-0000-0000-000000000921'),
    '00000000-0000-0000-0000-000000000911'::uuid,
    'the invited member joins the intended store'
);
SELECT extensions.is(
    (
        SELECT membership.role
        FROM public.store_memberships AS membership
        WHERE membership.user_id = '00000000-0000-0000-0000-000000000902'
          AND membership.store_id = '00000000-0000-0000-0000-000000000911'
          AND membership.status = 'active'
    ),
    'order_manager',
    'the invitation role is assigned to the member after acceptance'
);
RESET ROLE;
SELECT extensions.is(
    (
        SELECT invitation.status
        FROM public.store_invitations AS invitation
        WHERE invitation.id = '00000000-0000-0000-0000-000000000921'
    ),
    'accepted',
    'the invitation is marked accepted after the member joins'
);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000902', true);
SELECT extensions.throws_ok(
    $$ SELECT public.accept_store_invitation('00000000-0000-0000-0000-000000000921') $$,
    '22023',
    'This invitation has already been used',
    'an accepted invitation cannot be used again'
);
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000903', true);
SELECT extensions.throws_ok(
    $$ SELECT public.accept_store_invitation('00000000-0000-0000-0000-000000000923') $$,
    '22023',
    'Invitation is expired, revoked, or no longer pending',
    'a revoked invitation cannot be accepted'
);
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000904', true);
SELECT extensions.is(
    public.accept_store_invitation('00000000-0000-0000-0000-000000000925') IS NULL,
    true,
    'an expired invitation is rejected'
);
RESET ROLE;
SELECT extensions.is(
    (
        SELECT invitation.status
        FROM public.store_invitations AS invitation
        WHERE invitation.id = '00000000-0000-0000-0000-000000000925'
    ),
    'expired',
    'an expired pending invitation is marked expired during acceptance'
);

SELECT * FROM extensions.finish();
ROLLBACK;
