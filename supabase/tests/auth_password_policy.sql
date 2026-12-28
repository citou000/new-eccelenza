BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(7);

SELECT extensions.ok(
    to_regclass('private.user_security_state') IS NULL,
    'obsolete forced-password state table has been removed'
);
SELECT extensions.ok(
    to_regprocedure('public.password_change_required()') IS NULL
        AND to_regprocedure('private.password_change_required()') IS NULL,
    'the mandatory password-change RPCs have been removed'
);
SELECT extensions.ok(
    to_regprocedure('public.service_get_password_change_state(uuid)') IS NULL
        AND to_regprocedure('public.service_complete_password_change(uuid, integer)') IS NULL,
    'service delegates for forced password changes have been removed'
);
SELECT extensions.ok(
    EXISTS (
        SELECT 1
        FROM pg_proc AS procedure
        WHERE procedure.oid = 'private.business_access_allowed()'::regprocedure
          AND procedure.prosecdef
          AND procedure.proconfig @> ARRAY['search_path=pg_catalog, auth']
    )
    AND position(
        'user_security_state'
        IN pg_get_functiondef(
            'private.complete_client_provisioning(uuid, uuid, uuid)'::regprocedure
        )
    ) = 0
    AND position(
        'user_security_state'
        IN pg_get_functiondef('private.start_client_credential_reissue(uuid, uuid)'::regprocedure)
    ) = 0
    AND position(
        'user_security_state'
        IN pg_get_functiondef(
            'private.mark_client_credential_issued(uuid, integer, uuid)'::regprocedure
        )
    ) = 0,
    'access check is fixed-search-path and provisioning does not enforce password changes'
);
SELECT extensions.is(
    private.business_access_allowed(),
    false,
    'anonymous requests do not pass the business access check'
);
SELECT set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
SELECT extensions.is(
    private.business_access_allowed(),
    true,
    'authenticated users are not blocked by a password-change state'
);
SELECT extensions.is(
    (
        SELECT count(*)::integer
        FROM pg_proc AS procedure
        JOIN pg_namespace AS namespace ON namespace.oid = procedure.pronamespace
        WHERE namespace.nspname = 'public'
          AND procedure.proname LIKE 'service\_%' ESCAPE '\'
          AND has_function_privilege('service_role', procedure.oid, 'EXECUTE')
          AND NOT has_function_privilege('authenticated', procedure.oid, 'EXECUTE')
          AND NOT has_function_privilege('anon', procedure.oid, 'EXECUTE')
    ),
    9,
    'remaining service delegates are callable only by service_role'
);

SELECT * FROM extensions.finish();
ROLLBACK;
