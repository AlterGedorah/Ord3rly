BEGIN;

ALTER TABLE public.order_items DISABLE TRIGGER trg_order_total;
ALTER TABLE public.orders DISABLE TRIGGER trg_audit_order_insert;

WITH params AS (
    SELECT CURRENT_DATE AS anchor_date, 1095 AS days_span
),
existing_max AS (
    SELECT order_date, MAX(order_no) AS max_no
    FROM public.orders
    GROUP BY order_date
),
src AS (
    SELECT
        g,
        p.anchor_date - p.days_span + ((g - 1) % p.days_span) AS d,
        ((p.anchor_date - p.days_span + ((g - 1) % p.days_span))
            + time '07:00'
            + random() * interval '11 hours') AT TIME ZONE 'Asia/Manila' AS ts,
        CASE WHEN g % 33 = 0 THEN 'cancelled' ELSE 'served' END AS status,
        CASE WHEN g % 33 = 0 THEN 'Customer changed order' END AS cancel_reason,
        (SELECT array_agg(item_id ORDER BY random())
         FROM (SELECT item_id FROM public.menu_items WHERE NOT is_deleted ORDER BY item_id LIMIT 3) m) AS item_ids
    FROM generate_series(1, 1000000) AS g
    CROSS JOIN params p
),
numbered_orders AS (
    SELECT
        g,
        s.d AS order_date,
        (COALESCE(em.max_no, 0) + row_number() OVER (PARTITION BY s.d ORDER BY s.ts, s.g))::int AS order_no,
        2 AS cashier_id,
        s.status,
        s.ts AS created_at,
        s.cancel_reason,
        s.item_ids,
        (1 + (s.g % 2)) AS item_count,
        (1 + ((s.g * 7) % 3))::smallint AS qty1,
        (1 + ((s.g * 13) % 2))::smallint AS qty2
    FROM src s
    LEFT JOIN existing_max em ON em.order_date = s.d
),
inserted_orders AS (
    INSERT INTO public.orders (
        order_date, order_no, cashier_id, status, total_amount, created_at, cancel_reason
    )
    SELECT
        order_date,
        order_no,
        cashier_id,
        status,
        0,
        created_at,
        cancel_reason
    FROM numbered_orders
    ORDER BY created_at, g
    RETURNING order_id, order_date, order_no, status, created_at
),
expanded_items AS (
    SELECT
        io.order_id,
        no.item_ids[1] AS item_id,
        no.qty1 AS quantity
    FROM inserted_orders io
    JOIN numbered_orders no
      ON no.order_date = io.order_date AND no.order_no = io.order_no
    WHERE no.item_ids[1] IS NOT NULL
    UNION ALL
    SELECT
        io.order_id,
        no.item_ids[2] AS item_id,
        no.qty2 AS quantity
    FROM inserted_orders io
    JOIN numbered_orders no
      ON no.order_date = io.order_date AND no.order_no = io.order_no
    WHERE no.item_count >= 2 AND no.item_ids[2] IS NOT NULL
),
inserted_items AS (
    INSERT INTO public.order_items (order_id, item_id, quantity, unit_price, note)
    SELECT
        ei.order_id,
        ei.item_id,
        ei.quantity,
        mi.price,
        NULL
    FROM expanded_items ei
    JOIN public.menu_items mi ON mi.item_id = ei.item_id
    RETURNING order_id, quantity * unit_price AS line_total
),
order_totals AS (
    SELECT order_id, SUM(line_total)::numeric(10,2) AS total_amount
    FROM inserted_items
    GROUP BY order_id
)
UPDATE public.orders o
SET total_amount = ot.total_amount
FROM order_totals ot
WHERE o.order_id = ot.order_id;

INSERT INTO public.payments (order_id, method, cash_given, gcash_ref_no, paid_at)
SELECT
    o.order_id,
    CASE WHEN (o.order_id % 4) = 0 THEN 'gcash' ELSE 'cash' END,
    CASE WHEN (o.order_id % 4) <> 0
         THEN (ceil(o.total_amount / 50.0) * 50.0)::numeric(10,2)
    END,
    CASE WHEN (o.order_id % 4) = 0
         THEN 'GC' || lpad(o.order_id::text, 10, '0')
    END,
    CASE WHEN o.status <> 'cancelled' THEN o.created_at END
FROM public.orders o
WHERE NOT EXISTS (SELECT 1 FROM public.payments p WHERE p.order_id = o.order_id);

INSERT INTO public.tickets (order_id, is_reprint, print_status, printed_by, created_at, printed_at)
SELECT
    o.order_id,
    false,
    CASE WHEN o.status = 'served' THEN 'printed' ELSE 'pending' END,
    o.cashier_id,
    o.created_at,
    CASE WHEN o.status = 'served' THEN o.created_at + interval '2 minutes' END
FROM public.orders o
WHERE NOT EXISTS (SELECT 1 FROM public.tickets t WHERE t.order_id = o.order_id);

ALTER TABLE public.order_items ENABLE TRIGGER trg_order_total;
ALTER TABLE public.orders ENABLE TRIGGER trg_audit_order_insert;

SELECT setval(pg_get_serial_sequence('public.orders', 'order_id'), COALESCE((SELECT MAX(order_id) FROM public.orders), 1));
SELECT setval(pg_get_serial_sequence('public.order_items', 'order_item_id'), COALESCE((SELECT MAX(order_item_id) FROM public.order_items), 1));
SELECT setval(pg_get_serial_sequence('public.tickets', 'ticket_id'), COALESCE((SELECT MAX(ticket_id) FROM public.tickets), 1));

COMMIT;