-- =====================================================================
-- Ord3rly migration 01: staff login + extra sales-report functions
-- Run once, as the database owner (or postgres), against the "orderly" DB:
--     psql -d orderly -f schema/migration_01_auth_reports.sql
-- Safe to re-run (CREATE OR REPLACE).
-- =====================================================================

-- 1) Login: the original fn_get_login only returned admins (role = 'admin'),
--    so a cashier could never sign in. Return any ACTIVE user instead.
--    Same signature + return type, so existing owner and GRANTs are kept.
CREATE OR REPLACE FUNCTION public.fn_get_login(p_username text)
RETURNS TABLE(user_id integer, full_name character varying, role character varying, password_hash character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.user_id, u.full_name, u.role, u.password_hash
    FROM users u WHERE u.username = p_username AND u.is_active;
$$;

-- 2) Report: one-row summary for a date range (paid, non-cancelled orders
--    count as sales; cancelled orders are reported separately).
CREATE OR REPLACE FUNCTION public.fn_sales_summary(p_from date, p_to date)
RETURNS TABLE(order_count bigint, gross_sales numeric, avg_order numeric,
              cash_sales numeric, gcash_sales numeric,
              cancelled_count bigint, cancelled_amount numeric)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT
        COUNT(*) FILTER (WHERE o.status <> 'cancelled' AND p.status = 'paid'),
        COALESCE(SUM(o.total_amount) FILTER (WHERE o.status <> 'cancelled' AND p.status = 'paid'), 0),
        COALESCE(ROUND(AVG(o.total_amount) FILTER (WHERE o.status <> 'cancelled' AND p.status = 'paid'), 2), 0),
        COALESCE(SUM(o.total_amount) FILTER (WHERE o.status <> 'cancelled' AND p.status = 'paid' AND p.method = 'cash'), 0),
        COALESCE(SUM(o.total_amount) FILTER (WHERE o.status <> 'cancelled' AND p.status = 'paid' AND p.method = 'gcash'), 0),
        COUNT(*) FILTER (WHERE o.status = 'cancelled'),
        COALESCE(SUM(o.total_amount) FILTER (WHERE o.status = 'cancelled'), 0)
    FROM orders o JOIN payments p USING (order_id)
    WHERE o.order_date BETWEEN p_from AND p_to;
$$;

-- 3) Report: sales per cashier for a date range.
CREATE OR REPLACE FUNCTION public.fn_sales_by_cashier(p_from date, p_to date)
RETURNS TABLE(cashier character varying, order_count bigint, total_sales numeric)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.full_name, COUNT(*), SUM(o.total_amount)
    FROM orders o
    JOIN payments p USING (order_id)
    JOIN users u ON u.user_id = o.cashier_id
    WHERE o.order_date BETWEEN p_from AND p_to
      AND o.status <> 'cancelled' AND p.status = 'paid'
    GROUP BY u.user_id, u.full_name
    ORDER BY 3 DESC, 1;
$$;

-- 4) Permissions: admin only, same pattern as the other report functions.
REVOKE ALL ON FUNCTION public.fn_sales_summary(date, date)    FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_sales_by_cashier(date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_sales_summary(date, date)    TO ord3rly_admin;
GRANT EXECUTE ON FUNCTION public.fn_sales_by_cashier(date, date) TO ord3rly_admin;

-- 5) Keep ownership consistent with the rest of the schema (if that role exists).
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ord3rly_owner') THEN
        ALTER FUNCTION public.fn_sales_summary(date, date)    OWNER TO ord3rly_owner;
        ALTER FUNCTION public.fn_sales_by_cashier(date, date) OWNER TO ord3rly_owner;
    END IF;
END $$;
