-- Ord3rly migration 04: first-run setup (create the first admin from the browser)
-- Safe to re-run.

-- True only while NO admin account exists (active or not).
CREATE OR REPLACE FUNCTION public.fn_needs_setup()
RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT NOT EXISTS (SELECT 1 FROM users WHERE role = 'admin');
$$;

-- Creates the first admin. Refuses as soon as any admin exists, so it cannot be
-- used to add admins later. The advisory lock stops two people racing at setup.
CREATE OR REPLACE FUNCTION public.fn_create_first_admin(p_username text, p_password_hash text, p_full_name text)
RETURNS integer
    LANGUAGE plpgsql VOLATILE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE
    v_username text := trim(COALESCE(p_username, ''));
    v_name     text := trim(COALESCE(p_full_name, ''));
    v_id       integer;
BEGIN
    PERFORM pg_advisory_xact_lock(727301);

    IF EXISTS (SELECT 1 FROM users WHERE role = 'admin') THEN
        RAISE EXCEPTION 'Setup is already complete. Please sign in.';
    END IF;
    IF v_username !~ '^[A-Za-z0-9_.-]{3,30}$' THEN
        RAISE EXCEPTION 'Username must be 3-30 characters: letters, numbers, dot, dash or underscore.';
    END IF;
    IF length(v_name) NOT BETWEEN 1 AND 80 THEN
        RAISE EXCEPTION 'Full name is required (80 characters max).';
    END IF;
    IF length(COALESCE(p_password_hash, '')) < 50 THEN
        RAISE EXCEPTION 'Password must be hashed';
    END IF;
    IF EXISTS (SELECT 1 FROM users WHERE lower(username) = lower(v_username)) THEN
        RAISE EXCEPTION 'Username "%" is taken', v_username;
    END IF;

    INSERT INTO users (username, password_hash, full_name, role, is_active)
    VALUES (v_username, p_password_hash, v_name, 'admin', true)
    RETURNING user_id INTO v_id;

    RETURN v_id;
END $$;

REVOKE ALL ON FUNCTION public.fn_needs_setup()                       FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_create_first_admin(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_needs_setup()                       TO ord3rly_cashier, ord3rly_admin;
GRANT EXECUTE ON FUNCTION public.fn_create_first_admin(text, text, text) TO ord3rly_cashier, ord3rly_admin;