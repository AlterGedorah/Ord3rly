-- Ord3rly migration 02: staff picker + 4-digit PIN login
-- Run once, after migration_01:
--     psql -U postgres -d orderly -f schema/migration_02_pin_login.sql
-- Safe to re-run.

-- 1) Wrong-PIN counter, stored per account so clearing cookies cannot reset it.
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS failed_pins integer NOT NULL DEFAULT 0;
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS locked_until timestamptz;

-- 2) Names for the "Who's working?" screen (never returns the hash).
CREATE OR REPLACE FUNCTION public.fn_list_login_staff()
RETURNS TABLE(user_id integer, username character varying, full_name character varying, role character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.user_id, u.username, u.full_name, u.role
    FROM users u WHERE u.is_active ORDER BY u.role, u.user_id;
$$;

-- 3) Seconds left on an account lock (0 = not locked).
CREATE OR REPLACE FUNCTION public.fn_pin_lock_seconds(p_user_id integer)
RETURNS integer
    LANGUAGE sql VOLATILE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT COALESCE(GREATEST(CEIL(EXTRACT(EPOCH FROM (u.locked_until - now()))), 0), 0)::integer
    FROM users u WHERE u.user_id = p_user_id;
$$;

-- 4) Record a PIN attempt: success resets the counter, the 5th failure locks for 60 s.
CREATE OR REPLACE FUNCTION public.fn_pin_attempt(p_user_id integer, p_ok boolean)
RETURNS void
    LANGUAGE sql VOLATILE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    UPDATE users SET
        failed_pins  = CASE WHEN p_ok OR failed_pins >= 4 THEN 0 ELSE failed_pins + 1 END,
        locked_until = CASE WHEN NOT p_ok AND failed_pins >= 4 THEN now() + interval '60 seconds' END
    WHERE user_id = p_user_id;
$$;

REVOKE ALL ON FUNCTION public.fn_list_login_staff()           FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_pin_lock_seconds(integer)    FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_pin_attempt(integer, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_list_login_staff()           TO ord3rly_cashier, ord3rly_admin;
GRANT EXECUTE ON FUNCTION public.fn_pin_lock_seconds(integer)    TO ord3rly_cashier, ord3rly_admin;
GRANT EXECUTE ON FUNCTION public.fn_pin_attempt(integer, boolean) TO ord3rly_cashier, ord3rly_admin;