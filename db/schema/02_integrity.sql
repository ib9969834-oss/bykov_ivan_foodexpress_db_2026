BEGIN;
SET LOCAL search_path = bykov_food, exts;
-- Отложенная проверка позволяет собрать заказ и позиции одной транзакцией.
CREATE OR REPLACE FUNCTION check_order_integrity() RETURNS trigger
LANGUAGE plpgsql SET search_path = bykov_food, pg_catalog AS $$
BEGIN
 UPDATE "order" o SET order_amount = totals.amount
 FROM (SELECT order_id, round(sum(unit_price * quantity), 2) AS amount
       FROM order_structure GROUP BY order_id) totals
 WHERE o.order_id = totals.order_id AND o.order_amount IS DISTINCT FROM totals.amount;
 IF EXISTS (SELECT 1 FROM order_structure s JOIN "order" o USING(order_id)
            JOIN product p USING(product_id) WHERE p.restaurant_id <> o.restaurant_id) THEN
  RAISE EXCEPTION 'BR-7.3: блюдо относится к другому ресторану' USING ERRCODE = '23514';
 END IF;
 IF EXISTS (SELECT 1 FROM "order" o LEFT JOIN order_structure s USING(order_id)
            GROUP BY o.order_id HAVING count(s.product_id) = 0) THEN
  RAISE EXCEPTION 'BR-7.14: заказ должен содержать позиции' USING ERRCODE = '23514';
 END IF;
 IF EXISTS (SELECT 1 FROM payment p JOIN "order" o USING(order_id) WHERE p.amount <> o.total_amount) THEN
  RAISE EXCEPTION 'BR-8.4: сумма платежа должна равняться сумме заказа' USING ERRCODE = '23514';
 END IF;
 IF EXISTS (SELECT 1 FROM review r JOIN "order" o USING(order_id)
            WHERE r.client_id <> o.client_id
            OR (r.entity_type = 'заказ' AND r.entity_id <> o.order_id)
            OR (r.entity_type = 'ресторан' AND r.entity_id <> o.restaurant_id)
            OR (r.entity_type = 'блюдо' AND NOT EXISTS (
              SELECT 1 FROM order_structure s WHERE s.order_id = r.order_id AND s.product_id = r.entity_id))) THEN
  RAISE EXCEPTION 'BR-9.2: отзыв не соответствует заказу клиента' USING ERRCODE = '23514';
 END IF;
 RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER order_integrity AFTER INSERT OR UPDATE OR DELETE ON "order"
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_order_integrity();
CREATE CONSTRAINT TRIGGER structure_integrity AFTER INSERT OR UPDATE OR DELETE ON order_structure
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_order_integrity();
CREATE CONSTRAINT TRIGGER product_integrity AFTER UPDATE OR DELETE ON product
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_order_integrity();
CREATE CONSTRAINT TRIGGER payment_integrity AFTER INSERT OR UPDATE OR DELETE ON payment
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_order_integrity();
CREATE CONSTRAINT TRIGGER review_integrity AFTER INSERT OR UPDATE OR DELETE ON review
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_order_integrity();
COMMIT;
