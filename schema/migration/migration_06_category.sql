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