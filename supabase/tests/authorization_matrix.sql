BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.no_plan();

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
    ('00000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'owner-a@test.local', '', now(), '{}', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'stock-a@test.local', '', now(), '{}', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'orders-a@test.local', '', now(), '{}', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 'admin-a@test.local', '', now(), '{}', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 'client-a@test.local', '', now(), '{}', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000007', 'authenticated', 'authenticated', 'owner-b@test.local', '', now(), '{}', '{}', now(), now()),
    ('00000000-0000-0000-0000-000000000008', 'authenticated', 'authenticated', 'client-b@test.local', '', now(), '{}', '{}', now(), now());

INSERT INTO public.stores (id, name)
VALUES
    ('00000000-0000-0000-0000-000000000101', 'Store A1'),
    ('00000000-0000-0000-0000-000000000102', 'Store A2'),
    ('00000000-0000-0000-0000-000000000103', 'Store B1');

INSERT INTO public.store_memberships (user_id, store_id, role)
VALUES
    ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101', 'store_owner'),
    ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000102', 'store_owner'),
    ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000101', 'stock_manager'),
    ('00000000-0000-0000-0000-000000000004', '00000000-0000-0000-0000-000000000101', 'order_manager'),
    ('00000000-0000-0000-0000-000000000005', '00000000-0000-0000-0000-000000000101', 'store_admin'),
    ('00000000-0000-0000-0000-000000000007', '00000000-0000-0000-0000-000000000103', 'store_owner');

-- Client A is first assigned to Store A2, orders there, then is transferred to Store A1.
INSERT INTO public.clients (id, name, business_contact_email, owner_user_id)
VALUES
    ('00000000-0000-0000-0000-000000000201', 'Client A', 'client-a@test.local', '00000000-0000-0000-0000-000000000006'),
    ('00000000-0000-0000-0000-000000000202', 'Client B', 'client-b@test.local', '00000000-0000-0000-0000-000000000008');

INSERT INTO public.client_store_assignments (
    client_id, store_id, assigned_by, assigned_at
)
VALUES
    ('00000000-0000-0000-0000-000000000201', '00000000-0000-0000-0000-000000000102', '00000000-0000-0000-0000-000000000001', now() - interval '2 days'),
    ('00000000-0000-0000-0000-000000000202', '00000000-0000-0000-0000-000000000103', '00000000-0000-0000-0000-000000000007', now() - interval '2 days');

INSERT INTO public.orders (id, client_id, store_id, created_by, reference, status)
VALUES
    ('00000000-0000-0000-0000-000000000302', '00000000-0000-0000-0000-000000000201', '00000000-0000-0000-0000-000000000102', '00000000-0000-0000-0000-000000000006', 'A-2', 'pending'),
    ('00000000-0000-0000-0000-000000000303', '00000000-0000-0000-0000-000000000202', '00000000-0000-0000-0000-000000000103', '00000000-0000-0000-0000-000000000008', 'B-1', 'pending');

UPDATE public.client_store_assignments
SET ended_at = now() - interval '1 day'
WHERE client_id = '00000000-0000-0000-0000-000000000201'
  AND ended_at IS NULL;

INSERT INTO public.client_store_assignments (
    client_id, store_id, assigned_by, assigned_at
)
VALUES (
    '00000000-0000-0000-0000-000000000201',
    '00000000-0000-0000-0000-000000000101',
    '00000000-0000-0000-0000-000000000001',
    now() - interval '1 day'
);

INSERT INTO public.orders (id, client_id, store_id, created_by, reference, status)
VALUES
    ('00000000-0000-0000-0000-000000000301', '00000000-0000-0000-0000-000000000201', '00000000-0000-0000-0000-000000000101', '00000000-0000-0000-0000-000000000006', 'A-1', 'pending');

INSERT INTO public.order_items (id, order_id, lens_type, refraction_index, quantity)
VALUES
    ('00000000-0000-0000-0000-000000000401', '00000000-0000-0000-0000-000000000301', 'UNIFOCAL', 1.50, 1),
    ('00000000-0000-0000-0000-000000000402', '00000000-0000-0000-0000-000000000303', 'UNIFOCAL', 1.50, 1);
INSERT INTO public.order_prescriptions (order_item_id, side_of_eye, sphere, cylinder)
VALUES
    ('00000000-0000-0000-0000-000000000401', 'RIGHT', 0, 0),
    ('00000000-0000-0000-0000-000000000402', 'RIGHT', 0, 0);
INSERT INTO public.treatments (id, code, label)
VALUES (9001, 'AUTH-TEST', 'Authorization test');
INSERT INTO public.order_item_treatments (order_item_id, treatment_id)
VALUES ('00000000-0000-0000-0000-000000000401', 9001);

INSERT INTO public.lens_products (
    id, lens_type, refraction_index, side_of_eye, sphere, cylinder
)
VALUES (
    '00000000-0000-0000-0000-000000000501', 'UNIFOCAL', 1.50, 'UNIVERSAL', 0, 0
);
INSERT INTO public.store_stock (store_id, lens_product_id, quantity_on_hand)
VALUES
    ('00000000-0000-0000-0000-000000000101', '00000000-0000-0000-0000-000000000501', 5),
    ('00000000-0000-0000-0000-000000000102', '00000000-0000-0000-0000-000000000501', 5),
    ('00000000-0000-0000-0000-000000000103', '00000000-0000-0000-0000-000000000501', 5);

-- Store owner of A1 and A2.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.store_stock),
    2,
    'store owner reads stock across its own stores only'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.orders),
    2,
    'store owner reads orders across its own stores only'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.clients),
    1,
    'store owner reads only its own client directory'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.store_stock WHERE store_id = '00000000-0000-0000-0000-000000000103'),
    0,
    'store owner cannot read stock from another store'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.orders WHERE store_id = '00000000-0000-0000-0000-000000000103'),
    0,
    'store owner cannot read orders from another store'
);
SELECT extensions.is(
    public.adjust_store_stock(
        '00000000-0000-0000-0000-000000000102',
        '00000000-0000-0000-0000-000000000501',
        'ADJUSTMENT',
        2,
        'store owner authorization test'
    ),
    7,
    'store owner can adjust stock in its own store'
);
SELECT extensions.ok(
    public.add_store_lens_product(
        '00000000-0000-0000-0000-000000000102',
        'UNIFOCAL',
        1.50,
        'UNIVERSAL',
        1.25,
        0,
        NULL,
        NULL,
        ARRAY[]::integer[],
        2
    ) IS NOT NULL,
    'store owner can add a stock reference in its own store'
);
SELECT extensions.is(
    public.start_order_processing('00000000-0000-0000-0000-000000000302'),
    '00000000-0000-0000-0000-000000000302'::uuid,
    'store owner can start processing an order in its own store'
);
SELECT extensions.is(
    public.complete_order_delivery('00000000-0000-0000-0000-000000000302'),
    '00000000-0000-0000-0000-000000000302'::uuid,
    'store owner can finalize delivery for its own store order'
);
SELECT extensions.throws_ok(
    $$ SELECT public.adjust_store_stock(
        '00000000-0000-0000-0000-000000000103',
        '00000000-0000-0000-0000-000000000501',
        'ADJUSTMENT',
        1,
        'cross-store attempt'
    ) $$,
    '42501',
    'Stock manager or store administrator permission is required',
    'store owner cannot modify stock belonging to another store'
);
SELECT extensions.throws_ok(
    $$ SELECT public.start_order_processing('00000000-0000-0000-0000-000000000303') $$,
    '42501',
    'Order is unavailable or store order permission is missing',
    'store owner cannot process an order belonging to another store'
);
RESET ROLE;

-- Stock manager of A1.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000003', true);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.store_stock),
    1,
    'stock manager reads only stock from its own store'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.orders),
    0,
    'stock manager cannot read orders'
);
SELECT extensions.is(
    public.adjust_store_stock(
        '00000000-0000-0000-0000-000000000101',
        '00000000-0000-0000-0000-000000000501',
        'IN',
        1,
        'stock manager authorization test'
    ),
    6,
    'stock manager can adjust stock in its own store'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.stock_movements),
    1,
    'stock manager reads only movements from its own store'
);
SELECT extensions.throws_ok(
    $$ SELECT public.start_order_processing('00000000-0000-0000-0000-000000000301') $$,
    '42501',
    'Order is unavailable or store order permission is missing',
    'stock manager cannot start order processing'
);
RESET ROLE;

-- Order manager of A1.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000004', true);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.orders),
    1,
    'order manager reads only orders in its own store'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.store_stock),
    0,
    'order manager cannot read stock'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.stock_movements),
    0,
    'order manager cannot read stock movements'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.clients),
    1,
    'order manager reads only customers linked to its store orders'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.clients WHERE id = '00000000-0000-0000-0000-000000000202'),
    0,
    'order manager cannot read a customer from another store'
);
SELECT extensions.is(
    public.start_order_processing('00000000-0000-0000-0000-000000000301'),
    '00000000-0000-0000-0000-000000000301'::uuid,
    'order manager can start processing its store order'
);
SELECT extensions.is(
    public.complete_order_delivery('00000000-0000-0000-0000-000000000301'),
    '00000000-0000-0000-0000-000000000301'::uuid,
    'order manager can finalize delivery for its store order'
);
RESET ROLE;

-- Store administrator of A1.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000005', true);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.store_stock),
    1,
    'store administrator reads stock for its own store'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.orders),
    1,
    'store administrator reads orders for its own store'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.clients),
    1,
    'store administrator reads clients of its own store'
);
RESET ROLE;

-- Client owner A keeps access to both of its orders after transfer.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000006', true);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.orders),
    2,
    'client owner retains access to its own orders across store history'
);
SELECT extensions.is(
    (SELECT count(*)::integer FROM public.store_stock),
    0,
    'client owner cannot read operational stock'
);
RESET ROLE;

-- Store owner creates a client in its store, then transfers it to its other store.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
SELECT extensions.ok(
    public.create_client_from_store(
        '00000000-0000-0000-0000-000000000601',
        '00000000-0000-0000-0000-000000000102',
        'Boutique Test',
        'boutique-test@test.local'
    ) IS NOT NULL,
    'store owner can create a client in its store'
);
SELECT extensions.is(
    (
        SELECT assignment.store_id
        FROM public.client_store_assignments AS assignment
        JOIN public.clients AS client ON client.id = assignment.client_id
        WHERE client.business_contact_email = 'boutique-test@test.local'
          AND assignment.ended_at IS NULL
    ),
    '00000000-0000-0000-0000-000000000102'::uuid,
    'the created client is assigned to the store supplied by the workspace'
);
SELECT extensions.is(
    public.create_client_from_store(
        '00000000-0000-0000-0000-000000000601',
        '00000000-0000-0000-0000-000000000102',
        'Boutique Test',
        'boutique-test@test.local'
    ),
    (
        SELECT client.id
        FROM public.clients AS client
        WHERE client.business_contact_email = 'boutique-test@test.local'
    ),
    'provisioning retries with the same key return the same client'
);
SELECT extensions.throws_ok(
    $$ SELECT public.create_client_from_store(
        '00000000-0000-0000-0000-000000000602',
        '00000000-0000-0000-0000-000000000102',
        'Boutique Duplicate',
        'boutique-test@test.local'
    ) $$,
    '23505',
    'This email address is already associated with an account',
    'a client email cannot be used to create a second account'
);
SELECT extensions.throws_ok(
    $$ SELECT public.create_client_from_store(
        '00000000-0000-0000-0000-000000000603',
        '00000000-0000-0000-0000-000000000103',
        'Boutique Other Store',
        'other-store-client@test.local'
    ) $$,
    '42501',
    'An active store administered by the current user is required',
    'store owner cannot create a client in another store'
);
SELECT extensions.ok(
    public.assign_client_to_store(
        '00000000-0000-0000-0000-000000000201',
        '00000000-0000-0000-0000-000000000102'
    ) IS NOT NULL,
    'store owner can transfer a client between its own stores'
);
SELECT extensions.is(
    (
        SELECT assignment.store_id
        FROM public.client_store_assignments AS assignment
        WHERE assignment.client_id = '00000000-0000-0000-0000-000000000201'
          AND assignment.ended_at IS NULL
    ),
    '00000000-0000-0000-0000-000000000102'::uuid,
    'the client current assignment follows the transfer'
);
SELECT extensions.is(
    (
        SELECT count(*)::integer
        FROM public.orders
        WHERE client_id = '00000000-0000-0000-0000-000000000201'
          AND store_id = '00000000-0000-0000-0000-000000000102'
    ),
    1,
    'past orders keep their original store after client transfer'
);
RESET ROLE;

SELECT * FROM extensions.finish();
ROLLBACK;
