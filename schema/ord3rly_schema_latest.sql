--
-- PostgreSQL database dump
--

\restrict S0sTBvyf69fUjvR6qYM1a7bgyYNlVhxrgMeOiduo03BreqxfCdmhYBUXjLAx4Lc

-- Dumped from database version 18.7
-- Dumped by pg_dump version 18.7

-- Started on 2026-12-14 00:14:27 PST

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
-- TOC entry 2 (class 3079 OID 17706)
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- TOC entry 3683 (class 0 OID 0)
-- Dependencies: 2
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- TOC entry 249 (class 1255 OID 17744)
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
-- TOC entry 250 (class 1255 OID 17745)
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
-- TOC entry 301 (class 1255 OID 17746)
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
-- TOC entry 263 (class 1255 OID 17747)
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
-- TOC entry 302 (class 1255 OID 17748)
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
-- TOC entry 271 (class 1255 OID 17749)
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
-- TOC entry 267 (class 1255 OID 17750)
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
-- TOC entry 303 (class 1255 OID 17751)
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
-- TOC entry 323 (class 1255 OID 17977)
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
-- TOC entry 268 (class 1255 OID 17752)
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
-- TOC entry 269 (class 1255 OID 17753)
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
-- TOC entry 270 (class 1255 OID 17754)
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
-- TOC entry 304 (class 1255 OID 17755)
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
-- TOC entry 305 (class 1255 OID 17756)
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
-- TOC entry 272 (class 1255 OID 17757)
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
-- TOC entry 273 (class 1255 OID 17758)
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
-- TOC entry 325 (class 1255 OID 17979)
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
-- TOC entry 324 (class 1255 OID 17978)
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
-- TOC entry 322 (class 1255 OID 17974)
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
-- TOC entry 274 (class 1255 OID 17759)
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
-- TOC entry 321 (class 1255 OID 17973)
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
-- TOC entry 275 (class 1255 OID 17760)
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
-- TOC entry 276 (class 1255 OID 17761)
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
-- TOC entry 277 (class 1255 OID 17762)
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
-- TOC entry 278 (class 1255 OID 17763)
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
-- TOC entry 317 (class 1255 OID 17764)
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
-- TOC entry 318 (class 1255 OID 17765)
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
-- TOC entry 282 (class 1255 OID 17766)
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
-- TOC entry 283 (class 1255 OID 17767)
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
-- TOC entry 284 (class 1255 OID 17768)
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
-- TOC entry 285 (class 1255 OID 17769)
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
-- TOC entry 286 (class 1255 OID 17770)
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
-- TOC entry 287 (class 1255 OID 17771)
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
-- TOC entry 288 (class 1255 OID 17772)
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
-- TOC entry 289 (class 1255 OID 17773)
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
-- TOC entry 279 (class 1255 OID 17774)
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
-- TOC entry 319 (class 1255 OID 17775)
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
-- TOC entry 296 (class 1255 OID 17776)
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
-- TOC entry 320 (class 1255 OID 17777)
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
-- TOC entry 297 (class 1255 OID 17778)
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
-- TOC entry 298 (class 1255 OID 17779)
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
-- TOC entry 299 (class 1255 OID 17780)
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
-- TOC entry 300 (class 1255 OID 17781)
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
        IF NEW.gcash_ref_no IS NULL THEN RAISE EXCEPTION 'GCash reference number is required'; END IF;
        NEW.cash_given := NULL; NEW.change_amount := NULL;
        NEW.status := 'paid'; NEW.paid_at := COALESCE(NEW.paid_at, now());
    END IF;
    RETURN NEW;
END $$;


ALTER FUNCTION public.trg_fn_payment() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 220 (class 1259 OID 17782)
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
-- TOC entry 221 (class 1259 OID 17794)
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
-- TOC entry 222 (class 1259 OID 17795)
-- Name: categories; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.categories (
    category_id integer NOT NULL,
    name character varying(40) NOT NULL
);


ALTER TABLE public.categories OWNER TO postgres;

--
-- TOC entry 223 (class 1259 OID 17800)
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
-- TOC entry 224 (class 1259 OID 17801)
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
-- TOC entry 225 (class 1259 OID 17815)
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
-- TOC entry 226 (class 1259 OID 17816)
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
-- TOC entry 227 (class 1259 OID 17826)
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
-- TOC entry 228 (class 1259 OID 17827)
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
-- TOC entry 229 (class 1259 OID 17844)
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
-- TOC entry 230 (class 1259 OID 17845)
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
-- TOC entry 231 (class 1259 OID 17856)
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
-- TOC entry 232 (class 1259 OID 17869)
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
-- TOC entry 233 (class 1259 OID 17870)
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
    CONSTRAINT users_role_check CHECK (((role)::text = ANY (ARRAY[('admin'::character varying)::text, ('cashier'::character varying)::text])))
);


ALTER TABLE public.users OWNER TO postgres;

--
-- TOC entry 234 (class 1259 OID 17883)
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
-- TOC entry 3662 (class 0 OID 17782)
-- Dependencies: 220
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
\.


--
-- TOC entry 3664 (class 0 OID 17795)
-- Dependencies: 222
-- Data for Name: categories; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.categories (category_id, name) FROM stdin;
1	Kasalo Meal
\.


--
-- TOC entry 3666 (class 0 OID 17801)
-- Dependencies: 224
-- Data for Name: menu_items; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.menu_items (item_id, category_id, name, price, is_available, is_made_to_order, is_deleted) FROM stdin;
1	1	Sisig	85.00	t	t	f
\.


--
-- TOC entry 3668 (class 0 OID 17816)
-- Dependencies: 226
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
-- TOC entry 3670 (class 0 OID 17827)
-- Dependencies: 228
-- Data for Name: orders; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.orders (order_id, order_date, order_no, cashier_id, status, total_amount, created_at, updated_at, updated_by, cancel_reason) FROM stdin;
1	2026-12-13	1	1	served	85.00	2026-12-13 11:48:31.400905+08	2026-12-13 15:47:04.334752+08	1	\N
2	2026-12-13	2	1	served	85.00	2026-12-13 14:26:20.514522+08	2026-12-13 15:47:05.234459+08	1	\N
3	2026-12-13	3	1	served	170.00	2026-12-13 14:26:35.394349+08	2026-12-13 15:47:05.654563+08	1	\N
4	2026-12-13	4	1	served	85.00	2026-12-13 14:31:53.013191+08	2026-12-13 15:47:06.029457+08	1	\N
5	2026-12-13	5	1	served	85.00	2026-12-13 14:34:02.380285+08	2026-12-13 15:47:06.445182+08	1	\N
6	2026-12-13	6	1	served	85.00	2026-12-13 15:37:39.632258+08	2026-12-13 15:47:06.818583+08	1	\N
7	2026-12-13	7	1	preparing	85.00	2026-12-13 15:58:23.62035+08	2026-12-13 21:37:25.943511+08	3	\N
\.


--
-- TOC entry 3672 (class 0 OID 17845)
-- Dependencies: 230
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
-- TOC entry 3673 (class 0 OID 17856)
-- Dependencies: 231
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
-- TOC entry 3675 (class 0 OID 17870)
-- Dependencies: 233
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.users (user_id, username, password_hash, full_name, role, is_active, created_at, failed_pins, locked_until) FROM stdin;
2	admin2	$2a$06$ZpGlyB290pFnPTe8OwahI.BhY.45TGuVDS37Qt5GgYm0bmT2l4lqW	Second Admin	admin	t	2026-12-13 19:01:52.595015+08	0	\N
1	admin	$2y$10$hy0iB07xhTZNZMA4o9528e6nwzBy8Qu5p/vwx2JjvM9SGcwwUBLZ.	System Admin	admin	t	2026-12-13 11:45:03.586518+08	0	\N
3	Cashier1	$2a$06$FU1ycWPOhIJ.uRq2U6jhdOfq1DqEO8icN.1WZUIlRHZOeCLdloRJK	Cashier	cashier	t	2026-12-13 19:03:21.349888+08	0	\N
\.


--
-- TOC entry 3764 (class 0 OID 0)
-- Dependencies: 221
-- Name: audit_log_log_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.audit_log_log_id_seq', 46, true);


--
-- TOC entry 3765 (class 0 OID 0)
-- Dependencies: 223
-- Name: categories_category_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.categories_category_id_seq', 1, true);


--
-- TOC entry 3766 (class 0 OID 0)
-- Dependencies: 225
-- Name: menu_items_item_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.menu_items_item_id_seq', 1, true);


--
-- TOC entry 3767 (class 0 OID 0)
-- Dependencies: 227
-- Name: order_items_order_item_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.order_items_order_item_id_seq', 7, true);


--
-- TOC entry 3768 (class 0 OID 0)
-- Dependencies: 229
-- Name: orders_order_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.orders_order_id_seq', 7, true);


--
-- TOC entry 3769 (class 0 OID 0)
-- Dependencies: 232
-- Name: tickets_ticket_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.tickets_ticket_id_seq', 7, true);


--
-- TOC entry 3770 (class 0 OID 0)
-- Dependencies: 234
-- Name: users_user_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.users_user_id_seq', 3, true);


--
-- TOC entry 3470 (class 2606 OID 17885)
-- Name: audit_log audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_pkey PRIMARY KEY (log_id);


--
-- TOC entry 3473 (class 2606 OID 17887)
-- Name: categories categories_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_name_key UNIQUE (name);


--
-- TOC entry 3475 (class 2606 OID 17889)
-- Name: categories categories_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_pkey PRIMARY KEY (category_id);


--
-- TOC entry 3477 (class 2606 OID 17891)
-- Name: menu_items menu_items_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu_items
    ADD CONSTRAINT menu_items_name_key UNIQUE (name);


--
-- TOC entry 3479 (class 2606 OID 17893)
-- Name: menu_items menu_items_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu_items
    ADD CONSTRAINT menu_items_pkey PRIMARY KEY (item_id);


--
-- TOC entry 3483 (class 2606 OID 17895)
-- Name: order_items order_items_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_items
    ADD CONSTRAINT order_items_pkey PRIMARY KEY (order_item_id);


--
-- TOC entry 3486 (class 2606 OID 17897)
-- Name: orders orders_order_date_order_no_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_order_date_order_no_key UNIQUE (order_date, order_no);


--
-- TOC entry 3488 (class 2606 OID 17899)
-- Name: orders orders_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (order_id);


--
-- TOC entry 3490 (class 2606 OID 17901)
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (order_id);


--
-- TOC entry 3494 (class 2606 OID 17903)
-- Name: tickets tickets_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_pkey PRIMARY KEY (ticket_id);


--
-- TOC entry 3496 (class 2606 OID 17905)
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- TOC entry 3498 (class 2606 OID 17907)
-- Name: users users_username_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_username_key UNIQUE (username);


--
-- TOC entry 3471 (class 1259 OID 17908)
-- Name: idx_audit_time; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_audit_time ON public.audit_log USING btree (logged_at DESC);


--
-- TOC entry 3480 (class 1259 OID 17909)
-- Name: idx_order_items_item; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_order_items_item ON public.order_items USING btree (item_id);


--
-- TOC entry 3481 (class 1259 OID 17910)
-- Name: idx_order_items_order; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_order_items_order ON public.order_items USING btree (order_id) INCLUDE (item_id, quantity, unit_price);


--
-- TOC entry 3484 (class 1259 OID 17911)
-- Name: idx_orders_active; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_orders_active ON public.orders USING btree (created_at) WHERE ((status)::text = ANY (ARRAY[('pending'::character varying)::text, ('preparing'::character varying)::text, ('ready'::character varying)::text]));


--
-- TOC entry 3491 (class 1259 OID 17912)
-- Name: idx_tickets_failed; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_tickets_failed ON public.tickets USING btree (created_at) WHERE ((print_status)::text = 'failed'::text);


--
-- TOC entry 3492 (class 1259 OID 17913)
-- Name: idx_tickets_order; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_tickets_order ON public.tickets USING btree (order_id);


--
-- TOC entry 3508 (class 2620 OID 17914)
-- Name: menu_items trg_audit_menu; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_menu AFTER INSERT OR DELETE OR UPDATE ON public.menu_items FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 3510 (class 2620 OID 17915)
-- Name: orders trg_audit_order_insert; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE CONSTRAINT TRIGGER trg_audit_order_insert AFTER INSERT ON public.orders DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 3511 (class 2620 OID 17917)
-- Name: orders trg_audit_order_status; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_order_status AFTER UPDATE OF status ON public.orders FOR EACH ROW WHEN (((old.status)::text IS DISTINCT FROM (new.status)::text)) EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 3514 (class 2620 OID 17918)
-- Name: users trg_audit_users; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_users AFTER INSERT OR UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 3512 (class 2620 OID 17919)
-- Name: orders trg_order_status; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_order_status BEFORE UPDATE OF status ON public.orders FOR EACH ROW WHEN (((old.status)::text IS DISTINCT FROM (new.status)::text)) EXECUTE FUNCTION public.trg_fn_order_status();


--
-- TOC entry 3509 (class 2620 OID 17920)
-- Name: order_items trg_order_total; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_order_total AFTER INSERT OR DELETE OR UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION public.trg_fn_order_total();


--
-- TOC entry 3513 (class 2620 OID 17921)
-- Name: payments trg_payment; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_payment BEFORE INSERT OR UPDATE ON public.payments FOR EACH ROW EXECUTE FUNCTION public.trg_fn_payment();


--
-- TOC entry 3499 (class 2606 OID 17922)
-- Name: audit_log audit_log_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- TOC entry 3500 (class 2606 OID 17927)
-- Name: menu_items menu_items_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu_items
    ADD CONSTRAINT menu_items_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.categories(category_id);


--
-- TOC entry 3501 (class 2606 OID 17932)
-- Name: order_items order_items_item_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_items
    ADD CONSTRAINT order_items_item_id_fkey FOREIGN KEY (item_id) REFERENCES public.menu_items(item_id);


--
-- TOC entry 3502 (class 2606 OID 17937)
-- Name: order_items order_items_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_items
    ADD CONSTRAINT order_items_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- TOC entry 3503 (class 2606 OID 17942)
-- Name: orders orders_cashier_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_cashier_id_fkey FOREIGN KEY (cashier_id) REFERENCES public.users(user_id);


--
-- TOC entry 3504 (class 2606 OID 17947)
-- Name: orders orders_updated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.users(user_id);


--
-- TOC entry 3505 (class 2606 OID 17952)
-- Name: payments payments_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- TOC entry 3506 (class 2606 OID 17957)
-- Name: tickets tickets_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- TOC entry 3507 (class 2606 OID 17962)
-- Name: tickets tickets_printed_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_printed_by_fkey FOREIGN KEY (printed_by) REFERENCES public.users(user_id);


--
-- TOC entry 3682 (class 0 OID 0)
-- Dependencies: 6
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

REVOKE USAGE ON SCHEMA public FROM PUBLIC;


--
-- TOC entry 3684 (class 0 OID 0)
-- Dependencies: 290
-- Name: FUNCTION armor(bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.armor(bytea) FROM PUBLIC;


--
-- TOC entry 3685 (class 0 OID 0)
-- Dependencies: 291
-- Name: FUNCTION armor(bytea, text[], text[]); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.armor(bytea, text[], text[]) FROM PUBLIC;


--
-- TOC entry 3686 (class 0 OID 0)
-- Dependencies: 292
-- Name: FUNCTION crypt(text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.crypt(text, text) FROM PUBLIC;


--
-- TOC entry 3687 (class 0 OID 0)
-- Dependencies: 246
-- Name: FUNCTION dearmor(text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.dearmor(text) FROM PUBLIC;


--
-- TOC entry 3688 (class 0 OID 0)
-- Dependencies: 293
-- Name: FUNCTION decrypt(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.decrypt(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 3689 (class 0 OID 0)
-- Dependencies: 294
-- Name: FUNCTION decrypt_iv(bytea, bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.decrypt_iv(bytea, bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 3690 (class 0 OID 0)
-- Dependencies: 295
-- Name: FUNCTION digest(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.digest(bytea, text) FROM PUBLIC;


--
-- TOC entry 3691 (class 0 OID 0)
-- Dependencies: 235
-- Name: FUNCTION digest(text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.digest(text, text) FROM PUBLIC;


--
-- TOC entry 3692 (class 0 OID 0)
-- Dependencies: 280
-- Name: FUNCTION encrypt(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.encrypt(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 3693 (class 0 OID 0)
-- Dependencies: 281
-- Name: FUNCTION encrypt_iv(bytea, bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.encrypt_iv(bytea, bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 3694 (class 0 OID 0)
-- Dependencies: 247
-- Name: FUNCTION fips_mode(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fips_mode() FROM PUBLIC;


--
-- TOC entry 3695 (class 0 OID 0)
-- Dependencies: 249
-- Name: FUNCTION fn_active_orders(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_active_orders() FROM PUBLIC;


--
-- TOC entry 3696 (class 0 OID 0)
-- Dependencies: 250
-- Name: FUNCTION fn_audit_log(p_limit integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_audit_log(p_limit integer) FROM PUBLIC;


--
-- TOC entry 3697 (class 0 OID 0)
-- Dependencies: 301
-- Name: FUNCTION fn_best_sellers(p_from date, p_to date, p_limit integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_best_sellers(p_from date, p_to date, p_limit integer) FROM PUBLIC;


--
-- TOC entry 3698 (class 0 OID 0)
-- Dependencies: 263
-- Name: FUNCTION fn_compute_change(p_total numeric, p_cash numeric); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_compute_change(p_total numeric, p_cash numeric) FROM PUBLIC;


--
-- TOC entry 3699 (class 0 OID 0)
-- Dependencies: 302
-- Name: FUNCTION fn_daily_sales(p_date date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_daily_sales(p_date date) FROM PUBLIC;


--
-- TOC entry 3700 (class 0 OID 0)
-- Dependencies: 271
-- Name: FUNCTION fn_get_login(p_username text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_get_login(p_username text) FROM PUBLIC;


--
-- TOC entry 3701 (class 0 OID 0)
-- Dependencies: 267
-- Name: FUNCTION fn_get_ticket(p_ticket_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_get_ticket(p_ticket_id bigint) FROM PUBLIC;


--
-- TOC entry 3702 (class 0 OID 0)
-- Dependencies: 303
-- Name: FUNCTION fn_insert_items(p_order_id bigint, p_items jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_insert_items(p_order_id bigint, p_items jsonb) FROM PUBLIC;


--
-- TOC entry 3703 (class 0 OID 0)
-- Dependencies: 323
-- Name: FUNCTION fn_list_login_staff(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_list_login_staff() FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_list_login_staff() TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_list_login_staff() TO ord3rly_admin;


--
-- TOC entry 3704 (class 0 OID 0)
-- Dependencies: 268
-- Name: FUNCTION fn_list_users(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_list_users() FROM PUBLIC;


--
-- TOC entry 3705 (class 0 OID 0)
-- Dependencies: 269
-- Name: FUNCTION fn_menu(p_category_id integer, p_available_only boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_menu(p_category_id integer, p_available_only boolean) FROM PUBLIC;


--
-- TOC entry 3706 (class 0 OID 0)
-- Dependencies: 270
-- Name: FUNCTION fn_mto_sales(p_from date, p_to date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_mto_sales(p_from date, p_to date) FROM PUBLIC;


--
-- TOC entry 3707 (class 0 OID 0)
-- Dependencies: 304
-- Name: FUNCTION fn_order_details(p_order_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_order_details(p_order_id bigint) FROM PUBLIC;


--
-- TOC entry 3708 (class 0 OID 0)
-- Dependencies: 305
-- Name: FUNCTION fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer) FROM PUBLIC;


--
-- TOC entry 3709 (class 0 OID 0)
-- Dependencies: 272
-- Name: FUNCTION fn_order_tickets(p_order_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_order_tickets(p_order_id bigint) FROM PUBLIC;


--
-- TOC entry 3710 (class 0 OID 0)
-- Dependencies: 273
-- Name: FUNCTION fn_order_total(p_order_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_order_total(p_order_id bigint) FROM PUBLIC;


--
-- TOC entry 3711 (class 0 OID 0)
-- Dependencies: 325
-- Name: FUNCTION fn_pin_attempt(p_user_id integer, p_ok boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_pin_attempt(p_user_id integer, p_ok boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_pin_attempt(p_user_id integer, p_ok boolean) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_pin_attempt(p_user_id integer, p_ok boolean) TO ord3rly_admin;


--
-- TOC entry 3712 (class 0 OID 0)
-- Dependencies: 324
-- Name: FUNCTION fn_pin_lock_seconds(p_user_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_pin_lock_seconds(p_user_id integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_pin_lock_seconds(p_user_id integer) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_pin_lock_seconds(p_user_id integer) TO ord3rly_admin;


--
-- TOC entry 3713 (class 0 OID 0)
-- Dependencies: 322
-- Name: FUNCTION fn_sales_by_cashier(p_from date, p_to date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_sales_by_cashier(p_from date, p_to date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_sales_by_cashier(p_from date, p_to date) TO ord3rly_admin;


--
-- TOC entry 3714 (class 0 OID 0)
-- Dependencies: 274
-- Name: FUNCTION fn_sales_by_day(p_from date, p_to date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_sales_by_day(p_from date, p_to date) FROM PUBLIC;


--
-- TOC entry 3715 (class 0 OID 0)
-- Dependencies: 321
-- Name: FUNCTION fn_sales_summary(p_from date, p_to date); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_sales_summary(p_from date, p_to date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_sales_summary(p_from date, p_to date) TO ord3rly_admin;


--
-- TOC entry 3716 (class 0 OID 0)
-- Dependencies: 275
-- Name: FUNCTION fn_search_menu(p_keyword text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_search_menu(p_keyword text) FROM PUBLIC;


--
-- TOC entry 3717 (class 0 OID 0)
-- Dependencies: 276
-- Name: FUNCTION fn_set_actor(p_user_id integer, p_admin_only boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fn_set_actor(p_user_id integer, p_admin_only boolean) FROM PUBLIC;


--
-- TOC entry 3718 (class 0 OID 0)
-- Dependencies: 306
-- Name: FUNCTION gen_random_bytes(integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_random_bytes(integer) FROM PUBLIC;


--
-- TOC entry 3719 (class 0 OID 0)
-- Dependencies: 307
-- Name: FUNCTION gen_random_uuid(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_random_uuid() FROM PUBLIC;


--
-- TOC entry 3720 (class 0 OID 0)
-- Dependencies: 308
-- Name: FUNCTION gen_salt(text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_salt(text) FROM PUBLIC;


--
-- TOC entry 3721 (class 0 OID 0)
-- Dependencies: 309
-- Name: FUNCTION gen_salt(text, integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_salt(text, integer) FROM PUBLIC;


--
-- TOC entry 3722 (class 0 OID 0)
-- Dependencies: 236
-- Name: FUNCTION hmac(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.hmac(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 3723 (class 0 OID 0)
-- Dependencies: 237
-- Name: FUNCTION hmac(text, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.hmac(text, text, text) FROM PUBLIC;


--
-- TOC entry 3724 (class 0 OID 0)
-- Dependencies: 248
-- Name: FUNCTION pgp_armor_headers(text, OUT key text, OUT value text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_armor_headers(text, OUT key text, OUT value text) FROM PUBLIC;


--
-- TOC entry 3725 (class 0 OID 0)
-- Dependencies: 244
-- Name: FUNCTION pgp_key_id(bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_key_id(bytea) FROM PUBLIC;


--
-- TOC entry 3726 (class 0 OID 0)
-- Dependencies: 310
-- Name: FUNCTION pgp_pub_decrypt(bytea, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt(bytea, bytea) FROM PUBLIC;


--
-- TOC entry 3727 (class 0 OID 0)
-- Dependencies: 311
-- Name: FUNCTION pgp_pub_decrypt(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 3728 (class 0 OID 0)
-- Dependencies: 312
-- Name: FUNCTION pgp_pub_decrypt(bytea, bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt(bytea, bytea, text, text) FROM PUBLIC;


--
-- TOC entry 3729 (class 0 OID 0)
-- Dependencies: 243
-- Name: FUNCTION pgp_pub_decrypt_bytea(bytea, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt_bytea(bytea, bytea) FROM PUBLIC;


--
-- TOC entry 3730 (class 0 OID 0)
-- Dependencies: 313
-- Name: FUNCTION pgp_pub_decrypt_bytea(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt_bytea(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 3731 (class 0 OID 0)
-- Dependencies: 245
-- Name: FUNCTION pgp_pub_decrypt_bytea(bytea, bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt_bytea(bytea, bytea, text, text) FROM PUBLIC;


--
-- TOC entry 3732 (class 0 OID 0)
-- Dependencies: 314
-- Name: FUNCTION pgp_pub_encrypt(text, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt(text, bytea) FROM PUBLIC;


--
-- TOC entry 3733 (class 0 OID 0)
-- Dependencies: 315
-- Name: FUNCTION pgp_pub_encrypt(text, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt(text, bytea, text) FROM PUBLIC;


--
-- TOC entry 3734 (class 0 OID 0)
-- Dependencies: 316
-- Name: FUNCTION pgp_pub_encrypt_bytea(bytea, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt_bytea(bytea, bytea) FROM PUBLIC;


--
-- TOC entry 3735 (class 0 OID 0)
-- Dependencies: 242
-- Name: FUNCTION pgp_pub_encrypt_bytea(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt_bytea(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 3736 (class 0 OID 0)
-- Dependencies: 251
-- Name: FUNCTION pgp_sym_decrypt(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt(bytea, text) FROM PUBLIC;


--
-- TOC entry 3737 (class 0 OID 0)
-- Dependencies: 252
-- Name: FUNCTION pgp_sym_decrypt(bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt(bytea, text, text) FROM PUBLIC;


--
-- TOC entry 3738 (class 0 OID 0)
-- Dependencies: 240
-- Name: FUNCTION pgp_sym_decrypt_bytea(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt_bytea(bytea, text) FROM PUBLIC;


--
-- TOC entry 3739 (class 0 OID 0)
-- Dependencies: 241
-- Name: FUNCTION pgp_sym_decrypt_bytea(bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt_bytea(bytea, text, text) FROM PUBLIC;


--
-- TOC entry 3740 (class 0 OID 0)
-- Dependencies: 264
-- Name: FUNCTION pgp_sym_encrypt(text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt(text, text) FROM PUBLIC;


--
-- TOC entry 3741 (class 0 OID 0)
-- Dependencies: 238
-- Name: FUNCTION pgp_sym_encrypt(text, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt(text, text, text) FROM PUBLIC;


--
-- TOC entry 3742 (class 0 OID 0)
-- Dependencies: 265
-- Name: FUNCTION pgp_sym_encrypt_bytea(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt_bytea(bytea, text) FROM PUBLIC;


--
-- TOC entry 3743 (class 0 OID 0)
-- Dependencies: 239
-- Name: FUNCTION pgp_sym_encrypt_bytea(bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt_bytea(bytea, text, text) FROM PUBLIC;


--
-- TOC entry 3744 (class 0 OID 0)
-- Dependencies: 277
-- Name: PROCEDURE sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text) FROM PUBLIC;


--
-- TOC entry 3745 (class 0 OID 0)
-- Dependencies: 278
-- Name: PROCEDURE sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer) FROM PUBLIC;


--
-- TOC entry 3746 (class 0 OID 0)
-- Dependencies: 317
-- Name: PROCEDURE sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean, INOUT p_item_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean, INOUT p_item_id integer) FROM PUBLIC;


--
-- TOC entry 3747 (class 0 OID 0)
-- Dependencies: 318
-- Name: PROCEDURE sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint, INOUT p_order_no integer, INOUT p_ticket_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint, INOUT p_order_no integer, INOUT p_ticket_id bigint) FROM PUBLIC;


--
-- TOC entry 3748 (class 0 OID 0)
-- Dependencies: 282
-- Name: PROCEDURE sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer) FROM PUBLIC;


--
-- TOC entry 3749 (class 0 OID 0)
-- Dependencies: 283
-- Name: PROCEDURE sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer) FROM PUBLIC;


--
-- TOC entry 3750 (class 0 OID 0)
-- Dependencies: 284
-- Name: PROCEDURE sp_delete_category(IN p_user_id integer, IN p_category_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_delete_category(IN p_user_id integer, IN p_category_id integer) FROM PUBLIC;


--
-- TOC entry 3751 (class 0 OID 0)
-- Dependencies: 285
-- Name: PROCEDURE sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer) FROM PUBLIC;


--
-- TOC entry 3752 (class 0 OID 0)
-- Dependencies: 286
-- Name: PROCEDURE sp_log_login(IN p_user_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_log_login(IN p_user_id integer) FROM PUBLIC;


--
-- TOC entry 3753 (class 0 OID 0)
-- Dependencies: 287
-- Name: PROCEDURE sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint) FROM PUBLIC;


--
-- TOC entry 3754 (class 0 OID 0)
-- Dependencies: 288
-- Name: PROCEDURE sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text) FROM PUBLIC;


--
-- TOC entry 3755 (class 0 OID 0)
-- Dependencies: 289
-- Name: PROCEDURE sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text) FROM PUBLIC;


--
-- TOC entry 3756 (class 0 OID 0)
-- Dependencies: 279
-- Name: PROCEDURE sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean) FROM PUBLIC;


--
-- TOC entry 3757 (class 0 OID 0)
-- Dependencies: 319
-- Name: PROCEDURE sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric, IN p_gcash_ref text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric, IN p_gcash_ref text) FROM PUBLIC;


--
-- TOC entry 3758 (class 0 OID 0)
-- Dependencies: 296
-- Name: PROCEDURE sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text) FROM PUBLIC;


--
-- TOC entry 3759 (class 0 OID 0)
-- Dependencies: 320
-- Name: PROCEDURE sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text) FROM PUBLIC;


--
-- TOC entry 3760 (class 0 OID 0)
-- Dependencies: 297
-- Name: FUNCTION trg_fn_audit(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.trg_fn_audit() FROM PUBLIC;


--
-- TOC entry 3761 (class 0 OID 0)
-- Dependencies: 298
-- Name: FUNCTION trg_fn_order_status(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.trg_fn_order_status() FROM PUBLIC;


--
-- TOC entry 3762 (class 0 OID 0)
-- Dependencies: 299
-- Name: FUNCTION trg_fn_order_total(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.trg_fn_order_total() FROM PUBLIC;


--
-- TOC entry 3763 (class 0 OID 0)
-- Dependencies: 300
-- Name: FUNCTION trg_fn_payment(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.trg_fn_payment() FROM PUBLIC;


-- Completed on 2026-12-14 00:14:27 PST

--
-- PostgreSQL database dump complete
--

\unrestrict S0sTBvyf69fUjvR6qYM1a7bgyYNlVhxrgMeOiduo03BreqxfCdmhYBUXjLAx4Lc

