BEGIN;

SET LOCAL search_path = bykov_food, exts;

-- PK order_structure начинается с order_id. Обратный поиск нужен при смене
-- ресторана блюда. Проверка платежей должна видеть все попытки.
CREATE INDEX order_structure_product_idx ON order_structure (product_id);
CREATE INDEX payment_order_idx ON payment (order_id);

CREATE OR REPLACE FUNCTION check_order_integrity()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = bykov_food, pg_catalog
AS $$
DECLARE
    affected_orders uuid[];
    affected_order_id uuid;
    checked_order "order"%ROWTYPE;
    item_count bigint;
    subtotal numeric;
    same_restaurant boolean;
BEGIN
    -- Новая ссылка и перенос блюда должны конфликтовать и при фиксированном
    -- снимке REPEATABLE READ. UPDATE создаёт версию строки, FOR SHARE — нет.
    IF TG_TABLE_NAME = 'order_structure' AND TG_OP = 'INSERT' THEN
        UPDATE product
        SET description = description
        WHERE product_id = NEW.product_id;
    END IF;

    IF TG_TABLE_NAME = 'product' THEN
        SELECT array_agg(order_id ORDER BY order_id)
        INTO affected_orders
        FROM order_structure
        WHERE product_id = NEW.product_id;
    ELSIF TG_OP = 'INSERT' THEN
        affected_orders := ARRAY[NEW.order_id];
    ELSIF TG_OP = 'DELETE' THEN
        affected_orders := ARRAY[OLD.order_id];
    ELSIF OLD.order_id = NEW.order_id THEN
        affected_orders := ARRAY[NEW.order_id];
    ELSE
        affected_orders := ARRAY[OLD.order_id, NEW.order_id];
    END IF;

    FOREACH affected_order_id IN ARRAY coalesce(affected_orders, ARRAY[]::uuid[]) LOOP
        -- Общая строка для параллельных изменений корзины, платежей и отзывов.
        -- description не ставит повторное событие order_integrity в очередь.
        UPDATE "order"
        SET description = description
        WHERE order_id = affected_order_id
        RETURNING * INTO checked_order;

        -- После удаления заказа отложенные события его дочерних строк допустимы.
        CONTINUE WHEN NOT FOUND;

        SELECT count(*), round(sum(s.unit_price * s.quantity), 2),
               bool_and(p.restaurant_id = checked_order.restaurant_id)
        INTO item_count, subtotal, same_restaurant
        FROM order_structure s
        JOIN product p USING (product_id)
        WHERE s.order_id = affected_order_id;

        IF item_count = 0 THEN
            RAISE EXCEPTION 'BR-7.14: заказ должен содержать позиции'
                USING ERRCODE = '23514';
        END IF;

        IF NOT same_restaurant THEN
            RAISE EXCEPTION 'BR-7.3: блюдо относится к другому ресторану'
                USING ERRCODE = '23514';
        END IF;

        IF checked_order.order_amount IS DISTINCT FROM subtotal THEN
            UPDATE "order"
            SET order_amount = subtotal
            WHERE order_id = affected_order_id
            RETURNING total_amount INTO checked_order.total_amount;
        END IF;

        IF EXISTS (
            SELECT 1
            FROM payment p
            WHERE p.order_id = affected_order_id
              AND p.amount <> checked_order.total_amount
        ) THEN
            RAISE EXCEPTION 'BR-8.4: сумма платежа должна равняться сумме заказа'
                USING ERRCODE = '23514';
        END IF;

        IF EXISTS (
            SELECT 1
            FROM review r
            WHERE r.order_id = affected_order_id
              AND (
                  r.client_id <> checked_order.client_id
                  OR (r.entity_type = 'заказ' AND r.entity_id <> affected_order_id)
                  OR (r.entity_type = 'ресторан' AND r.entity_id <> checked_order.restaurant_id)
                  OR (r.entity_type = 'блюдо' AND NOT EXISTS (
                      SELECT 1
                      FROM order_structure s
                      WHERE s.order_id = affected_order_id AND s.product_id = r.entity_id
                  ))
              )
        ) THEN
            RAISE EXCEPTION 'BR-9.2: отзыв не соответствует заказу клиента'
                USING ERRCODE = '23514';
        END IF;
    END LOOP;

    RETURN NULL;
END
$$;

CREATE CONSTRAINT TRIGGER order_integrity
AFTER INSERT OR UPDATE OF order_id, restaurant_id, client_id, order_amount OR DELETE ON "order"
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION check_order_integrity();

CREATE CONSTRAINT TRIGGER structure_integrity
AFTER INSERT OR UPDATE OF order_id, product_id, quantity, unit_price OR DELETE ON order_structure
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION check_order_integrity();

CREATE CONSTRAINT TRIGGER product_integrity
AFTER UPDATE OF restaurant_id ON product
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
WHEN (OLD.restaurant_id IS DISTINCT FROM NEW.restaurant_id)
EXECUTE FUNCTION check_order_integrity();

CREATE CONSTRAINT TRIGGER payment_integrity
AFTER INSERT OR UPDATE OF order_id, amount OR DELETE ON payment
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION check_order_integrity();

CREATE CONSTRAINT TRIGGER review_integrity
AFTER INSERT OR UPDATE OF order_id, client_id, entity_type, entity_id OR DELETE ON review
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION check_order_integrity();

COMMIT;
