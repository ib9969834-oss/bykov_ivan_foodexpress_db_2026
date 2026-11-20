BEGIN;
SET LOCAL search_path = bykov_food, exts;
CREATE FUNCTION capture_unit_price() RETURNS trigger
LANGUAGE plpgsql SET search_path = bykov_food, pg_catalog AS $$
BEGIN
 IF NEW.unit_price IS NULL THEN
  SELECT price INTO NEW.unit_price FROM product WHERE product_id = NEW.product_id;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER capture_unit_price BEFORE INSERT ON order_structure
 FOR EACH ROW EXECUTE FUNCTION capture_unit_price();
COMMIT;
