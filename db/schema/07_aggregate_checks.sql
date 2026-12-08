BEGIN;

SET LOCAL search_path = bykov_food, exts;

CREATE FUNCTION check_aggregate_value()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = bykov_food, pg_catalog
AS $$
DECLARE
    expected_rating numeric;
    expected_status order_pay_status;
BEGIN
    IF TG_TABLE_NAME = 'product' THEN
        SELECT round(avg(rating), 2)
        INTO expected_rating
        FROM review
        WHERE entity_type = 'блюдо'
          AND entity_id = NEW.product_id;
        IF NEW.rating IS DISTINCT FROM expected_rating THEN
            RAISE EXCEPTION 'BR-9.6: рейтинг блюда должен соответствовать отзывам'
                USING ERRCODE = '23514';
        END IF;
    ELSIF TG_TABLE_NAME = 'restaurant' THEN
        SELECT round(avg(rating), 2)
        INTO expected_rating
        FROM review
        WHERE entity_type = 'ресторан'
          AND entity_id = NEW.restaurant_id;
        IF NEW.rating IS DISTINCT FROM expected_rating THEN
            RAISE EXCEPTION 'BR-9.6: рейтинг ресторана должен соответствовать отзывам'
                USING ERRCODE = '23514';
        END IF;
    ELSE
        SELECT CASE
                   WHEN count(*) FILTER (WHERE status = 'успех') > 0
                       THEN 'оплачен'::order_pay_status
                   WHEN count(*) = 0
                     OR count(*) FILTER (WHERE status = 'в_обработке') > 0
                       THEN 'ожидает'::order_pay_status
                   ELSE 'ошибка'::order_pay_status
               END
        INTO expected_status
        FROM payment
        WHERE order_id = NEW.order_id;
        IF NEW.pay_status IS DISTINCT FROM expected_status THEN
            RAISE EXCEPTION 'BR-8.7: статус оплаты должен соответствовать попыткам оплаты'
                USING ERRCODE = '23514';
        END IF;
    END IF;
    RETURN NEW;
END
$$;

CREATE TRIGGER check_product_rating
BEFORE INSERT OR UPDATE OF rating ON product
FOR EACH ROW
EXECUTE FUNCTION check_aggregate_value();

CREATE TRIGGER check_restaurant_rating
BEFORE INSERT OR UPDATE OF rating ON restaurant
FOR EACH ROW
EXECUTE FUNCTION check_aggregate_value();

CREATE TRIGGER check_payment_status
BEFORE INSERT OR UPDATE OF pay_status ON "order"
FOR EACH ROW
EXECUTE FUNCTION check_aggregate_value();

COMMIT;
