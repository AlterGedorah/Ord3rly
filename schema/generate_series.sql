INSERT INTO orders (order_date, order_no, cashier_id, status, created_at, cancel_reason)
SELECT d, row_number() OVER (PARTITION BY d ORDER BY ts),
       2,
       CASE WHEN g % 33 = 0 THEN 'cancelled' ELSE 'served' END,
       ts,
       CASE WHEN g % 33 = 0 THEN 'Customer changed order' END
FROM (SELECT g, d, (d + time '07:00' + random() * interval '11 hours') AT TIME ZONE 'Asia/Manila' AS ts
      FROM (SELECT g, CURRENT_DATE - 1095 + ((g - 1) % 1095) AS d
            FROM generate_series(1, 1000000) AS g) a) b
ORDER BY ts;