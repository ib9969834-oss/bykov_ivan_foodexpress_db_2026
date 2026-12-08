BEGIN;

SET LOCAL search_path = bykov_food, exts;

CREATE FUNCTION capture_unit_price()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = bykov_food, pg_catalog
AS $$
DECLARE
    menu_price product.price%TYPE;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF (NEW.order_id, NEW.product_id, NEW.unit_price)
            IS DISTINCT FROM (OLD.order_id, OLD.product_id, OLD.unit_price)
        THEN
            RAISE EXCEPTION 'Заказ, блюдо и цена сохранённой позиции неизменяемы'
                USING ERRCODE = '23514';
        END IF;
        RETURN NEW;
    END IF;

    SELECT price
    INTO menu_price
    FROM product
    WHERE product_id = NEW.product_id;

    IF FOUND THEN
        IF NEW.unit_price IS NULL THEN
            NEW.unit_price := menu_price;
        ELSIF NEW.unit_price <> menu_price THEN
            RAISE EXCEPTION 'Цена позиции должна совпадать с текущей ценой блюда'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    RETURN NEW;
END
$$;

CREATE TRIGGER capture_unit_price
BEFORE INSERT OR UPDATE OF order_id, product_id, unit_price ON order_structure
FOR EACH ROW
EXECUTE FUNCTION capture_unit_price();

COMMIT;
