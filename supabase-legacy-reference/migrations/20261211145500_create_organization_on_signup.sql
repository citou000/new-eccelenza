BEGIN
;
ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS username text
;
UPDATE public.profiles AS profile
SET username = NULLIF(btrim(auth_user.raw_user_meta_data->>'username'), '')
FROM auth.users AS auth_user
WHERE auth_user.id = profile.id
  AND profile.username IS NULL
  AND NULLIF(btrim(auth_user.raw_user_meta_data->>'username'), '') IS NOT NULL
;
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_username text;
    v_full_name text;
    v_email_name text;
    v_organization_name text;
    v_organization_id uuid;
BEGIN
    v_username := NULLIF(btrim(NEW.raw_user_meta_data->>'username'), '');
    v_full_name := COALESCE(
        NULLIF(btrim(NEW.raw_user_meta_data->>'full_name'), ''),
        NULLIF(btrim(NEW.raw_user_meta_data->>'name'), ''),
        'Utilisateur'
    );
    v_email_name := NULLIF(split_part(COALESCE(NEW.email, ''), '@', 1), '');

    INSERT INTO public.profiles AS current_profile (id, full_name, username)
    VALUES (NEW.id, v_full_name, v_username)
    ON CONFLICT (id) DO UPDATE
    SET full_name = EXCLUDED.full_name,
        username = COALESCE(EXCLUDED.username, current_profile.username),
        updated_at = pg_catalog.clock_timestamp();

    BEGIN
        IF NOT EXISTS (
            SELECT 1
            FROM public.members AS member
            WHERE member.user_id = NEW.id
        ) THEN
            SELECT COALESCE(
                v_username,
                NULLIF(btrim(profile.username), ''),
                NULLIF(btrim(NEW.raw_user_meta_data->>'full_name'), ''),
                NULLIF(btrim(NEW.raw_user_meta_data->>'name'), ''),
                v_email_name,
                'Nouvelle organisation'
            )
            INTO v_organization_name
            FROM public.profiles AS profile
            WHERE profile.id = NEW.id;

            INSERT INTO public.organizations (name, org_type)
            VALUES (v_organization_name, 'client')
            RETURNING id INTO v_organization_id;

            INSERT INTO public.members (user_id, organization_id, role, full_name)
            VALUES (NEW.id, v_organization_id, 'owner', v_full_name)
            ON CONFLICT (user_id, organization_id) DO NOTHING;
        END IF;
    EXCEPTION
        WHEN OTHERS THEN
            RAISE WARNING 'Automatic organization setup failed for user %: %',
                NEW.id, SQLERRM;
    END;

    RETURN NEW;
END;
$$
;
ALTER FUNCTION public.handle_new_user() OWNER TO postgres
;
COMMENT ON COLUMN public.profiles.username IS
    'Signup username, used as the default name for the account''s first organization.'
;
COMMENT ON TABLE public.members IS
    'Organization membership junction; role=owner records ownership while allowing multiple organization memberships per user.'
;
COMMIT
