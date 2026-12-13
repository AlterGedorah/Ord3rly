--
-- PostgreSQL database dump
--

\restrict kXHI8vNIXJd9ETmMK5LBjSj9H3mBXw3XzrbLpDfUtQ9Ed1dAXa7FAheJ5egXDkd

-- Dumped from database version 19.0
-- Dumped by pg_dump version 19.0

-- Started on 2026-12-13 09:48:06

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
-- TOC entry 2 (class 3079 OID 16682)
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- TOC entry 5244 (class 0 OID 0)
-- Dependencies: 2
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- TOC entry 298 (class 1255 OID 16894)
-- Name: fn_active_orders(); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_active_orders() OWNER TO ord3rly_owner;

--
-- TOC entry 317 (class 1255 OID 16906)
-- Name: fn_audit_log(integer); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
--

CREATE FUNCTION public.fn_audit_log(p_limit integer DEFAULT 50) RETURNS TABLE(logged_at timestamp with time zone, username character varying, action character varying, table_name character varying, record_id bigint, old_value jsonb, new_value jsonb)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT a.logged_at, u.username, a.action, a.table_name, a.record_id, a.old_value, a.new_value
    FROM audit_log a LEFT JOIN users u USING (user_id)
    ORDER BY a.log_id DESC LIMIT p_limit;
$$;


ALTER FUNCTION public.fn_audit_log(p_limit integer) OWNER TO ord3rly_owner;

--
-- TOC entry 314 (class 1255 OID 16903)
-- Name: fn_best_sellers(date, date, integer); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_best_sellers(p_from date, p_to date, p_limit integer) OWNER TO ord3rly_owner;

--
-- TOC entry 304 (class 1255 OID 16900)
-- Name: fn_compute_change(numeric, numeric); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_compute_change(p_total numeric, p_cash numeric) OWNER TO ord3rly_owner;

--
-- TOC entry 312 (class 1255 OID 16901)
-- Name: fn_daily_sales(date); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_daily_sales(p_date date) OWNER TO ord3rly_owner;

--
-- TOC entry 295 (class 1255 OID 16891)
-- Name: fn_get_login(text); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
--

CREATE FUNCTION public.fn_get_login(p_username text) RETURNS TABLE(user_id integer, full_name character varying, role character varying, password_hash character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.user_id, u.full_name, u.role, u.password_hash
    FROM users u WHERE u.username = p_username AND u.is_active AND u.role = 'admin';
$$;


ALTER FUNCTION public.fn_get_login(p_username text) OWNER TO ord3rly_owner;

--
-- TOC entry 301 (class 1255 OID 16897)
-- Name: fn_get_ticket(bigint); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_get_ticket(p_ticket_id bigint) OWNER TO ord3rly_owner;

--
-- TOC entry 288 (class 1255 OID 16908)
-- Name: fn_insert_items(bigint, jsonb); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_insert_items(p_order_id bigint, p_items jsonb) OWNER TO ord3rly_owner;

--
-- TOC entry 316 (class 1255 OID 16905)
-- Name: fn_list_users(); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
--

CREATE FUNCTION public.fn_list_users() RETURNS TABLE(user_id integer, username character varying, full_name character varying, role character varying, is_active boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT u.user_id, u.username, u.full_name, u.role, u.is_active FROM users u ORDER BY u.user_id;
$$;


ALTER FUNCTION public.fn_list_users() OWNER TO ord3rly_owner;

--
-- TOC entry 296 (class 1255 OID 16892)
-- Name: fn_menu(integer, boolean); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_menu(p_category_id integer, p_available_only boolean) OWNER TO ord3rly_owner;

--
-- TOC entry 315 (class 1255 OID 16904)
-- Name: fn_mto_sales(date, date); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_mto_sales(p_from date, p_to date) OWNER TO ord3rly_owner;

--
-- TOC entry 300 (class 1255 OID 16896)
-- Name: fn_order_details(bigint); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
--

CREATE FUNCTION public.fn_order_details(p_order_id bigint) RETURNS TABLE(item_id integer, item_name character varying, quantity smallint, unit_price numeric, subtotal numeric, note character varying)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT oi.item_id, m.name, oi.quantity, oi.unit_price, oi.quantity * oi.unit_price, oi.note
    FROM order_items oi JOIN menu_items m USING (item_id)
    WHERE oi.order_id = p_order_id ORDER BY oi.order_item_id;
$$;


ALTER FUNCTION public.fn_order_details(p_order_id bigint) OWNER TO ord3rly_owner;

--
-- TOC entry 299 (class 1255 OID 16895)
-- Name: fn_order_history(date, date, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer) OWNER TO ord3rly_owner;

--
-- TOC entry 302 (class 1255 OID 16898)
-- Name: fn_order_tickets(bigint); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
--

CREATE FUNCTION public.fn_order_tickets(p_order_id bigint) RETURNS TABLE(ticket_id bigint, is_reprint boolean, print_status character varying, created_at timestamp with time zone, printed_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT t.ticket_id, t.is_reprint, t.print_status, t.created_at, t.printed_at
    FROM tickets t WHERE t.order_id = p_order_id ORDER BY t.ticket_id;
$$;


ALTER FUNCTION public.fn_order_tickets(p_order_id bigint) OWNER TO ord3rly_owner;

--
-- TOC entry 303 (class 1255 OID 16899)
-- Name: fn_order_total(bigint); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
--

CREATE FUNCTION public.fn_order_total(p_order_id bigint) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT COALESCE(SUM(quantity * unit_price), 0) FROM order_items WHERE order_id = p_order_id;
$$;


ALTER FUNCTION public.fn_order_total(p_order_id bigint) OWNER TO ord3rly_owner;

--
-- TOC entry 313 (class 1255 OID 16902)
-- Name: fn_sales_by_day(date, date); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_sales_by_day(p_from date, p_to date) OWNER TO ord3rly_owner;

--
-- TOC entry 297 (class 1255 OID 16893)
-- Name: fn_search_menu(text); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
--

CREATE FUNCTION public.fn_search_menu(p_keyword text) RETURNS TABLE(item_id integer, name character varying, price numeric, is_available boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
    SELECT m.item_id, m.name, m.price, m.is_available FROM menu_items m
    WHERE NOT m.is_deleted AND m.name ILIKE '%' || p_keyword || '%'
    ORDER BY m.name;
$$;


ALTER FUNCTION public.fn_search_menu(p_keyword text) OWNER TO ord3rly_owner;

--
-- TOC entry 287 (class 1255 OID 16907)
-- Name: fn_set_actor(integer, boolean); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.fn_set_actor(p_user_id integer, p_admin_only boolean) OWNER TO ord3rly_owner;

--
-- TOC entry 309 (class 1255 OID 16912)
-- Name: sp_cancel_order(integer, bigint, text); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text) OWNER TO ord3rly_owner;

--
-- TOC entry 318 (class 1255 OID 16915)
-- Name: sp_create_category(integer, text, integer); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer) OWNER TO ord3rly_owner;

--
-- TOC entry 321 (class 1255 OID 16918)
-- Name: sp_create_menu_item(integer, integer, text, numeric, boolean, integer); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean, INOUT p_item_id integer) OWNER TO ord3rly_owner;

--
-- TOC entry 306 (class 1255 OID 16909)
-- Name: sp_create_order(integer, jsonb, text, numeric, text, bigint, integer, bigint); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint, INOUT p_order_no integer, INOUT p_ticket_id bigint) OWNER TO ord3rly_owner;

--
-- TOC entry 324 (class 1255 OID 16921)
-- Name: sp_create_user(integer, text, text, text, text, integer); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer) OWNER TO ord3rly_owner;

--
-- TOC entry 326 (class 1255 OID 16923)
-- Name: sp_deactivate_user(integer, integer); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer) OWNER TO ord3rly_owner;

--
-- TOC entry 320 (class 1255 OID 16917)
-- Name: sp_delete_category(integer, integer); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_delete_category(IN p_user_id integer, IN p_category_id integer) OWNER TO ord3rly_owner;

--
-- TOC entry 323 (class 1255 OID 16920)
-- Name: sp_delete_menu_item(integer, integer); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer) OWNER TO ord3rly_owner;

--
-- TOC entry 305 (class 1255 OID 16924)
-- Name: sp_log_login(integer); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_log_login(IN p_user_id integer) OWNER TO ord3rly_owner;

--
-- TOC entry 310 (class 1255 OID 16913)
-- Name: sp_reprint_ticket(integer, bigint, bigint); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint) OWNER TO ord3rly_owner;

--
-- TOC entry 311 (class 1255 OID 16914)
-- Name: sp_set_print_status(integer, bigint, text); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text) OWNER TO ord3rly_owner;

--
-- TOC entry 319 (class 1255 OID 16916)
-- Name: sp_update_category(integer, integer, text); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text) OWNER TO ord3rly_owner;

--
-- TOC entry 322 (class 1255 OID 16919)
-- Name: sp_update_menu_item(integer, integer, integer, text, numeric, boolean, boolean); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean) OWNER TO ord3rly_owner;

--
-- TOC entry 307 (class 1255 OID 16910)
-- Name: sp_update_order_items(integer, bigint, jsonb, numeric, text); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric, IN p_gcash_ref text) OWNER TO ord3rly_owner;

--
-- TOC entry 308 (class 1255 OID 16911)
-- Name: sp_update_order_status(integer, bigint, text); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text) OWNER TO ord3rly_owner;

--
-- TOC entry 325 (class 1255 OID 16922)
-- Name: sp_update_user(integer, integer, text, text, boolean, text); Type: PROCEDURE; Schema: public; Owner: ord3rly_owner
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


ALTER PROCEDURE public.sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text) OWNER TO ord3rly_owner;

--
-- TOC entry 292 (class 1255 OID 16931)
-- Name: trg_fn_audit(); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.trg_fn_audit() OWNER TO ord3rly_owner;

--
-- TOC entry 291 (class 1255 OID 16929)
-- Name: trg_fn_order_status(); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.trg_fn_order_status() OWNER TO ord3rly_owner;

--
-- TOC entry 289 (class 1255 OID 16925)
-- Name: trg_fn_order_total(); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.trg_fn_order_total() OWNER TO ord3rly_owner;

--
-- TOC entry 290 (class 1255 OID 16927)
-- Name: trg_fn_payment(); Type: FUNCTION; Schema: public; Owner: ord3rly_owner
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


ALTER FUNCTION public.trg_fn_payment() OWNER TO ord3rly_owner;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 240 (class 1259 OID 16872)
-- Name: audit_log; Type: TABLE; Schema: public; Owner: ord3rly_owner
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


ALTER TABLE public.audit_log OWNER TO ord3rly_owner;

--
-- TOC entry 239 (class 1259 OID 16871)
-- Name: audit_log_log_id_seq; Type: SEQUENCE; Schema: public; Owner: ord3rly_owner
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
-- TOC entry 229 (class 1259 OID 16739)
-- Name: categories; Type: TABLE; Schema: public; Owner: ord3rly_owner
--

CREATE TABLE public.categories (
    category_id integer NOT NULL,
    name character varying(40) NOT NULL
);


ALTER TABLE public.categories OWNER TO ord3rly_owner;

--
-- TOC entry 228 (class 1259 OID 16738)
-- Name: categories_category_id_seq; Type: SEQUENCE; Schema: public; Owner: ord3rly_owner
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
-- TOC entry 231 (class 1259 OID 16749)
-- Name: menu_items; Type: TABLE; Schema: public; Owner: ord3rly_owner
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


ALTER TABLE public.menu_items OWNER TO ord3rly_owner;

--
-- TOC entry 230 (class 1259 OID 16748)
-- Name: menu_items_item_id_seq; Type: SEQUENCE; Schema: public; Owner: ord3rly_owner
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
-- TOC entry 235 (class 1259 OID 16805)
-- Name: order_items; Type: TABLE; Schema: public; Owner: ord3rly_owner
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


ALTER TABLE public.order_items OWNER TO ord3rly_owner;

--
-- TOC entry 234 (class 1259 OID 16804)
-- Name: order_items_order_item_id_seq; Type: SEQUENCE; Schema: public; Owner: ord3rly_owner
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
-- TOC entry 233 (class 1259 OID 16773)
-- Name: orders; Type: TABLE; Schema: public; Owner: ord3rly_owner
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
    CONSTRAINT orders_status_check CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'preparing'::character varying, 'ready'::character varying, 'served'::character varying, 'cancelled'::character varying])::text[]))),
    CONSTRAINT orders_total_amount_check CHECK ((total_amount >= (0)::numeric))
);


ALTER TABLE public.orders OWNER TO ord3rly_owner;

--
-- TOC entry 232 (class 1259 OID 16772)
-- Name: orders_order_id_seq; Type: SEQUENCE; Schema: public; Owner: ord3rly_owner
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
-- TOC entry 236 (class 1259 OID 16827)
-- Name: payments; Type: TABLE; Schema: public; Owner: ord3rly_owner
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
    CONSTRAINT payments_method_check CHECK (((method)::text = ANY ((ARRAY['cash'::character varying, 'gcash'::character varying])::text[]))),
    CONSTRAINT payments_status_check CHECK (((status)::text = ANY ((ARRAY['paid'::character varying, 'unpaid'::character varying])::text[])))
);


ALTER TABLE public.payments OWNER TO ord3rly_owner;

--
-- TOC entry 238 (class 1259 OID 16846)
-- Name: tickets; Type: TABLE; Schema: public; Owner: ord3rly_owner
--

CREATE TABLE public.tickets (
    ticket_id bigint NOT NULL,
    order_id bigint NOT NULL,
    is_reprint boolean DEFAULT false NOT NULL,
    print_status character varying(7) DEFAULT 'pending'::character varying NOT NULL,
    printed_by integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    printed_at timestamp with time zone,
    CONSTRAINT tickets_print_status_check CHECK (((print_status)::text = ANY ((ARRAY['pending'::character varying, 'printed'::character varying, 'failed'::character varying])::text[])))
);


ALTER TABLE public.tickets OWNER TO ord3rly_owner;

--
-- TOC entry 237 (class 1259 OID 16845)
-- Name: tickets_ticket_id_seq; Type: SEQUENCE; Schema: public; Owner: ord3rly_owner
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
-- TOC entry 227 (class 1259 OID 16721)
-- Name: users; Type: TABLE; Schema: public; Owner: ord3rly_owner
--

CREATE TABLE public.users (
    user_id integer NOT NULL,
    username character varying(30) NOT NULL,
    password_hash character varying(255) NOT NULL,
    full_name character varying(80) NOT NULL,
    role character varying(10) NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT users_role_check CHECK (((role)::text = ANY ((ARRAY['admin'::character varying, 'cashier'::character varying])::text[])))
);


ALTER TABLE public.users OWNER TO ord3rly_owner;

--
-- TOC entry 226 (class 1259 OID 16720)
-- Name: users_user_id_seq; Type: SEQUENCE; Schema: public; Owner: ord3rly_owner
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
-- TOC entry 5067 (class 2606 OID 16885)
-- Name: audit_log audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_pkey PRIMARY KEY (log_id);


--
-- TOC entry 5044 (class 2606 OID 16747)
-- Name: categories categories_name_key; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_name_key UNIQUE (name);


--
-- TOC entry 5046 (class 2606 OID 16745)
-- Name: categories categories_pkey; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.categories
    ADD CONSTRAINT categories_pkey PRIMARY KEY (category_id);


--
-- TOC entry 5048 (class 2606 OID 16766)
-- Name: menu_items menu_items_name_key; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.menu_items
    ADD CONSTRAINT menu_items_name_key UNIQUE (name);


--
-- TOC entry 5050 (class 2606 OID 16764)
-- Name: menu_items menu_items_pkey; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.menu_items
    ADD CONSTRAINT menu_items_pkey PRIMARY KEY (item_id);


--
-- TOC entry 5059 (class 2606 OID 16816)
-- Name: order_items order_items_pkey; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.order_items
    ADD CONSTRAINT order_items_pkey PRIMARY KEY (order_item_id);


--
-- TOC entry 5053 (class 2606 OID 16793)
-- Name: orders orders_order_date_order_no_key; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_order_date_order_no_key UNIQUE (order_date, order_no);


--
-- TOC entry 5055 (class 2606 OID 16791)
-- Name: orders orders_pkey; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (order_id);


--
-- TOC entry 5061 (class 2606 OID 16839)
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (order_id);


--
-- TOC entry 5065 (class 2606 OID 16860)
-- Name: tickets tickets_pkey; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_pkey PRIMARY KEY (ticket_id);


--
-- TOC entry 5040 (class 2606 OID 16735)
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- TOC entry 5042 (class 2606 OID 16737)
-- Name: users users_username_key; Type: CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_username_key UNIQUE (username);


--
-- TOC entry 5068 (class 1259 OID 16949)
-- Name: idx_audit_time; Type: INDEX; Schema: public; Owner: ord3rly_owner
--

CREATE INDEX idx_audit_time ON public.audit_log USING btree (logged_at DESC);


--
-- TOC entry 5056 (class 1259 OID 16945)
-- Name: idx_order_items_item; Type: INDEX; Schema: public; Owner: ord3rly_owner
--

CREATE INDEX idx_order_items_item ON public.order_items USING btree (item_id);


--
-- TOC entry 5057 (class 1259 OID 16944)
-- Name: idx_order_items_order; Type: INDEX; Schema: public; Owner: ord3rly_owner
--

CREATE INDEX idx_order_items_order ON public.order_items USING btree (order_id) INCLUDE (item_id, quantity, unit_price);


--
-- TOC entry 5051 (class 1259 OID 16946)
-- Name: idx_orders_active; Type: INDEX; Schema: public; Owner: ord3rly_owner
--

CREATE INDEX idx_orders_active ON public.orders USING btree (created_at) WHERE ((status)::text = ANY ((ARRAY['pending'::character varying, 'preparing'::character varying, 'ready'::character varying])::text[]));


--
-- TOC entry 5062 (class 1259 OID 16948)
-- Name: idx_tickets_failed; Type: INDEX; Schema: public; Owner: ord3rly_owner
--

CREATE INDEX idx_tickets_failed ON public.tickets USING btree (created_at) WHERE ((print_status)::text = 'failed'::text);


--
-- TOC entry 5063 (class 1259 OID 16947)
-- Name: idx_tickets_order; Type: INDEX; Schema: public; Owner: ord3rly_owner
--

CREATE INDEX idx_tickets_order ON public.tickets USING btree (order_id);


--
-- TOC entry 5079 (class 2620 OID 16935)
-- Name: menu_items trg_audit_menu; Type: TRIGGER; Schema: public; Owner: ord3rly_owner
--

CREATE TRIGGER trg_audit_menu AFTER INSERT OR DELETE OR UPDATE ON public.menu_items FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 5080 (class 2620 OID 16932)
-- Name: orders trg_audit_order_insert; Type: TRIGGER; Schema: public; Owner: ord3rly_owner
--

CREATE CONSTRAINT TRIGGER trg_audit_order_insert AFTER INSERT ON public.orders DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 5081 (class 2620 OID 16934)
-- Name: orders trg_audit_order_status; Type: TRIGGER; Schema: public; Owner: ord3rly_owner
--

CREATE TRIGGER trg_audit_order_status AFTER UPDATE OF status ON public.orders FOR EACH ROW WHEN (((old.status)::text IS DISTINCT FROM (new.status)::text)) EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 5078 (class 2620 OID 16936)
-- Name: users trg_audit_users; Type: TRIGGER; Schema: public; Owner: ord3rly_owner
--

CREATE TRIGGER trg_audit_users AFTER INSERT OR UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.trg_fn_audit();


--
-- TOC entry 5082 (class 2620 OID 16930)
-- Name: orders trg_order_status; Type: TRIGGER; Schema: public; Owner: ord3rly_owner
--

CREATE TRIGGER trg_order_status BEFORE UPDATE OF status ON public.orders FOR EACH ROW WHEN (((old.status)::text IS DISTINCT FROM (new.status)::text)) EXECUTE FUNCTION public.trg_fn_order_status();


--
-- TOC entry 5083 (class 2620 OID 16926)
-- Name: order_items trg_order_total; Type: TRIGGER; Schema: public; Owner: ord3rly_owner
--

CREATE TRIGGER trg_order_total AFTER INSERT OR DELETE OR UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION public.trg_fn_order_total();


--
-- TOC entry 5084 (class 2620 OID 16928)
-- Name: payments trg_payment; Type: TRIGGER; Schema: public; Owner: ord3rly_owner
--

CREATE TRIGGER trg_payment BEFORE INSERT OR UPDATE ON public.payments FOR EACH ROW EXECUTE FUNCTION public.trg_fn_payment();


--
-- TOC entry 5077 (class 2606 OID 16886)
-- Name: audit_log audit_log_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- TOC entry 5069 (class 2606 OID 16767)
-- Name: menu_items menu_items_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.menu_items
    ADD CONSTRAINT menu_items_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.categories(category_id);


--
-- TOC entry 5072 (class 2606 OID 16822)
-- Name: order_items order_items_item_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.order_items
    ADD CONSTRAINT order_items_item_id_fkey FOREIGN KEY (item_id) REFERENCES public.menu_items(item_id);


--
-- TOC entry 5073 (class 2606 OID 16817)
-- Name: order_items order_items_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.order_items
    ADD CONSTRAINT order_items_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- TOC entry 5070 (class 2606 OID 16794)
-- Name: orders orders_cashier_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_cashier_id_fkey FOREIGN KEY (cashier_id) REFERENCES public.users(user_id);


--
-- TOC entry 5071 (class 2606 OID 16799)
-- Name: orders orders_updated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.users(user_id);


--
-- TOC entry 5074 (class 2606 OID 16840)
-- Name: payments payments_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- TOC entry 5075 (class 2606 OID 16861)
-- Name: tickets tickets_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.orders(order_id) ON DELETE CASCADE;


--
-- TOC entry 5076 (class 2606 OID 16866)
-- Name: tickets tickets_printed_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: ord3rly_owner
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_printed_by_fkey FOREIGN KEY (printed_by) REFERENCES public.users(user_id);


--
-- TOC entry 5243 (class 0 OID 0)
-- Dependencies: 6
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

REVOKE USAGE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO ord3rly_cashier;
GRANT USAGE ON SCHEMA public TO ord3rly_admin;


--
-- TOC entry 5245 (class 0 OID 0)
-- Dependencies: 282
-- Name: FUNCTION armor(bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.armor(bytea) FROM PUBLIC;


--
-- TOC entry 5246 (class 0 OID 0)
-- Dependencies: 283
-- Name: FUNCTION armor(bytea, text[], text[]); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.armor(bytea, text[], text[]) FROM PUBLIC;


--
-- TOC entry 5247 (class 0 OID 0)
-- Dependencies: 293
-- Name: FUNCTION crypt(text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.crypt(text, text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.crypt(text, text) TO ord3rly_owner;


--
-- TOC entry 5248 (class 0 OID 0)
-- Dependencies: 284
-- Name: FUNCTION dearmor(text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.dearmor(text) FROM PUBLIC;


--
-- TOC entry 5249 (class 0 OID 0)
-- Dependencies: 243
-- Name: FUNCTION decrypt(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.decrypt(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5250 (class 0 OID 0)
-- Dependencies: 245
-- Name: FUNCTION decrypt_iv(bytea, bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.decrypt_iv(bytea, bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5251 (class 0 OID 0)
-- Dependencies: 261
-- Name: FUNCTION digest(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.digest(bytea, text) FROM PUBLIC;


--
-- TOC entry 5252 (class 0 OID 0)
-- Dependencies: 260
-- Name: FUNCTION digest(text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.digest(text, text) FROM PUBLIC;


--
-- TOC entry 5253 (class 0 OID 0)
-- Dependencies: 242
-- Name: FUNCTION encrypt(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.encrypt(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5254 (class 0 OID 0)
-- Dependencies: 244
-- Name: FUNCTION encrypt_iv(bytea, bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.encrypt_iv(bytea, bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5255 (class 0 OID 0)
-- Dependencies: 286
-- Name: FUNCTION fips_mode(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.fips_mode() FROM PUBLIC;


--
-- TOC entry 5256 (class 0 OID 0)
-- Dependencies: 298
-- Name: FUNCTION fn_active_orders(); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_active_orders() FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_active_orders() TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_active_orders() TO ord3rly_admin;


--
-- TOC entry 5257 (class 0 OID 0)
-- Dependencies: 317
-- Name: FUNCTION fn_audit_log(p_limit integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_audit_log(p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_audit_log(p_limit integer) TO ord3rly_admin;


--
-- TOC entry 5258 (class 0 OID 0)
-- Dependencies: 314
-- Name: FUNCTION fn_best_sellers(p_from date, p_to date, p_limit integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_best_sellers(p_from date, p_to date, p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_best_sellers(p_from date, p_to date, p_limit integer) TO ord3rly_admin;


--
-- TOC entry 5259 (class 0 OID 0)
-- Dependencies: 304
-- Name: FUNCTION fn_compute_change(p_total numeric, p_cash numeric); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_compute_change(p_total numeric, p_cash numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_compute_change(p_total numeric, p_cash numeric) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_compute_change(p_total numeric, p_cash numeric) TO ord3rly_admin;


--
-- TOC entry 5260 (class 0 OID 0)
-- Dependencies: 312
-- Name: FUNCTION fn_daily_sales(p_date date); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_daily_sales(p_date date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_daily_sales(p_date date) TO ord3rly_admin;


--
-- TOC entry 5261 (class 0 OID 0)
-- Dependencies: 295
-- Name: FUNCTION fn_get_login(p_username text); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_get_login(p_username text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_get_login(p_username text) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_get_login(p_username text) TO ord3rly_admin;


--
-- TOC entry 5262 (class 0 OID 0)
-- Dependencies: 301
-- Name: FUNCTION fn_get_ticket(p_ticket_id bigint); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_get_ticket(p_ticket_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_get_ticket(p_ticket_id bigint) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_get_ticket(p_ticket_id bigint) TO ord3rly_admin;


--
-- TOC entry 5263 (class 0 OID 0)
-- Dependencies: 288
-- Name: FUNCTION fn_insert_items(p_order_id bigint, p_items jsonb); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_insert_items(p_order_id bigint, p_items jsonb) FROM PUBLIC;


--
-- TOC entry 5264 (class 0 OID 0)
-- Dependencies: 316
-- Name: FUNCTION fn_list_users(); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_list_users() FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_list_users() TO ord3rly_admin;


--
-- TOC entry 5265 (class 0 OID 0)
-- Dependencies: 296
-- Name: FUNCTION fn_menu(p_category_id integer, p_available_only boolean); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_menu(p_category_id integer, p_available_only boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_menu(p_category_id integer, p_available_only boolean) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_menu(p_category_id integer, p_available_only boolean) TO ord3rly_admin;


--
-- TOC entry 5266 (class 0 OID 0)
-- Dependencies: 315
-- Name: FUNCTION fn_mto_sales(p_from date, p_to date); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_mto_sales(p_from date, p_to date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_mto_sales(p_from date, p_to date) TO ord3rly_admin;


--
-- TOC entry 5267 (class 0 OID 0)
-- Dependencies: 300
-- Name: FUNCTION fn_order_details(p_order_id bigint); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_order_details(p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_order_details(p_order_id bigint) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_order_details(p_order_id bigint) TO ord3rly_admin;


--
-- TOC entry 5268 (class 0 OID 0)
-- Dependencies: 299
-- Name: FUNCTION fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_order_history(p_from date, p_to date, p_order_no integer, p_limit integer, p_offset integer) TO ord3rly_admin;


--
-- TOC entry 5269 (class 0 OID 0)
-- Dependencies: 302
-- Name: FUNCTION fn_order_tickets(p_order_id bigint); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_order_tickets(p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_order_tickets(p_order_id bigint) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_order_tickets(p_order_id bigint) TO ord3rly_admin;


--
-- TOC entry 5270 (class 0 OID 0)
-- Dependencies: 303
-- Name: FUNCTION fn_order_total(p_order_id bigint); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_order_total(p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_order_total(p_order_id bigint) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_order_total(p_order_id bigint) TO ord3rly_admin;


--
-- TOC entry 5271 (class 0 OID 0)
-- Dependencies: 313
-- Name: FUNCTION fn_sales_by_day(p_from date, p_to date); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_sales_by_day(p_from date, p_to date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_sales_by_day(p_from date, p_to date) TO ord3rly_admin;


--
-- TOC entry 5272 (class 0 OID 0)
-- Dependencies: 297
-- Name: FUNCTION fn_search_menu(p_keyword text); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_search_menu(p_keyword text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.fn_search_menu(p_keyword text) TO ord3rly_cashier;
GRANT ALL ON FUNCTION public.fn_search_menu(p_keyword text) TO ord3rly_admin;


--
-- TOC entry 5273 (class 0 OID 0)
-- Dependencies: 287
-- Name: FUNCTION fn_set_actor(p_user_id integer, p_admin_only boolean); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.fn_set_actor(p_user_id integer, p_admin_only boolean) FROM PUBLIC;


--
-- TOC entry 5274 (class 0 OID 0)
-- Dependencies: 246
-- Name: FUNCTION gen_random_bytes(integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_random_bytes(integer) FROM PUBLIC;


--
-- TOC entry 5275 (class 0 OID 0)
-- Dependencies: 247
-- Name: FUNCTION gen_random_uuid(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_random_uuid() FROM PUBLIC;


--
-- TOC entry 5276 (class 0 OID 0)
-- Dependencies: 294
-- Name: FUNCTION gen_salt(text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_salt(text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.gen_salt(text) TO ord3rly_owner;


--
-- TOC entry 5277 (class 0 OID 0)
-- Dependencies: 241
-- Name: FUNCTION gen_salt(text, integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.gen_salt(text, integer) FROM PUBLIC;


--
-- TOC entry 5278 (class 0 OID 0)
-- Dependencies: 259
-- Name: FUNCTION hmac(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.hmac(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5279 (class 0 OID 0)
-- Dependencies: 262
-- Name: FUNCTION hmac(text, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.hmac(text, text, text) FROM PUBLIC;


--
-- TOC entry 5280 (class 0 OID 0)
-- Dependencies: 285
-- Name: FUNCTION pgp_armor_headers(text, OUT key text, OUT value text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_armor_headers(text, OUT key text, OUT value text) FROM PUBLIC;


--
-- TOC entry 5281 (class 0 OID 0)
-- Dependencies: 281
-- Name: FUNCTION pgp_key_id(bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_key_id(bytea) FROM PUBLIC;


--
-- TOC entry 5282 (class 0 OID 0)
-- Dependencies: 275
-- Name: FUNCTION pgp_pub_decrypt(bytea, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt(bytea, bytea) FROM PUBLIC;


--
-- TOC entry 5283 (class 0 OID 0)
-- Dependencies: 277
-- Name: FUNCTION pgp_pub_decrypt(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5284 (class 0 OID 0)
-- Dependencies: 279
-- Name: FUNCTION pgp_pub_decrypt(bytea, bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt(bytea, bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5285 (class 0 OID 0)
-- Dependencies: 276
-- Name: FUNCTION pgp_pub_decrypt_bytea(bytea, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt_bytea(bytea, bytea) FROM PUBLIC;


--
-- TOC entry 5286 (class 0 OID 0)
-- Dependencies: 278
-- Name: FUNCTION pgp_pub_decrypt_bytea(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt_bytea(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5287 (class 0 OID 0)
-- Dependencies: 280
-- Name: FUNCTION pgp_pub_decrypt_bytea(bytea, bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_decrypt_bytea(bytea, bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5288 (class 0 OID 0)
-- Dependencies: 271
-- Name: FUNCTION pgp_pub_encrypt(text, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt(text, bytea) FROM PUBLIC;


--
-- TOC entry 5289 (class 0 OID 0)
-- Dependencies: 273
-- Name: FUNCTION pgp_pub_encrypt(text, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt(text, bytea, text) FROM PUBLIC;


--
-- TOC entry 5290 (class 0 OID 0)
-- Dependencies: 272
-- Name: FUNCTION pgp_pub_encrypt_bytea(bytea, bytea); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt_bytea(bytea, bytea) FROM PUBLIC;


--
-- TOC entry 5291 (class 0 OID 0)
-- Dependencies: 274
-- Name: FUNCTION pgp_pub_encrypt_bytea(bytea, bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_pub_encrypt_bytea(bytea, bytea, text) FROM PUBLIC;


--
-- TOC entry 5292 (class 0 OID 0)
-- Dependencies: 267
-- Name: FUNCTION pgp_sym_decrypt(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt(bytea, text) FROM PUBLIC;


--
-- TOC entry 5293 (class 0 OID 0)
-- Dependencies: 269
-- Name: FUNCTION pgp_sym_decrypt(bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt(bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5294 (class 0 OID 0)
-- Dependencies: 268
-- Name: FUNCTION pgp_sym_decrypt_bytea(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt_bytea(bytea, text) FROM PUBLIC;


--
-- TOC entry 5295 (class 0 OID 0)
-- Dependencies: 270
-- Name: FUNCTION pgp_sym_decrypt_bytea(bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_decrypt_bytea(bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5296 (class 0 OID 0)
-- Dependencies: 263
-- Name: FUNCTION pgp_sym_encrypt(text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt(text, text) FROM PUBLIC;


--
-- TOC entry 5297 (class 0 OID 0)
-- Dependencies: 265
-- Name: FUNCTION pgp_sym_encrypt(text, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt(text, text, text) FROM PUBLIC;


--
-- TOC entry 5298 (class 0 OID 0)
-- Dependencies: 264
-- Name: FUNCTION pgp_sym_encrypt_bytea(bytea, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt_bytea(bytea, text) FROM PUBLIC;


--
-- TOC entry 5299 (class 0 OID 0)
-- Dependencies: 266
-- Name: FUNCTION pgp_sym_encrypt_bytea(bytea, text, text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.pgp_sym_encrypt_bytea(bytea, text, text) FROM PUBLIC;


--
-- TOC entry 5300 (class 0 OID 0)
-- Dependencies: 309
-- Name: PROCEDURE sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_cancel_order(IN p_user_id integer, IN p_order_id bigint, IN p_reason text) TO ord3rly_cashier;


--
-- TOC entry 5301 (class 0 OID 0)
-- Dependencies: 318
-- Name: PROCEDURE sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_create_category(IN p_user_id integer, IN p_name text, INOUT p_category_id integer) TO ord3rly_admin;


--
-- TOC entry 5302 (class 0 OID 0)
-- Dependencies: 321
-- Name: PROCEDURE sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean, INOUT p_item_id integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean, INOUT p_item_id integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_create_menu_item(IN p_user_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_made_to_order boolean, INOUT p_item_id integer) TO ord3rly_admin;


--
-- TOC entry 5303 (class 0 OID 0)
-- Dependencies: 306
-- Name: PROCEDURE sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint, INOUT p_order_no integer, INOUT p_ticket_id bigint); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint, INOUT p_order_no integer, INOUT p_ticket_id bigint) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_create_order(IN p_cashier_id integer, IN p_items jsonb, IN p_method text, IN p_cash_given numeric, IN p_gcash_ref text, INOUT p_order_id bigint, INOUT p_order_no integer, INOUT p_ticket_id bigint) TO ord3rly_cashier;


--
-- TOC entry 5304 (class 0 OID 0)
-- Dependencies: 324
-- Name: PROCEDURE sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_create_user(IN p_admin_id integer, IN p_username text, IN p_password_hash text, IN p_full_name text, IN p_role text, INOUT p_user_id integer) TO ord3rly_admin;


--
-- TOC entry 5305 (class 0 OID 0)
-- Dependencies: 326
-- Name: PROCEDURE sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_deactivate_user(IN p_admin_id integer, IN p_user_id integer) TO ord3rly_admin;


--
-- TOC entry 5306 (class 0 OID 0)
-- Dependencies: 320
-- Name: PROCEDURE sp_delete_category(IN p_user_id integer, IN p_category_id integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_delete_category(IN p_user_id integer, IN p_category_id integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_delete_category(IN p_user_id integer, IN p_category_id integer) TO ord3rly_admin;


--
-- TOC entry 5307 (class 0 OID 0)
-- Dependencies: 323
-- Name: PROCEDURE sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_delete_menu_item(IN p_user_id integer, IN p_item_id integer) TO ord3rly_admin;


--
-- TOC entry 5308 (class 0 OID 0)
-- Dependencies: 305
-- Name: PROCEDURE sp_log_login(IN p_user_id integer); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_log_login(IN p_user_id integer) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_log_login(IN p_user_id integer) TO ord3rly_cashier;
GRANT ALL ON PROCEDURE public.sp_log_login(IN p_user_id integer) TO ord3rly_admin;


--
-- TOC entry 5309 (class 0 OID 0)
-- Dependencies: 310
-- Name: PROCEDURE sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_reprint_ticket(IN p_user_id integer, IN p_order_id bigint, INOUT p_ticket_id bigint) TO ord3rly_cashier;


--
-- TOC entry 5310 (class 0 OID 0)
-- Dependencies: 311
-- Name: PROCEDURE sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_set_print_status(IN p_user_id integer, IN p_ticket_id bigint, IN p_status text) TO ord3rly_cashier;


--
-- TOC entry 5311 (class 0 OID 0)
-- Dependencies: 319
-- Name: PROCEDURE sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_update_category(IN p_user_id integer, IN p_category_id integer, IN p_name text) TO ord3rly_admin;


--
-- TOC entry 5312 (class 0 OID 0)
-- Dependencies: 322
-- Name: PROCEDURE sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_update_menu_item(IN p_user_id integer, IN p_item_id integer, IN p_category_id integer, IN p_name text, IN p_price numeric, IN p_available boolean, IN p_made_to_order boolean) TO ord3rly_admin;


--
-- TOC entry 5313 (class 0 OID 0)
-- Dependencies: 307
-- Name: PROCEDURE sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric, IN p_gcash_ref text); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric, IN p_gcash_ref text) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_update_order_items(IN p_user_id integer, IN p_order_id bigint, IN p_items jsonb, IN p_cash_given numeric, IN p_gcash_ref text) TO ord3rly_cashier;


--
-- TOC entry 5314 (class 0 OID 0)
-- Dependencies: 308
-- Name: PROCEDURE sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_update_order_status(IN p_user_id integer, IN p_order_id bigint, IN p_status text) TO ord3rly_cashier;


--
-- TOC entry 5315 (class 0 OID 0)
-- Dependencies: 325
-- Name: PROCEDURE sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON PROCEDURE public.sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.sp_update_user(IN p_admin_id integer, IN p_user_id integer, IN p_full_name text, IN p_role text, IN p_active boolean, IN p_password_hash text) TO ord3rly_admin;


--
-- TOC entry 5316 (class 0 OID 0)
-- Dependencies: 292
-- Name: FUNCTION trg_fn_audit(); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.trg_fn_audit() FROM PUBLIC;


--
-- TOC entry 5317 (class 0 OID 0)
-- Dependencies: 291
-- Name: FUNCTION trg_fn_order_status(); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.trg_fn_order_status() FROM PUBLIC;


--
-- TOC entry 5318 (class 0 OID 0)
-- Dependencies: 289
-- Name: FUNCTION trg_fn_order_total(); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.trg_fn_order_total() FROM PUBLIC;


--
-- TOC entry 5319 (class 0 OID 0)
-- Dependencies: 290
-- Name: FUNCTION trg_fn_payment(); Type: ACL; Schema: public; Owner: ord3rly_owner
--

REVOKE ALL ON FUNCTION public.trg_fn_payment() FROM PUBLIC;


--
-- TOC entry 2198 (class 826 OID 16943)
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: -; Owner: ord3rly_owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE ord3rly_owner REVOKE ALL ON FUNCTIONS FROM PUBLIC;


-- Completed on 2026-12-13 09:48:07

--
-- PostgreSQL database dump complete
--

\unrestrict kXHI8vNIXJd9ETmMK5LBjSj9H3mBXw3XzrbLpDfUtQ9Ed1dAXa7FAheJ5egXDkd

