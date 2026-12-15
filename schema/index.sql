CREATE INDEX IF NOT EXISTS idx_orders_order_date
    ON public.orders USING btree (order_date);

CREATE INDEX IF NOT EXISTS idx_orders_cashier_id
    ON public.orders USING btree (cashier_id);

ANALYZE public.orders;