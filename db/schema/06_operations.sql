BEGIN;

SET LOCAL search_path = bykov_food, exts;

CREATE OR REPLACE PROCEDURE add_product(
    p_restaurant_id uuid,
    p_product_category_id uuid,
    p_name varchar,
    p_price numeric,
    p_rating numeric,
    p_status product_status,
    p_description text,
    p_photo_url text DEFAULT NULL
)
LANGUAGE sql
SET search_path = bykov_food, pg_catalog
AS $$
    INSERT INTO product (
        restaurant_id,
        product_category_id,
        product_name,
        price,
        rating,
        status,
        description,
        photo_url
    )
    VALUES (
        p_restaurant_id,
        p_product_category_id,
        p_name,
        p_price,
        p_rating,
        p_status,
        p_description,
        p_photo_url
    );
$$;

CREATE INDEX review_entity_idx ON review (entity_type, entity_id);

CREATE FUNCTION rating_change()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = bykov_food, pg_catalog
AS $$
DECLARE
    target record;
    stored_rating numeric;
    recalculated_rating numeric;
BEGIN
    IF TG_OP = 'UPDATE' AND
       (OLD.entity_type, OLD.entity_id, OLD.rating)
           IS NOT DISTINCT FROM (NEW.entity_type, NEW.entity_id, NEW.rating)
    THEN
        RETURN NULL;
    END IF;

    FOR target IN
        SELECT OLD.entity_type AS entity_type, OLD.entity_id AS entity_id
        WHERE TG_OP <> 'INSERT' AND OLD.entity_type <> 'заказ'
        UNION
        SELECT NEW.entity_type, NEW.entity_id
        WHERE TG_OP <> 'DELETE' AND NEW.entity_type <> 'заказ'
        ORDER BY entity_type, entity_id
    LOOP
        -- Сериализуем пересчёт одного объекта до чтения отзывов.
        IF target.entity_type = 'блюдо' THEN
            SELECT rating INTO stored_rating
            FROM product
            WHERE product_id = target.entity_id
            FOR NO KEY UPDATE;
        ELSE
            SELECT rating INTO stored_rating
            FROM restaurant
            WHERE restaurant_id = target.entity_id
            FOR NO KEY UPDATE;
        END IF;

        CONTINUE WHEN NOT FOUND;

        SELECT round(avg(rating), 2) INTO recalculated_rating
        FROM review
        WHERE entity_type = target.entity_type
          AND entity_id = target.entity_id;

        CONTINUE WHEN stored_rating IS NOT DISTINCT FROM recalculated_rating;

        IF target.entity_type = 'блюдо' THEN
            UPDATE product
            SET rating = recalculated_rating
            WHERE product_id = target.entity_id;
        ELSE
            UPDATE restaurant
            SET rating = recalculated_rating
            WHERE restaurant_id = target.entity_id;
        END IF;
    END LOOP;

    RETURN NULL;
END
$$;

CREATE TRIGGER rating_change
AFTER INSERT OR UPDATE OR DELETE ON review
FOR EACH ROW
EXECUTE FUNCTION rating_change();

CREATE FUNCTION get_statistic()
RETURNS TABLE (
    restaurant_name varchar,
    best_product_name varchar,
    total_amount numeric,
    avg_amount numeric,
    best_user varchar
)
LANGUAGE sql
SET search_path = bykov_food, pg_catalog
AS $$
    WITH delivered AS MATERIALIZED (
        SELECT *
        FROM "order"
        WHERE status = 'доставлен'
    ),
    totals AS (
        SELECT restaurant_id,
               sum(total_amount) total,
               avg(total_amount) average
        FROM delivered
        GROUP BY restaurant_id
    ),
    products AS (
        SELECT o.restaurant_id, s.product_id, sum(s.quantity) quantity
        FROM delivered o
        JOIN order_structure s USING (order_id)
        GROUP BY o.restaurant_id, s.product_id
    ),
    product_max AS (
        SELECT restaurant_id, max(quantity) quantity
        FROM products
        GROUP BY restaurant_id
    ),
    product_choices AS (
        SELECT restaurant_id,
               (array_agg(product_id ORDER BY random()))[1] product_id
        FROM products
        JOIN product_max USING (restaurant_id, quantity)
        GROUP BY restaurant_id
    ),
    clients AS (
        SELECT restaurant_id, client_id, count(*) quantity
        FROM delivered
        GROUP BY restaurant_id, client_id
    ),
    client_max AS (
        SELECT restaurant_id, max(quantity) quantity
        FROM clients
        GROUP BY restaurant_id
    ),
    client_choices AS (
        SELECT restaurant_id,
               (array_agg(client_id ORDER BY random()))[1] client_id
        FROM clients
        JOIN client_max USING (restaurant_id, quantity)
        GROUP BY restaurant_id
    )
    SELECT r.restaurant_name,
           p.product_name,
           coalesce(t.total, 0),
           t.average,
           c.login
    FROM restaurant r
    LEFT JOIN totals t USING (restaurant_id)
    LEFT JOIN product_choices pc USING (restaurant_id)
    LEFT JOIN product p ON p.product_id = pc.product_id
    LEFT JOIN client_choices cc ON cc.restaurant_id = r.restaurant_id
    LEFT JOIN client c ON c.client_id = cc.client_id;
$$;

CREATE PROCEDURE courier_salary()
LANGUAGE plpgsql
SET search_path = bykov_food, pg_catalog
AS $$
DECLARE
    current_courier record;
    used_coefficient numeric;
    delivery_count bigint;
    commission_sum numeric;
    month_start timestamp := date_trunc('month', current_date);
    next_month_start timestamp := month_start + interval '1 month';
BEGIN
    FOR current_courier IN
        SELECT courier_id, status, coefficient
        FROM courier
        ORDER BY courier_id
        FOR UPDATE
    LOOP
        SELECT coefficient_used
        INTO used_coefficient
        FROM courier_pay
        WHERE courier_id = current_courier.courier_id
          AND year = extract(year FROM month_start)
          AND month = extract(month FROM month_start);

        IF NOT FOUND THEN
            used_coefficient := current_courier.coefficient;
        END IF;

        SELECT count(*), coalesce(sum(commission), 0)
        INTO delivery_count, commission_sum
        FROM "order"
        WHERE courier_id = current_courier.courier_id
          AND status = 'доставлен'
          AND order_timestamp >= month_start
          AND order_timestamp < next_month_start;

        INSERT INTO courier_pay (
            year,
            month,
            courier_id,
            amount,
            coefficient_used
        )
        VALUES (
            extract(year FROM month_start),
            extract(month FROM month_start),
            current_courier.courier_id,
            round(commission_sum * used_coefficient, 2),
            used_coefficient
        )
        ON CONFLICT (year, month, courier_id)
        DO UPDATE SET amount = excluded.amount;

        IF current_courier.status <> 'уволен' THEN
            UPDATE courier
            SET coefficient = CASE
                WHEN delivery_count <= 150 THEN 0.1
                WHEN delivery_count <= 250 THEN 0.2
                WHEN delivery_count <= 500 THEN 0.3
                ELSE 0.5
            END
            WHERE courier_id = current_courier.courier_id;
        END IF;
    END LOOP;
END
$$;

CREATE VIEW how_much_money AS
WITH RECURSIVE monthly AS (
    SELECT date_trunc('month', order_timestamp)::date m,
           sum(order_amount) a,
           sum(total_amount) t
    FROM "order"
    WHERE status = 'доставлен'
    GROUP BY 1
),
months(m, last_month) AS (
    SELECT min(m), max(m)
    FROM monthly
    HAVING count(*) > 0

    UNION ALL

    SELECT (m + interval '1 month')::date, last_month
    FROM months
    WHERE m < last_month
),
payments AS (
    SELECT make_date(year, month, 1) m, sum(amount) amount
    FROM courier_pay
    GROUP BY year, month
),
amounts AS (
    SELECT months.m,
           coalesce(a, 0) a,
           coalesce(t, 0) t,
           coalesce(t - a, 0) commission,
           coalesce(payments.amount, 0) courier_pay
    FROM months
    LEFT JOIN monthly USING (m)
    LEFT JOIN payments USING (m)
),
previous AS (
    SELECT *, lag(commission) OVER (ORDER BY m) prev
    FROM amounts
)
SELECT to_char(m, 'YYYY-MM') year_month,
       a sum_no_commission,
       t sum_with_commission,
       commission,
       prev prev_commission,
       commission - prev commission_diff,
       courier_pay,
       commission - courier_pay net_profit
FROM previous;

COMMIT;
