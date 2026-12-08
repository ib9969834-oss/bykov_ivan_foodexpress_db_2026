BEGIN;

SET LOCAL search_path = bykov_food, exts;

CREATE FUNCTION payment_status_change()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = bykov_food, pg_catalog
AS $$
DECLARE
    affected uuid;
BEGIN
    FOR affected IN
        SELECT order_id
        FROM "order"
        WHERE order_id IN (
            CASE WHEN TG_OP <> 'INSERT' THEN OLD.order_id END,
            CASE WHEN TG_OP <> 'DELETE' THEN NEW.order_id END
        )
        ORDER BY order_id
        FOR UPDATE
    LOOP
        UPDATE "order"
        SET pay_status = CASE
            WHEN EXISTS (
                SELECT 1
                FROM payment
                WHERE order_id = affected
                  AND status = 'успех'
            ) THEN 'оплачен'::order_pay_status
            WHEN EXISTS (
                SELECT 1
                FROM payment
                WHERE order_id = affected
                  AND status = 'в_обработке'
            ) OR NOT EXISTS (
                SELECT 1
                FROM payment
                WHERE order_id = affected
            ) THEN 'ожидает'::order_pay_status
            ELSE 'ошибка'::order_pay_status
        END
        WHERE order_id = affected;
    END LOOP;
    RETURN NULL;
END
$$;

CREATE TRIGGER payment_status_change
AFTER INSERT OR UPDATE OR DELETE ON payment
FOR EACH ROW
EXECUTE FUNCTION payment_status_change();

COMMIT;
