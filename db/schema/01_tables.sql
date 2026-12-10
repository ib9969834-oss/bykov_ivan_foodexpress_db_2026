BEGIN;

CREATE SCHEMA bykov_food;

SET LOCAL search_path = bykov_food, exts;

CREATE TYPE restaurant_status AS ENUM ('активен', 'неактивен');

CREATE TYPE product_status AS ENUM ('доступно', 'нет_в_наличии', 'архив');

CREATE TYPE courier_status AS ENUM (
    'свободен',
    'занят',
    'на_доставке',
    'уволен'
);

CREATE TYPE order_status AS ENUM (
    'создан',
    'готовится',
    'в_доставке',
    'доставлен',
    'отменён'
);

CREATE TYPE order_pay_status AS ENUM ('ожидает', 'оплачен', 'ошибка');

CREATE TYPE payment_status AS ENUM ('успех', 'ошибка', 'в_обработке');

CREATE TYPE payment_type AS ENUM ('карта', 'наличные', 'безнал');

CREATE TYPE review_entity_type AS ENUM ('блюдо', 'ресторан', 'заказ');

CREATE TABLE client (
    client_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    login varchar(100) NOT NULL UNIQUE CHECK (login <> ''),
    password varchar(32) NOT NULL CHECK (password ~ '^[0-9a-f]{32}$'),
    phone_number varchar(32) NOT NULL UNIQUE CHECK (phone_number <> '')
);

CREATE TABLE address (
    address_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    street varchar(200) NOT NULL CHECK (street <> ''),
    house_number varchar(30) NOT NULL CHECK (house_number <> ''),
    apartment_office varchar(30),
    UNIQUE NULLS NOT DISTINCT (street, house_number, apartment_office)
);

CREATE TABLE client_address (
    client_id uuid REFERENCES client NOT NULL,
    address_id uuid REFERENCES address NOT NULL,
    PRIMARY KEY (client_id, address_id)
);

CREATE TABLE restaurant (
    restaurant_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    restaurant_name varchar(200) NOT NULL CHECK (restaurant_name <> ''),
    address_id uuid NOT NULL UNIQUE REFERENCES address,
    description text NOT NULL,
    work_start time NOT NULL,
    work_end time NOT NULL CHECK (work_end > work_start),
    inn varchar(12) NOT NULL CHECK (inn <> ''),
    ogrn varchar(15) NOT NULL CHECK (ogrn <> ''),
    settlement_account varchar(20) NOT NULL CHECK (settlement_account <> ''),
    rating numeric(3, 2) CHECK (rating BETWEEN 0 AND 5),
    status restaurant_status NOT NULL
);

CREATE TABLE courier (
    courier_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    last_name varchar(200) NOT NULL CHECK (last_name <> ''),
    first_name varchar(200) NOT NULL CHECK (first_name <> ''),
    patronymic varchar(200) CHECK (patronymic <> ''),
    phone_number varchar(32) NOT NULL CHECK (phone_number <> ''),
    status courier_status NOT NULL,
    hire_date date NOT NULL,
    dismissal_date date,
    coefficient numeric(3, 2) NOT NULL DEFAULT 0.1 CHECK (coefficient BETWEEN 0.1 AND 0.5),
    CHECK (status <> 'уволен' OR dismissal_date IS NOT NULL),
    CHECK (dismissal_date >= hire_date)
);

CREATE TABLE courier_pay (
    year int NOT NULL CHECK (year BETWEEN 1 AND 5874897),
    month int NOT NULL CHECK (month BETWEEN 1 AND 12),
    courier_id uuid NOT NULL REFERENCES courier,
    amount numeric(10, 2) NOT NULL CHECK (amount >= 0 AND amount <> 'NaN'::numeric),
    coefficient_used numeric(3, 2) NOT NULL CHECK (coefficient_used BETWEEN 0.1 AND 0.5),
    PRIMARY KEY (year, month, courier_id)
);

CREATE TABLE product_category (
    product_category_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_category_name varchar(100) NOT NULL CHECK (product_category_name <> '')
);

CREATE TABLE product (
    product_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_name varchar(200) NOT NULL CHECK (product_name <> ''),
    product_category_id uuid NOT NULL REFERENCES product_category,
    price numeric(7, 2) NOT NULL CHECK (price >= 0 AND price <> 'NaN'::numeric),
    restaurant_id uuid NOT NULL REFERENCES restaurant,
    photo_url text,
    rating numeric(3, 2) CHECK (rating BETWEEN 0 AND 5),
    status product_status NOT NULL,
    description text NOT NULL
);

CREATE TABLE "order" (
    order_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    courier_id uuid REFERENCES courier,
    client_id uuid NOT NULL REFERENCES client,
    address_id uuid NOT NULL REFERENCES address,
    restaurant_id uuid NOT NULL REFERENCES restaurant,
    order_timestamp timestamp NOT NULL DEFAULT localtimestamp,
    delivery_timestamp timestamp,
    order_amount numeric(9, 2) NOT NULL CHECK (order_amount <> 'NaN'::numeric),
    commission numeric(9, 2) NOT NULL
        GENERATED ALWAYS AS (round(order_amount * 0.1, 2)) STORED,
    total_amount numeric(10, 2) NOT NULL
        GENERATED ALWAYS AS (order_amount + round(order_amount * 0.1, 2)) STORED,
    status order_status NOT NULL,
    pay_status order_pay_status NOT NULL DEFAULT 'ожидает',
    description text,
    CHECK (status NOT IN ('в_доставке', 'доставлен') OR courier_id IS NOT NULL),
    FOREIGN KEY (client_id, address_id) REFERENCES client_address,
    CHECK (total_amount >= 1000),
    CHECK (delivery_timestamp >= order_timestamp),
    CHECK (status <> 'доставлен' OR delivery_timestamp IS NOT NULL)
);

CREATE TABLE order_structure (
    order_id uuid NOT NULL REFERENCES "order",
    product_id uuid NOT NULL REFERENCES product,
    quantity numeric(12, 3) NOT NULL
        CHECK (quantity > 0 AND quantity <> 'NaN'::numeric),
    unit_price numeric(7, 2) NOT NULL
        CHECK (unit_price >= 0 AND unit_price <> 'NaN'::numeric),
    PRIMARY KEY (order_id, product_id)
);

CREATE TABLE payment (
    payment_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    order_id uuid NOT NULL REFERENCES "order",
    type payment_type NOT NULL,
    amount numeric(10, 2) NOT NULL CHECK (amount <> 'NaN'::numeric),
    transaction_reference varchar(200) NOT NULL UNIQUE CHECK (transaction_reference <> ''),
    transaction_timestamp timestamp NOT NULL,
    status payment_status NOT NULL
);

CREATE UNIQUE INDEX payment_one_success
    ON payment (order_id)
    WHERE status = 'успех';

CREATE TABLE review (
    review_id uuid PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    client_id uuid NOT NULL REFERENCES client,
    review_timestamp timestamp NOT NULL DEFAULT localtimestamp,
    entity_id uuid NOT NULL,
    entity_type review_entity_type NOT NULL,
    order_id uuid NOT NULL REFERENCES "order",
    description text NOT NULL,
    photo_url text,
    rating numeric(3, 2) NOT NULL CHECK (rating BETWEEN 1 AND 5),
    UNIQUE (order_id, entity_type, entity_id)
);

COMMIT;
