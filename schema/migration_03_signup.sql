-- Ord3rly migration 03: self sign-up (pending admin approval)
-- Safe to re-run.

-- 1) Marks accounts created through the Sign up tab until an admin approves them.
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS is_pending boolean NOT NULL DEFAULT false;

-- 2) Public registration. Always creates an INACTIVE CASHIER, never an admin.
CREATE OR REPLACE FUNCTION public.fn_register_user(p_username text, p_password_hash text, p_full_name text)
RETURNS integer
    LANGUAGE plpgsql VOLATILE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE
    v_username text := trim(COALESCE(p_username, ''));
    v_name     text := trim(COALESCE(p_full_name, ''));
    v_id       integer;
BEGIN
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

    INSERT INTO users (username, password_hash, full_name, role, is_active, is_pending)
    VALUES (v_username, p_password_hash, v_name, 'cashier', false, true)
    RETURNING user_id INTO v_id;

    RETURN v_id;
EXCEPTION
    WHEN unique_violation THEN RAISE EXCEPTION 'Username "%" is taken', v_username;
END $$;

-- 3) Ids of accounts still waiting for approval (the Staff page badges them).
CREATE OR REPLACE FUNCTION public.fn_list_pending_user_ids()
RETURNS TABLE(user_id integer)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.user_id FROM users u WHERE u.is_pending AND NOT u.is_active;
$$;

-- 4) Once an admin activates an account, it is no longer pending.
CREATE OR REPLACE FUNCTION public.trg_fn_clear_pending()
RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.is_active AND NOT OLD.is_active THEN
        NEW.is_pending := false;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_users_clear_pending ON public.users;
CREATE TRIGGER trg_users_clear_pending
    BEFORE UPDATE ON public.users
    FOR EACH ROW EXECUTE FUNCTION public.trg_fn_clear_pending();

-- 5) Permissions.
REVOKE ALL ON FUNCTION public.fn_register_user(text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_list_pending_user_ids()         FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_register_user(text, text, text) TO ord3rly_cashier, ord3rly_admin;
GRANT EXECUTE ON FUNCTION public.fn_list_pending_user_ids()         TO ord3rly_admin;