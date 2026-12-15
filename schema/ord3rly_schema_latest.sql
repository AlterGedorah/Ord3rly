--
-- PostgreSQL database dump
--

\restrict TcXNgmqT8qySpaCXcLwyW3S3NwIcAR07B24V1RwwS3vdxFFWxmCNiP8hBW3wMdF

-- Dumped from database version 17.11
-- Dumped by pg_dump version 17.11

-- Started on 2026-12-14 01:43:16

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 2 (class 3079 OID 25781)
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- TOC entry 5103 (class 0 OID 0)
-- Dependencies: 2
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- TOC entry 292 (class 1255 OID 25818)
-- Name: fn_active_orders(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_active_orders() RETURNS TABLE(order_id bigint, order_date date, order_no integer, status character varying, total_amount numeric, created_at timestamp with time zone, cashier character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT o.order_id, o.order_date, o.order_no, o.status, o.total_amount, o.created_at, u.full_name
    FROM orders o JOIN users u ON u.user_id = o.cashier_id
    WHERE o.status IN ('pending','preparing','ready')
    ORDER BY o.created_at;
$$;


ALTER FUNCTION public.fn_active_orders() OWNER TO postgres;

--
-- TOC entry 293 (class 1255 OID 25819)
-- Name: fn_audit_log(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_audit_log(p_limit integer DEFAULT 50) RETURNS TABLE(logged_at timestamp with time zone, username character varying, action character varying, table_name character varying, record_id bigint, old_value jsonb, new_value jsonb)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT a.logged_at, u.username, a.action, a.table_name, a.record_id, a.old_value, a.new_value
    FROM audit_log a LEFT JOIN users u USING (user_id)
    ORDER BY a.log_id DESC LIMIT p_limit;
$$;


ALTER FUNCTION public.fn_audit_log(p_limit integer) OWNER TO postgres;

--
-- TOC entry 294 (class 1255 OID 25820)
-- Name: fn_best_sellers(date, date, integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_best_sellers(p_from date, p_to date, p_limit integer DEFAULT 10) RETURNS TABLE(item_id integer, item_name character varying, qty_sold bigint, sales numeric)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT m.item_id, m.name, s.qty, s.amt
    FROM (SELECT oi.item_id, SUM(oi.quantity) AS qty, SUM(oi.quantity * oi.unit_price) AS amt
          FROM orders o
          JOIN payments p USING (order_id)
          JOIN order_items oi USING (order_id)
          WHERE o.order_date BETWEEN p_from AND p_to
            AND o.status <> 'cancelled' AND p.status = 'paid'
          GROUP BY oi.item_id) s
    JOIN menu_items m USING (item_id)
    ORDER BY s.qty DESC, m.name LIMIT p_limit;
$$;


ALTER FUNCTION public.fn_best_sellers(p_from date, p_to date, p_limit integer) OWNER TO postgres;

--
-- TOC entry 295 (class 1255 OID 25821)
-- Name: fn_compute_change(numeric, numeric); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_compute_change(p_total numeric, p_cash numeric) RETURNS numeric
    LANGUAGE plpgsql IMMUTABLE
    AS $$
BEGIN
    IF p_cash < p_total THEN
        RAISE EXCEPTION 'Kulang ang bayad: % (total %)', p_cash, p_total;
    END IF;
    RETURN p_cash - p_total;
END $$;


ALTER FUNCTION public.fn_compute_change(p_total numeric, p_cash numeric) OWNER TO postgres;

--
-- TOC entry 327 (class 1255 OID 26011)
-- Name: fn_create_first_admin(text, text, text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_create_first_admin(p_username text, p_password_hash text, p_full_name text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $_$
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
END $_$;


ALTER FUNCTION public.fn_create_first_admin(p_username text, p_password_hash text, p_full_name text) OWNER TO postgres;

--
-- TOC entry 296 (class 1255 OID 25822)
-- Name: fn_daily_sales(date); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_daily_sales(p_date date DEFAULT CURRENT_DATE) RETURNS TABLE(method text, order_count bigint, total_sales numeric)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT COALESCE(p.method, 'TOTAL')::text, COUNT(*), COALESCE(SUM(o.total_amount), 0)
    FROM orders o JOIN payments p USING (order_id)
    WHERE o.order_date = p_date AND o.status <> 'cancelled' AND p.status = 'paid'
    GROUP BY ROLLUP (p.method)
    ORDER BY p.method NULLS LAST;
$$;


ALTER FUNCTION public.fn_daily_sales(p_date date) OWNER TO postgres;

--
-- TOC entry 258 (class 1255 OID 25823)
-- Name: fn_get_login(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_get_login(p_username text) RETURNS TABLE(user_id integer, full_name character varying, role character varying, password_hash character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.user_id, u.full_name, u.role, u.password_hash
    FROM users u WHERE u.username = p_username AND u.is_active;
$$;


ALTER FUNCTION public.fn_get_login(p_username text) OWNER TO postgres;

--
-- TOC entry 259 (class 1255 OID 25824)
-- Name: fn_get_ticket(bigint); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_get_ticket(p_ticket_id bigint) RETURNS TABLE(order_no integer, order_time timestamp with time zone, cashier character varying, is_reprint boolean, item_name character varying, quantity smallint, note character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT o.order_no, o.created_at, u.full_name, t.is_reprint, m.name, oi.quantity, oi.note
    FROM tickets t
    JOIN orders o USING (order_id)
    JOIN users u ON u.user_id = o.cashier_id
    JOIN order_items oi ON oi.order_id = o.order_id
    JOIN menu_items m USING (item_id)
    WHERE t.ticket_id = p_ticket_id ORDER BY oi.order_item_id;
$$;


ALTER FUNCTION public.fn_get_ticket(p_ticket_id bigint) OWNER TO postgres;

--
-- TOC entry 297 (class 1255 OID 25825)
-- Name: fn_insert_items(bigint, jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_insert_items(p_order_id bigint, p_items jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE r record; v_price numeric;
BEGIN
    IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'An order needs at least one item';
    END IF;
    FOR r IN SELECT * FROM jsonb_to_recordset(p_items) AS x(item_id int, quantity int, note text) LOOP
        SELECT price INTO v_price FROM menu_items
        WHERE item_id = r.item_id AND is_available AND NOT is_deleted;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Menu item % does not exist or is unavailable', r.item_id;
        END IF;
        IF r.quantity IS NULL OR r.quantity NOT BETWEEN 1 AND 99 THEN
            RAISE EXCEPTION 'Quantity must be 1 to 99';
        END IF;
        IF length(r.note) > 100 THEN
            RAISE EXCEPTION 'Note is longer than 100 characters';
        END IF;
        INSERT INTO order_items (order_id, item_id, quantity, unit_price, note)
        VALUES (p_order_id, r.item_id, r.quantity, v_price, NULLIF(r.note, ''));
    END LOOP;
END $$;


ALTER FUNCTION public.fn_insert_items(p_order_id bigint, p_items jsonb) OWNER TO postgres;

--
-- TOC entry 262 (class 1255 OID 25826)
-- Name: fn_list_login_staff(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_list_login_staff() RETURNS TABLE(user_id integer, username character varying, full_name character varying, role character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.user_id, u.username, u.full_name, u.role
    FROM users u WHERE u.is_active ORDER BY u.role, u.user_id;
$$;


ALTER FUNCTION public.fn_list_login_staff() OWNER TO postgres;

--
-- TOC entry 325 (class 1255 OID 26007)
-- Name: fn_list_pending_user_ids(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_list_pending_user_ids() RETURNS TABLE(user_id integer)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.user_id FROM users u WHERE u.is_pending AND NOT u.is_active;
$$;


ALTER FUNCTION public.fn_list_pending_user_ids() OWNER TO postgres;

--
-- TOC entry 260 (class 1255 OID 25827)
-- Name: fn_list_users(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_list_users() RETURNS TABLE(user_id integer, username character varying, full_name character varying, role character varying, is_active boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.user_id, u.username, u.full_name, u.role, u.is_active FROM users u ORDER BY u.user_id;
$$;


ALTER FUNCTION public.fn_list_users() OWNER TO postgres;

--
-- TOC entry 261 (class 1255 OID 25828)
-- Name: fn_menu(integer, boolean); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_menu(p_category_id integer DEFAULT NULL::integer, p_available_only boolean DEFAULT true) RETURNS TABLE(item_id integer, category_id integer, category character varying, name character varying, price numeric, is_available boolean, is_made_to_order boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT m.item_id, c.category_id, c.name, m.name, m.price, m.is_available, m.is_made_to_order
    FROM menu_items m JOIN categories c USING (category_id)
    WHERE NOT m.is_deleted
      AND (p_category_id IS NULL OR m.category_id = p_category_id)
      AND (NOT p_available_only OR m.is_available)
    ORDER BY c.name, m.name;
$$;


ALTER FUNCTION public.fn_menu(p_category_id integer, p_available_only boolean) OWNER TO postgres;

--
-- TOC entry 299 (class 1255 OID 25829)
-- Name: fn_mto_sales(date, date); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_mto_sales(p_from date, p_to date) RETURNS TABLE(item_name character varying, qty_sold bigint, sales numeric)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT m.name, SUM(oi.quantity), SUM(oi.quantity * oi.unit_price)
    FROM orders o
    JOIN payments p USING (order_id)
    JOIN order_items oi USING (order_id)
    JOIN menu_items m USING (item_id)
    WHERE o.order_date BETWEEN p_from AND p_to AND m.is_made_to_order
      AND o.status <> 'cancelled' AND p.status = 'paid'
    GROUP BY m.name ORDER BY 2 DESC;
$$;


ALTER FUNCTION public.fn_mto_sales(p_from date, p_to date) OWNER TO postgres;

--
-- TOC entry 326 (class 1255 OID 26010)
-- Name: fn_needs_setup(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_needs_setup() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT NOT EXISTS (SELECT 1 FROM users WHERE role = 'admin');
$$;


ALTER FUNCTION public.fn_needs_setup() OWNER TO postgres;

--
-- TOC entry 300 (class 1255 OID 25830)
-- Name: fn_order_details(bigint); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_order_details(p_order_id bigint) RETURNS TABLE(item_id integer, item_name character varying, quantity smallint, unit_price numeric, subtotal numeric, note character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT oi.item_id, m.name, oi.quantity, oi.unit_price, oi.quantity * oi.unit_price, oi.note
    FROM order_items oi JOIN menu_items m USING (item_id)
    WHERE oi.order_id = p_order_id ORDER BY oi.order_item_id;
$$;


ALTER FUNCTION public.fn_order_details(p_order_id bigint) OWNER TO postgres;

--
-- TOC entry 301 (class 1255 OID 25831)
-- Name: fn_order_history(date, date, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_order_history(p_from date, p_to date, p_order_no integer DEFAULT NULL::integer, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0) RETURNS TABLE(order_id bigint, order_date date, order_no integer, status character varying, total_amount numeric, method character varying, payment_status character varying, created_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT o.order_id, o.order_date, o.order_no, o.status, o.total_amount, p.method, p.status, o.created_at
    FROM orders o JOIN payments p USING (order_id)
    WHERE o.order_date BETWEEN p_from AND p_to
      AND (p_order_no IS NULL OR o.order_no = p_order_no)
    ORDER BY o.order_date DESC, o.order_no DESC
    LIMIT p_limit OFFSET p_offset;
$$;


ALTER FUNCTION public.fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer) OWNER TO postgres;

--
-- TOC entry 264 (class 1255 OID 25832)
-- Name: fn_order_tickets(bigint); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_order_tickets(p_order_id bigint) RETURNS TABLE(ticket_id bigint, is_reprint boolean, print_status character varying, created_at timestamp with time zone, printed_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT t.ticket_id, t.is_reprint, t.print_status, t.created_at, t.printed_at
    FROM tickets t WHERE t.order_id = p_order_id ORDER BY t.ticket_id;
$$;


ALTER FUNCTION public.fn_order_tickets(p_order_id bigint) OWNER TO postgres;

--
-- TOC entry 265 (class 1255 OID 25833)
-- Name: fn_order_total(bigint); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_order_total(p_order_id bigint) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT COALESCE(SUM(quantity * unit_price), 0) FROM order_items WHERE order_id = p_order_id;
$$;


ALTER FUNCTION public.fn_order_total(p_order_id bigint) OWNER TO postgres;

--
-- TOC entry 266 (class 1255 OID 25834)
-- Name: fn_pin_attempt(integer, boolean); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_pin_attempt(p_user_id integer, p_ok boolean) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    UPDATE users SET
        failed_pins  = CASE WHEN p_ok OR failed_pins >= 4 THEN 0 ELSE failed_pins + 1 END,
        locked_until = CASE WHEN NOT p_ok AND failed_pins >= 4 THEN now() + interval '60 seconds' END
    WHERE user_id = p_user_id;
$$;


ALTER FUNCTION public.fn_pin_attempt(p_user_id integer, p_ok boolean) OWNER TO postgres;

--
-- TOC entry 267 (class 1255 OID 25835)
-- Name: fn_pin_lock_seconds(integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_pin_lock_seconds(p_user_id integer) RETURNS integer
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT COALESCE(GREATEST(CEIL(EXTRACT(EPOCH FROM (u.locked_until - now()))), 0), 0)::integer
    FROM users u WHERE u.user_id = p_user_id;
$$;


ALTER FUNCTION public.fn_pin_lock_seconds(p_user_id integer) OWNER TO postgres;

--
-- TOC entry 324 (class 1255 OID 26006)
-- Name: fn_register_user(text, text, text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_register_user(p_username text, p_password_hash text, p_full_name text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $_$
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
END $_$;


ALTER FUNCTION public.fn_register_user(p_username text, p_password_hash text, p_full_name text) OWNER TO postgres;

--
-- TOC entry 269 (class 1255 OID 25836)
-- Name: fn_sales_by_cashier(date, date); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_sales_by_cashier(p_from date, p_to date) RETURNS TABLE(cashier character varying, order_count bigint, total_sales numeric)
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


ALTER FUNCTION public.fn_sales_by_cashier(p_from date, p_to date) OWNER TO postgres;

--
-- TOC entry 268 (class 1255 OID 25837)
-- Name: fn_sales_by_day(date, date); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_sales_by_day(p_from date, p_to date) RETURNS TABLE(order_date date, order_count bigint, total_sales numeric)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT o.order_date, COUNT(*), SUM(o.total_amount)
    FROM orders o JOIN payments p USING (order_id)
    WHERE o.order_date BETWEEN p_from AND p_to AND o.status <> 'cancelled' AND p.status = 'paid'
    GROUP BY o.order_date ORDER BY o.order_date;
$$;


ALTER FUNCTION public.fn_sales_by_day(p_from date, p_to date) OWNER TO postgres;

--
-- TOC entry 302 (class 1255 OID 25838)
-- Name: fn_sales_summary(date, date); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_sales_summary(p_from date, p_to date) RETURNS TABLE(order_count bigint, gross_sales numeric, avg_order numeric, cash_sales numeric, gcash_sales numeric, cancelled_count bigint, cancelled_amount numeric)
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


ALTER FUNCTION public.fn_sales_summary(p_from date, p_to date) OWNER TO postgres;

--
-- TOC entry 270 (class 1255 OID 25839)
-- Name: fn_search_menu(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_search_menu(p_keyword text) RETURNS TABLE(item_id integer, name character varying, price numeric, is_available boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT m.item_id, m.name, m.price, m.is_available FROM menu_items m
    WHERE NOT m.is_deleted AND m.name ILIKE '%' || p_keyword || '%'
    ORDER BY m.name;
$$;


ALTER FUNCTION public.fn_search_menu(p_keyword text) OWNER TO postgres;

--
-- TOC entry 271 (class 1255 OID 25840)
-- Name: fn_set_actor(integer, boolean); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_set_actor(p_user_id integer, p_admin_only boolean DEFAULT false) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE user_id = p_user_id AND is_active
                   AND (NOT p_admin_only OR role = 'admin')) THEN
        RAISE EXCEPTION 'User % is not allowed to do this', p_user_id USING ERRCODE = '42501';
    END IF;
    PERFORM set_config('ord3rly.user_id', p_user_id::text, true);
END $$;


ALTER FUNCTION public.fn_set_actor(p_user_id integer, p_admin_only boolean) OWNER TO postgres;

--
-- TOC entry 272 (class 1255 OID 25841)
-- Name: sp_cancel_order(integer, bigint, text); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id);
    IF COALESCE(trim(p_reason), '') = '' THEN RAISE EXCEPTION 'A cancel reason is required'; END IF;
    UPDATE orders SET status = 'cancelled', cancel_reason = trim(p_reason),
                      updated_at = now(), updated_by = p_user_id
    WHERE order_id = p_order_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Order % not found', p_order_id; END IF;
END $$;


ALTER PROCEDURE public.sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text) OWNER TO postgres;

--
-- TOC entry 318 (class 1255 OID 25842)
-- Name: sp_create_category(integer, text, integer); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer DEFAULT NULL::integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id, true);
    IF COALESCE(trim(p_name), '') = '' THEN RAISE EXCEPTION 'Category name is required'; END IF;
    INSERT INTO categories (name) VALUES (trim(p_name)) RETURNING category_id INTO p_category_id;
EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Category "%" already exists', p_name;
END $$;


ALTER PROCEDURE public.sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer) OWNER TO postgres;

--
-- TOC entry 319 (class 1255 OID 25843)
-- Name: sp_create_menu_item(integer, integer, text, numeric, boolean, integer); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean DEFAULT false, INOUT p_item_id integer DEFAULT NULL::integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id, true);
    IF COALESCE(trim(p_name), '') = '' THEN RAISE EXCEPTION 'Item name is required'; END IF;
    INSERT INTO menu_items (category_id, name, price, is_made_to_order)
    VALUES (p_category_id, trim(p_name), p_price, p_made_to_order) RETURNING item_id INTO p_item_id;
EXCEPTION
    WHEN unique_violation THEN RAISE EXCEPTION 'Item "%" already exists', p_name;
    WHEN foreign_key_violation THEN RAISE EXCEPTION 'Category % not found', p_category_id;
    WHEN check_violation THEN RAISE EXCEPTION 'Price must be above 0';
END $$;


ALTER PROCEDURE public.sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean, INOUT p_item_id integer) OWNER TO postgres;

--
-- TOC entry 273 (class 1255 OID 25844)
-- Name: sp_create_order(integer, jsonb, text, numeric, text, bigint, integer, bigint); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint DEFAULT NULL::bigint, INOUT p_order_no integer DEFAULT NULL::integer, INOUT p_ticket_id bigint DEFAULT NULL::bigint)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE v_today date := (now() AT TIME ZONE 'Asia/Manila')::date;
BEGIN
    PERFORM fn_set_actor(p_cashier_id);
    PERFORM pg_advisory_xact_lock(3001);
    SELECT COALESCE(MAX(order_no), 0) + 1 INTO p_order_no FROM orders WHERE order_date = v_today;

    INSERT INTO orders (order_date, order_no, cashier_id)
    VALUES (v_today, p_order_no, p_cashier_id) RETURNING order_id INTO p_order_id;

    PERFORM fn_insert_items(p_order_id, p_items);

    INSERT INTO payments (order_id, method, cash_given, gcash_ref_no)
    VALUES (p_order_id, p_method, p_cash_given, NULLIF(trim(p_gcash_ref), ''));

    INSERT INTO tickets (order_id, printed_by) VALUES (p_order_id, p_cashier_id)
    RETURNING ticket_id INTO p_ticket_id;
EXCEPTION
    WHEN check_violation THEN
        RAISE EXCEPTION 'Order not saved, invalid value: %', SQLERRM USING ERRCODE = 'check_violation';
    WHEN invalid_text_representation OR numeric_value_out_of_range THEN
        RAISE EXCEPTION 'Order not saved, bad item data: %', SQLERRM;
END $$;


ALTER PROCEDURE public.sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint, INOUT p_order_no integer, INOUT p_ticket_id bigint) OWNER TO postgres;

--
-- TOC entry 274 (class 1255 OID 25845)
-- Name: sp_create_user(integer, text, text, text, text, integer); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer DEFAULT NULL::integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_admin_id, true);
    IF length(COALESCE(trim(p_username), '')) < 3 THEN RAISE EXCEPTION 'Username is too short'; END IF;
    IF length(COALESCE(p_password_hash, '')) < 50 THEN RAISE EXCEPTION 'Password must be hashed'; END IF;
    INSERT INTO users (username, password_hash, full_name, role)
    VALUES (trim(p_username), p_password_hash, p_full_name, p_role) RETURNING user_id INTO p_user_id;
EXCEPTION
    WHEN unique_violation THEN RAISE EXCEPTION 'Username "%" is taken', p_username;
    WHEN check_violation THEN RAISE EXCEPTION 'Role must be admin or cashier';
END $$;


ALTER PROCEDURE public.sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer) OWNER TO postgres;

--
-- TOC entry 275 (class 1255 OID 25846)
-- Name: sp_deactivate_user(integer, integer); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_admin_id, true);
    IF p_admin_id = p_user_id THEN RAISE EXCEPTION 'You cannot deactivate your own account'; END IF;
    UPDATE users SET is_active = false WHERE user_id = p_user_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'User % not found', p_user_id; END IF;
END $$;


ALTER PROCEDURE public.sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer) OWNER TO postgres;

--
-- TOC entry 276 (class 1255 OID 25847)
-- Name: sp_delete_category(integer, integer); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_delete_category(IN p_user_id integer, IN p_category_id integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id, true);
    DELETE FROM categories WHERE category_id = p_category_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Category % not found', p_category_id; END IF;
EXCEPTION WHEN foreign_key_violation THEN
    RAISE EXCEPTION 'Category still has menu items';
END $$;


ALTER PROCEDURE public.sp_delete_category(IN p_user_id integer, IN p_category_id integer) OWNER TO postgres;

--
-- TOC entry 277 (class 1255 OID 25848)
-- Name: sp_delete_menu_item(integer, integer); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id, true);
    IF EXISTS (SELECT 1 FROM order_items WHERE item_id = p_item_id) THEN
        UPDATE menu_items SET is_deleted = true, is_available = false WHERE item_id = p_item_id;
    ELSE
        DELETE FROM menu_items WHERE item_id = p_item_id;
        IF NOT FOUND THEN RAISE EXCEPTION 'Item % not found', p_item_id; END IF;
    END IF;
END $$;


ALTER PROCEDURE public.sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer) OWNER TO postgres;

--
-- TOC entry 278 (class 1255 OID 25849)
-- Name: sp_log_login(integer); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_log_login(IN p_user_id integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id);
    INSERT INTO audit_log (user_id, action, table_name, record_id)
    VALUES (p_user_id, 'LOGIN', 'users', p_user_id);
END $$;


ALTER PROCEDURE public.sp_log_login(IN p_user_id integer) OWNER TO postgres;

--
-- TOC entry 320 (class 1255 OID 25850)
-- Name: sp_reprint_ticket(integer, bigint, bigint); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint DEFAULT NULL::bigint)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id);
    INSERT INTO tickets (order_id, is_reprint, printed_by)
    VALUES (p_order_id, true, p_user_id) RETURNING ticket_id INTO p_ticket_id;
EXCEPTION WHEN foreign_key_violation THEN
    RAISE EXCEPTION 'Order % not found', p_order_id;
END $$;


ALTER PROCEDURE public.sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint) OWNER TO postgres;

--
-- TOC entry 281 (class 1255 OID 25851)
-- Name: sp_set_print_status(integer, bigint, text); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id);
    UPDATE tickets SET print_status = p_status,
           printed_at = CASE WHEN p_status = 'printed' THEN now() END
    WHERE ticket_id = p_ticket_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Ticket % not found', p_ticket_id; END IF;
END $$;


ALTER PROCEDURE public.sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text) OWNER TO postgres;

--
-- TOC entry 282 (class 1255 OID 25852)
-- Name: sp_update_category(integer, integer, text); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id, true);
    IF COALESCE(trim(p_name), '') = '' THEN RAISE EXCEPTION 'Category name is required'; END IF;
    UPDATE categories SET name = trim(p_name) WHERE category_id = p_category_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Category % not found', p_category_id; END IF;
EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Category "%" already exists', p_name;
END $$;


ALTER PROCEDURE public.sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text) OWNER TO postgres;

--
-- TOC entry 321 (class 1255 OID 25853)
-- Name: sp_update_menu_item(integer, integer, integer, text, numeric, boolean, boolean); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id, true);
    UPDATE menu_items SET category_id = p_category_id, name = trim(p_name), price = p_price,
           is_available = p_available, is_made_to_order = p_made_to_order
    WHERE item_id = p_item_id AND NOT is_deleted;
    IF NOT FOUND THEN RAISE EXCEPTION 'Item % not found', p_item_id; END IF;
EXCEPTION
    WHEN unique_violation THEN RAISE EXCEPTION 'Item "%" already exists', p_name;
    WHEN foreign_key_violation THEN RAISE EXCEPTION 'Category % not found', p_category_id;
    WHEN check_violation THEN RAISE EXCEPTION 'Price must be above 0';
END $$;


ALTER PROCEDURE public.sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean) OWNER TO postgres;

--
-- TOC entry 283 (class 1255 OID 25854)
-- Name: sp_update_order_items(integer, bigint, jsonb, numeric, text); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric DEFAULT NULL::numeric, IN p_gcash_ref text DEFAULT NULL::text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE v_status text;
BEGIN
    PERFORM fn_set_actor(p_user_id);
    SELECT status INTO v_status FROM orders WHERE order_id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Order % not found', p_order_id; END IF;
    IF v_status NOT IN ('pending','preparing') THEN
        RAISE EXCEPTION 'Order is already % and can no longer be edited', v_status;
    END IF;

    DELETE FROM order_items WHERE order_id = p_order_id;
    PERFORM fn_insert_items(p_order_id, p_items);
    UPDATE orders SET updated_at = now(), updated_by = p_user_id WHERE order_id = p_order_id;
    UPDATE payments SET cash_given   = COALESCE(p_cash_given, cash_given),
                        gcash_ref_no = COALESCE(p_gcash_ref, gcash_ref_no)
    WHERE order_id = p_order_id;

    INSERT INTO audit_log (user_id, action, table_name, record_id, new_value)
    VALUES (p_user_id, 'ORDER_EDIT', 'orders', p_order_id, p_items);
END $$;


ALTER PROCEDURE public.sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric, IN p_gcash_ref text) OWNER TO postgres;

--
-- TOC entry 284 (class 1255 OID 25855)
-- Name: sp_update_order_status(integer, bigint, text); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id);
    IF p_status = 'cancelled' THEN
        RAISE EXCEPTION 'Use sp_cancel_order so that a reason is recorded';
    END IF;
    UPDATE orders SET status = p_status, updated_at = now(), updated_by = p_user_id
    WHERE order_id = p_order_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Order % not found', p_order_id; END IF;
END $$;


ALTER PROCEDURE public.sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text) OWNER TO postgres;

--
-- TOC entry 322 (class 1255 OID 25856)
-- Name: sp_update_user(integer, integer, text, text, boolean, text); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text DEFAULT NULL::text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_admin_id, true);
    IF p_admin_id = p_user_id AND (NOT p_active OR p_role <> 'admin') THEN
        RAISE EXCEPTION 'You cannot deactivate or demote your own account';
    END IF;
    UPDATE users SET full_name = p_full_name, role = p_role, is_active = p_active,
           password_hash = COALESCE(p_password_hash, password_hash)
    WHERE user_id = p_user_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'User % not found', p_user_id; END IF;
END $$;


ALTER PROCEDURE public.sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text) OWNER TO postgres;

--
-- TOC entry 285 (class 1255 OID 25857)
-- Name: trg_fn_audit(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.trg_fn_audit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE
    v_old jsonb; v_new jsonb; v_row jsonb; v_action text;
    v_user int := NULLIF(current_setting('ord3rly.user_id', true), '')::int;
BEGIN
    IF TG_OP <> 'INSERT' THEN v_old := to_jsonb(OLD) - 'password_hash'; END IF;
    IF TG_OP <> 'DELETE' THEN v_new := to_jsonb(NEW) - 'password_hash'; END IF;
    IF TG_TABLE_NAME = 'orders' AND TG_OP = 'INSERT' THEN
        SELECT to_jsonb(o) INTO v_new FROM orders o WHERE o.order_id = NEW.order_id;
    END IF;
    v_row := COALESCE(v_new, v_old);

    v_action := CASE
        WHEN TG_TABLE_NAME = 'orders' AND TG_OP = 'INSERT' THEN 'ORDER_CREATE'
        WHEN TG_TABLE_NAME = 'orders' AND v_new->>'status' = 'cancelled' THEN 'ORDER_CANCEL'
        WHEN TG_TABLE_NAME = 'orders' THEN 'ORDER_STATUS'
        WHEN TG_TABLE_NAME = 'menu_items' AND TG_OP = 'UPDATE'
             AND v_old->>'price' <> v_new->>'price' THEN 'PRICE_CHANGE'
        ELSE upper(TG_TABLE_NAME || '_' || TG_OP) END;

    INSERT INTO audit_log (user_id, action, table_name, record_id, old_value, new_value)
    VALUES (v_user, v_action, TG_TABLE_NAME,
            COALESCE(v_row->>'order_id', v_row->>'item_id', v_row->>'user_id')::bigint,
            v_old, v_new);
    RETURN NULL;
END $$;


ALTER FUNCTION public.trg_fn_audit() OWNER TO postgres;

--
-- TOC entry 298 (class 1255 OID 26008)
-- Name: trg_fn_clear_pending(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.trg_fn_clear_pending() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.is_active AND NOT OLD.is_active THEN
        NEW.is_pending := false;
    END IF;
    RETURN NEW;
END $$;


ALTER FUNCTION public.trg_fn_clear_pending() OWNER TO postgres;

--
-- TOC entry 263 (class 1255 OID 25858)
-- Name: trg_fn_order_status(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.trg_fn_order_status() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NOT (   (OLD.status = 'pending'   AND NEW.status IN ('preparing','cancelled'))
            OR (OLD.status = 'preparing' AND NEW.status IN ('ready','cancelled'))
            OR (OLD.status = 'ready'     AND NEW.status = 'served')) THEN
        RAISE EXCEPTION 'Invalid status change: % to %', OLD.status, NEW.status;
    END IF;
    RETURN NEW;
END $$;


ALTER FUNCTION public.trg_fn_order_status() OWNER TO postgres;

--
-- TOC entry 279 (class 1255 OID 25859)
-- Name: trg_fn_order_total(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.trg_fn_order_total() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE v_id bigint := CASE WHEN TG_OP = 'DELETE' THEN OLD.order_id ELSE NEW.order_id END;
BEGIN
    UPDATE orders SET total_amount = fn_order_total(v_id) WHERE order_id = v_id;
    RETURN NULL;
END $$;


ALTER FUNCTION public.trg_fn_order_total() OWNER TO postgres;

--
-- TOC entry 323 (class 1255 OID 25860)
-- Name: trg_fn_payment(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.trg_fn_payment() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE v_total numeric;
BEGIN
    SELECT total_amount INTO v_total FROM orders WHERE order_id = NEW.order_id;
    IF NEW.method = 'cash' THEN
        NEW.gcash_ref_no := NULL;
        IF NEW.cash_given IS NULL THEN
            NEW.status := 'unpaid'; NEW.change_amount := NULL; NEW.paid_at := NULL;
        ELSE
            NEW.change_amount := fn_compute_change(v_total, NEW.cash_given);
            NEW.status := 'paid'; NEW.paid_at := COALESCE(NEW.paid_at, now());
        END IF;
    ELSIF NEW.method = 'gcash' THEN
        -- reference number is optional (may be NULL)
        NEW.cash_given := NULL; NEW.change_amount := NULL;
        NEW.status := 'paid'; NEW.paid_at := COALESCE(NEW.paid_at, now());
    END IF;
    RETURN NEW;
END $$;


ALTER FUNCTION public.trg_fn_payment() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 218 (class 1259 OID 25861)
-- Name: audit_log; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.audit_log (
    log_id bigint NOT NULL,
    user_id integer,
    action character varying(30) NOT NULL,
    table_name character varying(30) NOT NULL,
    record_id bigint,
    old_value jsonb,
    new_value jsonb,
    db_user text DEFAULT SESSION_USER NOT NULL,
    logged_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.audit_log OWNER TO postgres;

--
-- TOC entry 219 (class 1259 OID 25868)
-- Name: audit_log_log_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.audit_log ALTER COLUMN log_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.audit_log_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 220 (class 1259 OID 25869)
-- Name: categories; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.categories (
    category_id integer NOT NULL,
    name character varying(40) NOT NULL
);


ALTER TABLE public.categories OWNER TO postgres;

--
-- TOC entry 221 (class 1259 OID 25872)
-- Name: categories_category_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.categories ALTER COLUMN category_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.categories_category_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 222 (class 1259 OID 25873)
-- Name: menu_items; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.menu_items (
    item_id integer NOT NULL,
    category_id integer NOT NULL,
    name character varying(60) NOT NULL,
    price numeric(8,2) NOT NULL,
    is_available boolean DEFAULT true NOT NULL,
    is_made_to_order boolean DEFAULT false NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    CONSTRAINT menu_items_price_check CHECK ((price > (0)::numeric))
);


ALTER TABLE public.menu_items OWNER TO postgres;

--
-- TOC entry 223 (class 1259 OID 25880)
-- Name: menu_items_item_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.menu_items ALTER COLUMN item_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.menu_items_item_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 224 (class 1259 OID 25881)
-- Name: order_items; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.order_items (
    order_item_id bigint NOT NULL,
    order_id bigint NOT NULL,
    item_id integer NOT NULL,
    quantity smallint NOT NULL,
    unit_price numeric(8,2) NOT NULL,
    note character varying(100),
    CONSTRAINT order_items_quantity_check CHECK (((quantity >= 1) AND (quantity <= 99))),
    CONSTRAINT order_items_unit_price_check CHECK ((unit_price > (0)::numeric))
);


ALTER TABLE public.order_items OWNER TO postgres;

--
-- TOC entry 225 (class 1259 OID 25886)
-- Name: order_items_order_item_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.order_items ALTER COLUMN order_item_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.order_items_order_item_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 226 (class 1259 OID 25887)
-- Name: orders; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.orders (
    order_id bigint NOT NULL,
    order_date date NOT NULL,
    order_no integer NOT NULL,
    cashier_id integer NOT NULL,
    status character varying(10) DEFAULT 'pending'::character varying NOT NULL,
    total_amount numeric(10,2) DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone,
    updated_by integer,
    cancel_reason character varying(150),
    CONSTRAINT orders_check CHECK ((((status)::text <> 'cancelled'::text) OR (cancel_reason IS NOT NULL))),
    CONSTRAINT orders_order_no_check CHECK ((order_no > 0)),
    CONSTRAINT orders_status_check CHECK (((status)::text = ANY (ARRAY[('pending'::character varying)::text, ('preparing'::character varying)::text, ('ready'::character varying)::text, ('served'::character varying)::text, ('cancelled'::character varying)::text]))),
    CONSTRAINT orders_total_amount_check CHECK ((total_amount >= (0)::numeric))
);


ALTER TABLE public.orders OWNER TO postgres;

--
-- TOC entry 227 (class 1259 OID 25897)
-- Name: orders_order_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.orders ALTER COLUMN order_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.orders_order_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 228 (class 1259 OID 25898)
-- Name: payments; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.payments (
    order_id bigint NOT NULL,
    method character varying(5) NOT NULL,
    status character varying(6) DEFAULT 'unpaid'::character varying NOT NULL,
    cash_given numeric(10,2),
    change_amount numeric(10,2),
    gcash_ref_no character varying(30),
    paid_at timestamp with time zone,
    CONSTRAINT payments_cash_given_check CHECK ((cash_given >= (0)::numeric)),
    CONSTRAINT payments_change_amount_check CHECK ((change_amount >= (0)::numeric)),
    CONSTRAINT payments_method_check CHECK (((method)::text = ANY (ARRAY[('cash'::character varying)::text, ('gcash'::character varying)::text]))),
    CONSTRAINT payments_status_check CHECK (((status)::text = ANY (ARRAY[('paid'::character varying)::text, ('unpaid'::character varying)::text])))
);


ALTER TABLE public.payments OWNER TO postgres;

--
-- TOC entry 229 (class 1259 OID 25906)
-- Name: tickets; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.tickets (
    ticket_id bigint NOT NULL,
    order_id bigint NOT NULL,
    is_reprint boolean DEFAULT false NOT NULL,
    print_status character varying(7) DEFAULT 'pending'::character varying NOT NULL,
    printed_by integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    printed_at timestamp with time zone,
    CONSTRAINT tickets_print_status_check CHECK (((print_status)::text = ANY (ARRAY[('pending'::character varying)::text, ('printed'::character varying)::text, ('failed'::character varying)::text])))
);


ALTER TABLE public.tickets OWNER TO postgres;

--
-- TOC entry 230 (class 1259 OID 25913)
-- Name: tickets_ticket_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.tickets ALTER COLUMN ticket_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.tickets_ticket_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 231 (class 1259 OID 25914)
-- Name: users; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.users (
    user_id integer NOT NULL,
    username character varying(30) NOT NULL,
    password_hash character varying(255) NOT NULL,
    full_name character varying(80) NOT NULL,
    role character varying(10) NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    failed_pins integer DEFAULT 0 NOT NULL,
    locked_until timestamp with time zone,
    is_pending boolean DEFAULT false NOT NULL,
    CONSTRAINT users_role_check CHECK (((role)::text = ANY (ARRAY[('admin'::character varying)::text, ('cashier'::character varying)::text])))
);


ALTER TABLE public.users OWNER TO postgres;

--
-- TOC entry 232 (class 1259 OID 25921)
-- Name: users_user_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.users ALTER COLUMN user_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.users_user_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 5082 (class 0 OID 25861)
-- Dependencies: 218
-- Data for Name: audit_log; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.audit_log (log_id, user_id, action, table_name, record_id, old_value, new_value, db_user, logged_at) FROM stdin;
1	\N	USERS_INSERT	users	1	\N	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00"}	postgres	2026-12-13 11:45:03.586518+08
2	1	MENU_ITEMS_INSERT	menu_items	1	\N	{"name": "Sisig", "price": 85.00, "item_id": 1, "is_deleted": false, "category_id": 1, "is_available": true, "is_made_to_order": true}	postgres	2026-12-13 11:46:24.07107+08
3	1	ORDER_CREATE	orders	1	\N	{"status": "pending", "order_id": 1, "order_no": 1, "cashier_id": 1, "created_at": "2026-12-13T11:48:31.400905+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 11:48:31.400905+08
4	1	ORDER_CREATE	orders	2	\N	{"status": "pending", "order_id": 2, "order_no": 2, "cashier_id": 1, "created_at": "2026-12-13T14:26:20.514522+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 14:26:20.514522+08
5	1	ORDER_CREATE	orders	3	\N	{"status": "pending", "order_id": 3, "order_no": 3, "cashier_id": 1, "created_at": "2026-12-13T14:26:35.394349+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 170.00, "cancel_reason": null}	postgres	2026-12-13 14:26:35.394349+08
6	1	ORDER_CREATE	orders	4	\N	{"status": "pending", "order_id": 4, "order_no": 4, "cashier_id": 1, "created_at": "2026-12-13T14:31:53.013191+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 14:31:53.013191+08
7	1	ORDER_CREATE	orders	5	\N	{"status": "pending", "order_id": 5, "order_no": 5, "cashier_id": 1, "created_at": "2026-12-13T14:34:02.380285+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 14:34:02.380285+08
8	1	ORDER_CREATE	orders	6	\N	{"status": "pending", "order_id": 6, "order_no": 6, "cashier_id": 1, "created_at": "2026-12-13T15:37:39.632258+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:37:39.632258+08
9	1	ORDER_STATUS	orders	1	{"status": "pending", "order_id": 1, "order_no": 1, "cashier_id": 1, "created_at": "2026-12-13T11:48:31.400905+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	{"status": "preparing", "order_id": 1, "order_no": 1, "cashier_id": 1, "created_at": "2026-12-13T11:48:31.400905+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:18.945596+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:38:18.945596+08
10	1	ORDER_STATUS	orders	2	{"status": "pending", "order_id": 2, "order_no": 2, "cashier_id": 1, "created_at": "2026-12-13T14:26:20.514522+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	{"status": "preparing", "order_id": 2, "order_no": 2, "cashier_id": 1, "created_at": "2026-12-13T14:26:20.514522+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:20.188547+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:38:20.188547+08
11	1	ORDER_STATUS	orders	3	{"status": "pending", "order_id": 3, "order_no": 3, "cashier_id": 1, "created_at": "2026-12-13T14:26:35.394349+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 170.00, "cancel_reason": null}	{"status": "preparing", "order_id": 3, "order_no": 3, "cashier_id": 1, "created_at": "2026-12-13T14:26:35.394349+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:20.956461+08:00", "updated_by": 1, "total_amount": 170.00, "cancel_reason": null}	postgres	2026-12-13 15:38:20.956461+08
12	1	ORDER_STATUS	orders	6	{"status": "pending", "order_id": 6, "order_no": 6, "cashier_id": 1, "created_at": "2026-12-13T15:37:39.632258+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	{"status": "preparing", "order_id": 6, "order_no": 6, "cashier_id": 1, "created_at": "2026-12-13T15:37:39.632258+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:21.773745+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:38:21.773745+08
13	1	ORDER_STATUS	orders	5	{"status": "pending", "order_id": 5, "order_no": 5, "cashier_id": 1, "created_at": "2026-12-13T14:34:02.380285+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	{"status": "preparing", "order_id": 5, "order_no": 5, "cashier_id": 1, "created_at": "2026-12-13T14:34:02.380285+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:22.261447+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:38:22.261447+08
14	1	ORDER_STATUS	orders	4	{"status": "pending", "order_id": 4, "order_no": 4, "cashier_id": 1, "created_at": "2026-12-13T14:31:53.013191+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	{"status": "preparing", "order_id": 4, "order_no": 4, "cashier_id": 1, "created_at": "2026-12-13T14:31:53.013191+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:22.959894+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:38:22.959894+08
15	1	ORDER_STATUS	orders	1	{"status": "preparing", "order_id": 1, "order_no": 1, "cashier_id": 1, "created_at": "2026-12-13T11:48:31.400905+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:18.945596+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "ready", "order_id": 1, "order_no": 1, "cashier_id": 1, "created_at": "2026-12-13T11:48:31.400905+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:51.750465+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:46:51.750465+08
16	1	ORDER_STATUS	orders	2	{"status": "preparing", "order_id": 2, "order_no": 2, "cashier_id": 1, "created_at": "2026-12-13T14:26:20.514522+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:20.188547+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "ready", "order_id": 2, "order_no": 2, "cashier_id": 1, "created_at": "2026-12-13T14:26:20.514522+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:53.655349+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:46:53.655349+08
17	1	ORDER_STATUS	orders	3	{"status": "preparing", "order_id": 3, "order_no": 3, "cashier_id": 1, "created_at": "2026-12-13T14:26:35.394349+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:20.956461+08:00", "updated_by": 1, "total_amount": 170.00, "cancel_reason": null}	{"status": "ready", "order_id": 3, "order_no": 3, "cashier_id": 1, "created_at": "2026-12-13T14:26:35.394349+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:54.597251+08:00", "updated_by": 1, "total_amount": 170.00, "cancel_reason": null}	postgres	2026-12-13 15:46:54.597251+08
18	1	ORDER_STATUS	orders	6	{"status": "preparing", "order_id": 6, "order_no": 6, "cashier_id": 1, "created_at": "2026-12-13T15:37:39.632258+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:21.773745+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "ready", "order_id": 6, "order_no": 6, "cashier_id": 1, "created_at": "2026-12-13T15:37:39.632258+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:55.491362+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:46:55.491362+08
19	1	ORDER_STATUS	orders	5	{"status": "preparing", "order_id": 5, "order_no": 5, "cashier_id": 1, "created_at": "2026-12-13T14:34:02.380285+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:22.261447+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "ready", "order_id": 5, "order_no": 5, "cashier_id": 1, "created_at": "2026-12-13T14:34:02.380285+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:56.647486+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:46:56.647486+08
20	1	ORDER_STATUS	orders	4	{"status": "preparing", "order_id": 4, "order_no": 4, "cashier_id": 1, "created_at": "2026-12-13T14:31:53.013191+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:38:22.959894+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "ready", "order_id": 4, "order_no": 4, "cashier_id": 1, "created_at": "2026-12-13T14:31:53.013191+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:57.110822+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:46:57.110822+08
21	1	ORDER_STATUS	orders	1	{"status": "ready", "order_id": 1, "order_no": 1, "cashier_id": 1, "created_at": "2026-12-13T11:48:31.400905+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:51.750465+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "served", "order_id": 1, "order_no": 1, "cashier_id": 1, "created_at": "2026-12-13T11:48:31.400905+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:47:04.334752+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:47:04.334752+08
22	1	ORDER_STATUS	orders	2	{"status": "ready", "order_id": 2, "order_no": 2, "cashier_id": 1, "created_at": "2026-12-13T14:26:20.514522+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:53.655349+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "served", "order_id": 2, "order_no": 2, "cashier_id": 1, "created_at": "2026-12-13T14:26:20.514522+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:47:05.234459+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:47:05.234459+08
23	1	ORDER_STATUS	orders	3	{"status": "ready", "order_id": 3, "order_no": 3, "cashier_id": 1, "created_at": "2026-12-13T14:26:35.394349+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:54.597251+08:00", "updated_by": 1, "total_amount": 170.00, "cancel_reason": null}	{"status": "served", "order_id": 3, "order_no": 3, "cashier_id": 1, "created_at": "2026-12-13T14:26:35.394349+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:47:05.654563+08:00", "updated_by": 1, "total_amount": 170.00, "cancel_reason": null}	postgres	2026-12-13 15:47:05.654563+08
24	1	ORDER_STATUS	orders	4	{"status": "ready", "order_id": 4, "order_no": 4, "cashier_id": 1, "created_at": "2026-12-13T14:31:53.013191+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:57.110822+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "served", "order_id": 4, "order_no": 4, "cashier_id": 1, "created_at": "2026-12-13T14:31:53.013191+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:47:06.029457+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:47:06.029457+08
25	1	ORDER_STATUS	orders	5	{"status": "ready", "order_id": 5, "order_no": 5, "cashier_id": 1, "created_at": "2026-12-13T14:34:02.380285+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:56.647486+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "served", "order_id": 5, "order_no": 5, "cashier_id": 1, "created_at": "2026-12-13T14:34:02.380285+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:47:06.445182+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:47:06.445182+08
26	1	ORDER_STATUS	orders	6	{"status": "ready", "order_id": 6, "order_no": 6, "cashier_id": 1, "created_at": "2026-12-13T15:37:39.632258+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:46:55.491362+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "served", "order_id": 6, "order_no": 6, "cashier_id": 1, "created_at": "2026-12-13T15:37:39.632258+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T15:47:06.818583+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:47:06.818583+08
27	1	ORDER_CREATE	orders	7	\N	{"status": "pending", "order_id": 7, "order_no": 7, "cashier_id": 1, "created_at": "2026-12-13T15:58:23.62035+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 15:58:23.62035+08
28	1	USERS_INSERT	users	2	\N	{"role": "admin", "user_id": 2, "username": "admin2", "full_name": "Second Admin", "is_active": true, "created_at": "2026-12-13T19:01:52.595015+08:00"}	postgres	2026-12-13 19:01:52.595015+08
29	2	LOGIN	users	2	\N	\N	postgres	2026-12-13 19:02:17.647016+08
30	2	USERS_INSERT	users	3	\N	{"role": "cashier", "user_id": 3, "username": "Cashier1", "full_name": "Cashier", "is_active": true, "created_at": "2026-12-13T19:03:21.349888+08:00"}	postgres	2026-12-13 19:03:21.349888+08
31	2	LOGIN	users	2	\N	\N	postgres	2026-12-13 21:18:02.681325+08
32	3	LOGIN	users	3	\N	\N	postgres	2026-12-13 21:26:08.260565+08
33	2	LOGIN	users	2	\N	\N	postgres	2026-12-13 21:26:33.702615+08
34	3	LOGIN	users	3	\N	\N	postgres	2026-12-13 21:26:48.955774+08
35	3	ORDER_STATUS	orders	7	{"status": "pending", "order_id": 7, "order_no": 7, "cashier_id": 1, "created_at": "2026-12-13T15:58:23.62035+08:00", "order_date": "2026-12-13", "updated_at": null, "updated_by": null, "total_amount": 85.00, "cancel_reason": null}	{"status": "preparing", "order_id": 7, "order_no": 7, "cashier_id": 1, "created_at": "2026-12-13T15:58:23.62035+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T21:37:25.943511+08:00", "updated_by": 3, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-13 21:37:25.943511+08
36	\N	USERS_UPDATE	users	1	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 1, "locked_until": null}	postgres	2026-12-14 00:07:06.751522+08
37	\N	USERS_UPDATE	users	2	{"role": "admin", "user_id": 2, "username": "admin2", "full_name": "Second Admin", "is_active": true, "created_at": "2026-12-13T19:01:52.595015+08:00", "failed_pins": 0, "locked_until": null}	{"role": "admin", "user_id": 2, "username": "admin2", "full_name": "Second Admin", "is_active": true, "created_at": "2026-12-13T19:01:52.595015+08:00", "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 00:08:09.971692+08
38	1	LOGIN	users	1	\N	\N	postgres	2026-12-14 00:08:19.662044+08
39	\N	USERS_UPDATE	users	1	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 1, "locked_until": null}	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 00:08:19.671501+08
40	1	LOGIN	users	1	\N	\N	postgres	2026-12-14 00:08:25.694391+08
41	\N	USERS_UPDATE	users	1	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 00:08:25.69786+08
42	\N	USERS_UPDATE	users	3	{"role": "cashier", "user_id": 3, "username": "Cashier1", "full_name": "Cashier", "is_active": true, "created_at": "2026-12-13T19:03:21.349888+08:00", "failed_pins": 0, "locked_until": null}	{"role": "cashier", "user_id": 3, "username": "Cashier1", "full_name": "Cashier", "is_active": true, "created_at": "2026-12-13T19:03:21.349888+08:00", "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 00:11:23.991944+08
43	3	LOGIN	users	3	\N	\N	postgres	2026-12-14 00:11:28.277964+08
44	\N	USERS_UPDATE	users	3	{"role": "cashier", "user_id": 3, "username": "Cashier1", "full_name": "Cashier", "is_active": true, "created_at": "2026-12-13T19:03:21.349888+08:00", "failed_pins": 0, "locked_until": null}	{"role": "cashier", "user_id": 3, "username": "Cashier1", "full_name": "Cashier", "is_active": true, "created_at": "2026-12-13T19:03:21.349888+08:00", "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 00:11:28.327614+08
45	3	LOGIN	users	3	\N	\N	postgres	2026-12-14 00:12:52.371397+08
46	\N	USERS_UPDATE	users	3	{"role": "cashier", "user_id": 3, "username": "Cashier1", "full_name": "Cashier", "is_active": true, "created_at": "2026-12-13T19:03:21.349888+08:00", "failed_pins": 0, "locked_until": null}	{"role": "cashier", "user_id": 3, "username": "Cashier1", "full_name": "Cashier", "is_active": true, "created_at": "2026-12-13T19:03:21.349888+08:00", "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 00:12:52.385517+08
47	1	LOGIN	users	1	\N	\N	postgres	2026-12-14 00:32:28.511144+08
48	\N	USERS_UPDATE	users	1	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 00:32:28.536968+08
49	1	LOGIN	users	1	\N	\N	postgres	2026-12-14 00:32:52.81939+08
50	\N	USERS_UPDATE	users	1	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 00:32:52.829754+08
51	\N	USERS_UPDATE	users	1	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 1, "locked_until": null}	postgres	2026-12-14 00:33:15.905511+08
52	1	LOGIN	users	1	\N	\N	postgres	2026-12-14 00:33:17.681929+08
53	\N	USERS_UPDATE	users	1	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 1, "locked_until": null}	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 00:33:17.68765+08
54	\N	USERS_INSERT	users	4	\N	{"role": "cashier", "user_id": 4, "username": "Cashier", "full_name": "Riel Gosling", "is_active": false, "created_at": "2026-12-14T01:21:36.86778+08:00", "is_pending": true, "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 01:21:36.86778+08
55	\N	USERS_UPDATE	users	1	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "is_pending": false, "failed_pins": 0, "locked_until": null}	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "is_pending": false, "failed_pins": 1, "locked_until": null}	postgres	2026-12-14 01:21:46.448197+08
56	1	LOGIN	users	1	\N	\N	postgres	2026-12-14 01:21:49.494578+08
57	\N	USERS_UPDATE	users	1	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "is_pending": false, "failed_pins": 1, "locked_until": null}	{"role": "admin", "user_id": 1, "username": "admin", "full_name": "System Admin", "is_active": true, "created_at": "2026-12-13T11:45:03.586518+08:00", "is_pending": false, "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 01:21:49.503768+08
58	1	USERS_UPDATE	users	4	{"role": "cashier", "user_id": 4, "username": "Cashier", "full_name": "Riel Gosling", "is_active": false, "created_at": "2026-12-14T01:21:36.86778+08:00", "is_pending": true, "failed_pins": 0, "locked_until": null}	{"role": "cashier", "user_id": 4, "username": "Cashier", "full_name": "Riel Gosling", "is_active": true, "created_at": "2026-12-14T01:21:36.86778+08:00", "is_pending": false, "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 01:22:15.42861+08
59	1	ORDER_STATUS	orders	7	{"status": "preparing", "order_id": 7, "order_no": 7, "cashier_id": 1, "created_at": "2026-12-13T15:58:23.62035+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-13T21:37:25.943511+08:00", "updated_by": 3, "total_amount": 85.00, "cancel_reason": null}	{"status": "ready", "order_id": 7, "order_no": 7, "cashier_id": 1, "created_at": "2026-12-13T15:58:23.62035+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-14T01:22:22.960073+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-14 01:22:22.960073+08
60	1	ORDER_STATUS	orders	7	{"status": "ready", "order_id": 7, "order_no": 7, "cashier_id": 1, "created_at": "2026-12-13T15:58:23.62035+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-14T01:22:22.960073+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	{"status": "served", "order_id": 7, "order_no": 7, "cashier_id": 1, "created_at": "2026-12-13T15:58:23.62035+08:00", "order_date": "2026-12-13", "updated_at": "2026-12-14T01:22:27.235934+08:00", "updated_by": 1, "total_amount": 85.00, "cancel_reason": null}	postgres	2026-12-14 01:22:27.235934+08
61	4	LOGIN	users	4	\N	\N	postgres	2026-12-14 01:24:17.447681+08
62	\N	USERS_UPDATE	users	4	{"role": "cashier", "user_id": 4, "username": "Cashier", "full_name": "Riel Gosling", "is_active": true, "created_at": "2026-12-14T01:21:36.86778+08:00", "is_pending": false, "failed_pins": 0, "locked_until": null}	{"role": "cashier", "user_id": 4, "username": "Cashier", "full_name": "Riel Gosling", "is_active": true, "created_at": "2026-12-14T01:21:36.86778+08:00", "is_pending": false, "failed_pins": 0, "locked_until": null}	postgres	2026-12-14 01:24:17.469144+08
\.


--
-- TOC entry 5084 (class 0 OID 25869)
-- Dependencies: 220
-- Data for Name: categories; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.categories (category_id, name) FROM stdin;
1	Kasalo Meal
\.


--
-- TOC entry 5086 (class 0 OID 25873)
-- Dependencies: 222
-- Data for Name: menu_items; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.menu_items (item_id, category_id, name, price, is_available, is_made_to_order, is_deleted) FROM stdin;
1	1	Sisig	85.00	t	t	f
\.


--
-- TOC entry 5088 (class 0 OID 25881)
-- Dependencies: 224
-- Data for Name: order_items; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.order_items (order_item_id, order_id, item_id, quantity, unit_price, note) FROM stdin;
1	1	1	1	85.00	\N
2	2	1	1	85.00	\N
3	3	1	2	85.00	\N
4	4	1	1	85.00	\N
5	5	1	1	85.00	\N
6	6	1	1	85.00	\N
7	7	1	1	85.00	\N
\.


--
-- TOC entry 5090 (class 0 OID 25887)
-- Dependencies: 226
-- Data for Name: orders; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.orders (order_id, order_date, order_no, cashier_id, status, total_amount, created_at, updated_at, updated_by, cancel_reason) FROM stdin;
1	2026-12-13	1	1	served	85.00	2026-12-13 11:48:31.400905+08	2026-12-13 15:47:04.334752+08	1	\N
2	2026-12-13	2	1	served	85.00	2026-12-13 14:26:20.514522+08	2026-12-13 15:47:05.234459+08	1	\N
3	2026-12-13	3	1	served	170.00	2026-12-13 14:26:35.394349+08	2026-12-13 15:47:05.654563+08	1	\N
4	2026-12-13	4	1	served	85.00	2026-12-13 14:31:53.013191+08	2026-12-13 15:47:06.029457+08	1	\N
5	2026-12-13	5	1	served	85.00	2026-12-13 14:34:02.380285+08	2026-12-13 15:47:06.445182+08	1	\N
6	2026-12-13	6	1	served	85.00	2026-12-13 15:37:39.632258+08	2026-12-13 15:47:06.818583+08	1	\N
7	2026-12-13	7	1	served	85.00	2026-12-13 15:58:23.62035+08	2026-12-14 01:22:27.235934+08	1	\N
\.


--
-- TOC entry 5092 (class 0 OID 25898)
-- Dependencies: 228
-- Data for Name: payments; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.payments (order_id, method, status, cash_given, change_amount, gcash_ref_no, paid_at) FROM stdin;
1	cash	paid	100.00	15.00	\N	2026-12-13 11:48:31.400905+08
2	cash	paid	100.00	15.00	\N	2026-12-13 14:26:20.514522+08
3	cash	paid	200.00	30.00	\N	2026-12-13 14:26:35.394349+08
4	cash	paid	100.00	15.00	\N	2026-12-13 14:31:53.013191+08
5	cash	paid	100.00	15.00	\N	2026-12-13 14:34:02.380285+08
6	cash	paid	100.00	15.00	\N	2026-12-13 15:37:39.632258+08
7	gcash	paid	\N	\N	123213	2026-12-13 15:58:23.62035+08
\.


--
-- TOC entry 5093 (class 0 OID 25906)
-- Dependencies: 229
-- Data for Name: tickets; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.tickets (ticket_id, order_id, is_reprint, print_status, printed_by, created_at, printed_at) FROM stdin;
1	1	f	pending	1	2026-12-13 11:48:31.400905+08	\N
2	2	f	pending	1	2026-12-13 14:26:20.514522+08	\N
3	3	f	pending	1	2026-12-13 14:26:35.394349+08	\N
4	4	f	pending	1	2026-12-13 14:31:53.013191+08	\N
5	5	f	pending	1	2026-12-13 14:34:02.380285+08	\N
6	6	f	pending	1	2026-12-13 15:37:39.632258+08	\N
7	7	f	pending	1	2026-12-13 15:58:23.62035+08	\N
\.


--
-- TOC entry 5095 (class 0 OID 25914)
-- Dependencies: 231
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.users (user_id, username, password_hash, full_name, role, is_active, created_at, failed_pins, locked_until, is_pending) FROM stdin;
2	admin2	$2a$06$ZpGlyB290pFnPTe8OwahI.BhY.45TGuVDS37Qt5GgYm0bmT2l4lqW	Second Admin	admin	t	2026-12-13 19:01:52.595015+08	0	\N	f
3	Cashier1	$2a$06$FU1ycWPOhIJ.uRq2U6jhdOfq1DqEO8icN.1WZUIlRHZOeCLdloRJK	Cashier	cashier	t	2026-12-13 19:03:21.349888+08	0	\N	f
1	admin	$2y$10$hy0iB07xhTZNZMA4o9528e6nwzBy8Qu5p/vwx2JjvM9SGcwwUBLZ.	System Admin	admin	t	2026-12-13 11:45:03.586518+08	0	\N	f
4	Cashier	$2y$10$WKMypVAI8BjZ978P8Bm8MO9jLcEVdjPcOmZ3H9/Hq1C2LT/sD50qq	Riel Gosling	cashier	t	2026-12-14 01:21:36.86778+08	0	\N	f
\.


--
-- TOC entry 5187 (class 0 OID 0)
-- Dependencies: 219
-- Name: audit_log_log_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.audit_log_log_id_seq', 62, true);


--
-- TOC entry 5188 (class 0 OID 0)
-- Dependencies: 221
-- Name: categories_category_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.categories_category_id_seq', 1, true);


--
-- TOC entry 5189 (class 0 OID 0)
-- Dependencies: 223
-- Name: menu_items_item_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.menu_items_item_id_seq', 1, true);


--
-- TOC entry 5190 (class 0 OID 0)
-- Dependencies: 225
-- Name: order_items_order_item_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.order_items_order_item_id_seq', 7, true);


--
-- TOC entry 5191 (class 0 OID 0)
-- Dependencies: 227
-- Name: orders_order_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.orders_order_id_seq', 7, true);


--
-- TOC entry 5192 (class 0 OID 0)
-- Dependencies: 230
-- Name: tickets_ticket_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.tickets_ticket_id_seq', 7, true);


--
-- TOC entry 5193 (class 0 OID 0)
-- Dependencies: 232
-- Name: users_user_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.users_user_id_seq', 4, true);


--
-- TOC entry 4891 (class 2606 OID 25923)
-- Name: audit_log audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_pkey PRIMARY KEY (log_id);


--
-- TOC entry 4894 (class 2606 OID 25925)
-- Name: categories categories_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_name_key UNIQUE (name);


--
-- TOC entry 4896 (class 2606 OID 25927)
-- Name: categories categories_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_pkey PRIMARY KEY (category_id);


--
-- TOC entry 4898 (class 2606 OID 25929)
-- Name: menu_items menu_items_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu_items
    ADD CONSTRAINT menu_items_name_key UNIQUE (name);


--
-- TOC entry 4900 (class 2606 OID 25931)
-- Name: menu_items menu_items_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu_items
    ADD CONSTRAINT menu_items_pkey PRIMARY KEY (item_id);


--
-- TOC entry 4904 (class 2606 OID 25933)
-- Name: order_items order_items_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_items
    ADD CONSTRAINT order_items_pkey PRIMARY KEY (order_item_id);


--
-- TOC entry 4907 (class 2606 OID 25935)
-- Name: orders orders_order_date_order_no_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_order_date_order_no_key UNIQUE (order_date, order_no);


--
-- TOC entry 4909 (class 2606 OID 25937)
-- Name: orders orders_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (order_id);


--
-- TOC entry 4911 (class 2606 OID 25939)
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (order_id);


--
-- TOC entry 4915 (class 2606 OID 25941)
-- Name: tickets tickets_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_pkey PRIMARY KEY (ticket_id);


--
-- TOC entry 4917 (class 2606 OID 25943)
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- TOC entry 4919 (class 2606 OID 25945)
-- Name: users users_username_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_username_key UNIQUE (username);


--
-- TOC entry 4892 (class 1259 OID 25946)
-- Name: idx_audit_time; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_audit_time ON public.audit_log USING btree (logged_at DESC);


--
-- TOC entry 4901 (class 1259 OID 25947)
-- Name: idx_order_items_item; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_order_items_item ON public.order_items USING btree (item_id);


--
-- TOC entry 4902 (class 1259 OID 25948)
-- Name: idx_order_items_order; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_order_items_order ON public.order_items USING btree (order_id) INCLUDE (item_id, quantity, unit_price);


--
-- TOC entry 4905 (class 1259 OID 25949)
-- Name: idx_orders_active; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_orders_active ON public.orders USING btree (created_at) WHERE ((status)::text = ANY (ARRAY[('pending'::character varying)::text, ('preparing'::character varying)::text, ('ready'::character varying)::text]));


--
-- TOC entry 4912 (class 1259 OID 25950)
-- Name: idx_tickets_failed; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_tickets_failed ON public.tickets USING btree (created_at) WHERE ((print_status)::text = 'failed'::text);


--
-- TOC entry 4913 (class 1259 OID 25951)
-- Name: idx_tickets_order; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_tickets_order ON public.tickets USING btree (order_id);


--
-- TOC entry 4929 (class 2620 OID 25952)
-- Name: menu_items trg_audit_menu; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_menu AFTER INSERT OR DELETE OR UPDATE ON public.menu_items FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 4931 (class 2620 OID 25953)
-- Name: orders trg_audit_order_insert; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE CONSTRAINT TRIGGER trg_audit_order_insert AFTER INSERT ON public.orders DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 4932 (class 2620 OID 25955)
-- Name: orders trg_audit_order_status; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_order_status AFTER UPDATE OF status ON public.orders FOR EACH ROW WHEN (((old.status)::text IS DISTINCT FROM (new.status)::text)) EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 4935 (class 2620 OID 25956)
-- Name: users trg_audit_users; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_users AFTER INSERT OR UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 4933 (class 2620 OID 25957)
-- Name: orders trg_order_status; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_order_status BEFORE UPDATE OF status ON public.orders FOR EACH ROW WHEN (((old.status)::text IS DISTINCT FROM (new.status)::text)) EXECUTE FUNCTION public.trg_fn_order_status();


--
-- TOC entry 4930 (class 2620 OID 25958)
-- Name: order_items trg_order_total; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_order_total AFTER INSERT OR DELETE OR UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION public.trg_fn_order_total();


--
-- TOC entry 4934 (class 2620 OID 25959)
-- Name: payments trg_payment; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_payment BEFORE INSERT OR UPDATE ON public.payments FOR EACH ROW EXECUTE FUNCTION public.trg_fn_payment();


--
-- TOC entry 4936 (class 2620 OID 26009)
-- Name: users trg_users_clear_pending; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_users_clear_pending BEFORE UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.trg_fn_clear_pending();


--
-- TOC entry 4920 (class 2606 OID 25960)
-- Name: audit_log audit_log_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- TOC entry 4921 (class 2606 OID 25965)
-- Name: menu_items menu_items_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu_items
    ADD CONSTRAINT menu_items_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.categories(category_id);


--
-- TOC entry 4922 (class 2606 OID 25970)
-- Name: order_items order_items_item_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_items
    ADD CONSTRAINT order_items_item_id_fkey FOREIGN KEY (item_id) REFERENCES public.menu_items(item_id);


--
-- TOC entry 4923 (class 2606 OID 25975)
-- Name: order_items order_items_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_items
    ADD CONSTRAINT order_items_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- TOC entry 4924 (class 2606 OID 25980)
-- Name: orders orders_cashier_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_cashier_id_fkey FOREIGN KEY (cashier_id) REFERENCES public.users(user_id);


--
-- TOC entry 4925 (class 2606 OID 25985)
-- Name: orders orders_updated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.users(user_id);


--
-- TOC entry 4926 (class 2606 OID 25990)
-- Name: payments payments_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- TOC entry 4927 (class 2606 OID 25995)
-- Name: tickets tickets_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- TOC entry 4928 (class 2606 OID 26000)
-- Name: tickets tickets_printed_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_printed_by_fkey FOREIGN KEY (printed_by) REFERENCES public.users(user_id);


--
-- TOC entry 5102 (class 0 OID 0)
-- Dependencies: 6
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

REVOKE USAGE ON SCHEMA public FROM PUBLIC;


--
-- TOC entry 5104 (class 0 OID 0)
-- Dependencies: 286
-- Name: FUNCTION armor(bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.armor(bytea) FROM PUBLIC;


--
-- TOC entry 5105 (class 0 OID 0)
-- Dependencies: 287
-- Name: FUNCTION armor(bytea, text[], text[]); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.armor(bytea, text[], text[]) FROM PUBLIC;


--
-- TOC entry 5106 (class 0 OID 0)
-- Dependencies: 288
-- Name: FUNCTION crypt(text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.crypt(text, text) FROM PUBLIC;


--
-- TOC entry 5107 (class 0 OID 0)
-- Dependencies: 245
-- Name: FUNCTION dearmor(text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.dearmor(text) FROM PUBLIC;


--
-- TOC entry 5108 (class 0 OID 0)
-- Dependencies: 289
-- Name: FUNCTION decrypt(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.decrypt(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5109 (class 0 OID 0)
-- Dependencies: 290
-- Name: FUNCTION decrypt_iv(bytea, bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.decrypt_iv(bytea, bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5110 (class 0 OID 0)
-- Dependencies: 233
-- Name: FUNCTION digest(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.digest(bytea, text) FROM PUBLIC;


--
-- TOC entry 5111 (class 0 OID 0)
-- Dependencies: 291
-- Name: FUNCTION digest(text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.digest(text, text) FROM PUBLIC;


--
-- TOC entry 5112 (class 0 OID 0)
-- Dependencies: 235
-- Name: FUNCTION encrypt(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.encrypt(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5113 (class 0 OID 0)
-- Dependencies: 236
-- Name: FUNCTION encrypt_iv(bytea, bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.encrypt_iv(bytea, bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5114 (class 0 OID 0)
-- Dependencies: 292
-- Name: FUNCTION fn_active_orders(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_active_orders() FROM PUBLIC;


--
-- TOC entry 5115 (class 0 OID 0)
-- Dependencies: 293
-- Name: FUNCTION fn_audit_log(p_limit integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_audit_log(p_limit integer) FROM PUBLIC;


--
-- TOC entry 5116 (class 0 OID 0)
-- Dependencies: 294
-- Name: FUNCTION fn_best_sellers(p_from date, p_to date, p_limit integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_best_sellers(p_from date, p_to date, p_limit integer) FROM PUBLIC;


--
-- TOC entry 5117 (class 0 OID 0)
-- Dependencies: 295
-- Name: FUNCTION fn_compute_change(p_total numeric, p_cash numeric); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_compute_change(p_total numeric, p_cash numeric) FROM PUBLIC;


--
-- TOC entry 5118 (class 0 OID 0)
-- Dependencies: 327
-- Name: FUNCTION fn_create_first_admin(p_username text, p_password_hash text, p_full_name text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_create_first_admin(p_username text, p_password_hash text, p_full_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_create_first_admin(p_username text, p_password_hash text, p_full_name text) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_create_first_admin(p_username text, p_password_hash text, p_full_name text) TO ord3rly_admin;


--
-- TOC entry 5119 (class 0 OID 0)
-- Dependencies: 296
-- Name: FUNCTION fn_daily_sales(p_date date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_daily_sales(p_date date) FROM PUBLIC;


--
-- TOC entry 5120 (class 0 OID 0)
-- Dependencies: 258
-- Name: FUNCTION fn_get_login(p_username text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_get_login(p_username text) FROM PUBLIC;


--
-- TOC entry 5121 (class 0 OID 0)
-- Dependencies: 259
-- Name: FUNCTION fn_get_ticket(p_ticket_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_get_ticket(p_ticket_id bigint) FROM PUBLIC;


--
-- TOC entry 5122 (class 0 OID 0)
-- Dependencies: 297
-- Name: FUNCTION fn_insert_items(p_order_id bigint, p_items jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_insert_items(p_order_id bigint, p_items jsonb) FROM PUBLIC;


--
-- TOC entry 5123 (class 0 OID 0)
-- Dependencies: 262
-- Name: FUNCTION fn_list_login_staff(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_list_login_staff() FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_list_login_staff() TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_list_login_staff() TO ord3rly_admin;


--
-- TOC entry 5124 (class 0 OID 0)
-- Dependencies: 325
-- Name: FUNCTION fn_list_pending_user_ids(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_list_pending_user_ids() FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_list_pending_user_ids() TO ord3rly_admin;


--
-- TOC entry 5125 (class 0 OID 0)
-- Dependencies: 260
-- Name: FUNCTION fn_list_users(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_list_users() FROM PUBLIC;


--
-- TOC entry 5126 (class 0 OID 0)
-- Dependencies: 261
-- Name: FUNCTION fn_menu(p_category_id integer, p_available_only boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_menu(p_category_id integer, p_available_only boolean) FROM PUBLIC;


--
-- TOC entry 5127 (class 0 OID 0)
-- Dependencies: 299
-- Name: FUNCTION fn_mto_sales(p_from date, p_to date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_mto_sales(p_from date, p_to date) FROM PUBLIC;


--
-- TOC entry 5128 (class 0 OID 0)
-- Dependencies: 326
-- Name: FUNCTION fn_needs_setup(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_needs_setup() FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_needs_setup() TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_needs_setup() TO ord3rly_admin;


--
-- TOC entry 5129 (class 0 OID 0)
-- Dependencies: 300
-- Name: FUNCTION fn_order_details(p_order_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_order_details(p_order_id bigint) FROM PUBLIC;


--
-- TOC entry 5130 (class 0 OID 0)
-- Dependencies: 301
-- Name: FUNCTION fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer) FROM PUBLIC;


--
-- TOC entry 5131 (class 0 OID 0)
-- Dependencies: 264
-- Name: FUNCTION fn_order_tickets(p_order_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_order_tickets(p_order_id bigint) FROM PUBLIC;


--
-- TOC entry 5132 (class 0 OID 0)
-- Dependencies: 265
-- Name: FUNCTION fn_order_total(p_order_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_order_total(p_order_id bigint) FROM PUBLIC;


--
-- TOC entry 5133 (class 0 OID 0)
-- Dependencies: 266
-- Name: FUNCTION fn_pin_attempt(p_user_id integer, p_ok boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_pin_attempt(p_user_id integer, p_ok boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_pin_attempt(p_user_id integer, p_ok boolean) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_pin_attempt(p_user_id integer, p_ok boolean) TO ord3rly_admin;


--
-- TOC entry 5134 (class 0 OID 0)
-- Dependencies: 267
-- Name: FUNCTION fn_pin_lock_seconds(p_user_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_pin_lock_seconds(p_user_id integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_pin_lock_seconds(p_user_id integer) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_pin_lock_seconds(p_user_id integer) TO ord3rly_admin;


--
-- TOC entry 5135 (class 0 OID 0)
-- Dependencies: 324
-- Name: FUNCTION fn_register_user(p_username text, p_password_hash text, p_full_name text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_register_user(p_username text, p_password_hash text, p_full_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_register_user(p_username text, p_password_hash text, p_full_name text) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_register_user(p_username text, p_password_hash text, p_full_name text) TO ord3rly_admin;


--
-- TOC entry 5136 (class 0 OID 0)
-- Dependencies: 269
-- Name: FUNCTION fn_sales_by_cashier(p_from date, p_to date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_sales_by_cashier(p_from date, p_to date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_sales_by_cashier(p_from date, p_to date) TO ord3rly_admin;


--
-- TOC entry 5137 (class 0 OID 0)
-- Dependencies: 268
-- Name: FUNCTION fn_sales_by_day(p_from date, p_to date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_sales_by_day(p_from date, p_to date) FROM PUBLIC;


--
-- TOC entry 5138 (class 0 OID 0)
-- Dependencies: 302
-- Name: FUNCTION fn_sales_summary(p_from date, p_to date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_sales_summary(p_from date, p_to date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_sales_summary(p_from date, p_to date) TO ord3rly_admin;


--
-- TOC entry 5139 (class 0 OID 0)
-- Dependencies: 270
-- Name: FUNCTION fn_search_menu(p_keyword text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_search_menu(p_keyword text) FROM PUBLIC;


--
-- TOC entry 5140 (class 0 OID 0)
-- Dependencies: 271
-- Name: FUNCTION fn_set_actor(p_user_id integer, p_admin_only boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_set_actor(p_user_id integer, p_admin_only boolean) FROM PUBLIC;


--
-- TOC entry 5141 (class 0 OID 0)
-- Dependencies: 237
-- Name: FUNCTION gen_random_bytes(integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_random_bytes(integer) FROM PUBLIC;


--
-- TOC entry 5142 (class 0 OID 0)
-- Dependencies: 238
-- Name: FUNCTION gen_random_uuid(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_random_uuid() FROM PUBLIC;


--
-- TOC entry 5143 (class 0 OID 0)
-- Dependencies: 239
-- Name: FUNCTION gen_salt(text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_salt(text) FROM PUBLIC;


--
-- TOC entry 5144 (class 0 OID 0)
-- Dependencies: 303
-- Name: FUNCTION gen_salt(text, integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_salt(text, integer) FROM PUBLIC;


--
-- TOC entry 5145 (class 0 OID 0)
-- Dependencies: 234
-- Name: FUNCTION hmac(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.hmac(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5146 (class 0 OID 0)
-- Dependencies: 304
-- Name: FUNCTION hmac(text, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.hmac(text, text, text) FROM PUBLIC;


--
-- TOC entry 5147 (class 0 OID 0)
-- Dependencies: 246
-- Name: FUNCTION pgp_armor_headers(text, OUT key text, OUT value text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_armor_headers(text, OUT key text, OUT value text) FROM PUBLIC;


--
-- TOC entry 5148 (class 0 OID 0)
-- Dependencies: 244
-- Name: FUNCTION pgp_key_id(bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_key_id(bytea) FROM PUBLIC;


--
-- TOC entry 5149 (class 0 OID 0)
-- Dependencies: 305
-- Name: FUNCTION pgp_pub_decrypt(bytea, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt(bytea, bytea) FROM PUBLIC;


--
-- TOC entry 5150 (class 0 OID 0)
-- Dependencies: 306
-- Name: FUNCTION pgp_pub_decrypt(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5151 (class 0 OID 0)
-- Dependencies: 307
-- Name: FUNCTION pgp_pub_decrypt(bytea, bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt(bytea, bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5152 (class 0 OID 0)
-- Dependencies: 308
-- Name: FUNCTION pgp_pub_decrypt_bytea(bytea, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt_bytea(bytea, bytea) FROM PUBLIC;


--
-- TOC entry 5153 (class 0 OID 0)
-- Dependencies: 243
-- Name: FUNCTION pgp_pub_decrypt_bytea(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt_bytea(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5154 (class 0 OID 0)
-- Dependencies: 309
-- Name: FUNCTION pgp_pub_decrypt_bytea(bytea, bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt_bytea(bytea, bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5155 (class 0 OID 0)
-- Dependencies: 310
-- Name: FUNCTION pgp_pub_encrypt(text, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt(text, bytea) FROM PUBLIC;


--
-- TOC entry 5156 (class 0 OID 0)
-- Dependencies: 311
-- Name: FUNCTION pgp_pub_encrypt(text, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt(text, bytea, text) FROM PUBLIC;


--
-- TOC entry 5157 (class 0 OID 0)
-- Dependencies: 242
-- Name: FUNCTION pgp_pub_encrypt_bytea(bytea, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt_bytea(bytea, bytea) FROM PUBLIC;


--
-- TOC entry 5158 (class 0 OID 0)
-- Dependencies: 312
-- Name: FUNCTION pgp_pub_encrypt_bytea(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt_bytea(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5159 (class 0 OID 0)
-- Dependencies: 313
-- Name: FUNCTION pgp_sym_decrypt(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt(bytea, text) FROM PUBLIC;


--
-- TOC entry 5160 (class 0 OID 0)
-- Dependencies: 314
-- Name: FUNCTION pgp_sym_decrypt(bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt(bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5161 (class 0 OID 0)
-- Dependencies: 315
-- Name: FUNCTION pgp_sym_decrypt_bytea(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt_bytea(bytea, text) FROM PUBLIC;


--
-- TOC entry 5162 (class 0 OID 0)
-- Dependencies: 241
-- Name: FUNCTION pgp_sym_decrypt_bytea(bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt_bytea(bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5163 (class 0 OID 0)
-- Dependencies: 316
-- Name: FUNCTION pgp_sym_encrypt(text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt(text, text) FROM PUBLIC;


--
-- TOC entry 5164 (class 0 OID 0)
-- Dependencies: 317
-- Name: FUNCTION pgp_sym_encrypt(text, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt(text, text, text) FROM PUBLIC;


--
-- TOC entry 5165 (class 0 OID 0)
-- Dependencies: 240
-- Name: FUNCTION pgp_sym_encrypt_bytea(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt_bytea(bytea, text) FROM PUBLIC;


--
-- TOC entry 5166 (class 0 OID 0)
-- Dependencies: 280
-- Name: FUNCTION pgp_sym_encrypt_bytea(bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt_bytea(bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5167 (class 0 OID 0)
-- Dependencies: 272
-- Name: PROCEDURE sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text) FROM PUBLIC;


--
-- TOC entry 5168 (class 0 OID 0)
-- Dependencies: 318
-- Name: PROCEDURE sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer) FROM PUBLIC;


--
-- TOC entry 5169 (class 0 OID 0)
-- Dependencies: 319
-- Name: PROCEDURE sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean, INOUT p_item_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean, INOUT p_item_id integer) FROM PUBLIC;


--
-- TOC entry 5170 (class 0 OID 0)
-- Dependencies: 273
-- Name: PROCEDURE sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint, INOUT p_order_no integer, INOUT p_ticket_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint, INOUT p_order_no integer, INOUT p_ticket_id bigint) FROM PUBLIC;


--
-- TOC entry 5171 (class 0 OID 0)
-- Dependencies: 274
-- Name: PROCEDURE sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer) FROM PUBLIC;


--
-- TOC entry 5172 (class 0 OID 0)
-- Dependencies: 275
-- Name: PROCEDURE sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer) FROM PUBLIC;


--
-- TOC entry 5173 (class 0 OID 0)
-- Dependencies: 276
-- Name: PROCEDURE sp_delete_category(IN p_user_id integer, IN p_category_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_delete_category(IN p_user_id integer, IN p_category_id integer) FROM PUBLIC;


--
-- TOC entry 5174 (class 0 OID 0)
-- Dependencies: 277
-- Name: PROCEDURE sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer) FROM PUBLIC;


--
-- TOC entry 5175 (class 0 OID 0)
-- Dependencies: 278
-- Name: PROCEDURE sp_log_login(IN p_user_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_log_login(IN p_user_id integer) FROM PUBLIC;


--
-- TOC entry 5176 (class 0 OID 0)
-- Dependencies: 320
-- Name: PROCEDURE sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint) FROM PUBLIC;


--
-- TOC entry 5177 (class 0 OID 0)
-- Dependencies: 281
-- Name: PROCEDURE sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text) FROM PUBLIC;


--
-- TOC entry 5178 (class 0 OID 0)
-- Dependencies: 282
-- Name: PROCEDURE sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text) FROM PUBLIC;


--
-- TOC entry 5179 (class 0 OID 0)
-- Dependencies: 321
-- Name: PROCEDURE sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean) FROM PUBLIC;


--
-- TOC entry 5180 (class 0 OID 0)
-- Dependencies: 283
-- Name: PROCEDURE sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric, IN p_gcash_ref text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric, IN p_gcash_ref text) FROM PUBLIC;


--
-- TOC entry 5181 (class 0 OID 0)
-- Dependencies: 284
-- Name: PROCEDURE sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text) FROM PUBLIC;


--
-- TOC entry 5182 (class 0 OID 0)
-- Dependencies: 322
-- Name: PROCEDURE sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text) FROM PUBLIC;


--
-- TOC entry 5183 (class 0 OID 0)
-- Dependencies: 285
-- Name: FUNCTION trg_fn_audit(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.trg_fn_audit() FROM PUBLIC;


--
-- TOC entry 5184 (class 0 OID 0)
-- Dependencies: 263
-- Name: FUNCTION trg_fn_order_status(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.trg_fn_order_status() FROM PUBLIC;


--
-- TOC entry 5185 (class 0 OID 0)
-- Dependencies: 279
-- Name: FUNCTION trg_fn_order_total(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.trg_fn_order_total() FROM PUBLIC;


--
-- TOC entry 5186 (class 0 OID 0)
-- Dependencies: 323
-- Name: FUNCTION trg_fn_payment(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.trg_fn_payment() FROM PUBLIC;

ALTER TABLE public.categories ADD COLUMN IF NOT EXISTS is_deleted boolean NOT NULL DEFAULT false;

CREATE OR REPLACE PROCEDURE public.sp_delete_category(IN p_user_id integer, IN p_category_id integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
BEGIN
    PERFORM fn_set_actor(p_user_id, true);
    IF NOT EXISTS (SELECT 1 FROM categories WHERE category_id = p_category_id AND NOT is_deleted) THEN
        RAISE EXCEPTION 'Category % not found', p_category_id;
    END IF;

    UPDATE menu_items SET is_deleted = true, is_available = false
    WHERE category_id = p_category_id
      AND EXISTS (SELECT 1 FROM order_items oi WHERE oi.item_id = menu_items.item_id);
    DELETE FROM menu_items
    WHERE category_id = p_category_id
      AND NOT EXISTS (SELECT 1 FROM order_items oi WHERE oi.item_id = menu_items.item_id);

    IF EXISTS (SELECT 1 FROM menu_items WHERE category_id = p_category_id) THEN
        UPDATE categories
           SET is_deleted = true,
               name = left(name, 20) || ' [deleted ' || category_id || ']'
         WHERE category_id = p_category_id;
    ELSE
        DELETE FROM categories WHERE category_id = p_category_id;
    END IF;
END $$;

CREATE OR REPLACE FUNCTION public.fn_menu(p_category_id integer DEFAULT NULL::integer, p_available_only boolean DEFAULT true) RETURNS TABLE(item_id integer, category_id integer, category character varying, name character varying, price numeric, is_available boolean, is_made_to_order boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT m.item_id, c.category_id, c.name, m.name, m.price, m.is_available, m.is_made_to_order
    FROM menu_items m JOIN categories c USING (category_id)
    WHERE NOT m.is_deleted AND NOT c.is_deleted
      AND (p_category_id IS NULL OR m.category_id = p_category_id)
      AND (NOT p_available_only OR m.is_available)
    ORDER BY c.name, m.name;
$$;
BEGIN;

-- 1. Allow the same item name in different categories.
ALTER TABLE public.menu_items
DROP CONSTRAINT IF EXISTS menu_items_name_key;

ALTER TABLE public.menu_items
ADD CONSTRAINT menu_items_category_name_key
UNIQUE (category_id, name);

-- 2. Insert all categories.
INSERT INTO public.categories (name)
VALUES
    ('Kasalo Meal'),
    ('Pansit'),
    ('Rice Meal w/ Egg'),
    ('Rice Meal'),
    ('Ice Coolers'),
    ('Double Treat'),
    ('Add-ons'),
    ('Milk Drinks'),
    ('Fruit Soda'),
    ('Fruit Tea'),
    ('Iced Coffee')
ON CONFLICT (name) DO NOTHING;

-- 3. Insert menu items and prices.
INSERT INTO public.menu_items
    (category_id, name, price)
SELECT
    c.category_id,
    v.item_name,
    v.price
FROM (
    VALUES
    -- KASALO MEAL
    ('Kasalo Meal', 'Longganisa', 85.00),
    ('Kasalo Meal', 'Hotdog', 85.00),
    ('Kasalo Meal', 'Burger Steak', 95.00),
    ('Kasalo Meal', 'Footlong', 100.00),
    ('Kasalo Meal', 'Embutido', 100.00),

    -- PANSIT
    ('Pansit', 'Lomi', 65.00),
    ('Pansit', 'Bihon', 65.00),
    ('Pansit', 'Chami', 65.00),
    ('Pansit', 'Miki Bihon', 65.00),

    -- RICE MEAL W/ EGG
    ('Rice Meal w/ Egg', 'Corned Beef', 60.00),
    ('Rice Meal w/ Egg', 'Embutido', 55.00),
    ('Rice Meal w/ Egg', 'Longganisa', 60.00),
    ('Rice Meal w/ Egg', 'Footlong', 55.00),
    ('Rice Meal w/ Egg', 'Burger Steak', 65.00),
    ('Rice Meal w/ Egg', 'Tocino', 65.00),
    ('Rice Meal w/ Egg', 'Tapa', 65.00),
    ('Rice Meal w/ Egg', 'Sisig', 70.00),

    -- RICE MEAL
    ('Rice Meal', 'Hotdog', 60.00),
    ('Rice Meal', 'Porkchop', 75.00),
    ('Rice Meal', 'Liempo', 85.00),
    ('Rice Meal', 'Hungarian Sausage', 80.00),

    -- ICE COOLERS
    ('Ice Coolers', 'Banana', 39.00),
    ('Ice Coolers', 'Sweet Corn', 39.00),
    ('Ice Coolers', 'Coffee', 40.00),

    -- DOUBLE TREAT
    ('Double Treat', 'Embutido | Longganisa', 70.00),
    ('Double Treat', 'Embutido | Burger Steak', 70.00),
    ('Double Treat', 'Corned Beef | Longganisa', 70.00),
    ('Double Treat', 'Corned Beef | Burger Steak', 70.00),
    ('Double Treat', 'Footlong | Longganisa', 70.00),
    ('Double Treat', 'Footlong | Burger Steak', 70.00),
    ('Double Treat', 'Tocino | Longganisa', 80.00),
    ('Double Treat', 'Tapa | Longganisa', 85.00),
    ('Double Treat', 'Tocino | Burger Steak', 85.00),
    ('Double Treat', 'Embutido | Footlong', 80.00),
    ('Double Treat', 'Tapa | Burger Steak', 85.00),

    -- ADD-ONS
    ('Add-ons', 'Egg', 15.00),
    ('Add-ons', 'Takeout', 5.00),

    -- MILK DRINKS
    ('Milk Drinks', 'Strawberry Milk Drink', 60.00),
    ('Milk Drinks', 'Blueberry Milk Drink', 60.00),

    -- FRUIT SODA
    ('Fruit Soda', '16 oz - Strawberry', 35.00),
    ('Fruit Soda', '16 oz - Blueberry', 35.00),
    ('Fruit Soda', '16 oz - Honey Peach', 35.00),
    ('Fruit Soda', '16 oz - Passion Fruit', 35.00),
    ('Fruit Soda', '16 oz - Green Apple', 35.00),
    ('Fruit Soda', '16 oz - Lemon', 35.00),
    ('Fruit Soda', '16 oz - Lychee', 35.00),
    ('Fruit Soda', '22 oz - Strawberry', 50.00),
    ('Fruit Soda', '22 oz - Blueberry', 50.00),
    ('Fruit Soda', '22 oz - Honey Peach', 50.00),
    ('Fruit Soda', '22 oz - Passion Fruit', 50.00),
    ('Fruit Soda', '22 oz - Green Apple', 50.00),
    ('Fruit Soda', '22 oz - Lemon', 50.00),
    ('Fruit Soda', '22 oz - Lychee', 50.00),

    -- FRUIT TEA
    ('Fruit Tea', '16 oz - Strawberry', 35.00),
    ('Fruit Tea', '16 oz - Blueberry', 35.00),
    ('Fruit Tea', '16 oz - Honey Peach', 35.00),
    ('Fruit Tea', '16 oz - Passion Fruit', 35.00),
    ('Fruit Tea', '16 oz - Green Apple', 35.00),
    ('Fruit Tea', '16 oz - Lemon', 35.00),
    ('Fruit Tea', '16 oz - Lychee', 35.00),
    ('Fruit Tea', '22 oz - Strawberry', 45.00),
    ('Fruit Tea', '22 oz - Blueberry', 45.00),
    ('Fruit Tea', '22 oz - Honey Peach', 45.00),
    ('Fruit Tea', '22 oz - Passion Fruit', 45.00),
    ('Fruit Tea', '22 oz - Green Apple', 45.00),
    ('Fruit Tea', '22 oz - Lemon', 45.00),
    ('Fruit Tea', '22 oz - Lychee', 45.00),

    -- ICED COFFEE
    ('Iced Coffee', 'Senti (16 oz.)', 40.00),
    ('Iced Coffee', 'Venti (22 oz.)', 70.00)

) AS v(category_name, item_name, price)
JOIN public.categories c
    ON c.name = v.category_name

ON CONFLICT (category_id, name)
DO UPDATE SET
    price = EXCLUDED.price,
    is_available = TRUE,
    is_deleted = FALSE;

COMMIT;
-- Completed on 2026-12-14 01:43:16

--
-- PostgreSQL database dump complete
--

\unrestrict TcXNgmqT8qySpaCXcLwyW3S3NwIcAR07B24V1RwwS3vdxFFWxmCNiP8hBW3wMdF

