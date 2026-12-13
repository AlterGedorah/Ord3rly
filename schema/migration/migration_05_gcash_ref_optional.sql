-- Ord3rly migration 05: GCash reference number is now optional.
-- Safe to re-run. Only the "reference number is required" check is removed;
-- everything else in the payment trigger is unchanged.

CREATE OR REPLACE FUNCTION public.trg_fn_payment() RETURNS trigger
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