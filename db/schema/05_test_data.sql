BEGIN;

SET LOCAL search_path = bykov_food, exts;

CREATE PROCEDURE erase_test_data()
LANGUAGE plpgsql
SET search_path = bykov_food, pg_catalog
AS $$
BEGIN
    DELETE FROM review;
    DELETE FROM payment;

    -- При немедленной проверке заказ и его последние позиции должны
    -- исчезнуть в одном операторе (BR-7.14).
    WITH removed_items AS (
        DELETE FROM order_structure
    )
    DELETE FROM "order";

    DELETE FROM courier_pay;
    DELETE FROM client_address;
    DELETE FROM product;
    DELETE FROM product_category;
    DELETE FROM restaurant;
    DELETE FROM courier;
    DELETE FROM client;
    DELETE FROM address;
END
$$;

CREATE OR REPLACE PROCEDURE insert_test_data(value int)
LANGUAGE plpgsql
SET search_path = bykov_food, exts, pg_catalog
AS $$
DECLARE
    client_ids uuid[] := '{}';
    courier_ids uuid[] := '{}';
    active_courier_slots int[] := '{}';
    category_ids uuid[] := '{}';
    address_ids uuid[] := '{}';
    restaurant_ids uuid[] := '{}';
    active_restaurant_slots int[] := '{}';
    product_ids uuid[] := '{}';
    product_prices numeric[] := '{}';
    product_available boolean[] := '{}';
    hire_dates date[] := '{}';
    dismissal_dates date[] := '{}';
    category_names text[] := ARRAY[
        'Домашняя кухня', 'Кавказская кухня', 'Паназиатская кухня',
        'Итальянская кухня', 'Вегетарианское меню', 'Гриль'
    ];
    streets text[] := ARRAY[
        'Садовая', 'Лесная', 'Советская', 'Мира', 'Школьная', 'Заречная',
        'Новая', 'Северная', 'Парковая', 'Солнечная', 'Полевая', 'Береговая'
    ];
    restaurant_names text[] := ARRAY[
        'Уютный двор', 'Вкусный обед', 'Мята', 'Тёплый хлеб', 'Три ложки',
        'Соль и перец', 'Добрый стол', 'Печь', 'Чайный сад', 'Лавровый лист'
    ];
    restaurant_styles text[] := ARRAY['Бистро', 'Кафе', 'Кухня', 'Столовая'];
    last_names text[] := ARRAY['Смирнов', 'Орлов', 'Петров', 'Волков', 'Соколов', 'Миронов'];
    first_names text[] := ARRAY['Илья', 'Павел', 'Артём', 'Михаил', 'Иван', 'Антон'];
    patronymics text[] := ARRAY['Андреевич', 'Игоревич', 'Сергеевич', 'Ильич', 'Олегович'];
    login_names text[] := ARRAY['anna', 'maria', 'pavel', 'anton', 'igor', 'olga'];
    dish_names text[][] := ARRAY[
        ARRAY['Семейный обед', 'Котлеты с пюре', 'Уха', 'Медовик', 'Винегрет на вес'],
        ARRAY['Хинкали на двоих', 'Чахохбили', 'Харчо', 'Хачапури', 'Лобио на вес'],
        ARRAY['Сет роллов', 'Лапша с курицей', 'Рамен', 'Гёдза', 'Кимчи на вес'],
        ARRAY['Две пиццы', 'Карбонара', 'Минестроне', 'Тирамису', 'Лазанья на вес'],
        ARRAY['Овощной обед на двоих', 'Фалафель', 'Чечевичный суп', 'Салат с нутом',
              'Овощи на вес'],
        ARRAY['Гриль-сет', 'Шашлык из курицы', 'Бургер', 'Кукуруза гриль', 'Рёбра на вес']
    ];
    courier_states courier_status[] := enum_range(NULL::courier_status);
    restaurant_states restaurant_status[] := enum_range(NULL::restaurant_status);
    product_states product_status[] := enum_range(NULL::product_status);
    order_states order_status[] := enum_range(NULL::order_status);
    payment_types payment_type[] := enum_range(NULL::payment_type);
    payment_states payment_status[] := enum_range(NULL::payment_status);
    review_types review_entity_type[] := enum_range(NULL::review_entity_type);
    latest_month timestamp := date_trunc('month', localtimestamp);
    first_month timestamp := latest_month - interval '5 months';
    first_date date := greatest(first_month::date, current_date - 179);
    i int;
    slot int;
    category_slot int;
    cuisine_slot int;
    attempt int;
    phone_suffix text;
    new_id uuid;
    picked_client int;
    picked_restaurant int;
    picked_courier int;
    client_id_for_order uuid;
    order_uuid uuid;
    menu_start int;
    basket_size int;
    basket_offset int := floor(random() * 5)::int;
    basket_slots int[];
    basket_quantities numeric[];
    total_without_fee numeric;
    total_with_fee numeric;
    item_price numeric;
    quantity_for_item numeric;
    restaurant_opens time;
    restaurant_state restaurant_status;
    product_state product_status;
    courier_state courier_status;
    hired date;
    dismissed date;
    first_order_day date;
    last_order_day date;
    order_day date;
    placed_at timestamp;
    paid_at timestamp;
    delivered_at timestamp;
    order_state order_status;
    unfinished boolean;
    payment_kind payment_type;
    kind review_entity_type;
    reviewed_id uuid;
    monthly record;
    current_courier uuid;
    used_coefficient numeric;
BEGIN
    IF value IS NULL OR value <= 0 THEN
        RAISE EXCEPTION 'value должен быть положительным целым числом'
            USING ERRCODE = '22023';
    END IF;

    -- Справочники без внешних ключей.
    FOR i IN 1..value LOOP
        INSERT INTO product_category (product_category_name)
        VALUES (category_names[1 + (i - 1) % cardinality(category_names)])
        RETURNING product_category_id INTO new_id;
        category_ids := array_append(category_ids, new_id);

        courier_state := courier_states[1 + floor(random() * 3)::int];
        hired := first_date + floor(random() * 7)::int;
        dismissed := NULL;
        IF i % 5 = 0 THEN
            courier_state := courier_states[4];
            dismissed := first_date + 75 + floor(random() * 20)::int;
        ELSE
            active_courier_slots := array_append(active_courier_slots, i);
        END IF;

        INSERT INTO courier (
            last_name, first_name, patronymic, phone_number, status, hire_date, dismissal_date
        )
        VALUES (
            last_names[1 + floor(random() * cardinality(last_names))::int],
            first_names[1 + floor(random() * cardinality(first_names))::int],
            CASE WHEN random() < 0.8
                 THEN patronymics[1 + floor(random() * cardinality(patronymics))::int]
            END,
            '+7901' || lpad(floor(random() * 10000000)::int::text, 7, '0'),
            courier_state, hired, dismissed
        )
        RETURNING courier_id INTO new_id;
        courier_ids := array_append(courier_ids, new_id);
        hire_dates := array_append(hire_dates, hired);
        dismissal_dates := array_append(dismissal_dates, dismissed);
    END LOOP;

    FOR i IN 1..(5 * value) LOOP
        FOR attempt IN 1..100 LOOP
            INSERT INTO address (street, house_number, apartment_office)
            VALUES (
                streets[1 + floor(random() * cardinality(streets))::int],
                (1 + floor(random() * 250)::int)::text,
                CASE WHEN random() < CASE WHEN i <= value THEN 0.30 ELSE 0.85 END
                     THEN (
                         1 + floor(random() * CASE WHEN i <= value THEN 20 ELSE 160 END)::int
                     )::text
                END
            )
            ON CONFLICT DO NOTHING
            RETURNING address_id INTO new_id;
            EXIT WHEN FOUND;
        END LOOP;
        IF new_id IS NULL THEN
            RAISE EXCEPTION 'Не удалось подобрать уникальный адрес за 100 попыток';
        END IF;
        address_ids := array_append(address_ids, new_id);
    END LOOP;

    FOR i IN 1..value LOOP
        restaurant_opens := make_time(8 + floor(random() * 3)::int, 0, 0);
        INSERT INTO restaurant (
            restaurant_name, address_id, description, work_start, work_end,
            inn, ogrn, settlement_account, status
        )
        VALUES (
            restaurant_styles[1 + floor(random() * cardinality(restaurant_styles))::int]
                || ' «' || restaurant_names[1 + (i - 1) % cardinality(restaurant_names)] || '»',
            address_ids[i], 'Горячие блюда и обеды', restaurant_opens,
            restaurant_opens + interval '13 hours',
            lpad(floor(random() * 10000000000)::bigint::text, 10, '0'),
            '1' || lpad(floor(random() * 1000000000000)::bigint::text, 12, '0'),
            '40702810' || lpad(floor(random() * 1000000000000)::bigint::text, 12, '0'),
            restaurant_states[CASE WHEN i % 10 = 0 THEN 2 ELSE 1 END]
        )
        RETURNING restaurant_id, status INTO new_id, restaurant_state;
        restaurant_ids := array_append(restaurant_ids, new_id);
        IF restaurant_state = restaurant_states[1] THEN
            active_restaurant_slots := array_append(active_restaurant_slots, i);
        END IF;

        FOR attempt IN 1..100 LOOP
            phone_suffix := lpad(floor(random() * 10000000)::int::text, 7, '0');
            INSERT INTO client (login, password, phone_number)
            VALUES (
                login_names[1 + floor(random() * cardinality(login_names))::int]
                    || '_' || phone_suffix,
                md5(random()::text), '+7900' || phone_suffix
            )
            ON CONFLICT DO NOTHING
            RETURNING client_id INTO new_id;
            EXIT WHEN FOUND;
        END LOOP;
        IF new_id IS NULL THEN
            RAISE EXCEPTION 'Не удалось подобрать уникальные логин и телефон за 100 попыток';
        END IF;
        client_ids := array_append(client_ids, new_id);
    END LOOP;

    -- Четыре новых адреса на клиента по BR-11.7 и один общий с соседом.
    FOR i IN 1..value LOOP
        FOR slot IN 1..4 LOOP
            INSERT INTO client_address (client_id, address_id)
            VALUES (client_ids[i], address_ids[value + 4 * (i - 1) + slot]);
        END LOOP;
        IF value > 1 THEN
            INSERT INTO client_address (client_id, address_id)
            VALUES (client_ids[i], address_ids[value + 4 * (i % value) + 1]);
        END IF;
    END LOOP;

    -- Пять блюд ресторана лежат подряд в массивах меню.
    FOR i IN 1..value LOOP
        FOR slot IN 1..5 LOOP
            category_slot := 1 + (i + slot - 2) % value;
            cuisine_slot := 1 + (category_slot - 1) % cardinality(category_names);
            item_price := CASE WHEN slot = 1 THEN 920 + round((random() * 380)::numeric, 2)
                               ELSE 220 + round((random() * 630)::numeric, 2)
                          END;
            INSERT INTO product (
                product_name, product_category_id, price, restaurant_id,
                photo_url, status, description
            )
            VALUES (
                dish_names[cuisine_slot][slot], category_ids[category_slot],
                item_price, restaurant_ids[i],
                CASE WHEN slot % 2 = 0
                     THEN 'https://foodexpress.example/img/dish-' || i || '-' || slot || '.jpg'
                END,
                product_states[CASE WHEN i = 1 OR slot <= 3 THEN 1
                                    ELSE 1 + floor(random() * cardinality(product_states))::int
                               END],
                CASE WHEN slot = 5 THEN 'Цена за килограмм' ELSE 'Блюдо из меню' END
            )
            RETURNING product_id, status INTO new_id, product_state;
            product_ids := array_append(product_ids, new_id);
            product_prices := array_append(product_prices, item_price);
            product_available := array_append(product_available, product_state = product_states[1]);
        END LOOP;
    END LOOP;

    FOR i IN 1..(5 * value) LOOP
        picked_client := 1 + (i - 1) % value;
        picked_restaurant := 1 + floor(random() * value)::int;
        picked_courier := 1 + floor(random() * value)::int;
        IF i BETWEEN 3 AND 5 THEN
            picked_courier := active_courier_slots[
                1 + floor(random() * cardinality(active_courier_slots))::int
            ];
        END IF;
        client_id_for_order := client_ids[picked_client];
        -- Первые четыре круга покрывают выделенные адреса, пятый — общий.
        slot := 1 + (i - 1) / value;
        new_id := CASE WHEN slot = 5 AND value > 1 THEN
                           address_ids[value + 4 * (picked_client % value) + 1]
                       ELSE address_ids[value + 4 * (picked_client - 1) + least(slot, 4)]
                  END;

        first_order_day := hire_dates[picked_courier] + 1;
        last_order_day := least(current_date - 1, dismissal_dates[picked_courier] - 1);
        order_day := first_order_day
            + floor(random() * (last_order_day - first_order_day + 1))::int;
        IF i BETWEEN 3 AND 5 THEN
            order_day := current_date - 1;
        END IF;
        placed_at := order_day + time '11:00' + random() * interval '10 hours';
        paid_at := placed_at + interval '2 minutes';
        order_state := CASE
            WHEN i IN (1, 6) THEN order_states[4]
            WHEN i = 2 THEN order_states[5]
            WHEN i BETWEEN 3 AND 5 THEN order_states[i - 2]
            WHEN order_day >= current_date - 2 THEN
                order_states[1 + floor(random() * cardinality(order_states))::int]
            WHEN random() < 0.15 THEN order_states[5]
            ELSE order_states[4]
        END;
        unfinished := order_state IN (order_states[1], order_states[2], order_states[3]);
        IF unfinished AND NOT (picked_restaurant = ANY(active_restaurant_slots)) THEN
            picked_restaurant := active_restaurant_slots[
                1 + floor(random() * cardinality(active_restaurant_slots))::int
            ];
        END IF;
        IF order_state = order_states[3] THEN
            UPDATE courier
            SET status = courier_states[3]
            WHERE courier_id = courier_ids[picked_courier]
              AND status IS DISTINCT FROM courier_states[3];
        END IF;
        delivered_at := CASE WHEN order_state = order_states[4]
                             THEN placed_at + (25 + floor(random() * 51)::int) * interval '1 minute'
                        END;

        menu_start := 5 * (picked_restaurant - 1) + 1;
        basket_size := 1 + (i - 1 + basket_offset) % 5;
        basket_slots := ARRAY(
            SELECT menu_slot
            FROM generate_series(menu_start, menu_start + 4) AS menu(menu_slot)
            WHERE NOT unfinished OR product_available[menu_slot]
            ORDER BY random()
            LIMIT basket_size
        );
        basket_size := cardinality(basket_slots);
        basket_quantities := '{}';
        total_without_fee := 0;
        FOREACH slot IN ARRAY basket_slots LOOP
            quantity_for_item := 1 + floor(random() * 3)::int;
            IF slot % 5 = 0 THEN
                quantity_for_item := quantity_for_item - 0.5;
            END IF;
            basket_quantities := array_append(basket_quantities, quantity_for_item);
            total_without_fee := total_without_fee + product_prices[slot] * quantity_for_item;
        END LOOP;

        -- 909,09 ₽ за блюда дают ровно 1 000,00 ₽ с учётом округления комиссии.
        IF total_without_fee < 909.09 THEN
            slot := basket_slots[1];
            quantity_for_item := ceil((909.09 - total_without_fee) / product_prices[slot]);
            basket_quantities[1] := basket_quantities[1] + quantity_for_item;
            total_without_fee := total_without_fee + quantity_for_item * product_prices[slot];
        END IF;

        INSERT INTO "order" (
            courier_id, client_id, address_id, restaurant_id, order_timestamp,
            delivery_timestamp, order_amount, status, description
        )
        VALUES (
            courier_ids[picked_courier], client_id_for_order, new_id,
            restaurant_ids[picked_restaurant], placed_at, delivered_at,
            round(total_without_fee, 2), order_state,
            CASE WHEN i % 4 = 0 THEN 'Позвонить перед доставкой' END
        )
        RETURNING order_id, total_amount INTO order_uuid, total_with_fee;

        INSERT INTO order_structure (order_id, product_id, quantity)
        SELECT order_uuid, product_ids[basket_slots[position]], basket_quantities[position]
        FROM generate_subscripts(basket_slots, 1) AS basket(position);

        payment_kind := payment_types[1 + floor(random() * cardinality(payment_types))::int];
        IF unfinished AND payment_kind = 'наличные' THEN
            payment_kind := payment_types[CASE WHEN random() < 0.5 THEN 1 ELSE 3 END];
        END IF;
        INSERT INTO payment (
            order_id, type, amount, transaction_reference, transaction_timestamp, status
        )
        VALUES (
            order_uuid, payment_kind,
            total_with_fee, 'test_' || order_uuid::text, paid_at, payment_states[1]
        );

        kind := CASE WHEN i = 1 THEN review_types[1]
                     WHEN i = 6 THEN review_types[2]
                     WHEN delivered_at IS NULL THEN review_types[3]
                     ELSE review_types[1 + floor(random() * cardinality(review_types))::int]
                END;
        reviewed_id := CASE kind
            WHEN 'блюдо' THEN product_ids[basket_slots[1 + floor(random() * basket_size)::int]]
            WHEN 'ресторан' THEN restaurant_ids[picked_restaurant]
            ELSE order_uuid
        END;
        INSERT INTO review (
            client_id, order_id, entity_type, entity_id, description, photo_url,
            rating, review_timestamp
        )
        VALUES (
            client_id_for_order, order_uuid, kind, reviewed_id,
            CASE kind WHEN 'блюдо' THEN 'Понравилась подача'
                      WHEN 'ресторан' THEN 'Хорошо упаковали заказ'
                      ELSE 'Общие впечатления от заказа'
            END,
            CASE WHEN kind = review_types[1] AND i % 3 = 0
                 THEN 'https://foodexpress.example/img/review-' || order_uuid::text || '.jpg'
            END,
            1 + floor(random() * 5)::int,
            coalesce(delivered_at, paid_at) + interval '10 minutes'
        );
    END LOOP;

    -- Один агрегат заказов и последовательный переход ставки по месяцам.
    FOR monthly IN
        WITH deliveries AS (
            SELECT courier_id, date_trunc('month', order_timestamp) AS month_start,
                   count(*) AS delivery_count, sum(commission) AS commission_sum
            FROM "order"
            WHERE courier_id = ANY (courier_ids)
              AND status = 'доставлен'
              AND order_timestamp >= first_month
              AND order_timestamp < latest_month + interval '1 month'
            GROUP BY courier_id, date_trunc('month', order_timestamp)
        )
        SELECT c.courier_id, c.dismissal_date, months.month_start,
               coalesce(d.delivery_count, 0) AS delivery_count,
               coalesce(d.commission_sum, 0) AS commission_sum
        FROM courier c
        CROSS JOIN generate_series(first_month, latest_month, interval '1 month')
            AS months(month_start)
        LEFT JOIN deliveries d ON d.courier_id = c.courier_id
            AND d.month_start = months.month_start
        WHERE c.courier_id = ANY (courier_ids)
        ORDER BY c.courier_id, months.month_start
    LOOP
        IF current_courier IS DISTINCT FROM monthly.courier_id THEN
            current_courier := monthly.courier_id;
            used_coefficient := 0.1;
        END IF;

        INSERT INTO courier_pay (year, month, courier_id, amount, coefficient_used)
        VALUES (
            extract(year FROM monthly.month_start)::int,
            extract(month FROM monthly.month_start)::int,
            monthly.courier_id, round(used_coefficient * monthly.commission_sum, 2),
            used_coefficient
        );

        IF monthly.dismissal_date IS NULL
           OR monthly.dismissal_date > monthly.month_start + interval '1 month'
        THEN
            used_coefficient := CASE
                WHEN monthly.delivery_count <= 150 THEN 0.1
                WHEN monthly.delivery_count <= 250 THEN 0.2
                WHEN monthly.delivery_count <= 500 THEN 0.3
                ELSE 0.5
            END;
        END IF;
        IF monthly.month_start = latest_month THEN
            UPDATE courier SET coefficient = used_coefficient
            WHERE courier_id = monthly.courier_id;
        END IF;
    END LOOP;
END
$$;

COMMIT;
